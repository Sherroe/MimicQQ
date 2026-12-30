# Manual QQNT edge experiment. No typing, no sending, no changes to the guard's saved placement.
param([int[]]$Widths=@(0,1,2,5,10),[switch]$Corner,[string]$RoundTripTo='',[string[]]$Pair,
      [ValidateRange(600,15000)][int]$HoldMs=600)
$ErrorActionPreference='Stop'
$base=if($PSScriptRoot){$PSScriptRoot}elseif(Test-Path .\tests\test_edge.ps1){'.\tests'}else{'.'}
$source=Get-Content -LiteralPath (Join-Path $base '..\worker.ps1') -Raw -Encoding UTF8
Invoke-Expression $source.Substring(0,$source.IndexOf('while($null -ne ($line='))
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class EdgeProbe {
 [StructLayout(LayoutKind.Sequential)] public struct Rect { public int left,top,right,bottom; }
 [StructLayout(LayoutKind.Sequential)] struct Info { public int size; public Rect monitor,work; public uint flags; }
 [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m,ref Info info);
 [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h,out Rect r);
 [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,uint flags);
 [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr dpi);
 [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h,int attr,out Rect r,int size);
 public static Rect Monitor(IntPtr m){
   Info i=new Info(); i.size=Marshal.SizeOf(typeof(Info));
   if(!GetMonitorInfo(m,ref i))throw new InvalidOperationException("Monitor unavailable");
   return i.monitor;
 }
 public static Rect Bounds(IntPtr h,bool frame){
   Rect r;
   if(frame ? DwmGetWindowAttribute(h,9,out r,16)!=0 : !GetWindowRect(h,out r))
     throw new InvalidOperationException("Bounds unavailable");
   return r;
 }
 public static void Move(IntPtr h,int x,int y){
   if(!SetWindowPos(h,IntPtr.Zero,x,y,0,0,0x15))throw new InvalidOperationException("Move failed");
 }
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 public static int samples,active,moved;
 static volatile bool running;
 static System.Threading.Thread thread;
 public static void Start(IntPtr h,Rect expected){
   samples=active=moved=0;
   running=true;
   thread=new System.Threading.Thread(()=>{
     SetThreadDpiAwarenessContext(new IntPtr(-4));
     while(running){
       Rect r;
       if(!GetWindowRect(h,out r) || !r.Equals(expected))moved++;
       if(GetForegroundWindow()==h)active++;
       samples++;
       System.Threading.Thread.Sleep(5);
     }
   });
   thread.IsBackground=true;
   thread.Start();
 }
 public static void Stop(){running=false;thread.Join();}
}
"@
function Assert-Window {
 if([NativeQQ]::Owner($h) -ne $owner -or [NativeQQ]::IsIconic($h) -or
    ![NativeQQ]::IsWindowVisible($h)){throw 'QQ window changed'}
}
function Test-RoundTrip {
 # Only when the caller explicitly selects a second chat. One attempt per leg.
 if(!$onMonitor){throw 'Need a visible edge'}
 if(!$Pair){$Pair=@($initial,$RoundTripTo)}
 if($Pair.Count -ne 2 -or !$Pair[0] -or !$Pair[1] -or $Pair[0] -eq $Pair[1]){throw 'Need two distinct chats'}
 if($Pair[1] -ceq $initial){$Pair=@($Pair[1],$Pair[0])}
 $snapshot=Get-Nodes $win
 [void](Find-OpenTarget $snapshot $initial)
 foreach($name in $Pair){[void](Find-OpenTarget $snapshot $name)}
 if(Draft (One $snapshot 'ExEditor-qq-msg-editor')){throw 'Draft present'}
 $pids=[uint32[]]@(Get-Process -Name chrome,msedge -ErrorAction SilentlyContinue|ForEach-Object {$_.Id})
 $apps=@(foreach($handle in [NativeQQ]::VisibleWindows($pids)){
   $app=[Windows.Automation.AutomationElement]::FromHandle($handle)
   if($app.Current.Name -match '^MimicQQ [a-f0-9]{10}'){$app}
 })
 if($apps.Count -ne 1){throw 'Expected one MimicQQ client'}
 $client=[IntPtr]$apps[0].Current.NativeWindowHandle
 $env:QQ_WEB_CAPTION=[regex]::Match($apps[0].Current.Name,'^MimicQQ [a-f0-9]{10}').Value
 if(!$env:QQ_WEB_CAPTION){throw 'MimicQQ window changed'}
 if([NativeQQ]::IsIconic($client)){throw 'MimicQQ is minimized'}
 if([NativeQQ]::Front() -ne $client){
   [void][NativeQQ]::SetForegroundWindow($client)
   Start-Sleep -Milliseconds 180
   if([NativeQQ]::Front() -ne $client){
     $buttons=@(foreach($node in (Get-Nodes $apps[0])){
       if($node.Current.ControlType -eq [Windows.Automation.ControlType]::Button -and
          $node.Current.IsKeyboardFocusable -and $node.Current.Name -ceq 'MimicQQ'){$node}
     })
     if($buttons.Count -eq 1){$buttons[0].SetFocus()}
     Start-Sleep -Milliseconds 180
   }
   if([NativeQQ]::Front() -ne $client){
     'Waiting for MimicQQ foreground, no input or switch yet'
     for($i=0;$i -lt 150 -and [NativeQQ]::Front() -ne $client;$i++){Start-Sleep -Milliseconds 100}
   }
 }
 $previous=$initial
 $route=@($Pair[1],$Pair[0])
 if($initial -cne $Pair[0]){$route=@($Pair[0])+$route}
 foreach($target in $route){
   Assert-Window
   if([NativeQQ]::Front() -ne $client -or !([EdgeProbe]::Bounds($h,$false)).Equals($placed)){
     throw 'Focus or window position changed'
   }
   $clock=[Diagnostics.Stopwatch]::StartNew()
   [EdgeProbe]::Start($h,$placed)
   try {
     $result=ProcessRequest @{op='open';title=$target;previous=$previous;session="$h"}
   } finally {
     [EdgeProbe]::Stop()
     "samples=$([EdgeProbe]::samples) qqForeground=$([EdgeProbe]::active) moved=$([EdgeProbe]::moved)"
   }
   $openMs=$clock.ElapsedMilliseconds
   $read=ProcessRequest @{op='read'}
   $readMs=$clock.ElapsedMilliseconds
   $check=Get-Nodes $win
   $row=Find-OpenTarget $check $target
   if(!$result.opened -or $read.title -cne $target -or !(Test-OpenComplete $check $row $target)){
     throw 'Selection mismatch'
   }
   $steady=([EdgeProbe]::Bounds($h,$false)).Equals($placed)
   $focusNow=[NativeQQ]::Front() -eq $client
   Start-Sleep -Milliseconds 1000
   $focusLater=[NativeQQ]::Front() -eq $client
   "edge=$px verified=True openMs=$openMs withReadMs=$readMs steady=$steady clientFocus=$focusNow focus1s=$focusLater"
   if(!$steady -or !$focusLater){throw 'Position or focus changed'}
   $previous=$target
 }
}
if(($RoundTripTo -or $Pair) -and ($Widths.Count -ne 1 -or $Widths[0] -le 0)){throw 'Select a single positive width'}
$prior=[EdgeProbe]::SetThreadDpiAwarenessContext([IntPtr](-4))
if(!$prior.ToInt64()){throw 'Cannot use physical pixels'}
$moveStarted=$false
try {
 $win=Get-QQWindow
 $h=[IntPtr]$win.Current.NativeWindowHandle
 $owner=$win.Current.ProcessId
 Assert-Window
 $original=[EdgeProbe]::Bounds($h,$false)
 $monitor=[EdgeProbe]::Monitor([NativeQQ]::MonitorFromWindow($h,2))
 $parked=$original.left -eq ($monitor.right-1) -and $original.top -eq ($monitor.bottom-1)
 if(!$parked){
   throw 'Start with QQ parked via MimicQQ'
 }
 $origin=[NativeQQ]::Front()
 $initial=Title
 $y=[Math]::Max($monitor.top,[Math]::Min($original.top,$monitor.bottom-64))
 foreach($px in $Widths){
   if($px -lt 0 -or $px -gt 16){throw 'Out of range'}
   if($Corner){$y=$monitor.bottom-$px}
   Assert-Window
   if($moveStarted -and !([EdgeProbe]::Bounds($h,$false)).Equals($placed)){throw 'Window moved externally'}
   $moveStarted=$true
   [EdgeProbe]::Move($h,($monitor.right-$px),$y)
   $placed=[EdgeProbe]::Bounds($h,$false)
   $hold=[Diagnostics.Stopwatch]::StartNew()
   $first=-1
   $dropped=$false
   $retained=$true
   do {
     Start-Sleep -Milliseconds 50
     if([NativeQQ]::Front() -ne $origin){$retained=$false}
     if([NativeQQ]::Renderer($h).ToInt64()){
       if($first -lt 0){$first=$hold.ElapsedMilliseconds}
     }elseif($first -ge 0){$dropped=$true}
   }while($hold.ElapsedMilliseconds -lt $HoldMs)
   $frame=[EdgeProbe]::Bounds($h,$true)
   $onMonitor=[NativeQQ]::MonitorFromWindow($h,0).ToInt64() -ne 0
   $elapsed=[Diagnostics.Stopwatch]::StartNew()
   $tree=Get-Nodes $win
   $same=[string]::Equals((Title $tree),$initial,[StringComparison]::Ordinal)
   $rows=@(foreach($n in $tree){if($n.Cached.ClassName -match '^recent-contact-item( |$)'){$n}})
   $selected=@($rows | Where-Object {$_.Cached.ClassName -match 'item--selected'})
   $matchesTitle=$selected.Count -eq 1 -and (Get-RecentName $selected[0]) -ceq $initial
   $ms=$elapsed.ElapsedMilliseconds
   $renderer=[NativeQQ]::Renderer($h).ToInt64() -ne 0
   $height=[Math]::Max(0,[Math]::Min($monitor.bottom,$frame.bottom)-$frame.top)
   "edge=$px frame=$([Math]::Max(0,$monitor.right-$frame.left))x$height attached=$onMonitor title=$same selected=$matchesTitle rows=$($rows.Count) renderer=$renderer firstMs=$first dropped=$dropped foreground=$retained treeMs=$ms"
   if(!$same -or !$matchesTitle){throw 'Chat changed during measurement'}
   if($RoundTripTo -or $Pair){Test-RoundTrip}
 }
} finally {
 try {
   if($moveStarted){
     Assert-Window
     if($placed -and ([EdgeProbe]::Bounds($h,$false)).Equals($placed)){
       [EdgeProbe]::Move($h,$original.left,$original.top)
     }
     "restored=$(([EdgeProbe]::Bounds($h,$false)).Equals($original))"
   }
 } finally {[void][EdgeProbe]::SetThreadDpiAwarenessContext($prior)}
}
