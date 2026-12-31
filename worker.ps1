$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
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
 // A CIM query on the click path can outlive a short-lived viewer. Take a
 // process snapshot first and restrict window enumeration to QQ's own helpers.
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]
 struct ProcessEntry {
  public uint size,usage,id; public UIntPtr heap;
  public uint module,threads,parent; public int priority; public uint flags;
  [MarshalAs(UnmanagedType.ByValTStr,SizeConst=260)] public string exe;
 }
 [DllImport("kernel32.dll")] static extern IntPtr CreateToolhelp32Snapshot(uint flags,uint pid);
 [DllImport("kernel32.dll")] static extern bool Process32FirstW(IntPtr snapshot,ref ProcessEntry entry);
 [DllImport("kernel32.dll")] static extern bool Process32NextW(IntPtr snapshot,ref ProcessEntry entry);
 [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access,bool inherit,uint pid);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h,uint flags,StringBuilder path,ref int size);
 public static string ProcessPath(uint pid){
  IntPtr h=OpenProcess(0x1000,false,pid); // PROCESS_QUERY_LIMITED_INFORMATION
  if(h==IntPtr.Zero)return null;
  try {
   int size=32768;
   var path=new StringBuilder(size);
   return QueryFullProcessImageName(h,0,path,ref size) ? path.ToString() : null;
  } finally { CloseHandle(h); }
 }
 public static uint[] ViewerProcesses(uint parent){
  var kits=new System.Collections.Generic.List<uint>();
  IntPtr snap=CreateToolhelp32Snapshot(2,0);
  if(snap==new IntPtr(-1))throw new InvalidOperationException("Viewer lookup failed");
  try {
   var e=new ProcessEntry(); e.size=(uint)Marshal.SizeOf(e);
   for(bool ok=Process32FirstW(snap,ref e);ok;ok=Process32NextW(snap,ref e)){
    if(e.parent==parent && String.Equals(e.exe,"QQKit.exe",StringComparison.OrdinalIgnoreCase))
     kits.Add(e.id);
   }
  } finally { CloseHandle(snap); }
  return kits.ToArray();
 }
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p,Callback c,IntPtr l);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr h,uint flags);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h,uint flags);
 [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h,uint flag);
 // QQ's native Open dialog can expose Win32 buttons as UIA panes.
 [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr h,int id);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent,IntPtr after,string cls,string title);
 [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr SendMessageTimeoutW(IntPtr h,uint m,IntPtr w,string l,uint flags,uint ms,out IntPtr result);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr SendMessageTimeoutW(IntPtr h,uint m,IntPtr w,StringBuilder l,uint flags,uint ms,out IntPtr result);
 static bool HasClass(IntPtr h,string expected){
  var b=new StringBuilder(64);
  return h!=IntPtr.Zero && GetClassName(h,b,b.Capacity)>0 && b.ToString()==expected;
 }
 public static IntPtr PickerEdit(IntPtr dialog){
  IntPtr box=GetDlgItem(dialog,1148);
  if(!HasClass(dialog,"#32770") || !HasClass(box,"ComboBoxEx32") ||
     !HasClass(GetDlgItem(dialog,1),"Button") || !HasClass(GetDlgItem(dialog,2),"Button"))return IntPtr.Zero;
  IntPtr inner=FindWindowEx(box,IntPtr.Zero,"ComboBox",null);
  IntPtr edit=FindWindowEx(inner==IntPtr.Zero?box:inner,IntPtr.Zero,"Edit",null);
  if(edit==IntPtr.Zero && inner!=IntPtr.Zero)edit=FindWindowEx(box,IntPtr.Zero,"Edit",null);
  return edit!=IntPtr.Zero && GetAncestor(edit,2)==dialog && IsWindowEnabled(edit)?edit:IntPtr.Zero;
 }
 static bool MatchesEdit(IntPtr edit,string value){
  IntPtr read;
  var b=new StringBuilder(1024);
  return SendMessageTimeoutW(edit,13,new IntPtr(b.Capacity),b,2,500,out read)!=IntPtr.Zero &&
         read.ToInt32()==value.Length && b.ToString()==value;
 }
 public static bool FillPicker(IntPtr dialog,IntPtr edit,string path){
  IntPtr result;
  return edit!=IntPtr.Zero && PickerEdit(dialog)==edit && MatchesEdit(edit,"") && Front()==dialog &&
         SendMessageTimeoutW(edit,12,IntPtr.Zero,path,2,500,out result)!=IntPtr.Zero &&
         result!=IntPtr.Zero && MatchesEdit(edit,path);
 }
 public static bool AcceptPicker(IntPtr dialog,IntPtr edit,string path){
  IntPtr open=GetDlgItem(dialog,1);
  return edit!=IntPtr.Zero && PickerEdit(dialog)==edit && IsWindowEnabled(open) &&
         MatchesEdit(edit,path) && Front()==dialog && PostMessageW(open,0x00F5,IntPtr.Zero,IntPtr.Zero);
 }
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
 [StructLayout(LayoutKind.Sequential)] struct Point { public int x,y; }
 [StructLayout(LayoutKind.Sequential)] struct Rect { public int left,top,right,bottom; }
 [StructLayout(LayoutKind.Sequential)] struct MonitorInfo { public int size; public Rect screen,work; public int flags; }
 static readonly IntPtr PerMonitorV2=new IntPtr(-4);
 [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
 public static bool UsePhysicalPixels(){
  // Keep this worker thread in the same context from UIA discovery through Win32.
  try { return SetThreadDpiAwarenessContext(PerMonitorV2)!=IntPtr.Zero; }
  catch(EntryPointNotFoundException) { return false; }
 }
 [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr h,ref Point point);
 [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h,out Rect rect);
 [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h,out Rect rect);
 [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr monitor,ref MonitorInfo info);
 [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,uint flags);
 [DllImport("user32.dll")] static extern uint GetClassLongW(IntPtr h,int index);
 public static bool IsParked(IntPtr main){
  IntPtr old=SetThreadDpiAwarenessContext(PerMonitorV2);
  if(old==IntPtr.Zero)return false;
  try {
   Rect r;
   MonitorInfo info=new MonitorInfo(); info.size=Marshal.SizeOf(info);
   return !IsIconic(main) && GetWindowRect(main,out r) &&
          GetMonitorInfo(MonitorFromWindow(main,0),ref info) &&
          r.left==info.screen.right-1 && r.top==info.screen.bottom-1;
  } finally { SetThreadDpiAwarenessContext(old); }
 }
 public static bool MediaClick(IntPtr main,IntPtr renderer,IntPtr origin,int x,int y,bool video){
  return MessageClick(main,renderer,origin,x,y,false,video);
 }
 public static bool ContextClick(IntPtr main,IntPtr renderer,IntPtr origin,int x,int y){
  return MessageClick(main,renderer,origin,x,y,true,false);
 }
 static bool MessageClick(IntPtr main,IntPtr renderer,IntPtr origin,int x,int y,bool context,bool video){
  // UIA reports physical screen pixels, even for a parked window. Never move the cursor.
  IntPtr old=SetThreadDpiAwarenessContext(PerMonitorV2);
  if(old==IntPtr.Zero)return false;
  try {
   Point p=new Point{x=x,y=y}; Rect bounds;
   if(renderer==IntPtr.Zero || Renderer(main)!=renderer || IsIconic(main) ||
      !ScreenToClient(renderer,ref p) || !GetClientRect(renderer,out bounds) ||
      p.x<=0 || p.y<=0 || p.x>=bounds.right || p.y>=bounds.bottom || Front()!=origin)return false;
   IntPtr pos=new IntPtr((p.y<<16)|p.x);
   if(context)return PostMessageW(renderer,0x204,new IntPtr(2),pos) && PostMessageW(renderer,0x205,IntPtr.Zero,pos);
   // The video preview has a central play/download control. Never click it twice.
   if(video)return PostMessageW(renderer,0x201,new IntPtr(1),pos) && PostMessageW(renderer,0x202,IntPtr.Zero,pos);
   // One double-click, using the second down event Windows would deliver for this class.
   uint second=(GetClassLongW(renderer,-26)&8)!=0 ? 0x203u : 0x201u;
   return PostMessageW(renderer,0x201,new IntPtr(1),pos) && PostMessageW(renderer,0x202,IntPtr.Zero,pos)
       && PostMessageW(renderer,second,new IntPtr(1),pos) && PostMessageW(renderer,0x202,IntPtr.Zero,pos);
  } finally { SetThreadDpiAwarenessContext(old); }
 }
 public static bool PlaceViewer(IntPtr viewer,IntPtr main,IntPtr origin,uint pid,uint viewerPid){
  if(viewer==main || viewer==IntPtr.Zero || Owner(viewer)!=viewerPid || Owner(main)!=pid ||
     !IsWindowVisible(viewer) || IsIconic(viewer))return false;
  IntPtr old=SetThreadDpiAwarenessContext(PerMonitorV2);
  if(old==IntPtr.Zero)return false;
  try {
   MonitorInfo info=new MonitorInfo(); info.size=Marshal.SizeOf(info);
   Rect v;
   if(!GetMonitorInfo(MonitorFromWindow(origin,2),ref info) || !GetWindowRect(viewer,out v))return false;
   Rect a=info.work;
   int w=Math.Min(v.right-v.left,a.right-a.left),h=Math.Min(v.bottom-v.top,a.bottom-a.top);
   if(w<100 || h<100)return false;
   if(v.left<a.left || v.top<a.top || v.right>a.right || v.bottom>a.bottom){
    if(!SetWindowPos(viewer,IntPtr.Zero,a.left+(a.right-a.left-w)/2,a.top+(a.bottom-a.top-h)/2,w,h,20))return false;
   }
   IntPtr active=Front();
   if(active==origin || active==main)SetForegroundWindow(viewer);
   return GetWindowRect(viewer,out v) && v.left>=a.left && v.top>=a.top && v.right<=a.right && v.bottom<=a.bottom;
  } finally { SetThreadDpiAwarenessContext(old); }
 }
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
if(![NativeQQ]::UsePhysicalPixels()){
 [Console]::Error.WriteLine('[DPI] Per-Monitor V2 unavailable on the worker thread.')
}
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
$scope=[Windows.Automation.TreeScope]::Descendants
$all=[Windows.Automation.Condition]::TrueCondition
$classCache=[Windows.Automation.CacheRequest]::new()
$classCache.Add([Windows.Automation.AutomationElement]::ClassNameProperty)
$viewCache=$classCache.Clone()
$viewCache.TreeFilter=[Windows.Automation.Automation]::RawViewCondition
$messageCache=$viewCache.Clone()
$viewCache.Add([Windows.Automation.AutomationElement]::AutomationIdProperty)
$messageCache.Add([Windows.Automation.AutomationElement]::ControlTypeProperty)
$messageCache.Add([Windows.Automation.AutomationElement]::NameProperty)
function Class-Filter($name){
 return [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ClassNameProperty,$name)
}
$headerFilter=Class-Filter 'chat-header__contact-name'
$submitFilter=[Windows.Automation.OrCondition]::new($headerFilter,(Class-Filter 'send-msg'))
$paneFilter=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,[Windows.Automation.ControlType]::Pane)
$actionFilter=[Windows.Automation.OrCondition]::new($headerFilter,$paneFilter,
 (Class-Filter 'ProseMirror ExEditor-qq-msg-editor is-empty'),(Class-Filter 'ProseMirror ExEditor-qq-msg-editor'))
$viewFilter=[Windows.Automation.OrCondition]::new($headerFilter,$paneFilter,(Class-Filter 'ml-item'),(Class-Filter 'message'))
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
 $cache=if($action){$classCache}else{$viewCache}
 try {
   $condition=if($action){$actionFilter}else{$viewFilter}
   $small=Get-Nodes $win $cache $condition
   $null=One $small 'chat-header__contact-name'
   if($action){$null=One $small 'ExEditor-qq-msg-editor'}
   $rail=One $small 'recent-contact-list'
   $rows=Get-Nodes $rail $classCache $all ([Windows.Automation.TreeScope]::Children)
   if(!$rows.Count -or $rows[0].Cached.ClassName -notmatch '^recent-contact-item( |$)'){throw 'List changed'}
   return ,(@($small)+@($rows))
 } catch {return ,(Get-Nodes $win $cache)}
}
$txt=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,[Windows.Automation.ControlType]::Text)
function Get-RecentName($row,$unread=$null){
 $first=$row.FindFirst($scope,$txt)
 if(!$first){return ''}
 $walker=[Windows.Automation.TreeWalker]::RawViewWalker
 $info=$walker.GetParent($first)
 if(!$info -or $info.Current.ClassName -cnotmatch '(^| )item__info( |$)'){return ''}
 $name=Join-RecentName $first $walker
 if($name -and $null -ne $unread){
   # A stale badge must never remove the conversation or invalidate the poll.
   try {$count=Get-RecentUnread $info $walker} catch {$count=-1}
   $unread.Add($count)
 }
 return $name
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
function Get-RecentUnread($info,$walker){
 # Only inspect the badge within item__info. Numeric names and summaries are not counts.
 $wrapper=$walker.GetLastChild($info)
 if(!$wrapper){return 0}
 $class='(^| )q-badge-num( |$)'
 $badge=$wrapper
 if($wrapper.Current.ClassName -cnotmatch $class){
   $badge=$walker.GetFirstChild($wrapper)
   if(!$badge -or $badge.Current.ClassName -cnotmatch $class){return 0}
 }
 # QQ can update the visible number before refreshing the parent's accessible name.
 for($depth=0;$badge -and $depth -lt 4;$depth++){
   $label=([string]$badge.Current.Name).Trim()
   if($label -cmatch '^([0-9]{1,9})(\+?)$'){
     return [int]$Matches[1]+[int]($Matches[2] -eq '+')
   }
   $badge=$walker.GetFirstChild($badge)
 }
 if($wrapper.Current.Name -cmatch '^\s*([0-9]{1,9})\s*条未读(消息)?\s*$'){return [int]$Matches[1]}
 return -1
}
function Get-MessageRows($tree,$itemId='',[switch]$withItemId){
 # Raw view returns list wrappers followed by their message descendants.
 # Keep the wrapper only when it has no standard message node.
 $pending=$null
 $include=!$itemId
 foreach($node in $tree){
   if($node.Cached.ClassName -cmatch '^ml-item( |$)'){
     if($pending){$pending}
     $include=!$itemId -or $node.Cached.AutomationId -ceq $itemId
     if(!$include){$pending=$null;continue}
     # Keep the cached message ID for history, without querying every parent.
     $pending=if($withItemId){@{node=$node;itemId=$node.Cached.AutomationId}}else{$node}
   }elseif($include -and $node.Cached.ClassName -cmatch '^message( |$)'){
     if($withItemId){@{node=$node;itemId=$pending.itemId}}else{$node}
     $pending=$null
   }
 }
 if($pending){$pending}
}

# Match complete class tokens only. These are display hints, never actions.
$messageKinds=@{
 'reply-element'='引用'; 'gray-tip-message'='系统提示'; 'gray-tip-element'='系统提示'
 'ptt-element'='语音'; 'voice-element'='语音'; 'audio-element'='语音'; 'voice-message'='语音'
 'ptt-message'='语音'; 'msg-preview--audio'='语音'; 'msg-preview--ptt'='语音'
 'file-element'='文件'; 'file-message'='文件'; 'online-file-element'='文件'; 'folder-element'='文件夹'
 'msg-preview--file'='文件'; 'msg-preview--folder'='文件夹'
 'face-element'='表情'; 'emoji-element'='表情'; 'market-face-element'='表情'; 'mface-element'='表情'
 'sticker-element'='表情'; 'large-face-element'='表情'; 'yellow-face'='表情'
 'multi-forward-element'='聊天记录'; 'multi-msg-element'='聊天记录'; 'forward-element'='聊天记录'
 'ark-element'='卡片'; 'struct-msg-element'='卡片'; 'card-element'='卡片'
 'link-element'='链接'; 'url-element'='链接'; 'mini-program-element'='小程序'
 'location-element'='位置'; 'map-element'='位置'; 'contact-element'='名片'
 'red-packet-element'='红包'; 'redbag-element'='红包'; 'transfer-element'='转账'
 'wallet-element'='钱包消息'; 'gift-element'='礼物'; 'poke-element'='戳一戳'
 'call-element'='通话'; 'av-call-element'='通话'; 'group-notice-element'='群公告'
 'music-element'='音乐'; 'vote-element'='投票'; 'markdown-element'='Markdown'
}
function Join-MessageText($values){
 # UIA sometimes returns a line break as its own text node. Keep spaces the
 # sender typed, but do not insert separator spaces on either side of a break.
 $joined=$values -join ' '
 if(!$joined.Contains("`n")){return $joined}
 $result=[Text.StringBuilder]::new()
 foreach($part in $values){
   if($result.Length -and $result[$result.Length-1] -ne [char]10 -and !$part.StartsWith("`n")){
     $null=$result.Append(' ')
   }
   $null=$result.Append($part)
 }
 return $result.ToString()
}
function Join-MessageBadges($labels){
 # A tag can expose its name both on the group and on one or more text
 # children. Keep a level and any distinct titles, in display order.
 $level=''
 $prefix=''
 $titles=@()
 foreach($label in $labels){
   $value=([string]$label).Trim()
   if(!$value){continue}
   # QQ can split the LV prefix, number and title into three Text nodes.
   if($value -match '^LV\.?$'){$prefix=$value;continue}
   if($prefix -and $value -match '^\d+$'){$value=$prefix+$value}
   $prefix=''
   if($value -match '^(LV\.?\s*\d+)(?:\s+|$)(.*)$'){
     $level=$Matches[1]
     $value=$Matches[2].Trim()
   }
   if($value -and $value -cnotin $titles){$titles+=$value}
 }
 return (($level+' '+($titles -join ' ')).Trim())
}
function Get-QuotedImageTail($first,$walker){
 # QQ exposes an unnamed quoted thumbnail followed by two hidden "false"
 # labels. Match that subtree only. A literal text reply can also say false.
 try{
   $group=$walker.GetParent($first)
   if($group.Current.ControlType -ne [Windows.Automation.ControlType]::Group -or
      $walker.GetParent($group).Current.ClassName -cnotmatch '(^| )reply-element( |$)'){return}
   $children=Get-Nodes $group $messageCache $all ([Windows.Automation.TreeScope]::Children)
   if($children.Count -eq 3 -and $children[1] -eq $first -and
      $children[0].Cached.ControlType -eq [Windows.Automation.ControlType]::Image -and
      !$children[0].Cached.Name -and $children[0].Cached.ClassName -cnotmatch '(^| )pic-element( |$)' -and
      $children[2].Cached.ControlType -eq [Windows.Automation.ControlType]::Text -and
      $children[2].Cached.Name -ceq 'false' -and
      $first.Current.IsOffscreen -and $children[2].Current.IsOffscreen){return $children[2]}
 }catch{} # Leave the original text intact if the group changed.
}
function Get-MessageRow($nodes,$walker=[Windows.Automation.TreeWalker]::RawViewWalker,$row=$null,$targets=$null){
 $area='text'
 $fields=@{stamp=@();badge=@();sender=@();text=@()}
 $pictures=@()
 $videos=@()
 $parts=@()
 $afterQuote=$null
 $imageTail=$null
 $quoteCount=0
 $avatars=@()
 $headerNames=@()
 $kinds=@()
 $descriptions=@()
 # Only the first wrapper and content container count, ignoring nested quotes.
 $outerSelf=$contentSelf=$null
 $outerContainer=$row
 $inWrapper=$false
 $raw=foreach($node in $nodes){
   $classes=$node.Cached.ClassName -csplit '\s+'
   # The flattened list includes all descendants of reply-element. The
   # next sibling starts the actual reply, with or without a mention.
   if($afterQuote){
     try{
       if($afterQuote -eq $node){$quoteCount=$parts.Count;$afterQuote=$null}
     }catch{$afterQuote=$null}
   }elseif(!$parts.Count -and $classes -ccontains 'reply-element'){
     try{$afterQuote=$walker.GetNextSibling($node)}catch{} # Keep the full line if UIA changed.
   }
   $outer=$null -eq $outerSelf -and $classes -ccontains 'message-container'
   if($outer){
     $outerContainer=$node
     $outerSelf=$classes -ccontains 'message-container--self'
   }
   if($null -eq $contentSelf -and $classes -ccontains 'msg-content-container'){
     $contentSelf=$classes -ccontains 'container--self' -and $classes -cnotcontains 'container--others'
   }
   if($area -ne 'body'){
     if($classes -ccontains 'message__timestamp'){$area='stamp'}
     elseif($outer){$area='header';$inWrapper=$false}
     elseif($classes -ccontains 'msg-content-container' -or $classes -ccontains 'message-container'){$area='body'}
     elseif($classes -ccontains 'message-content__wrapper'){$inWrapper=$true}
   }
   # The outer container can emit a type label before its avatar. Metadata
   # belongs to the header regardless of how many labels are in the body.
   if($classes -ccontains 'avatar-span'){
     if($area -eq 'header' -and !$inWrapper){$avatars+=$node}
     elseif($outerContainer){
       # A late avatar is safe only when directly owned by this message.
       try{if($outerContainer.Equals($walker.GetParent($node))){$avatars+=$node}}catch{}
     }
     continue
   }
   if($area -eq 'header' -and $node.Cached.ControlType -ne [Windows.Automation.ControlType]::Text){
     if($classes -ccontains 'user-name'){
       if($node.Cached.Name){$headerNames+=$node.Cached.Name}
       continue
     }
     if($classes -ccontains 'group-member-label' -or $classes -ccontains 'q-tag'){
       if($node.Cached.Name){$fields.badge+=$node.Cached.Name}
       continue
     }
   }
   # QQNT may only expose the cover and transfer mask in FindAll. Both
   # belong to the same video wrapper in the raw accessibility tree.
   $video=$null
   if($classes -ccontains 'video-element' -or $classes -ccontains 'msg-preview--video'){
     $video=$node
   }elseif($classes -ccontains 'pic-no-drag' -or $classes -ccontains 'file-status-mask'){
     $parent=$walker.GetParent($node)
     if($parent.Current.ClassName -cmatch '(^| )(video-element|msg-preview--video)( |$)'){$video=$parent}
   }
   if($video){
     $area='body'
     $id=$video.GetRuntimeId() -join ','
     if($videos -cnotcontains $id){
       $parts+=@{video=$videos.Count}
       $videos+=$id
       if($targets){$targets.video+=$video}
       '[视频]'
     }
     continue
   }
   if($classes -ccontains 'pic-element'){
     $area='body'
     $parts+=$pictures.Count
     $pictures+=($node.GetRuntimeId() -join ',')
     if($targets){$targets.picture+=$node}
     '[图片]'
     continue
   }
   $kind=$null
   foreach($class in $classes){
     if($messageKinds.ContainsKey($class)){$kind=$messageKinds[$class];break}
   }
   if(!$kind -and $node.Cached.ControlType -eq [Windows.Automation.ControlType]::Hyperlink){$kind='链接'}
   if(!$kind -and $classes -cmatch '^[a-z-]+-(element|card)$' -and
      $classes -cnotcontains 'text-element' -and $classes -cnotcontains 'at-element'){
     $kind='未识别内容'
   }
   if(!$kind -and $area -eq 'body' -and $node.Cached.Name -and
      $node.Cached.ControlType -in @([Windows.Automation.ControlType]::Document,[Windows.Automation.ControlType]::Custom)){
     $descriptions+=$node.Cached.Name
   }
   if($kind){
     # Compact cards and replies may omit msg-content-container. Their own
     # user-name and avatar nodes must never identify the outer sender.
     if(!$outer){$area='body'}
     if($kind -eq '表情' -or $kind -notin $kinds){
       $label="[$kind]"
       $kinds+=$kind
       $fields.text+=$label
       $parts+=$label
       $label
     }
     if($node.Cached.ControlType -notin @([Windows.Automation.ControlType]::Text,[Windows.Automation.ControlType]::Button) -and $node.Cached.Name){
       $descriptions+=$node.Cached.Name
     }
   }
   if($node.Cached.ControlType -ne [Windows.Automation.ControlType]::Text -or !$node.Cached.Name){continue}
   $value=([string]$node.Cached.Name).Replace("`r`n","`n").Replace("`r","`n")
   if($value -ceq 'false' -and $kinds -ccontains '引用' -and !$quoteCount){
     if($imageTail -and $imageTail -eq $node){$imageTail=$null;continue}
     $imageTail=Get-QuotedImageTail $node $walker
     if($imageTail){$value='[图片]'}
   }
   $value
   $field='text'
   if($area -eq 'stamp'){$field='stamp'}
   elseif($area -eq 'header'){
     # The control view flattens member labels and nickname into sibling Text nodes.
     $metadata=$node.Cached.ClassName
     if($metadata -cnotmatch '(^| )(user-name|group-member-label|q-tag)( |$)'){
       $metadata=$walker.GetParent($node).Current.ClassName
     }
     if($metadata -cmatch '(^| )user-name( |$)'){$field='sender'}
     elseif($metadata -cmatch '(^| )(group-member-label|q-tag)( |$)'){$field='badge'}
   }
   $fields[$field]+=$value
   if($field -eq 'text'){$parts+=$value}
 }
 # Prefer actual Text children over a card's accessible name. Never copy
 # arbitrary UI labels (avatar, toolbar buttons, progress icons) into the body.
 if($descriptions.Count){
   $visible=$fields.text -join ' '
   foreach($name in $descriptions){
     if([string]::IsNullOrWhiteSpace($name) -or $visible.Contains($name) -or
        $name -cin $fields.text -or $name -cin $kinds){continue}
     $parts+=$name
     $fields.text+=$name
     $raw=if($raw){@($raw)+$name}else{$name}
   }
 }
 $text=Join-MessageText $fields.text
 if(!$pictures.Count -and !$videos.Count -and [string]::IsNullOrWhiteSpace($text)){
   $text='[未识别消息]'
   $kinds+='未识别消息'
   $raw=if($raw){@($raw)+$text}else{$text}
 }
 $record=@{raw=(Join-MessageText $raw);text=$text;stamp=($fields.stamp -join ' ');
          badge=(Join-MessageBadges $fields.badge);sender=($fields.sender -join '');
          mine=($outerSelf -or $contentSelf)}
 if($kinds.Count -or $descriptions.Count){$record.preview=$true}
 if($quoteCount -gt 0 -and $quoteCount -lt $parts.Count){
   $record.quoteCount=$quoteCount
   $record.parts=$parts
 }
 if([string]::IsNullOrWhiteSpace($record.sender)){
   $record.sender=if($headerNames.Count -eq 1){$headerNames[0].Trim()}else{''}
 }
 if(!$record.mine -and !$record.sender -and $avatars.Count -eq 1){
   $name=([string]$avatars[0].Cached.Name).Trim()
   if($name -and $name -notmatch '^(头像|用户头像|avatar)$'){$record.sender=$name}
 }
 if($row){$record.rowId=$row.GetRuntimeId() -join ','}
 if($pictures.Count -or $videos.Count){
   $record.parts=$parts
   if($row){
     # QQ recreates both the message and media runtime IDs on long scrolls.
     try {
       $item=if($row.Cached.ClassName -cmatch '^ml-item( |$)'){$row}else{$walker.GetParent($row)}
       if($item.Current.ClassName -cmatch '^ml-item( |$)' -and $item.Current.AutomationId -cmatch '^[0-9]{15,22}$'){
         $record.itemId=$item.Current.AutomationId
       }
     } catch {} # Older QQ builds can still use the live row and picture IDs.
   }
 }
 if($pictures.Count){$record.pictures=$pictures}
 if($videos.Count){$record.videos=$videos}
 return $record
}
function Read-MessageRow($row,$itemId=''){
 try {
   $record=Get-MessageRow (Get-Nodes $row $messageCache) -row $row
   # Media uses the directly verified parent ID for thumbnail lookup.
   if(!$record.pictures -and !$record.videos -and $itemId -cmatch '^[0-9]{15,22}$'){$record.itemId=$itemId}
   return $record
 } catch {
   # A single stale UIA subtree must not discard the whole page. Media
   # actions deliberately use Get-MessageRow directly and fail closed.
   $record=@{raw='[消息暂时无法读取]';text='[消息暂时无法读取]';stamp='';badge='';sender='';mine=$false;preview=$true}
   try {$record.rowId=$row.GetRuntimeId() -join ','} catch {}
   return $record
 }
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
function Draft($e,[string]$expected=''){
 $v=$e.GetCurrentPattern([Windows.Automation.TextPattern]::Pattern).DocumentRange.GetText(-1)
 $v=$v.Replace("`r`n","`n").Replace("`r","`n")
 # A user-supplied final line break is part of the draft. Never synthesize it.
 if($expected.Contains("`n")){
   if($v.EndsWith($expected+"`n",[StringComparison]::Ordinal)){return $v.Substring(0,$v.Length-1)}
   return $v
 }
 $v.TrimEnd([char]10)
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
function Write-QQCharacters($editor,$h,$r,[string]$text){
 if($text -match '[\r\n]'){throw 'Unexpected line break'}
 # Post in order, without a Windows timer tick between UTF-16 code units.
 foreach($ch in $text.ToCharArray()){
   Assert-QQFocus $editor $h $r
   if(![NativeQQ]::PostMessageW($r,258,[IntPtr][int]$ch,[IntPtr]1)){throw 'Input failed. Check QQ draft.'}
 }
}
function Test-QQEditorEmpty($editor){
 return ($editor.Current.ClassName -cmatch '(^| )is-empty( |$)' -and !(Draft $editor))
}
function Test-QQReplacement($editor,$op){
 if(Test-QQEditorEmpty $editor){return $false}
 # Only explicit sends from the independent chat may take over a draft.
 if(!$env:QQ_WEB_CAPTION -or $op -notin @('send','attachment')){throw 'Clear draft first'}
 return $true
}
function Get-DraftMediaIds($editor){
 foreach($node in (Get-Nodes $editor $messageCache)){
   if($node.Cached.ControlType -eq [Windows.Automation.ControlType]::Image -or
      $node.Cached.ClassName -cmatch '(^| )(editor-el--inline-block|file-element|file-node)( |$)'){
     $id=$node.GetRuntimeId() -join ','
     if(!$id){throw 'Unknown attachment draft'}
     $id
   }
 }
}
function Invoke-QQPaste($paste,$editor,$h,$r,[bool]$replace){
 Assert-QQFocus $editor $h $r
 $outcome=$paste.Paste($h,$replace)
 if($outcome -cne 'sent'){throw "Paste stopped: $outcome"}
}
function Close-QQPaste($paste){
 if($paste){try{$paste.Dispose()}catch{throw 'Check QQ and clipboard'}}
}
function Paste-QQText($editor,$h,$r,[string]$text,$title,$paste,$req=$null,$draftId=$null,[bool]$replace=$false,$reply=$null){
 # Never type a Return key into QQ. Its meaning depends on QQ's send shortcut.
 Assert-QQFocus $editor $h $r
 try{$paste.SetText($text)}catch{throw 'Clipboard unavailable'}
 if((Title) -cne $title){throw 'Chat or draft changed'}
 if($req){
   if($replace){throw 'Attachment draft changed'}
   if((Get-AttachmentDraft $editor $req) -cne $draftId){throw 'Attachment draft changed'}
 }elseif($reply){Assert-ReplyDraft $editor $reply}
 elseif(!$replace -and !(Test-QQEditorEmpty $editor)){throw 'Chat or draft changed'}
 Invoke-QQPaste $paste $editor $h $r $replace
}
function Write-QQDraft($editor,$h,$r,[string]$text,$title,[bool]$replace=$false,$reply=$null){
 $paste=$null
 $expected=$text
 if($reply){
   if($replace -or (Title) -cne $title){throw 'Reply mismatch'}
   Assert-ReplyDraft $editor $reply
   $expected=$reply.prefix+$text
 }
 try{
   if($replace -or $text.Contains("`n")){
     $paste=New-AttachmentPaste
     Paste-QQText $editor $h $r $text $title $paste -replace $replace -reply $reply
     # An identical old draft can match before QQ consumes the queued paste.
     if($replace){Start-Sleep -Milliseconds 120}
   }else{Write-QQCharacters $editor $h $r $text}
   $limit=if($paste){1500}else{400}
   $wait=[Diagnostics.Stopwatch]::StartNew()
   do {
     Assert-QQFocus $editor $h $r
     $draft=Draft $editor $expected
     if($paste){
       if(!$paste.Unchanged){throw 'Check QQ and clipboard'}
       if((Title) -cne $title){throw 'Chat or draft changed'}
     }
     if($expected.Equals($draft,[StringComparison]::Ordinal)){return}
     if($paste){
       # Ctrl+V replaces a whole document asynchronously. UIA may still
       # expose the empty paragraph's LF or a partially rebuilt set of lines.
       # Only reread here. Submit-QQDraft checks the full text again.
       Start-Sleep -Milliseconds 25
     }else{
       if(!$expected.StartsWith($draft,[StringComparison]::Ordinal)){break}
       Start-Sleep -Milliseconds 5
     }
   } while($wait.ElapsedMilliseconds -lt $limit)
   throw 'Incomplete or conflicting QQ draft. Check manually.'
 }finally{Close-QQPaste $paste}
}
function Test-QQDraftCleared($editor,[string]$draft){
 # QQNT may keep one ProseMirror trailing break in an empty editor. Only
 # accept that placeholder after Invoke, and only with the empty class.
 if(!$draft){return $true}
 return ($draft.Equals("`n",[StringComparison]::Ordinal) -and
         $editor.Current.ClassName -cmatch '(^| )is-empty( |$)')
}
function Get-QQSendAction($win,$title){
 # Resolve button and header from the same snapshot. Only the lookup can
 # fall back to the full tree. Callers verify the live draft before Invoke.
 try{
   $tree=Get-Nodes $win $classCache $submitFilter
   try {$button=One $tree 'send-msg';$target=Title $tree}
   catch {$tree=Get-Nodes $win;$button=One $tree 'send-msg';$target=Title $tree}
   if(!$button.Current.IsEnabled){throw 'Disabled'}
   $invoke=$button.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern)
 }catch{throw 'Send button unavailable'}
 if($target -cne $title){throw 'QQ chat title changed'}
 return $invoke
}
function Submit-QQDraft($win,$editor,$h,$r,$title,$text,[bool]$replace=$false,$reply=$null){
 $invoke=Get-QQSendAction $win $title
 if($reply){
   Assert-ReplyDraft $editor $reply $text
   $text=$reply.prefix+$text
 }
 if($replace -and @(Get-DraftMediaIds $editor).Count){throw 'QQ draft changed. Check manually.'}
 if(!$text.Equals((Draft $editor $text),[StringComparison]::Ordinal)){throw 'QQ draft changed. Check manually.'}
 Assert-QQFocus $editor $h $r
 try {
   $invoke.Invoke()
   $wait=[Diagnostics.Stopwatch]::StartNew()
   do {
     $draft=Draft $editor $text
     if(Test-QQDraftCleared $editor $draft){return}
     # The text range can clear one UIA update before the empty class arrives.
     if($draft -cne "`n" -and !$text.Equals($draft,[StringComparison]::Ordinal)){break}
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
function Test-ContactsOnly($tree){
 # A missing header alone could be a transient UIA failure during a switch.
 $lists=0
 foreach($node in $tree){
   $cls=$node.Cached.ClassName
   if($cls -cmatch '(^| )(chat-header__contact-name|ExEditor-qq-msg-editor|recent-contact-item--selected|ml-item|message)( |$)'){
     return $false
   }
   if($cls -cmatch '(^| )recent-contact-list( |$)'){$lists++}
 }
 return $lists -eq 1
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
 $firstOpen=$null -eq $title
 if([NativeQQ]::IsIconic($h)){throw 'QQ still minimized'}
 if([NativeQQ]::MonitorFromWindow($h,0) -eq [IntPtr]::Zero){throw 'Restore QQ first'}
 $before=Get-EditorFocus $origin
 $timer=[Diagnostics.Stopwatch]::StartNew()
 $stage='preflight'
 try {
   Assert-Origin $origin $ownerId
   $stage='verify'
   if($firstOpen){$nodes=Get-View $win $true}
   # A scrolled page may publish its rows after the scroll percentage changes.
   # Retry only the lookup. Never repeat Invoke.
   do {
     if($firstOpen -and !(Test-ContactsOnly $nodes)){throw 'QQ chat title changed'}
     try {$target=Find-OpenTarget $nodes $req.title;break}
     catch {
       if($_.Exception.Message -ne 'Open target unavailable' -or
          $null -eq $req.position -or $timer.ElapsedMilliseconds -gt 900){throw}
       Start-Sleep -Milliseconds 50
       $nodes=Get-View $win $true
       if(!$firstOpen){$liveHeader=One $nodes 'chat-header__contact-name'}
     }
   } while($true)
   if(!$firstOpen -and (Test-OpenComplete $nodes $target $req.title)){
     $stage='synced'
   } else {
     $invoke=$target.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern)
     if(!$firstOpen){
       $editor=One $nodes 'ExEditor-qq-msg-editor'
       if(!(Test-QQEditorEmpty $editor)){throw 'Clear draft first'}
       if(![string]::Equals((Title),$req.previous,[StringComparison]::Ordinal)){throw 'QQ chat title changed'}
     }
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
 $class=if($contacts){'recent-contact-item'}else{'(message|ml-item)'}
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
function Read-Contacts($tree,$interruptible=$false,$unread=$null){
 $i=0
 foreach($n in $tree){
   if($n.Cached.ClassName -match '^recent-contact-item( |$)'){
     if($interruptible -and ($i++ % 16) -eq 0){Poll-Checkpoint}
     $name=Get-RecentName $n $unread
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
function Find-Media($tree,$req){
 $stable=$req.op -eq 'thumbnail' -and $req.itemId -cmatch '^[0-9]{15,22}$'
 if($stable){
   $rows=@(Get-MessageRows $tree $req.itemId)
   if(!$rows.Count){return}
 }else{
   $rows=@(foreach($node in (Get-MessageRows $tree)){
     if(($node.GetRuntimeId() -join ',') -ceq $req.rowId){$node}
   })
 }
 if($rows.Count -ne 1){throw 'Media expired'}
 $children=Get-Nodes $rows[0] $messageCache
 $targets=@{picture=@();video=@()}
 $record=Get-MessageRow $children -targets $targets
 $kind=if($req.op -eq 'thumbnail'){$req.kind}else{$req.op}
 if($kind -cnotin @('picture','video')){throw 'Unsupported media'}
 $items=$targets[$kind]
 # Closing QQKit can change a nickname in raw. Verify the exact message body
 # (including the image slots) and live row/image IDs, independent of labels.
 if($req.index -lt 0 -or $req.index -ge $items.Count -or !$req.mediaId -or
    (!$stable -and ($items[$req.index].GetRuntimeId() -join ',') -cne $req.mediaId) -or $record.mine -ne $req.mine -or
    $record.parts.Count -ne $req.parts.Count){throw 'Media expired'}
 for($i=0;$i -lt $record.parts.Count;$i++){
   $part=$record.parts[$i]
   $expected=$req.parts[$i]
   if($part -is [Collections.IDictionary]){
     if($null -eq $expected.video -or $part.video -ne $expected.video){throw 'Media expired'}
     continue
   }
   if(($part -is [string]) -ne ($expected -is [string]) -or
      ![string]::Equals([string]$part,[string]$expected,[StringComparison]::Ordinal)){throw 'Media expired'}
 }
 return $items[$req.index]
}
function Get-MediaViewport($image){
 $walker=[Windows.Automation.TreeWalker]::RawViewWalker
 $parent=$image
 for($i=0;$i -lt 20;$i++){
   $parent=$walker.GetParent($parent)
   if(!$parent){break}
   if($parent.Current.ClassName -cmatch '(^| )ml-root( |$)'){return $parent}
 }
 throw 'Media outside message list'
}
function Get-MediaPoint($image,$viewport){
 $r=$image.Current.BoundingRectangle
 $v=$viewport.Current.BoundingRectangle
 if($r.IsEmpty -or $v.IsEmpty -or $r.Width -lt 4 -or $r.Height -lt 4){return}
 $x=[int]($r.Left+$r.Width/2)
 $y=[int]($r.Top+$r.Height/2)
 if($x -gt $v.Left+2 -and $x -lt $v.Right-2 -and $y -gt $v.Top+2 -and $y -lt $v.Bottom-2){
   return @{x=$x;y=$y}
 }
}
function Get-ReplyTarget($win,$req,$h){
 $tree=Get-View $win $false
 Confirm-Target $req $h (Title $tree) @(Read-Contacts $tree)
 if($req.itemId -cnotmatch '^[0-9]{15,22}$'){throw 'Reply expired'}
 $rows=@(Get-MessageRows $tree $req.itemId)
 if($rows.Count -ne 1){throw 'Reply expired'}
 $nodes=Get-Nodes $rows[0] $messageCache
 $record=Get-MessageRow $nodes
 if($record.mine -ne $req.mine -or !$record.text.Equals($req.body,[StringComparison]::Ordinal) -or
    (ConvertTo-Json -Compress -InputObject $record.parts) -cne (ConvertTo-Json -Compress -InputObject $req.parts)){
   throw 'Reply expired'
 }
 $bubble=One $nodes 'msg-content-container'
 $avatar=One $nodes 'avatar-span'
 $body=$record.text
 if($record.pictures -or $record.videos){
   $body=(@(foreach($p in $record.parts){
     if($p -is [string]){$p}elseif($p -is [Collections.IDictionary]){'[视频]'}else{'[图片]'}
   }) -join '')
 }
 if(!$body){throw 'Reply expired'}
 return @{bubble=$bubble;point=(Get-MediaPoint $bubble (Get-MediaViewport $bubble));
          author=$avatar.Cached.Name;sender=$record.sender;body=$body}
}
function Get-ReplyMenu($win){
 $menus=@(foreach($node in (Get-Nodes $win $classCache)){
   if($node.Cached.ClassName -cmatch '(^| )aio-right-click-menu( |$)'){$node}
 })
 if($menus.Count -gt 1){throw 'Reply unavailable'}
 if($menus.Count){return $menus[0]}
}
function Get-ReplyAction($menu){
 $items=@(foreach($item in (Get-Nodes $menu $messageCache)){
   if($item.Cached.ClassName -cmatch '(^| )q-context-menu-item( |$)' -and
      $item.Cached.ControlType -eq [Windows.Automation.ControlType]::MenuItem -and
      $item.Cached.Name -cin @('引用','回复')){$item}
 })
 if($items.Count -ne 1 -or !$items[0].Current.IsEnabled){throw 'Reply unavailable'}
 return $items[0].GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern)
}
function Read-ReplyText($node){
 # QQ hides some quoted Text descendants from the default control view.
 return (@(foreach($child in (Get-Nodes $node $messageCache)){
   if($child.Cached.ControlType -eq [Windows.Automation.ControlType]::Text){$child.Cached.Name}
 }) -join '')
}
function Get-ReplyDraft($editor,$target){
 $nodes=Get-Nodes $editor $messageCache
 $wrapper=One $nodes 'editor-el__reply-wrapper'
 $name=One $nodes 'editor-el__reply--name'
 $content=One $nodes 'mixed-container'
 $heading=Read-ReplyText $name
 if($heading -notmatch '^(.+)[:：]$'){throw 'Reply mismatch'}
 $author=$Matches[1]
 if(!(Read-ReplyText $content).Equals($target.body,[StringComparison]::Ordinal)){throw 'Reply mismatch'}
 # Group replies can insert a real mention after the quoted message.
 $prefix=$heading+"`n"+$target.body+"`n"
 $mention=''
 if($nodes.Cached.ClassName -cmatch '(^| )editor-el__at( |$)'){
   $at=One $nodes 'editor-el__at'
   if(!(Read-ReplyText $at).Equals('@'+$author,[StringComparison]::Ordinal)){throw 'Reply author mismatch'}
   $mention=$at.GetRuntimeId() -join ','
   $prefix+='@'+$author+' '
 }
 if(!$author.Equals($target.author) -and !$author.Equals($target.sender)){
   # QQ may shorten a hyphenated group card in both the quote and native @.
   # Require both source labels to agree and match the entire final component.
   $card=[string]$target.sender
   $separator=$card.LastIndexOf('-')
   if(!$mention -or !$card.Equals($target.author,[StringComparison]::Ordinal) -or
      $separator -le 0 -or !$author.Equals($card.Substring($separator+1),[StringComparison]::Ordinal)){
     throw 'Reply author mismatch'
   }
 }
 $reply=@{prefix=$prefix;id=($wrapper.GetRuntimeId() -join ',');mention=$mention}
 Assert-ReplyDraft $editor $reply
 return $reply
}
function Assert-ReplyDraft($editor,$reply,[string]$text=''){
 try{
   $nodes=Get-Nodes $editor $classCache
   $wrapper=One $nodes 'editor-el__reply-wrapper'
   if(($wrapper.GetRuntimeId() -join ',') -cne $reply.id){throw 'Reply mismatch'}
   if($reply.mention){
     $at=One $nodes 'editor-el__at'
     if(($at.GetRuntimeId() -join ',') -cne $reply.mention){throw 'Reply mismatch'}
   }elseif($nodes.Cached.ClassName -cmatch '(^| )editor-el__at( |$)'){throw 'Reply mismatch'}
   $expected=$reply.prefix+$text
   if($expected.Equals((Draft $editor $expected),[StringComparison]::Ordinal)){return}
 }catch{} # A stale or missing native control must block submission too.
 throw 'Reply mismatch'
}
function Start-QQReply($win,$req,$h,$r,$origin,$ownerId,$editor){
 if(!(Test-QQEditorEmpty $editor)){throw 'Reply draft exists'}
 try{
   $target=Get-ReplyTarget $win $req $h
   if(!$target.point){
     Assert-Origin $origin $ownerId
     $target.bubble.GetCurrentPattern([Windows.Automation.ScrollItemPattern]::Pattern).ScrollIntoView()
     Start-Sleep -Milliseconds 150
     $target=Get-ReplyTarget $win $req $h
   }
   $pt=$target.point
   if(!$pt){throw 'Reply expired'}
   if(Get-ReplyMenu $win){throw 'Reply unavailable'}
   Start-Sleep -Milliseconds 45
   $target=Get-ReplyTarget $win $req $h
   if(!$target.point -or $pt.x -ne $target.point.x -or $pt.y -ne $target.point.y){throw 'Reply expired'}
 }catch{if($_.Exception.Message -eq 'Reply unavailable'){throw};throw 'Reply expired'}
 Assert-Origin $origin $ownerId
 if(!(Test-QQEditorEmpty $editor)){throw 'Reply draft exists'}
 if(![NativeQQ]::ContextClick($h,$r,$origin,$pt.x,$pt.y)){throw 'Reply unavailable'}
 try{
   $timer=[Diagnostics.Stopwatch]::StartNew()
   do{
     Start-Sleep -Milliseconds 50
     $menu=Get-ReplyMenu $win
   }while(!$menu -and $timer.ElapsedMilliseconds -lt 1000)
   if(!$menu){throw 'Reply unavailable'}
   $action=Get-ReplyAction $menu
   $now=Get-ReplyTarget $win $req $h
   if(!$now.point -or $pt.x -ne $now.point.x -or $pt.y -ne $now.point.y -or
      !(Test-QQEditorEmpty $editor)){throw 'Reply expired'}
   Assert-Origin $origin $ownerId
   $action.Invoke()
 }catch{
   try{
     if($menu -and [NativeQQ]::Front() -eq $origin -and $menu.Current.IsEnabled){
       [void][NativeQQ]::PostMessageW($r,256,[IntPtr]27,[IntPtr]1)
       [void][NativeQQ]::PostMessageW($r,257,[IntPtr]27,[IntPtr]1)
     }
   }catch{} # The transient menu may already have closed.
   throw 'Reply unavailable'
 }
 $timer.Restart()
 $failure='Reply mismatch'
 do{
   Start-Sleep -Milliseconds 45
   if([NativeQQ]::Front() -notin @($origin,$h,$r) -or (Title) -cne $req.title){break}
   try{
     Assert-QQFocus $editor $h $r
     return Get-ReplyDraft $editor $target
   }catch{
     # Wait for the quote and mention. Never invoke a second time.
     if($_.Exception.Message -eq 'Reply author mismatch'){$failure='Reply author mismatch'}
   }
 }while($timer.ElapsedMilliseconds -lt 1500)
 throw $failure
}
function Get-ThumbnailTarget($req,$h,$tree){
 Confirm-Target $req $h (Title $tree) @(Read-Contacts $tree)
 if([NativeQQ]::IsIconic($h)){throw 'QQ still minimized'}
 $image=Find-Media $tree $req
 if(!$image){return}
 $r=$image.Current.BoundingRectangle
 $v=(Get-MediaViewport $image).Current.BoundingRectangle
 if($v.IsEmpty -or (!$r.IsEmpty -and ($r.Width -gt $v.Width -or $r.Height -gt $v.Height))){
   throw 'Media outside message list'
 }
 if($r.IsEmpty -or $r.Width -lt 4 -or $r.Height -lt 4 -or !$v.Contains($r)){$r=$null}
 return @{image=$image;bounds=$r}
}
function Read-Thumbnail($req,$win,$h,$tree){
 if(!$env:QQ_WEB_CAPTION -or $req.op -ne 'thumbnail'){throw 'Media requires chat window'}
 if(!('PictureThumbnail' -as [type])){
   Add-Type -Path (Resolve-Path 'PictureThumbnail.cs') -ReferencedAssemblies System.Drawing
 }
 $target=Get-ThumbnailTarget $req $h $tree
 $r=$target.bounds
 $restore=$false
 try {
   if(!$r){
     # The web history can be much taller than the parked QQ viewport.
     $list=Get-ListScroll $tree $false
     if(!$list -or !$list.Current.VerticallyScrollable){throw 'Media outside message list'}
     $original=$list.Current.VerticalScrollPercent
     if($original -lt 0 -or $original -gt 100 -or ![NativeQQ]::IsParked($h) -or (Title $tree) -cne $req.title){
       throw 'Media outside message list'
     }
     if(!$target){
       # Seek only once, to the page where this exact item was last observed.
       if($null -eq $req.position -or $req.position -lt 0 -or $req.position -gt 100 -or
          [Math]::Abs($original-$req.position) -lt 0.00001){throw 'Media expired'}
       $restore=$true
       $script:lastRead=$null
       Set-ListOffset $list $req.position
       $target=Get-ThumbnailTarget $req $h (Get-View $win $false)
       if(!$target){throw 'Media expired'}
     }
     if(!$target.bounds){
       $scroll=$target.image.GetCurrentPattern([Windows.Automation.ScrollItemPattern]::Pattern)
       if(![NativeQQ]::IsParked($h)){throw 'Media moved'}
       $restore=$true
       $script:lastRead=$null
       $scroll.ScrollIntoView()
     }
     # Wait for two stable samples. A recycled row must not yield another picture.
     $timer=[Diagnostics.Stopwatch]::StartNew()
     do {
       Start-Sleep -Milliseconds 85
       if(![NativeQQ]::IsParked($h)){throw 'Media moved'}
       $previous=$r
       $r=(Get-ThumbnailTarget $req $h (Get-View $win $false)).bounds
       if($r -and $r -eq $previous){break}
     } while($timer.ElapsedMilliseconds -lt 1200)
     if(!$r -or $r -ne $previous){throw 'Media moved'}
   }
   $left=[Math]::Ceiling($r.Left)
   $top=[Math]::Ceiling($r.Top)
   $jpeg=[PictureThumbnail]::Capture($h,$left,$top,([Math]::Floor($r.Right)-$left),([Math]::Floor($r.Bottom)-$top))
   if(!$jpeg -or $r -ne (Get-ThumbnailTarget $req $h (Get-View $win $false)).bounds){throw 'Media moved'}
   return @{jpeg=$jpeg}
 } finally {
   if($restore -and [NativeQQ]::IsParked($h)){
     $fresh=Get-View $win $false
     Confirm-Target $req $h (Title $fresh) @(Read-Contacts $fresh)
     if([NativeQQ]::IsParked($h)){Set-ListOffset $list $original $false}
   }
 }
}
function Get-ViewerWindows($main,$processId){
 $owners=[NativeQQ]::ViewerProcesses($processId)
 if(!$owners.Count){return}
 foreach($hwnd in [NativeQQ]::VisibleWindows($owners)){
   if($hwnd -eq $main){continue}
   try {
     $window=[Windows.Automation.AutomationElement]::FromHandle($hwnd)
     $props=$window.Current
     if($props.ClassName -cnotin @('viewer::ViewerWindow','player::PlayerWindow','video::VideoPlayerWindow') -or
        $props.ProcessId -notin $owners){continue}
     $root=[IO.Path]::GetDirectoryName([NativeQQ]::ProcessPath($processId))
     $file=[NativeQQ]::ProcessPath($props.ProcessId)
     if(!$root -or !$file -or !$file.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)){continue}
     $hwnd
   } catch {continue}
 }
}
function Wait-RepeatMedia($req){
 # QQNT can ignore a second double-click on the same image shortly after the first.
 # Delay this user request BEFORE resolving any UIA elements. Do not retry a gesture.
 $last=$script:lastMedia
 if($last -and $last.session -ceq $req.session -and $last.mediaId -ceq $req.mediaId){
   $remaining=1700-$last.age.ElapsedMilliseconds
   if($remaining -gt 0){Start-Sleep -Milliseconds $remaining}
 }
}
function Open-Media($req,$win,$h,$title,$nodes,$origin,$ownerId){
 if(!$env:QQ_WEB_CAPTION){throw 'Media requires chat window'}
 Confirm-Target $req $h $title @(Read-Contacts $nodes)
 $image=Find-Media $nodes $req
 $viewport=Get-MediaViewport $image
 $point=Get-MediaPoint $image $viewport
 if(!$point){
   Assert-Origin $origin $ownerId
   $image.GetCurrentPattern([Windows.Automation.ScrollItemPattern]::Pattern).ScrollIntoView()
   $timer=[Diagnostics.Stopwatch]::StartNew()
   do {
     Start-Sleep -Milliseconds 60
     $point=Get-MediaPoint $image $viewport
   } while(!$point -and $timer.ElapsedMilliseconds -lt 800)
   if(!$point){throw 'Media outside message list'}
 }
 $processId=$win.Current.ProcessId
 $before=@(Get-ViewerWindows $h $processId)
 $renderer=[NativeQQ]::Renderer($h)
 # Re-resolve after scrolling. A recycled row or moving target must never receive a click.
 Start-Sleep -Milliseconds 45
 $fresh=Get-View $win $false
 Confirm-Target $req $h (Title $fresh) @(Read-Contacts $fresh)
 $image=Find-Media $fresh $req
 $now=Get-MediaPoint $image (Get-MediaViewport $image)
 if(!$now -or $point.x -ne $now.x -or $point.y -ne $now.y){throw 'Media moved'}
 Assert-Origin $origin $ownerId
 if(![NativeQQ]::MediaClick($h,$renderer,$origin,$now.x,$now.y,($req.op -eq 'video'))){throw 'Media click failed'}
 $script:lastMedia=@{session=$req.session;mediaId=$req.mediaId;age=[Diagnostics.Stopwatch]::StartNew()}
 return Wait-MediaViewer $h $processId $origin $before
}
function Wait-MediaViewer($h,$processId,$origin,$before){
 $timer=[Diagnostics.Stopwatch]::StartNew()
 do {
   Start-Sleep -Milliseconds 40
   $viewers=@(Get-ViewerWindows $h $processId)
   $candidate=@($viewers | Where-Object {$_ -notin $before -or $_ -eq [NativeQQ]::Front()})
   if($candidate.Count -eq 1){
     $viewer=$candidate[0]
     $kitId=[NativeQQ]::Owner($viewer)
     if(!$kitId -or ![NativeQQ]::IsWindowVisible($viewer)){return @{opened=$true}}
     if([NativeQQ]::PlaceViewer($viewer,$h,$origin,$processId,$kitId)){
       # A user can close the viewer during the resize check. It still opened.
       Start-Sleep -Milliseconds 150
       if([NativeQQ]::IsWindowVisible($viewer) -and [NativeQQ]::Owner($viewer) -eq $kitId){
         [void][NativeQQ]::PlaceViewer($viewer,$h,$origin,$processId,$kitId)
       }
       return @{opened=$true}
     }
     if(![NativeQQ]::IsWindowVisible($viewer)){return @{opened=$true}}
   }
 } while($timer.ElapsedMilliseconds -lt 2800)
 return @{opened=$false}
}
function Find-AttachmentButton($bar,$kind){
 $labels=@{image=([string][char]0x56fe+[char]0x7247);folder=([string][char]0x6587+[char]0x4ef6)}
 $groupFilter=[Windows.Automation.PropertyCondition]::new(
   [Windows.Automation.AutomationElement]::AutomationIdProperty,"id-func-bar-$kind")
 $groups=Get-Nodes $bar $viewCache $groupFilter
 if($groups.Count -ne 1){throw 'Missing or ambiguous attachment tool'}
 $button=One (Get-Nodes $groups[0] $viewCache) 'icon-item'
 if($button.Current.ControlType -ne [Windows.Automation.ControlType]::Button -or
    $button.Current.Name -cne $labels[$kind]){throw 'Unexpected attachment button'}
 return $button
}

function Get-OwnedPickers($h,$processId){
 foreach($hwnd in [NativeQQ]::VisibleWindows([uint32[]]@($processId))){
   if($hwnd -ne $h -and [NativeQQ]::GetWindow($hwnd,4) -eq $h){$hwnd}
 }
}
function Assert-Picker($hwnd,$h,$processId){
 if([NativeQQ]::Front() -ne $hwnd -or [NativeQQ]::Owner($hwnd) -ne $processId -or
    [NativeQQ]::GetWindow($hwnd,4) -ne $h -or [NativeQQ]::Owner($h) -ne $processId){
   throw 'Attachment picker changed'
 }
}
function Confirm-AttachmentTarget($win,$req,$h,[bool]$replace=$false){
 $tree=Get-View $win $true
 Confirm-Target $req $h (Title $tree) @(Read-Contacts $tree)
 $editor=One $tree 'ExEditor-qq-msg-editor'
 if($replace){return}
 if(!(Test-QQEditorEmpty $editor)){throw 'Clear draft first'}
 $children=Get-Nodes $editor $viewCache
 if($children.Count -and ($children.Count -ne 1 -or $children[0].Cached.ClassName -cne 'ProseMirror-trailingBreak')){
   throw 'Clear draft first'
 }
}
function Select-QQAttachment($win,$req,$h,$renderer,$editor){
 $processId=$win.Current.ProcessId
 $kind=if($req.kind -eq 'image'){'image'}else{'folder'}
 $bar=One (Get-Nodes $win $viewCache (Class-Filter 'chat-func-bar')) 'chat-func-bar'
 $tool=Find-AttachmentButton $bar $kind
 if(!$tool.Current.IsEnabled -or !$win.Current.IsEnabled -or @(Get-OwnedPickers $h $processId).Count){throw 'Attachment tool unavailable'}
 $invoke=$tool.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern)
 Confirm-AttachmentTarget $win $req $h
 Assert-QQFocus $editor $h $renderer
 $invoke.Invoke()
 $timer=[Diagnostics.Stopwatch]::StartNew()
 do {
   Start-Sleep -Milliseconds 60
   $new=@(Get-OwnedPickers $h $processId)
 }while(!$new.Count -and $timer.ElapsedMilliseconds -lt 3500)
 if($new.Count -ne 1){throw 'Attachment picker missing'}
 $hwnd=$new[0]
 $dialog=[Windows.Automation.AutomationElement]::FromHandle($hwnd)
 if($dialog.Current.ClassName -cne '#32770'){throw 'Unexpected attachment picker'}
 $submitted=$false
 try{
   do {
     $field=[NativeQQ]::PickerEdit($hwnd)
     if($field -ne [IntPtr]::Zero -and [NativeQQ]::Front() -eq $hwnd){break}
     Start-Sleep -Milliseconds 50
   }while($timer.ElapsedMilliseconds -lt 5000)
   Assert-Picker $hwnd $h $processId
   if(![NativeQQ]::FillPicker($hwnd,$field,$req.path)){throw 'Attachment picker unavailable'}
   # The Open action itself can send. Check the full field and chat one last time.
   Confirm-AttachmentTarget $win $req $h
   Assert-Picker $hwnd $h $processId
   $submitted=[NativeQQ]::AcceptPicker($hwnd,$field,$req.path)
   if(!$submitted){throw 'Attachment selection changed'}
 }finally{
   if(!$submitted -and [NativeQQ]::GetWindow($hwnd,4) -eq $h -and [NativeQQ]::Owner($hwnd) -eq $processId){
     $null=[NativeQQ]::PostMessageW($hwnd,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
   }
 }
 $timer.Restart()
 while([NativeQQ]::IsWindowVisible($hwnd)){
   if($timer.ElapsedMilliseconds -gt 2500){throw 'Picker did not close'}
   Start-Sleep -Milliseconds 40
 }
}
function Confirm-AttachmentText($children,$start,$parentId,[string]$text,[string]$caption,$editorId){
 # Read both the text range and the UIA leaves. Strip only the editor's
 # object boundary and caret marker, never whitespace from the user's text.
 $marker=[char]0x200b
 $body=[Text.StringBuilder]::new()
 for($i=$start;$i -lt $children.Count;$i++){
   $node=$children[$i]
   # A plain-text paste may create a sibling paragraph for each line.
   if($caption.Contains("`n") -and $editorId -and
      $node.Cached.ControlType -eq [Windows.Automation.ControlType]::Group -and
      !$node.Cached.ClassName -and !$node.Cached.Name -and (Get-DraftParentId $node) -ceq $editorId){
     $parentId=$node.GetRuntimeId() -join ','
     if(!$parentId){throw 'Mixed draft mismatch'}
     $null=$body.Append("`n")
     continue
   }
   if($node.Cached.ControlType -ne [Windows.Automation.ControlType]::Text -or
      (Get-DraftParentId $node) -cne $parentId){throw 'Mixed draft mismatch'}
   $leaf=([string]$node.Cached.Name).Replace("`r`n","`n").Replace("`r","`n")
   if($node.Cached.ClassName -ceq 'ProseMirror-trailingBreak' -and $leaf -ceq "`n"){continue}
   $null=$body.Append($leaf)
 }
 if($text.StartsWith([string][char]0xfffc,[StringComparison]::Ordinal)){
   $text=$text.Substring(1)
   if($text.StartsWith("`n",[StringComparison]::Ordinal)){$text=$text.Substring(1)}
 }
 foreach($value in @($text,$body.ToString())){
   if(!$caption.Equals($value.Trim($marker),[StringComparison]::Ordinal)){throw 'Mixed draft mismatch'}
 }
}
function Get-InlineImageDraft($editor,$children,$text,[string]$caption,[int]$images){
 # QQNT exposes one inline group per image, followed by a shared caret marker.
 # Compare ordinally: culture-aware comparison can ignore the zero-width space.
 $marker=[string][char]0x200b
 $boundary=([string][char]0xfffc)+"`n"
 $outer=$children[0]
 $group=[Windows.Automation.ControlType]::Group
 $label=[Windows.Automation.ControlType]::Text
 if($outer.Cached.ControlType -ne $group -or $outer.Cached.ClassName -or $outer.Cached.Name -or
    $children.Count -lt $images+2){
   throw 'Unknown attachment draft'
 }
 $outerId=$outer.GetRuntimeId() -join ','
 if(!$outerId -or (Get-DraftParentId $outer) -cne ($editor.GetRuntimeId() -join ',')){
   throw 'Unknown attachment draft'
 }
 $blockIds=@()
 for($i=1;$i -le $images;$i++){
   $block=$children[$i]
   $id=$block.GetRuntimeId() -join ','
   if(!$id -or $id -cin $blockIds -or $block.Cached.ControlType -ne $group -or
      $block.Cached.ClassName -cne 'editor-el--inline-block' -or $block.Cached.Name -or
      (Get-DraftParentId $block) -cne $outerId){throw 'Unknown attachment draft'}
   $blockIds+=$id
 }
 if($caption){
   $prefix=$boundary*($images-1)
   if(!$text.StartsWith($prefix,[StringComparison]::Ordinal)){throw 'Mixed draft mismatch'}
   Confirm-AttachmentText $children ($images+1) $outerId $text.Substring($prefix.Length) $caption ($editor.GetRuntimeId() -join ',')
 }else{
   if($children.Count -ne $images+3){throw 'Unknown attachment draft'}
   $placeholder=($boundary*$images)+$marker
   $caret=$children[$images+1]
   $br=$children[$images+2]
   if(![string]::Equals($text,$placeholder,[StringComparison]::Ordinal) -or
      $caret.Cached.ControlType -ne $label -or $caret.Cached.ClassName -or
      ![string]::Equals($caret.Cached.Name,$marker,[StringComparison]::Ordinal) -or
      $br.Cached.ControlType -ne $label -or $br.Cached.ClassName -cne 'ProseMirror-trailingBreak' -or
      ![string]::Equals($br.Cached.Name,"`n",[StringComparison]::Ordinal) -or
      (Get-DraftParentId $caret) -cne $outerId -or (Get-DraftParentId $br) -cne $outerId){
     throw 'Unknown attachment draft'
   }
 }
 return "inline/$outerId/"+($blockIds -join '/')
}
function Get-DraftParentId($node){
 $parent=[Windows.Automation.TreeWalker]::RawViewWalker.GetParent($node)
 if(!$parent){throw 'Draft node retired'}
 return $parent.GetRuntimeId() -join ','
}
function Get-AttachmentDraft($editor,$req,[string]$caption='',[int]$images=(1+$req.additional.Count)){
 $text=[string](Draft $editor $caption)
 # Wait for the full caption before walking the UIA tree. Use that same
 # range for the exact comparison so one check never mixes two snapshots.
 if($caption -and !$text.TrimEnd([char]0x200b).EndsWith($caption,[StringComparison]::Ordinal)){
   throw 'Mixed draft mismatch'
 }
 if($editor.Current.ClassName -cmatch '(^| )is-empty( |$)'){
   if($text){throw 'Conflicting draft'}
   return
 }
 $name=[IO.Path]::GetFileName($req.path)
 $children=Get-Nodes $editor $messageCache
 if($req.kind -eq 'image' -and $children.Count -ge 2 -and
    $children[1].Cached.ClassName -ceq 'editor-el--inline-block'){
   return Get-InlineImageDraft $editor $children $text $caption $images
 }
 if($images -ne 1){throw 'Unknown attachment draft'}
 if($caption){
   Confirm-AttachmentText $children 1 ($editor.GetRuntimeId() -join ',') $text $caption
   $children=@($children[0])
 }
 $media=@(foreach($node in $children){
   if($node.Cached.ClassName -ceq 'ProseMirror-trailingBreak'){continue}
   if($req.kind -eq 'image' -and $node.Cached.ControlType -eq [Windows.Automation.ControlType]::Image){
     if($node.Cached.Name -and $node.Cached.Name -cnotin @($name,$req.path,'图片','[图片]')){throw 'Image draft changed'}
     $node
   }elseif($req.kind -eq 'file' -and $node.Cached.ClassName -cmatch '(^| )(file-element|file-node)( |$)' -and
           $node.Cached.Name -ceq $name){
     $node
   }else{throw 'Unexpected draft component'}
 })
 if($media.Count -ne 1 -or (!$caption -and $text -and $text -cne ([string][char]0xfffc) -and $text -cne $name)){
   throw 'Unknown attachment draft'
 }
 return $media[0].GetRuntimeId() -join ','
}
function Get-AttachmentTail($win){
 $rows=@(Get-MessageRows (Get-View $win $false))
 if($rows.Count){return $rows[-1]}
}
function New-AttachmentPaste($req){
 try{
   if(!('AttachmentPaste' -as [type])){
     Add-Type -Path (Resolve-Path 'AttachmentPaste.cs') -ReferencedAssemblies System.Drawing,System.Windows.Forms
   }
   if(!$req){return [AttachmentPaste]::new()}
   return [AttachmentPaste]::new($req.path,($req.kind -eq 'image'))
 }catch{throw 'Clipboard unavailable'}
}
function Send-QQAttachment($win,$req,$h,$renderer,$editor,$progress=@{},[bool]$replace=$false){
 if(!$env:QQ_WEB_CAPTION -or $req.kind -notin @('image','file') -or
    $req.source -notin @('picker','paste') -or ![IO.File]::Exists($req.path)){
   throw 'Invalid attachment'
 }
 if($req.additional.Count){
   if($req.source -ne 'paste' -or $req.kind -ne 'image' -or $req.additional.Count -gt 19){throw 'Invalid attachment'}
   foreach($path in $req.additional){
     if(![IO.File]::Exists($path)){throw 'Invalid attachment'}
   }
 }
 $last=Get-AttachmentTail $win
 $beforeId=if($last){$last.GetRuntimeId() -join ','}
 $paste=$null
 try{
   # Opening a native picker can lose the current selection or submit at once.
   # With an existing draft, paste the staged file directly instead.
   if($replace -or $req.source -eq 'paste'){
     Confirm-AttachmentTarget $win $req $h $replace
     Assert-QQFocus $editor $h $renderer
     $paste=New-AttachmentPaste $req
     Confirm-AttachmentTarget $win $req $h $replace
     if($replace){
       $progress.oldMedia=@(Get-DraftMediaIds $editor)
       if((Title) -cne $req.title){throw 'Attachment target changed'}
     }
     Invoke-QQPaste $paste $editor $h $renderer $replace
   }else{
     Select-QQAttachment $win $req $h $renderer $editor
     if($req.text -match '\n'){$paste=New-AttachmentPaste}
   }
   return Wait-QQAttachment $win $req $h $renderer $editor $beforeId $paste $progress
 }finally{Close-QQPaste $paste}
}
function Add-AttachmentText($editor,$req,$h,$renderer,$draftId,$paste){
 if($req.text.Contains("`n")){
   # SetText checks ownership before changing the clipboard. Paste-QQText
   # then rechecks the chat, attachment and focus just before Ctrl+V.
   Paste-QQText $editor $h $renderer $req.text $req.title $paste $req $draftId
 }else{
   if((Title) -cne $req.title -or (Get-AttachmentDraft $editor $req) -cne $draftId){throw 'Attachment draft changed'}
   if($paste -and !$paste.Unchanged){throw 'Check QQ and clipboard'}
   Write-QQCharacters $editor $h $renderer $req.text
 }
 # Input is asynchronous. The caret and trailing break disappear when the
 # first character arrives. Wait for the full range before walking live nodes.
 $wait=[Diagnostics.Stopwatch]::StartNew()
 $failure='Mixed draft mismatch'
 do{
   Start-Sleep -Milliseconds 25
   Assert-QQFocus $editor $h $renderer
   if((Title) -cne $req.title){throw 'Attachment target changed'}
   if($paste -and !$paste.Unchanged){throw 'Check QQ and clipboard'}
   try{
     $current=Get-AttachmentDraft $editor $req $req.text
     if($current -cne $draftId){throw 'Attachment draft changed'}
     return
   }catch{
     # Retry only a read of the transitioning tree. A different image ID,
     # unexpected object, lost focus or changed chat is still a hard stop.
     $failure=$_.Exception.Message
     if($failure -eq 'Mixed draft mismatch'){continue}
     if($failure -ne 'Draft node retired' -and
        $_.Exception.GetBaseException() -isnot [Windows.Automation.ElementNotAvailableException]){throw}
     $failure='Draft node retired'
   }
 }while($wait.ElapsedMilliseconds -lt 1500)
 throw $failure
}
function Wait-QQAttachment($win,$req,$h,$renderer,$editor,$beforeId,$paste,$progress){
 # Both routes may submit immediately or insert a draft. Keep pasted data
 # available until QQ has consumed it. Never retry through the other route.
 $timer=[Diagnostics.Stopwatch]::StartNew()
 $expected=1
 $previous=$null
 do{
   $progress.phase='images'
   Start-Sleep -Milliseconds 120
   if([NativeQQ]::Front() -notin @($h,$renderer) -or (Title) -cne $req.title){throw 'Check QQ after attachment'}
   try{$draftId=Get-AttachmentDraft $editor $req '' $expected}
   catch{
     # A UIA read can still show the previous complete draft while the next
     # picture loads. Wait only for an unchanged prefix, never paste twice.
     if(!$previous -or $_.Exception.Message -ne 'Unknown attachment draft' -or
        (Get-AttachmentDraft $editor $req '' ($expected-1)) -cne $previous){throw}
     continue
   }
   if($draftId){
     # Inline IDs consist of the outer paragraph followed by one ID per
     # image. The paragraph can survive replacement, the old media cannot.
     if($progress.oldMedia.Count -and ($draftId -split '/')[-1] -cin $progress.oldMedia){
       throw 'Attachment draft changed'
     }
     if($previous -and !$draftId.StartsWith($previous+'/',[StringComparison]::Ordinal)){
       throw 'Attachment draft changed'
     }
     if($expected -le $req.additional.Count){
       if(!$draftId.StartsWith('inline/',[StringComparison]::Ordinal)){throw 'Unknown attachment draft'}
       Assert-QQFocus $editor $h $renderer
       if(!$paste.Unchanged){throw 'Check QQ and clipboard'}
       try{$paste.NextImage($req.additional[$expected-1])}catch{throw 'Next image unavailable'}
       if((Title) -cne $req.title -or (Get-AttachmentDraft $editor $req '' $expected) -cne $draftId){
         throw 'Attachment draft changed'
       }
       Assert-QQFocus $editor $h $renderer
       if($paste.Paste($h) -cne 'sent'){throw 'Next image unavailable'}
       $previous=$draftId
       $expected++
       $timer.Restart()
       continue
     }
     if($req.text){
       $progress.phase='caption'
       Add-AttachmentText $editor $req $h $renderer $draftId $paste
     }
     $progress.phase='verify'
     $invoke=Get-QQSendAction $win $req.title
     if((Get-AttachmentDraft $editor $req $req.text) -cne $draftId){throw 'Attachment draft changed'}
     Assert-QQFocus $editor $h $renderer
     if($paste -and !$paste.Unchanged){throw 'Check QQ and clipboard'}
     # Once Invoke starts the outcome may be uncertain. Never retry it.
     $progress.phase='submit'
     try{$invoke.Invoke()}catch{throw 'Attachment invoke uncertain'}
     $progress.phase='clear'
     $timer.Restart()
     do{
       Start-Sleep -Milliseconds 60
       try{
         if((Title) -cne $req.title){break}
         if(Test-QQEditorEmpty $editor){return @{submitted=$true}}
       }catch{break}
     }while($timer.ElapsedMilliseconds -lt 1500)
     throw 'Attachment not cleared'
   }
   $tail=Get-AttachmentTail $win
   if($tail -and ($tail.GetRuntimeId() -join ',') -cne $beforeId){
     $row=Read-MessageRow $tail
     if($row.mine -and (Title) -ceq $req.title -and
        (($req.kind -eq 'image' -and $row.pictures.Count -eq 1) -or
         ($req.kind -eq 'file' -and $row.text.Contains('[文件]') -and $row.text.Contains([IO.Path]::GetFileName($req.path))))){
       if($req.text -or $req.additional.Count){throw 'Attachment submitted separately'}
       return @{submitted=$true}
     }
   }
 }while($timer.ElapsedMilliseconds -lt 2500)
 throw 'Attachment unconfirmed'
}
function ProcessRequest($req){
 # DPI awareness is thread-local. Reapply before any UIA or window lookup.
 if($req.op -eq 'reply' -and !$env:QQ_WEB_CAPTION){throw 'Reply unavailable'}
 if(![NativeQQ]::UsePhysicalPixels() -and $req.op -in @('picture','video','thumbnail','reply')){
   throw 'Media DPI unavailable'
 }
 $preparation=[Diagnostics.Stopwatch]::StartNew()
 if($req.op -notin @('read','thumbnail')){$script:lastRead=$null}
 if($req.op -in @('send','reply','attachment','focus-test','open','picture','video')){
   $origin=[NativeQQ]::Front()
   $ownerId=[NativeQQ]::Owner($origin)
   Assert-Origin $origin $ownerId
   if($req.op -in @('picture','video')){
     Wait-RepeatMedia $req
     Assert-Origin $origin $ownerId
   }
 }
 $win=Get-QQWindow
 $h=[IntPtr]$win.Current.NativeWindowHandle
 if($req.op -eq 'window'){
   $process=Get-Process -Id $win.Current.ProcessId
   if($process.ProcessName -ne 'QQ'){throw 'QQ window changed'}
   return @{hwnd=$h.ToInt64();pid=$process.Id;started=$process.StartTime.ToFileTimeUtc()}
 }
 if($req.op -in @('open','send','reply','attachment','page','picture','video')){Wait-QQWindow $h}
 $action=$req.op -in @('open','send','reply','attachment','focus-prepare','focus-test')
 $nodes=Get-View $win $action
 $allowList=$env:QQ_WEB_CAPTION -and ($req.op -eq 'read' -or
   ($req.op -eq 'open' -and $null -eq $req.previous) -or
   ($req.op -eq 'page' -and $req.direction -in @('contacts','previous') -and $null -eq $req.title))
 $liveHeader=$title=$null
 if(!$allowList -or !(Test-ContactsOnly $nodes)){
   $liveHeader=One $nodes 'chat-header__contact-name'
   $title=Read-Header $liveHeader
   if(!$title){throw 'Open a chat first'}
 }
 if($req.op -eq 'thumbnail'){
   return Read-Thumbnail $req $win $h $nodes
 }
 if($req.op -in @('picture','video')){
   return Open-Media $req $win $h $title $nodes $origin $ownerId
 }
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
       $unread=[Collections.Generic.List[int]]::new()
       $rows=@(Read-Contacts (Get-View $win $false) $false $unread)
       return @{rows=$rows;unread=$unread.ToArray();position=$list.Current.VerticalScrollPercent}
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
     if($title){
       $nodes=Get-View $win $true
       $liveHeader=One $nodes 'chat-header__contact-name'
       $title=Read-Header $liveHeader
       if(!$title){throw 'QQ chat title changed'}
     }
   }
   return Open-RecentChat $req $win $h $title $nodes $origin $ownerId
 }
 $poll=$req.op -eq 'read' -and $req.background
 if($req.op -in @('read','page')){$messageRows=@(Get-MessageRows $nodes -withItemId)}
 $unread=$null
 if($env:QQ_WEB_CAPTION -and $req.op -in @('read','page')){$unread=[Collections.Generic.List[int]]::new()}
 $rows=@(Read-Contacts $nodes $poll $unread)
 if(!$rows.Count){throw 'No contacts. Open QQ chats and enable Narrator once.'}
 if($req.op -eq 'read' -and $null -eq $title){
   $script:lastRead=$null
   $rail=Get-ListScroll $nodes $true
   return @{contactsOnly=$true;title=$null;rows=$rows;unread=$unread.ToArray();session="$h";
            position=$rail.Current.VerticalScrollPercent;offset=$null;messages=@()}
 }
 if($req.op -eq 'read' -and $env:QQ_WEB_CAPTION){
   # Runtime IDs are hints for skipping idle polls, never send targets.
   try {
     $ids=foreach($node in $nodes){
       if($node.Cached.ClassName -cmatch '^(message|ml-item|recent-contact-item)( |$)'){
         $node.GetRuntimeId() -join ','
       }
     }
     $stamp=$ids -join ';'
   } catch {$stamp=$null} # Skip the idle shortcut if a UIA node expired.
   $last=$script:lastRead
   if($poll -and $stamp -and $last -and $last.age.ElapsedMilliseconds -lt 5000 -and
      $last.h -eq $h -and $last.title -ceq $title -and $last.stamp -ceq $stamp){
     $tail=$messageRows[-1]
     $line=if($tail){Read-MessageRow $tail.node $tail.itemId}
     if($line.raw -ceq $last.tail -and (Title) -ceq $title){
       # The thread can be unchanged while other contacts receive new messages.
       return @{unchanged=$true;session="$h";title=$title;rows=$rows;unread=$unread.ToArray()}
     }
   }
 }
 if($req.op -in @('read','page')){
   $i=0
   $messages=@(foreach($n in $messageRows){
     if($poll -and ($i++ % 12) -eq 0){Poll-Checkpoint}
     Read-MessageRow $n.node $n.itemId
   })
   $rail=Get-ListScroll $nodes $true
   $thread=Get-ListScroll $nodes $false
   if((Title) -cne $title){throw 'Chat changed'}
   if($stamp){
     $script:lastRead=@{h=$h;title=$title;stamp=$stamp;tail=$messages[-1].raw;
                        age=[Diagnostics.Stopwatch]::StartNew()}
   }
   return @{title=$title;rows=$rows;unread=$unread;messages=$messages;session="$h";
            position=$rail.Current.VerticalScrollPercent;offset=$thread.Current.VerticalScrollPercent}
 }
 $probe=$req.op -in @('focus-prepare','focus-test')
 if(!$probe -and $req.op -notin @('send','reply','attachment')){throw 'Unsupported operation'}
 Confirm-Target $req $h $title $rows
 $r=[NativeQQ]::Renderer($h)
 if([NativeQQ]::IsIconic($h)){throw 'QQ still minimized'}
 if(!$r.ToInt64()){throw 'QQ renderer unavailable'}
 $editor=One $nodes 'ExEditor-qq-msg-editor'
 if((!$env:QQ_WEB_CAPTION -or $probe) -and !(Test-QQEditorEmpty $editor)){throw 'Clear draft first'}
 if($req.op -eq 'focus-prepare'){return @{title=$title;session="$h"}}
 if([NativeQQ]::Front() -ne $origin){throw 'Foreground changed during preparation'}
 $before=Get-EditorFocus $origin
 if($env:QQ_WEB_CAPTION){Assert-Origin $origin $ownerId}
 if([NativeQQ]::Front() -ne $origin -or [NativeQQ]::Owner($origin) -ne $ownerId){throw 'Foreground changed before focus'}
 $prepareMs=$preparation.ElapsedMilliseconds
 $stage='focus'
 $clock=[Diagnostics.Stopwatch]::StartNew()
 $reply=$null
 try {
   if($req.op -eq 'reply'){
     $stage='reply'
     $reply=Start-QQReply $win $req $h $r $origin $ownerId $editor
     if(!$reply.id){throw 'Reply mismatch'}
     $clock.Restart()
   }else{$editor.SetFocus()}
   while(!$editor.Current.HasKeyboardFocus -or $editor.Current.ClassName -notmatch 'ProseMirror-focused'){
     if($clock.ElapsedMilliseconds -ge 500 -or [NativeQQ]::Front() -notin @($origin,$h,$r)){throw 'QQ focus unavailable'}
     Start-Sleep -Milliseconds 5
   }
   if((Title) -cne $title){throw 'Chat or draft changed'}
   $replace=if($reply){$false}else{Test-QQReplacement $editor $req.op}
   Assert-QQFocus $editor $h $r
   if($probe){return @{test='QQ focused; no input or send'}}
   if($req.op -eq 'attachment'){
     $stage='attachment'
     $progress=@{phase='prepare'}
     try{return Send-QQAttachment $win $req $h $r $editor $progress $replace}
     catch{
       return @{error=$_.Exception.Message;phase=$progress.phase;line=$_.InvocationInfo.ScriptLineNumber}
     }
   }
   $stage='input'
   Write-QQDraft $editor $h $r $req.text $title $replace $reply
   $stage='submit'
   Submit-QQDraft $win $editor $h $r $title $req.text $replace $reply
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
 if((Title) -cne $title -or !(Test-QQDraftCleared $editor (Draft $editor $req.text))){
   throw 'Delivery uncertain. Check QQ before retry.'
 }
 return @{clicked=$true}
}
while($null -ne ($line=[Console]::ReadLine())){
 try{$result=ProcessRequest (ConvertFrom-Json -InputObject $line)}
 catch{$result=@{error=$_.Exception.Message}}
 [Console]::WriteLine((ConvertTo-Json -InputObject $result -Depth 5 -Compress))
}
