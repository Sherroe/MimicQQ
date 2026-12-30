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
 [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr h,uint flags);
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
$messageCache=$classCache.Clone()
$messageCache.Add([Windows.Automation.AutomationElement]::ControlTypeProperty)
$messageCache.Add([Windows.Automation.AutomationElement]::NameProperty)
function Class-Filter($name){
 return [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ClassNameProperty,$name)
}
$headerFilter=Class-Filter 'chat-header__contact-name'
$submitFilter=[Windows.Automation.OrCondition]::new($headerFilter,(Class-Filter 'send-msg'))
$paneFilter=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,[Windows.Automation.ControlType]::Pane)
$actionFilter=[Windows.Automation.OrCondition]::new($headerFilter,$paneFilter,(Class-Filter 'ProseMirror ExEditor-qq-msg-editor is-empty'))
$viewFilter=[Windows.Automation.OrCondition]::new($headerFilter,$paneFilter,(Class-Filter 'message'))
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
function Get-Nodes($window,$cache=$classCache,$condition=$all,$depth=$scope){
 $cache.Push()
 try {return ,$window.FindAll($depth,$condition)} finally {$cache.Pop()}
}
function Get-View($win,$action){
 try {
   $condition=if($action){$actionFilter}else{$viewFilter}
   $small=Get-Nodes $win $classCache $condition
   $null=One $small 'chat-header__contact-name'
   if($action){$null=One $small 'ExEditor-qq-msg-editor'}
   $rail=One $small 'recent-contact-list'
   $rows=Get-Nodes $rail $classCache $all ([Windows.Automation.TreeScope]::Children)
   if(!$rows.Count -or $rows[0].Cached.ClassName -notmatch '^recent-contact-item( |$)'){throw 'List changed'}
   return ,(@($small)+@($rows))
 } catch {return ,(Get-Nodes $win)}
}
$txt=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,[Windows.Automation.ControlType]::Text)
function Get-RecentName($row){
 $first=$row.FindFirst($scope,$txt)
 if(!$first){return ''}
 $walker=[Windows.Automation.TreeWalker]::RawViewWalker
 $info=$walker.GetParent($first)
 if(!$info -or $info.Current.ClassName -cnotmatch '(^| )item__info( |$)'){return ''}
 return Join-RecentName $first $walker
}
function Join-RecentName($part,$walker){
 # Only the leading raw Text siblings belong to the name. The control
 # view flattens the timestamp and summary into the same list of Texts.
 $name=[Text.StringBuilder]::new()
 while($part -and $part.Current.ControlType -eq [Windows.Automation.ControlType]::Text){
   [void]$name.Append([string]$part.Current.Name)
   $part=$walker.GetNextSibling($part)
 }
 return $name.ToString()
}
function Get-MessageRow($nodes,$walker=[Windows.Automation.TreeWalker]::RawViewWalker){
 $area='text'
 $fields=@{stamp=@();badge=@();sender=@();text=@()}
 $picture=$false
 $raw=foreach($node in $nodes){
   $classes=$node.Cached.ClassName -csplit '\s+'
   if($area -ne 'body'){
     if($classes -ccontains 'message__timestamp'){$area='stamp'}
     elseif($classes -ccontains 'message-container'){$area='header'}
     elseif($classes -ccontains 'msg-content-container'){$area='body'}
   }
   if($classes -ccontains 'pic-element'){$picture=$true}
   if($node.Cached.ControlType -ne [Windows.Automation.ControlType]::Text -or !$node.Cached.Name){continue}
   $value=$node.Cached.Name
   $value
   $field='text'
   if($area -eq 'stamp'){$field='stamp'}
   elseif($area -eq 'header'){
     # The control view flattens member labels and nickname into sibling Text nodes.
     $parent=$walker.GetParent($node)
     if($parent.Current.ClassName -cmatch '(^| )user-name( |$)'){$field='sender'}
     elseif($parent.Current.ClassName -cmatch '(^| )(group-member-label|q-tag)( |$)'){$field='badge'}
   }
   $fields[$field]+=$value
 }
 if(!$raw){return}
 $text=$fields.text -join ' '
 if(!$text -and $picture){$text='[图片]'}
 return @{raw=($raw -join ' ');text=$text;stamp=($fields.stamp -join ' ');
          badge=($fields.badge -join ' ');sender=($fields.sender -join '');
          mine=((Get-MessageSide $nodes) -eq 'self')}
}
function Get-MessageSide($nodes){
 # The outer message container owns the row, even if it quotes another message.
 foreach($node in $nodes){
   $classes=$node.Cached.ClassName -csplit '\s+'
   if($classes -ccontains 'message-container'){
     if($classes -ccontains 'message-container--self'){return 'self'}
     break
   }
 }
 foreach($node in $nodes){
   $classes=$node.Cached.ClassName -csplit '\s+'
   if($classes -ccontains 'msg-content-container'){
     if($classes -ccontains 'container--others'){return 'other'}
     if($classes -ccontains 'container--self'){return 'self'}
     break
   }
 }
 return 'unknown'
}
function One($nodes,$cls){
 $hits=@(foreach($node in $nodes){if($node.Cached.ClassName -cmatch "(^| )$cls( |$)"){$node}})
 if($hits.Count -ne 1){throw "Missing or ambiguous: $cls"}
 $hits[0]
}
function Read-Header($n){
 $name=$n.Current.Name
 if($name){return $name}
 return ($n.FindAll($scope,$txt) | ForEach-Object {$_.Current.Name}) -join ''
}
function Title($tree){
 if($null -ne $tree){return Read-Header (One $tree 'chat-header__contact-name')}
 # Never keep an automation element across requests or an Invoke.
 if($liveHeader){
   try {
     $value=Read-Header $liveHeader
     if($value){return $value}
   } catch {}
 }
 $matches=Get-Nodes $win $classCache $headerFilter
 if(!$matches.Count){$matches=Get-Nodes $win}
 return Read-Header (One $matches 'chat-header__contact-name')
}
function Wait-ChatTitle($expected){
 # QQ may rebuild the header after Invoke. Retry only the read.
 $timer=[Diagnostics.Stopwatch]::StartNew()
 $liveHeader=$null
 do {
   Start-Sleep -Milliseconds 15
   try {$actual=Title} catch {continue}
   if([string]::Equals($actual,$expected,[StringComparison]::Ordinal)){return}
 } while($timer.ElapsedMilliseconds -lt 4000)
 throw 'Open timeout'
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
 $currentNodes=Get-Nodes $win $classCache $submitFilter
 try {$button=One $currentNodes 'send-msg';$null=One $currentNodes 'chat-header__contact-name'}
 catch {$currentNodes=Get-Nodes $win;$button=One $currentNodes 'send-msg'}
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
function Assert-Origin($origin,$ownerId){
 if(!$ownerId -or [NativeQQ]::Front() -ne $origin -or [NativeQQ]::Owner($origin) -ne $ownerId){throw 'Foreground changed'}
 $processName=(Get-Process -Id $ownerId).ProcessName
 if($env:QQ_WEB_CAPTION){
   if($processName -notin @('msedge','chrome')){throw 'Keep MimicQQ in foreground'}
   $caption=[Windows.Automation.AutomationElement]::FromHandle($origin).Current.Name
   if(!$caption -or !$caption.StartsWith($env:QQ_WEB_CAPTION,[StringComparison]::Ordinal)){throw 'MimicQQ window changed'}
 } elseif($processName -notin @('Code','Code - Insiders')){throw 'Keep VS Code in foreground'}
}
function Find-OpenTarget($tree,$name){
 $hits=@(foreach($node in $tree){
   if($node.Cached.ClassName -match '^recent-contact-item( |$)' -and
      [string]::Equals((Get-RecentName $node),$name,[StringComparison]::Ordinal)){$node}
 })
 if($hits.Count -gt 1){throw 'QQ chat name is ambiguous'}
 if(!$hits.Count -or !$hits[0].Current.IsEnabled){throw 'Open target unavailable'}
 return $hits[0]
}
function Test-OpenComplete($tree,$target,$expected){
 # Chromium can publish the previous click only after the window is on a monitor.
 if(![string]::Equals((Title $tree),$expected,[StringComparison]::Ordinal)){return $false}
 if($target.Cached.ClassName -notmatch '(^| )recent-contact-item--selected( |$)'){
   throw 'QQ chat title changed'
 }
 return $true
}
function Wait-QQWindow($h){
 # The guard restores minimized windows independently. Never repeat an action.
 if(![NativeQQ]::IsIconic($h)){return}
 $timer=[Diagnostics.Stopwatch]::StartNew()
 do {
   Start-Sleep -Milliseconds 20
   if(![NativeQQ]::IsIconic($h) -and [NativeQQ]::MonitorFromWindow($h,0) -ne [IntPtr]::Zero){return}
 } while($timer.ElapsedMilliseconds -lt 1200)
 throw 'QQ still minimized'
}
function Open-RecentChat($req,$win,$h,$title,$nodes,$origin,$ownerId){
 if(!$env:QQ_WEB_CAPTION){throw 'Select the chat in QQ first'}
 if("$h" -ne $req.session){throw 'QQ window changed'}
 if($title -cne $req.previous -and $title -cne $req.title){throw 'QQ chat title changed'}
 if([NativeQQ]::IsIconic($h)){throw 'QQ still minimized'}
 if([NativeQQ]::MonitorFromWindow($h,0) -eq [IntPtr]::Zero){throw 'Restore QQ first'}
 $before=Get-EditorFocus $origin
 $timer=[Diagnostics.Stopwatch]::StartNew()
 $stage='preflight'
 try {
   Assert-Origin $origin $ownerId
   $stage='verify'
   # A scrolled page may publish its rows after the scroll percentage changes.
   # Retry only the lookup. Never repeat Invoke.
   do {
     try {$target=Find-OpenTarget $nodes $req.title;break}
     catch {
       if($_.Exception.Message -ne 'Open target unavailable' -or
          $null -eq $req.position -or $timer.ElapsedMilliseconds -gt 900){throw}
       Start-Sleep -Milliseconds 50
       $nodes=Get-View $win $true
       $liveHeader=One $nodes 'chat-header__contact-name'
     }
   } while($true)
   if(Test-OpenComplete $nodes $target $req.title){
     $stage='synced'
   } else {
     $editor=One $nodes 'ExEditor-qq-msg-editor'
     $invoke=$target.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern)
     if((Draft $editor) -or $editor.Current.ClassName -notmatch 'is-empty'){throw 'Clear draft first'}
     if(![string]::Equals((Title),$req.previous,[StringComparison]::Ordinal)){throw 'QQ chat title changed'}
     if(![string]::Equals((Get-RecentName $target),$req.title,[StringComparison]::Ordinal)){throw 'Open target unavailable'}
     Assert-Origin $origin $ownerId
     $stage='invoke'
     $invoke.Invoke()
     $stage='header'
     Wait-ChatTitle $req.title
     $stage='done'
   }
 } finally {
   $status=Restore-Editor $origin $ownerId $before.Control $h $h
   [Console]::Error.WriteLine("[Open] stage=$stage elapsed=$($timer.ElapsedMilliseconds)ms | $status")
 }
 # The clicked row can be rebuilt during navigation. Confirm against a fresh header.
 $liveHeader=$null
 if((Title) -cne $req.title){throw 'Open timeout'}
 return @{opened=$true;title=$req.title;session="$h"}
}
function Get-ListScroll($tree,$contacts){
 $class=if($contacts){'recent-contact-item'}else{'message'}
 $walker=[Windows.Automation.TreeWalker]::RawViewWalker
 foreach($node in $tree){
   if($node.Cached.ClassName -cnotmatch "^$class( |$)"){continue}
   for($i=0;$i -lt 6;$i++){
     $node=$walker.GetParent($node)
     if(!$node){return}
     $pattern=$null
     if($node.TryGetCurrentPattern([Windows.Automation.ScrollPattern]::Pattern,[ref]$pattern)){
       return $pattern
     }
   }
   return
 }
}
function Poll-Checkpoint {
 [Console]::WriteLine('{"checkpoint":true}')
 if([Console]::ReadLine() -ne 'true'){throw 'Poll interrupted'}
}
function Read-Contacts($tree,$interruptible=$false){
 $i=0
 foreach($n in $tree){
   if($n.Cached.ClassName -match '^recent-contact-item( |$)'){
     if($interruptible -and ($i++ % 16) -eq 0){Poll-Checkpoint}
     $name=Get-RecentName $n
     if($name){$name}
   }
 }
}
function Set-ListOffset($pattern,[double]$position,$waitForRows=$true){
 if(!$pattern -or !$pattern.Current.VerticallyScrollable){return}
 $position=[Math]::Max(0.0,[Math]::Min(100.0,$position))
 if([Math]::Abs($pattern.Current.VerticalScrollPercent-$position) -lt 0.00001){return}
 $pattern.SetScrollPercent(-1,$position)
 # QQ virtualizes both lists; the scrollbar moves before the rows are published.
 if($waitForRows){Start-Sleep -Milliseconds 720}
}
function Get-PageOffset($pattern,[double]$start,[double]$direction){
 $size=$pattern.Current.VerticalViewSize
 if($size -ge 100 -or $size -le 0){return $start}
 return $start+$direction*65.0*$size/(100.0-$size)
}
function ProcessRequest($req){
 $preparation=[Diagnostics.Stopwatch]::StartNew()
 if($req.op -ne 'read'){$script:lastRead=$null}
 if($req.op -in @('send','focus-test','open')){
   $origin=[NativeQQ]::Front()
   $ownerId=[NativeQQ]::Owner($origin)
   Assert-Origin $origin $ownerId
 }
 $win=Get-QQWindow
 $h=[IntPtr]$win.Current.NativeWindowHandle
 if($req.op -eq 'window'){
   $process=Get-Process -Id $win.Current.ProcessId
   if($process.ProcessName -ne 'QQ'){throw 'QQ window changed'}
   return @{hwnd=$h.ToInt64();pid=$process.Id;started=$process.StartTime.ToFileTimeUtc()}
 }
 if($req.op -in @('open','send','page')){Wait-QQWindow $h}
 $action=$req.op -in @('open','send','focus-prepare','focus-test')
 $nodes=Get-View $win $action
 $liveHeader=One $nodes 'chat-header__contact-name'
 $title=Read-Header $liveHeader
 if(!$title){throw 'Open a chat first'}
 if($req.op -eq 'page'){
   if(!$env:QQ_WEB_CAPTION -or "$h" -ne $req.session -or $title -cne $req.title){throw 'Chat changed'}
   if($req.direction -in @('contacts','previous')){
     $list=Get-ListScroll $nodes $true
     if(!$list -or !$list.Current.VerticallyScrollable){return @{rows=@();position=100}}
     $original=$list.Current.VerticalScrollPercent
     try {
       $step=if($req.direction -eq 'previous'){-1}else{1}
       $next=Get-PageOffset $list $req.position $step
       Set-ListOffset $list $next
       $rows=@(Read-Contacts (Get-View $win $false))
       return @{rows=$rows;position=$list.Current.VerticalScrollPercent}
     } finally {Set-ListOffset $list $original}
   }
   $list=Get-ListScroll $nodes $false
   if($list -and $list.Current.VerticallyScrollable){
     $next=switch($req.direction){
       'older' {Get-PageOffset $list $list.Current.VerticalScrollPercent -1}
       'newer' {Get-PageOffset $list $list.Current.VerticalScrollPercent 1}
       'latest' {100}
       default {throw 'Unknown direction'}
     }
     Set-ListOffset $list $next
     $nodes=Get-View $win $false
     $liveHeader=One $nodes 'chat-header__contact-name'
   }
 }
 if($req.op -eq 'open'){
   if($null -ne $req.position -and "$h" -eq $req.session -and $title -ceq $req.previous){
     $list=Get-ListScroll $nodes $true
     Set-ListOffset $list $req.position $false
     $nodes=Get-View $win $true
     $liveHeader=One $nodes 'chat-header__contact-name'
     $title=Read-Header $liveHeader
   }
   return Open-RecentChat $req $win $h $title $nodes $origin $ownerId
 }
 $poll=$req.op -eq 'read' -and $req.background
 if($req.op -eq 'read' -and $env:QQ_WEB_CAPTION){
   # Runtime IDs are hints for skipping idle polls, never send targets.
   $ids=foreach($node in $nodes){
     if($node.Cached.ClassName -cmatch '^(message$|recent-contact-item( |$))'){
       $node.GetRuntimeId() -join ','
     }
   }
   $stamp=$ids -join ';'
   $last=$script:lastRead
   if($poll -and $last -and $last.age.ElapsedMilliseconds -lt 5000 -and
      $last.h -eq $h -and $last.title -ceq $title -and $last.stamp -ceq $stamp){
     $tail=@($nodes | Where-Object {$_.Cached.ClassName -ceq 'message'})[-1]
     $line=if($tail){Get-MessageRow (Get-Nodes $tail $messageCache)}
     if($line.raw -ceq $last.tail -and (Title) -ceq $title){
       return @{unchanged=$true;session="$h";title=$title}
     }
   }
 }
 $rows=@(Read-Contacts $nodes $poll)
 if(!$rows.Count){throw 'No contacts. Open QQ chats and enable Narrator once.'}
 if($req.op -in @('read','page')){
   $i=0
   $messages=@(foreach($n in $nodes){
     if($n.Cached.ClassName -ceq 'message'){
       if($poll -and ($i++ % 12) -eq 0){Poll-Checkpoint}
       Get-MessageRow (Get-Nodes $n $messageCache)
     }
   })
   $rail=Get-ListScroll $nodes $true
   $thread=Get-ListScroll $nodes $false
   if((Title) -cne $title){throw 'Chat changed'}
   if($stamp){
     $script:lastRead=@{h=$h;title=$title;stamp=$stamp;tail=$messages[-1].raw;
                        age=[Diagnostics.Stopwatch]::StartNew()}
   }
   return @{title=$title;rows=$rows;messages=$messages;session="$h";
            position=$rail.Current.VerticalScrollPercent;offset=$thread.Current.VerticalScrollPercent}
 }
 $probe=$req.op -in @('focus-prepare','focus-test')
 if(!$probe -and $req.op -ne 'send'){throw 'Unsupported operation'}
 Confirm-Target $req $h $title $rows
 $r=[NativeQQ]::Renderer($h)
 if([NativeQQ]::IsIconic($h)){throw 'QQ still minimized'}
 if(!$r.ToInt64()){throw 'QQ renderer unavailable'}
 $editor=One $nodes 'ExEditor-qq-msg-editor'
 if((Draft $editor) -or $editor.Current.ClassName -notmatch 'is-empty'){throw 'Clear draft first'}
 if($req.op -eq 'focus-prepare'){return @{title=$title;session="$h"}}
 if([NativeQQ]::Front() -ne $origin){throw 'Foreground changed during preparation'}
 $before=Get-EditorFocus $origin
 if($env:QQ_WEB_CAPTION){Assert-Origin $origin $ownerId}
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
 $liveHeader=$null
 if((Title) -cne $title -or (Draft $editor)){throw 'Delivery uncertain. Check QQ before retry.'}
 return @{clicked=$true}
}
while($null -ne ($line=[Console]::ReadLine())){
 try{$result=ProcessRequest (ConvertFrom-Json -InputObject $line)}
 catch{$result=@{error=$_.Exception.Message}}
 [Console]::WriteLine((ConvertTo-Json -InputObject $result -Depth 5 -Compress))
}
