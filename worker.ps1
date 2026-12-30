$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class NativeQQ {
 delegate bool Callback(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(Callback c,IntPtr l);
 public static IntPtr[] VisibleWindows(uint[] pids){
  var hits=new System.Collections.Generic.List<IntPtr>();
  bool ok=EnumWindows(delegate(IntPtr h,IntPtr l){
   if(IsWindowVisible(h) && Array.IndexOf(pids,Owner(h))>=0) hits.Add(h);
   return true;
  },IntPtr.Zero);
  if(!ok) throw new InvalidOperationException("Window enumeration failed");
  return hits.ToArray();
 }
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p,Callback c,IntPtr l);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h,uint flags);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 public static uint Owner(IntPtr h){uint id; GetWindowThreadProcessId(h,out id); return id;}
 public static IntPtr Front(){
  var h=GetForegroundWindow(); var root=GetAncestor(h,2);
  return root==IntPtr.Zero?h:root;
 }
 [StructLayout(LayoutKind.Sequential)]
 struct GuiThreadInfo {
  public int size,flags;
  public IntPtr active,focus,capture,menuOwner,moveSize,caret;
  public int left,top,right,bottom;
 }
 [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread,ref GuiThreadInfo info);
 public static IntPtr KeyboardFocus(IntPtr root){
  uint pid;
  uint thread=GetWindowThreadProcessId(root,out pid);
  var info=new GuiThreadInfo { size=Marshal.SizeOf(typeof(GuiThreadInfo)) };
  if(thread==0 || !GetGUIThreadInfo(thread,ref info) || info.focus==IntPtr.Zero)
   return IntPtr.Zero;
  return GetAncestor(info.focus,2)==root ? info.focus : IntPtr.Zero;
 }
 [DllImport("user32.dll",ExactSpelling=true)] public static extern bool PostMessageW(IntPtr h,uint m,IntPtr w,IntPtr l);
 public static IntPtr Renderer(IntPtr p){
  IntPtr r=IntPtr.Zero; int n=0;
  EnumChildWindows(p,delegate(IntPtr h,IntPtr l){
   var b=new StringBuilder(256);GetClassName(h,b,256);
   if(b.ToString()=="Chrome_RenderWidgetHostHWND"){r=h;n++;}return true;
  },IntPtr.Zero);
  return n==1?r:IntPtr.Zero;
 }
}
"@
$scope=[Windows.Automation.TreeScope]::Descendants
$all=[Windows.Automation.Condition]::TrueCondition
$classCache=[Windows.Automation.CacheRequest]::new()
$classCache.Add([Windows.Automation.AutomationElement]::ClassNameProperty)
function Get-QQWindow {
 # Asking every desktop application for its UIA name can block on unrelated windows.
 $pids=[uint32[]]@(Get-Process -Name QQ -ErrorAction SilentlyContinue | ForEach-Object {$_.Id})
 $wins=@(foreach($hwnd in [NativeQQ]::VisibleWindows($pids)){
   $candidate=[Windows.Automation.AutomationElement]::FromHandle($hwnd)
   if($candidate.Current.Name -eq 'QQ' -and $candidate.Current.ProcessId -in $pids -and
      [IntPtr]$candidate.Current.NativeWindowHandle -eq $hwnd){$candidate}
 })
 if($wins.Count -ne 1){throw 'Open exactly one official QQ main window'}
 return $wins[0]
}
function Get-Nodes($window){
 $classCache.Push()
 try {return ,$window.FindAll($scope,$all)} finally {$classCache.Pop()}
}
$txt=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,[Windows.Automation.ControlType]::Text)
function Parts($node){
 foreach($part in $node.FindAll($scope,$txt)){if($part.Current.Name){$part.Current.Name}}
}
function One($nodes,$cls){
 $hits=@(foreach($node in $nodes){if($node.Cached.ClassName -cmatch "(^| )$cls( |$)"){$node}})
 if($hits.Count -ne 1){throw "Missing or ambiguous: $cls"}
 $hits[0]
}
function Title($tree=(Get-Nodes $win)) {
 $n=One $tree 'chat-header__contact-name'
 $name=$n.Current.Name
 if($name){return $name}
 return (@(Parts $n) -join '')
}
function Draft($e){
 $v=$e.GetCurrentPattern([Windows.Automation.TextPattern]::Pattern).DocumentRange.GetText(-1)
 $v.TrimEnd([char[]](13,10))
}
function Restore-Editor($origin,$ownerId,$saved,$qqHandle,$renderer){
 $method='already'
 for($step=0;$step -lt 3;$step++){
   $front=[NativeQQ]::Front()
   if($front -notin @($origin,$qqHandle,$renderer)){return 'skipped: another window active'}
   if([NativeQQ]::Owner($origin) -ne $ownerId -or [NativeQQ]::IsIconic($origin) -or ![NativeQQ]::IsWindowVisible($origin)){return 'skipped: source unavailable'}
   if($front -eq $origin){return "window restored via $method"}
   try {
     if($step -eq 0){
       $method='Win32'
       [void][NativeQQ]::SetForegroundWindow($origin)
     } elseif($step -eq 1){
       if(!$saved){continue}
       $method='UIA control'
       $saved.SetFocus()
     } else {
       $method='UIA window'
       $root=[Windows.Automation.AutomationElement]::FromHandle($origin)
       if([NativeQQ]::Front() -notin @($qqHandle,$renderer)){continue}
       $root.SetFocus()
     }
   } catch {continue}
   for($j=0;$j -le 10;$j++){
     if($j){Start-Sleep -Milliseconds 15}
     $front=[NativeQQ]::Front()
     if($front -eq $origin){
       if([NativeQQ]::Owner($origin) -ne $ownerId){return 'skipped: source unavailable'}
       return "window restored via $method"
     }
     if($front -notin @($qqHandle,$renderer)){return 'skipped: another window active'}
   }
 }
 return 'failed: check VS Code focus'
}
# Only compare identities in memory. Never read the editor name or contents.
function Get-EditorFocus($origin){
 $keyboard=[NativeQQ]::KeyboardFocus($origin).ToInt64()
 $control=$null
 $runtime=$null
 try {
   $focused=[Windows.Automation.AutomationElement]::FocusedElement
   $node=$focused
   for($i=0;$node -and $i -lt 40;$i++){
     $handle=[IntPtr]$node.Current.NativeWindowHandle
     if($handle -ne [IntPtr]::Zero){
       if($handle -eq $origin -or [NativeQQ]::GetAncestor($handle,2) -eq $origin){
         $runtime=$focused.GetRuntimeId() -join ','
         $control=$focused
       }
       break
     }
     $node=[Windows.Automation.TreeWalker]::RawViewWalker.GetParent($node)
   }
 } catch {}
 return @{Keyboard=$keyboard;Runtime=$runtime;Control=$control}
}
function Compare-FocusId($before,$after){
 if(!$before -or !$after){return 'unknown'}
 if($before -eq $after){return 'same'}
 return 'changed'
}
function Measure-EditorFocus($origin,$ownerId,$before){
 $window='other'
 $keyboard='unknown'
 $control='unknown'
 if([NativeQQ]::Front() -eq $origin -and [NativeQQ]::Owner($origin) -eq $ownerId){
   $after=Get-EditorFocus $origin
   if([NativeQQ]::Front() -eq $origin -and [NativeQQ]::Owner($origin) -eq $ownerId){
     $window='same'
     $keyboard=Compare-FocusId $before.Keyboard $after.Keyboard
     $control=Compare-FocusId $before.Runtime $after.Runtime
   }
 }
 return "window=$window keyboard=$keyboard control=$control"
}
function Confirm-Target($req,$h,$title,$rows){
 if($req.op -ne 'focus-prepare'){
   if("$h" -ne $req.session){throw 'QQ window changed'}
   if($title -cne $req.title){throw 'QQ chat title changed'}
 }
 $matchesFound=@($rows | Where-Object {$_ -ceq $title}).Count
 if(!$matchesFound){throw 'QQ chat missing from visible recent list'}
 if($matchesFound -gt 1){throw 'QQ chat name is ambiguous'}
}
function Assert-QQFocus($editor,$h,$r){
 if(!$editor.Current.HasKeyboardFocus -or [NativeQQ]::GetForegroundWindow() -notin @($h,$r)){
   throw 'Lost focus. Check QQ draft before continuing.'
 }
}
function Write-QQDraft($editor,$h,$r,[string]$text){
 # Post in order, without a Windows timer tick between UTF-16 code units.
 foreach($ch in $text.ToCharArray()){
   Assert-QQFocus $editor $h $r
   if(![NativeQQ]::PostMessageW($r,258,[IntPtr][int]$ch,[IntPtr]1)){throw 'Input failed. Check QQ draft.'}
 }
 $wait=[Diagnostics.Stopwatch]::StartNew()
 do {
   Assert-QQFocus $editor $h $r
   $draft=Draft $editor
   if($text.Equals($draft,[StringComparison]::Ordinal)){return}
   if(!$text.StartsWith($draft,[StringComparison]::Ordinal)){break}
   Start-Sleep -Milliseconds 5
 } while($wait.ElapsedMilliseconds -lt 400)
 throw 'Incomplete or conflicting QQ draft. Check manually.'
}
function Submit-QQDraft($win,$editor,$h,$r,$title,$text){
 # One fresh tree for the button and header. Draft and focus are always live.
 $currentNodes=Get-Nodes $win
 $button=One $currentNodes 'send-msg'
 if((Title $currentNodes) -cne $title -or !$button.Current.IsEnabled){throw 'Check QQ chat and draft manually'}
 $invoke=$button.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern)
 if(!$text.Equals((Draft $editor),[StringComparison]::Ordinal)){throw 'QQ draft changed. Check manually.'}
 Assert-QQFocus $editor $h $r
 try {
   $invoke.Invoke()
   $wait=[Diagnostics.Stopwatch]::StartNew()
   do {
     $draft=Draft $editor
     if(!$draft){return}
     if(!$text.Equals($draft,[StringComparison]::Ordinal)){break}
     Start-Sleep -Milliseconds 5
   } while($wait.ElapsedMilliseconds -lt 500)
 } catch {}
 throw 'Delivery uncertain. Check QQ before retry.'
}
function ProcessRequest($req){
 $preparation=[Diagnostics.Stopwatch]::StartNew()
 if($req.op -in @('send','focus-test')){
   $origin=[NativeQQ]::Front()
   $ownerId=[NativeQQ]::Owner($origin)
   if(!$ownerId -or (Get-Process -Id $ownerId).ProcessName -notin @('Code','Code - Insiders')){throw 'Keep VS Code in foreground'}
 }
 $win=Get-QQWindow
 $h=[IntPtr]$win.Current.NativeWindowHandle
 if($req.op -eq 'window'){
   $process=Get-Process -Id $win.Current.ProcessId
   if($process.ProcessName -ne 'QQ'){throw 'QQ window changed'}
   return @{hwnd=$h.ToInt64();pid=$process.Id;started=$process.StartTime.ToFileTimeUtc()}
 }
 $nodes=Get-Nodes $win
 $rows=@(foreach($n in $nodes){
   if($n.Cached.ClassName -match '^recent-contact-item( |$)'){
     $parts=@(Parts $n)
     if($parts.Count){[string]$parts[0]}
   }
 })
 if(!$rows.Count){throw 'No contacts. Open QQ chats and enable Narrator once.'}
 $title=Title $nodes
 if(!$title){throw 'Open a chat first'}
 if($req.op -eq 'read'){
   $messages=@(foreach($n in $nodes){
     if($n.Cached.ClassName -ceq 'message'){
       $line=@(Parts $n) -join ' '
       if($line){$line}
     }
   })
   if((Title) -cne $title){throw 'Chat changed'}
   return @{title=$title;rows=$rows;messages=$messages;session="$h"}
 }
 $probe=$req.op -in @('focus-prepare','focus-test')
 if(!$probe -and ($req.op -ne 'send' -or $env:QQ_ALLOW_SEND -ne '1')){throw 'Read only'}
 Confirm-Target $req $h $title $rows
 $r=[NativeQQ]::Renderer($h)
 if(!$r.ToInt64() -or [NativeQQ]::IsIconic($h)){throw 'Restore QQ first'}
 $editor=One $nodes 'ExEditor-qq-msg-editor'
 if((Draft $editor) -or $editor.Current.ClassName -notmatch 'is-empty'){throw 'Clear draft first'}
 if($req.op -eq 'focus-prepare'){return @{title=$title;session="$h"}}
 if([NativeQQ]::Front() -ne $origin){throw 'Foreground changed during preparation'}
 $before=Get-EditorFocus $origin
 if([NativeQQ]::Front() -ne $origin -or [NativeQQ]::Owner($origin) -ne $ownerId){throw 'Foreground changed before focus'}
 $prepareMs=$preparation.ElapsedMilliseconds
 $stage='focus'
 $clock=[Diagnostics.Stopwatch]::StartNew()
 try {
   $editor.SetFocus()
   while(!$editor.Current.HasKeyboardFocus -or $editor.Current.ClassName -notmatch 'ProseMirror-focused'){
     if($clock.ElapsedMilliseconds -ge 500 -or [NativeQQ]::Front() -notin @($origin,$h,$r)){throw 'QQ focus unavailable'}
     Start-Sleep -Milliseconds 5
   }
   if((Title) -cne $title -or (Draft $editor)){throw 'Chat or draft changed'}
   Assert-QQFocus $editor $h $r
   if($probe){return @{test='QQ focused; no input or send'}}
   $stage='input'
   Write-QQDraft $editor $h $r $req.text
   $stage='submit'
   Submit-QQDraft $win $editor $h $r $title $req.text
   $stage='cleared'
 } finally {
   try {
     $status=Restore-Editor $origin $ownerId $before.Control $h $r
     $duration=$clock.ElapsedMilliseconds
     [Console]::Error.WriteLine("[Focus] $status | elapsed=${duration}ms prepare=${prepareMs}ms stage=$stage")
     $checks=@(0)
     if($probe){$checks=@(200,1000)}
     foreach($delay in $checks){
       $remaining=$duration+$delay-$clock.ElapsedMilliseconds
       if($remaining -gt 0){Start-Sleep -Milliseconds $remaining}
       $at=$clock.ElapsedMilliseconds-$duration
       $sample=Measure-EditorFocus $origin $ownerId $before
       [Console]::Error.WriteLine("[Focus] +${at}ms | $sample")
     }
   } catch {[Console]::Error.WriteLine('[Focus] restore or measurement failed')}
 }
 if((Title) -cne $title -or (Draft $editor)){throw 'Delivery uncertain. Check QQ before retry.'}
 return @{clicked=$true}
}
while($null -ne ($line=[Console]::ReadLine())){
 try{$result=ProcessRequest (ConvertFrom-Json -InputObject $line)}
 catch{$result=@{error=$_.Exception.Message}}
 [Console]::WriteLine((ConvertTo-Json -InputObject $result -Depth 5 -Compress))
}
