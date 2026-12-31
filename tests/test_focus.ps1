$ErrorActionPreference='Stop'
# ScriptBlock.Create has no PSScriptRoot when run from the console.
$base=if($PSScriptRoot){$PSScriptRoot}elseif(Test-Path .\tests\test_focus.ps1){'.\tests'}else{'.'}
$source=Get-Content -LiteralPath (Join-Path $base '..\worker.ps1') -Raw -Encoding UTF8
Invoke-Expression $source.Substring($source.IndexOf('function Draft'),$source.IndexOf('function ProcessRequest')-$source.IndexOf('function Draft'))
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,WindowsBase
Add-Type @"
public class PictureThumbnail{
 public static int captures=0;
 public static string Capture(int h,int left,int top,int width,int height){
   if(h!=2 || left!=2401 || top!=1200 || width!=199 || height!=100)throw new System.Exception("wrong crop");
   captures++;
   return "jpeg";
 }
}
public class NativeQQ{
 public static bool UsePhysicalPixels(){return true;}
 public static bool parked=false;
 public static bool IsParked(int h){return parked;}
 public static string posted="";
 public static int loseAfter=-1;
 public static int GetForegroundWindow(){return active;}
 public static bool PostMessageW(int h,int msg,System.IntPtr code,System.IntPtr flag){
   if(h!=3 || msg!=258)throw new System.Exception("wrong input destination");
   posted+=(char)code.ToInt32();
   if(posted.Length==loseAfter)active=4;
   return true;
 }
 public static int active=2,calls=0;
 public static bool outside=false;
 public static System.IntPtr MonitorFromWindow(int h,int flags){return new System.IntPtr(outside ? 0 : 1);}
 public static bool allow=false,interrupt=false;
 public static int Front(){return active;}
 public static int Owner(int x){return 9;}
 public static int Renderer(int h){return 3;}
 public static bool isVideo=false; public static int gestures=0,placements=0;
 public static bool MediaClick(int main,int renderer,int origin,int x,int y,bool video){
   if(main!=2 || renderer!=3 || origin!=1 || x!=2500 || y!=1250)throw new System.Exception("bad target");
   gestures++; isVideo=video; return true;
 }
 public static bool PlaceViewer(int viewer,int main,int origin,int pid,int kit){
   if(viewer!=5 || main!=2 || origin!=1 || pid!=8 || kit!=9)throw new System.Exception("wrong window");
   placements++; return true;
 }
 public static int minimizedChecks=0;
 public static bool IsIconic(int x){if(minimizedChecks<=0)return false;minimizedChecks--;return true;}
 public static bool closeEarly=false;
 public static bool IsWindowVisible(int x){return !(x==5 && closeEarly && placements>0);}
 public static bool SetForegroundWindow(int x){calls++;if(interrupt)active=4;else if(allow)active=x;return allow;}
}
"@
$saved=New-Object PSObject
$saved | Add-Member ScriptMethod SetFocus {[NativeQQ]::active=1}
if((Restore-Editor 1 9 $saved 2 3) -ne 'window restored via UIA control'){throw 'fallback'}
[NativeQQ]::active=4
if((Restore-Editor 1 9 $saved 2 3) -notlike 'skipped: another*' -or [NativeQQ]::calls -ne 1){throw 'user change'}
[NativeQQ]::active=2
if((Restore-Editor 1 8 $saved 2 3) -notlike 'skipped: source*'){throw 'owner'}
[NativeQQ]::allow=$true
if((Restore-Editor 1 9 $saved 2 3) -ne 'window restored via Win32'){throw 'primary'}
if((Restore-Editor 1 8 $saved 2 3) -notlike 'skipped: source*'){throw 'reused handle'}
[NativeQQ]::active=2
[NativeQQ]::interrupt=$true
if((Restore-Editor 1 9 $saved 2 3) -notlike 'skipped: another*' -or [NativeQQ]::active -ne 4){throw 'interrupted'}
'PASS: focus restoration policy'

function Get-EditorFocus($origin){return $script:observed}
$before=@{Keyboard=42;Runtime='1,2'}
$script:observed=$before
[NativeQQ]::active=1
if((Measure-EditorFocus 1 9 $before) -ne 'window=same keyboard=same control=same'){throw 'same'}
$script:observed=@{Keyboard=42;Runtime='1,3'}
if((Measure-EditorFocus 1 9 $before) -ne 'window=same keyboard=same control=changed'){throw 'internal change'}
$script:observed=@{Keyboard=43;Runtime=$null}
if((Measure-EditorFocus 1 9 $before) -ne 'window=same keyboard=changed control=unknown'){throw 'missing UIA'}
$script:observed=@{Keyboard=0;Runtime=$null}
if((Measure-EditorFocus 1 9 $script:observed) -ne 'window=same keyboard=unknown control=unknown'){throw 'missing both'}
[NativeQQ]::active=2
if((Measure-EditorFocus 1 9 $before) -ne 'window=other keyboard=unknown control=unknown'){throw 'late activation'}
'PASS: focus diagnostics'

$request=ConvertFrom-Json '{"op":"focus-test","session":"123","title":"\u6d4b\u8bd5"}'
$chat=$request.title
Confirm-Target $request ([IntPtr]123) $chat @($chat,'other')
function Assert-Blocked($session,$name,$list,$reason){
 try{Confirm-Target $request $session $name $list}
 catch{if($_.Exception.Message -like $reason){return};throw}
 throw "Unexpected match: $reason"
}
Assert-Blocked 124 $chat @($chat) '*window changed'
Assert-Blocked 123 'other' @('other') '*title changed'
Assert-Blocked 123 $chat @('other') '*missing*'
Assert-Blocked 123 $chat @($chat,$chat) '*ambiguous'
'PASS: target checks'

# The send helpers below see only fake UIA controls and the NativeQQ stub.
$editor=[pscustomobject]@{Current=@{HasKeyboardFocus=$true}}
$script:button=[pscustomobject]@{Current=@{IsEnabled=$true}}
$button | Add-Member ScriptMethod GetCurrentPattern {param($pattern) return $this}
$button | Add-Member ScriptMethod Invoke {
 $script:clicked++
 if($script:uncertain){throw 'invoke error'}
 if($script:clearToBreak){
   $script:range.Value="`n"
   $script:editor.Current.ClassName='ProseMirror is-empty'
   return
 }
 [NativeQQ]::posted=''
}
function Get-Nodes($window){return 'snapshot'}
function One($tree,$cls){return $script:button}
function Title($tree){return $script:header}
$range=[pscustomobject]@{Value="line one`r`n`r`n  two`r`n"}
$range | Add-Member ScriptMethod GetText {return $this.Value}
$editor | Add-Member ScriptMethod GetCurrentPattern {return @{DocumentRange=$script:range}}
foreach($expected in @("line one`n`n  two","line one`n`n  two`n")){
 if(!(Draft $editor $expected).Equals($expected)){throw 'Draft line endings changed'}
}
$range.Value="line one`r`n`r`n  two"
if((Draft $editor $expected).Equals($expected)){throw 'Missing line break accepted'}
# Reproduce the real QQNT empty editor through the original Draft reader.
$script:clicked=0
$script:header=$chat
$script:clearToBreak=$true
[NativeQQ]::active=2
$editor.Current.ClassName='ProseMirror'
$multi="line one`n`n  two"
Submit-QQDraft 'window' $editor 2 3 $chat $multi
$script:clearToBreak=$false
if($script:clicked -ne 1 -or !(Test-QQDraftCleared $editor (Draft $editor $multi))){
 throw 'QQ trailing break mistaken for remaining text'
}
foreach($value in @("`n`n"," `n","remaining`n",([string][char]0xfffc+"`n"))){
 if(Test-QQDraftCleared $editor $value){throw 'Unexpected draft accepted as empty'}
}
$editor.Current.ClassName='ProseMirror'
if(Test-QQDraftCleared $editor "`n"){throw 'Ignored a newline without the empty class'}
'PASS: one multiline submission, confirmed empty placeholder, remaining content rejected'
function Draft($e){
 if($script:pendingRead){$script:pendingRead=$false;return ''}
 if([NativeQQ]::posted -and $script:pasteReads.Count){return $script:pasteReads.Dequeue()}
 return [NativeQQ]::posted
}
function Assert-Stopped($action,$pattern){
 try{& $action}
 catch{if($_.Exception.Message -like $pattern){return};throw}
 throw "Expected stop: $pattern"
}
$script:header=$chat
$script:clicked=0
$script:pendingRead=$true
$message=$chat+[char]::ConvertFromUtf32(0x1F600)+('x'*197)
[NativeQQ]::active=2
Write-QQDraft $editor 2 3 $message
if([NativeQQ]::posted -cne $message){throw 'unicode input'}
$submit={Submit-QQDraft 'window' $editor 2 3 $chat $message}
$script:header='other'
Assert-Stopped $submit '*chat*'
$script:header=$chat
$script:button.Current.IsEnabled=$false
Assert-Stopped $submit '*button unavailable*'
$script:button.Current.IsEnabled=$true
[NativeQQ]::posted+='!'
Assert-Stopped $submit '*draft changed*'
[NativeQQ]::posted=$message
$editor.Current.HasKeyboardFocus=$false
Assert-Stopped $submit '*Lost focus*'
$editor.Current.HasKeyboardFocus=$true
[NativeQQ]::active=4
Assert-Stopped $submit '*Lost focus*'
if($script:clicked){throw 'clicked after user change'}
[NativeQQ]::active=2
& $submit
if($script:clicked -ne 1 -or [NativeQQ]::posted){throw 'send once'}
[NativeQQ]::loseAfter=2
Assert-Stopped {Write-QQDraft $editor 2 3 'abcd'} '*Lost focus*'
if([NativeQQ]::posted -cne 'ab'){throw 'continued after loss'}
[NativeQQ]::active=2
Assert-Stopped {Write-QQDraft $editor 2 3 'xyz'} '*conflicting*'
[NativeQQ]::posted=$message
$script:uncertain=$true
Assert-Stopped $submit '*uncertain*'
if($script:clicked -ne 2){throw 'retried'}
'PASS: fast input, draft checks, focus loss, no resend'

# A multiline draft is a single plain-text paste regardless of QQ's Enter binding.
function New-AttachmentPaste {
 $stub=[pscustomobject]@{Unchanged=$true;Text=''}
 $stub | Add-Member ScriptMethod SetText {param($value) $this.Text=$value}
 $stub | Add-Member ScriptMethod Paste {
   param($target,$replace)
   if($target -ne 2){throw 'Wrong target'}
   $script:textPastes++
   if($replace){[NativeQQ]::posted=$this.Text}else{[NativeQQ]::posted+=$this.Text}
   if($script:clipboardChanged){$this.Unchanged=$false}
   if($script:flatten){[NativeQQ]::posted=$this.Text.Replace("`n",' ')}
   return 'sent'
 }
 $stub | Add-Member ScriptMethod Dispose {$script:textRestores++}
 return $stub
}
$script:uncertain=$false
$script:clicked=$script:textPastes=$script:textRestores=0
$editor.Current.ClassName='is-empty'
[NativeQQ]::posted=''
$message="first`n`n  last "+[char]::ConvertFromUtf32(0x1F642)
$write={Write-QQDraft $editor 2 3 $message $chat}
# The first snapshots after Ctrl+V need not be prefixes of the final text.
$script:pasteReads=[Collections.Generic.Queue[string]]::new()
$script:pasteReads.Enqueue("`n")
$script:pasteReads.Enqueue("first`n  last ")
& $write
if($script:pasteReads.Count -or $script:clicked){throw 'Did not wait for the complete draft'}
& $submit
if($script:clicked -ne 1 -or [NativeQQ]::posted -or $script:textPastes -ne 1 -or $script:textRestores -ne 1){throw 'Multiline submit count'}
$script:clipboardChanged=$true
Assert-Stopped $write '*clipboard*'
$script:clipboardChanged=$false
[NativeQQ]::posted=''
$script:flatten=$true
Assert-Stopped $write '*conflicting*'
$script:flatten=$false
if($script:clicked -ne 1 -or $script:textPastes -ne 3 -or $script:textRestores -ne 3){throw 'Retried text or missed cleanup'}
[NativeQQ]::posted=''
& $write
[NativeQQ]::posted+='!'
Assert-Stopped $submit '*draft changed*'
if($script:clicked -ne 1 -or $script:textPastes -ne 4 -or $script:textRestores -ne 4){throw 'Changed multiline draft submitted'}
'PASS: transient non-prefix multiline drafts, final exact recheck, no second paste'
Assert-Stopped {Write-QQCharacters $editor 2 3 $message} '*line break*'
[NativeQQ]::posted=''
'PASS: multiline text, one paste, exact draft, clipboard change, no Return keystroke'

$editor.Current.ClassName='draft'
$script:clicked=$script:textPastes=$script:textRestores=0
$env:QQ_WEB_CAPTION=''
Assert-Stopped {Test-QQReplacement $editor 'send'} '*Clear draft*'
$env:QQ_WEB_CAPTION='mock'
Assert-Stopped {Test-QQReplacement $editor 'focus-test'} '*Clear draft*'
if(!(Test-QQReplacement $editor 'attachment')){throw 'Did not detect an attachment draft'}
foreach($newText in @('new text',"new`ntext")){
 [NativeQQ]::posted='old draft'
 $replace=Test-QQReplacement $editor 'send'
 Write-QQDraft $editor 2 3 $newText $chat $replace
 if(![NativeQQ]::posted.Equals($newText)){throw 'Draft was appended instead of replaced'}
 Submit-QQDraft 'window' $editor 2 3 $chat $newText $true
}
[NativeQQ]::posted='untouched'
$script:header='elsewhere'
Assert-Stopped {Write-QQDraft $editor 2 3 'new' $chat $true} '*Chat or draft changed*'
$script:header=$chat
if([NativeQQ]::posted -cne 'untouched' -or $script:textPastes -ne 2 -or $script:clicked -ne 2){throw 'Wrong replacement target'}
[NativeQQ]::posted=''
$editor.Current.ClassName='ProseMirror is-empty'
if(Test-QQReplacement $editor 'send'){throw 'Unnecessary selection for an empty editor'}
'PASS: text and multiline replace an existing draft once, changed chat prevents paste'

& {
 function Node($class,$name,$id){
   $n=[pscustomobject]@{Cached=@{ClassName=$class;Name=$name;ControlType=[Windows.Automation.ControlType]::Text};Number=$id}
   $n | Add-Member ScriptMethod GetRuntimeId {return @(42,$this.Number)}
   return $n
 }
 $wrapper=Node 'editor-el__reply-wrapper' '' 1
 $at=Node 'editor-el__at' '@Alice' 2
 $quoteNodes=@($wrapper,$at,(Node 'editor-el__reply--name' 'Alice:' 3),(Node 'mixed-container' 'original' 4))
 function Get-Nodes($window){
   if($window -eq $editor){return ,$quoteNodes}
   return ,@($window)
 }
 function One($tree,$cls){
   if($cls -eq 'send-msg'){return $script:button}
   $found=@($tree | Where-Object {$_.Cached.ClassName -eq $cls})
   if($found.Count -ne 1){throw 'Reply mismatch'}
   return $found[0]
 }
 $menuItem=Node 'q-context-menu-item q-context-menu-item--normal' ([string][char]0x5f15+[char]0x7528) 5
 $menuItem.Cached.ControlType=[Windows.Automation.ControlType]::MenuItem
 $menuItem | Add-Member NoteProperty Current @{IsEnabled=$true}
 $menuItem | Add-Member ScriptMethod GetCurrentPattern {return 'invoke'}
 if((Get-ReplyAction $menuItem) -ne 'invoke'){throw 'Missing quote action'}
 $menuItem.Cached.Name='Delete'
 Assert-Stopped {Get-ReplyAction $menuItem} 'Reply unavailable'
 $target=@{author='Alice';sender='Alias';body='original'}
 $prefix="Alice:`noriginal`n@Alice "
 $script:clicked=0
 foreach($body in @('test',"first`nsecond")){
   [NativeQQ]::posted=$prefix
   $reply=Get-ReplyDraft $editor $target
   Assert-Stopped {Write-QQDraft $editor 2 3 $body $chat $true $reply} 'Reply mismatch'
   Write-QQDraft $editor 2 3 $body $chat $false $reply
   if(![NativeQQ]::posted.Equals($prefix+$body)){throw 'Quote overwritten'}
   $submitReply={Submit-QQDraft 'window' $editor 2 3 $chat $body $false $reply}
   foreach($control in @($wrapper,$at)){
     $control.Number++
     Assert-Stopped $submitReply 'Reply mismatch'
     $control.Number--
   }
   & $submitReply
 }
 if($script:clicked -ne 2 -or [NativeQQ]::posted){throw 'Wrong reply submission count'}
 [NativeQQ]::posted=$prefix
 $target.body='different'
 Assert-Stopped {Get-ReplyDraft $editor $target} 'Reply mismatch'
 # A group card can include a class prefix that QQ omits from both the
 # native quote and the mention. Only the complete final component is valid.
 $target=@{author='Class-02-Alice';sender='Class-02-Alice';body='original'}
 $reply=Get-ReplyDraft $editor $target
 Write-QQDraft $editor 2 3 'response' $chat $false $reply
 if(![NativeQQ]::posted.Equals($prefix+'response')){throw 'Short name quote overwritten'}
 Submit-QQDraft 'window' $editor 2 3 $chat 'response' $false $reply
 if($script:clicked -ne 3 -or [NativeQQ]::posted){throw 'Short name reply not submitted once'}
 [NativeQQ]::posted=$prefix
 foreach($invalid in @('Class-02-Other','Class-02-NotAlice','Class-02-alice')){
   $other=@{author=$invalid;sender=$invalid;body='original'}
   Assert-Stopped {Get-ReplyDraft $editor $other} 'Reply *mismatch'
 }
 $differentCard=@{author='Class-01-Alice';sender='Class-02-Alice';body='original'}
 Assert-Stopped {Get-ReplyDraft $editor $differentCard} 'Reply author mismatch'
 $at.Cached.Name='@Other'
 [NativeQQ]::posted="Alice:`noriginal`n@Other "
 Assert-Stopped {Get-ReplyDraft $editor $target} 'Reply author mismatch'
 $at.Cached.Name='@Alice'
 $quoteNodes=@($quoteNodes[0],$quoteNodes[2],$quoteNodes[3])
 [NativeQQ]::posted="Alice:`noriginal`n"
 Assert-Stopped {Get-ReplyDraft $editor $target} 'Reply author mismatch'
 $plain=Get-ReplyDraft $editor @{author='Alice';sender='Alice';body='original'}
 if($plain.mention -or !$plain.prefix.Equals([NativeQQ]::posted)){throw 'Exact reply without mention changed'}
 if($script:clicked -ne 3){throw 'Unverified short name submitted'}
 [NativeQQ]::posted=''
}
'PASS: native reply menu, author, quoted text, mention, append only, one submission'

$env:QQ_WEB_CAPTION='mock'
$script:header='current'
$script:rowName='target'
$script:opens=0
$script:timeout=$false
$script:row=[pscustomobject]@{Cached=@{ClassName='recent-contact-item'};Current=@{IsEnabled=$true}}
$row | Add-Member ScriptMethod GetCurrentPattern {param($pattern) return $this}
$row | Add-Member ScriptMethod Invoke {$script:opens++}
$openReq=@{session='2';previous='current';title='target'}
function Get-Nodes($window){return $script:row}
function One($tree,$cls){return @{Current=@{ClassName='is-empty'}}}
function Assert-Origin($origin,$ownerId){if([NativeQQ]::active -ne $origin){throw 'Foreground changed'}}
function Get-RecentName($element){return $script:rowName}
function Wait-ChatTitle($expected){if($script:timeout){throw 'Open timeout'};$script:header=$expected}
[NativeQQ]::active=1
$open={Open-RecentChat $openReq @{Current=@{ProcessId=9}} 2 'current' @($row) 1 9}
[NativeQQ]::minimizedChecks=3
Wait-QQWindow 2
if([NativeQQ]::minimizedChecks -or $script:opens){throw 'Unexpected action during restore'}
[NativeQQ]::minimizedChecks=1
Assert-Stopped $open '*still minimized*'
[NativeQQ]::posted='draft'
Assert-Stopped $open '*draft*'
[NativeQQ]::posted=''
$script:rowName='renamed'
Assert-Stopped $open '*target unavailable*'
$script:rowName='target'
[NativeQQ]::outside=$true
Assert-Stopped $open '*restore QQ*'
[NativeQQ]::outside=$false
if($script:opens){throw 'Unexpected preflight click'}
$result=& $open
if(!$result.opened -or $script:opens -ne 1){throw 'Open failed'}
$script:header='current'
$script:timeout=$true
Assert-Stopped $open '*timeout*'
if($script:opens -ne 2){throw 'Repeated timed-out click'}
$script:timeout=$false
$script:header='target'
Assert-Stopped $open '*title changed*'
$row.Cached.ClassName='recent-contact-item recent-contact-item--selected'
$result=& $open
if(!$result.opened -or $script:opens -ne 2){throw 'Repeated delayed click'}
$script:header='unrelated'
Assert-Stopped $open '*title changed*'
if($script:opens -ne 2){throw 'Overrode user switch'}
'PASS: direct switching, timeout, delayed selection and draft guard'

& {
 # Exercise the real dispatcher with only a recent list, no editor or header.
 $start=$source.IndexOf('function ProcessRequest')
 Invoke-Expression $source.Substring($start,$source.IndexOf('while($null -ne ($line=')-$start)
 $start=$source.IndexOf('function One(')
 Invoke-Expression $source.Substring($start,$source.IndexOf('function Title(')-$start)
 function Get-QQWindow {return @{Current=@{NativeWindowHandle=2}}}
 function Get-MessageRows {}
 function Get-ListScroll {return @{Current=@{VerticalScrollPercent=25;VerticallyScrollable=$false}}}
 function Get-RecentName($element,$unread){
   if($null -ne $unread){$unread.Add(4)}
   return 'target'
 }
 $list=@{Cached=@{ClassName='recent-contact-list'}}
 $row.Cached.ClassName='recent-contact-item'
 $tree=@($list,$row)
 function Get-View {return ,$tree}
 $script:header=$null
 $initial=$script:opens
 $snapshot=ProcessRequest @{op='read'}
 if(!$snapshot.contactsOnly -or $null -ne $snapshot.title -or $snapshot.messages.Count -or
    $snapshot.rows[0] -cne 'target' -or $snapshot.unread[0] -ne 4 -or $snapshot.position -ne 25){
   throw 'Incomplete initial list'
 }
 $null=ProcessRequest @{op='page';direction='contacts';session='2';title=$null}
 foreach($op in 'send','reply','attachment','picture','thumbnail','page'){
   Assert-Stopped {ProcessRequest @{op=$op;session='2';direction='older'}} '*ambiguous*'
 }
 $first=@{op='open';previous=$null;session='2';title='target'}
 foreach($cls in 'ExEditor-qq-msg-editor','recent-contact-item--selected','message','recent-contact-list'){
   $tree=@($list,$row,@{Cached=@{ClassName=$cls}})
   Assert-Stopped {ProcessRequest $first} '*ambiguous*'
 }
 $tree=@($list,$row,$row)
 Assert-Stopped {ProcessRequest $first} 'QQ chat name is ambiguous'
 $tree=@($list,$row)
 $env:QQ_WEB_CAPTION=''
 Assert-Stopped {ProcessRequest @{op='read'}} '*ambiguous*'
 $env:QQ_WEB_CAPTION='mock'
 if($script:opens -ne $initial){throw 'Clicked before choosing a chat'}
 $result=ProcessRequest ($first + @{position=50})
 if(!$result.opened -or $script:header -cne 'target' -or $script:opens -ne ($initial+1)){
   throw 'First selection must invoke exactly once'
 }
}
'PASS: list-only startup, unread count, first selection and fail-closed guards'

$pattern=@{Current=@{VerticalViewSize=20.0}}
if((Get-PageOffset $pattern 100 -1) -ne 83.75){throw 'Wrong previous page offset'}
if((Get-PageOffset $pattern 10 1) -ne 26.25){throw 'Wrong next page offset'}
$pattern.Current.VerticalViewSize=100
if((Get-PageOffset $pattern 0 1) -ne 0){throw 'Non-scrollable viewport'}
'PASS: scroll percentages in both directions'

$script:header='current'
$script:img=@{Current=@{BoundingRectangle=@{Left=2400;Top=1200;Width=200;Height=100}}}
$script:area=@{Current=@{BoundingRectangle=@{Left=2300;Top=1100;Right=3000;Bottom=4000}}}
function Read-Contacts {return 'current'}
function Get-View {
 if($script:shiftPreview){$script:img.Current.BoundingRectangle=[Windows.Rect]::new(2402,1200,200,100)}
 return 'fresh'
}
function Find-Media {return $script:img}
function Get-MediaViewport {return $script:area}
function Get-ListScroll {return $script:mockList}
$thumbReq=@{session='2';title='current';op='thumbnail';kind='picture'}
$readThumb={Read-Thumbnail $thumbReq @{} 2 @()}
$originalImage=$script:img
$originalArea=$script:area
$script:area=@{Current=@{BoundingRectangle=[Windows.Rect]::new(2300,1100,500,400)}}
$script:img=@{Current=@{BoundingRectangle=[Windows.Rect]::new(2299,1200,200,100)}}
Assert-Stopped $readThumb '*outside message list*'
if([PictureThumbnail]::captures){throw 'Captured partially clipped image'}
$script:img.Current.BoundingRectangle=[Windows.Rect]::new(2400.25,1200,200,100)
if((& $readThumb).jpeg -ne 'jpeg'){throw 'Missing thumbnail'}
$script:shiftPreview=$true
Assert-Stopped $readThumb '*Media moved*'
$script:shiftPreview=$false
if([NativeQQ]::gestures -or [PictureThumbnail]::captures -ne 2){throw 'Unexpected thumbnail action'}
$script:mockList=[pscustomobject]@{Current=@{VerticallyScrollable=$true;VerticalScrollPercent=98.5}}
$script:mockList | Add-Member ScriptMethod SetScrollPercent {
 param($x,$y)
 $this.Current.VerticalScrollPercent=$y
 $script:seeks+=$y
}
$script:scrollCount=0
$mockScroll=New-Object PSObject
$mockScroll | Add-Member ScriptMethod ScrollIntoView {
 $script:scrollCount++
 $script:mockList.Current.VerticalScrollPercent=42
 $script:img.Current.BoundingRectangle=[Windows.Rect]::new(2400.25,1200,200,100)
 if($script:failScroll){throw 'mock scroll interrupted'}
}
$script:img=[pscustomobject]@{Current=@{BoundingRectangle=[Windows.Rect]::new(2400.25,-1000,200,100)}}
$script:img | Add-Member ScriptMethod GetCurrentPattern {return $script:mockScroll}
Assert-Stopped $readThumb '*outside message list*'
if($script:scrollCount){throw 'Moved visible QQ'}
[NativeQQ]::parked=$true
$script:seeks=@()
if((& $readThumb).jpeg -ne 'jpeg' -or $script:scrollCount -ne 1 -or ($script:seeks -join ',') -ne '98.5'){
 throw 'Old thumbnail or restoration failed'
}
$script:img.Current.BoundingRectangle=[Windows.Rect]::new(2400.25,-1000,200,100)
$script:failScroll=$true
Assert-Stopped $readThumb '*mock scroll interrupted*'
if($script:mockList.Current.VerticalScrollPercent -ne 98.5){throw 'Scroll failed without restoration'}
$script:failScroll=$false
function Find-Media {
 if($script:mockList.Current.VerticalScrollPercent -eq 30){return $script:img}
}
$thumbReq.position=30
$thumbReq.kind='video'
$script:seeks=@()
if((& $readThumb).jpeg -ne 'jpeg' -or ($script:seeks -join ',') -ne '30,98.5' -or [NativeQQ]::gestures){
 throw 'Unloaded thumbnail page lookup or restoration failed'
}
$thumbReq.position=25
Assert-Stopped $readThumb '*Media expired*'
if($script:mockList.Current.VerticalScrollPercent -ne 98.5){throw 'Unloaded page left behind'}
function Find-Media {return $script:img}
[NativeQQ]::parked=$false
'PASS: parked picture and video thumbnails, page seek, restoration after success and failure'
$script:img=$originalImage
$script:area=$originalArea
'PASS: thumbnail bounds, clipped and moving images, no clicks'
function Get-ViewerWindows {
 if($script:moving){$script:img.Current.BoundingRectangle.Left+=10}
 if([NativeQQ]::gestures){return 5}
}
$pictureReq=@{session='2';title='current';op='picture';mediaId='image-a'}
$picture={Open-Media $pictureReq @{Current=@{ProcessId=8}} 2 'current' @() 1 9}
$script:moving=$true
Assert-Stopped $picture '*Media moved*'
if([NativeQQ]::gestures){throw 'Clicked a moving target'}
$script:moving=$false
$script:img.Current.BoundingRectangle.Left=2400
$result=& $picture
if(!$result.opened -or [NativeQQ]::gestures -ne 1 -or [NativeQQ]::placements -ne 2){throw 'Viewer handling'}
if([NativeQQ]::isVideo){throw 'Wrong media gesture'}
'PASS: stable image gesture and viewer-only placement'

# A confirmed viewer closing before its resize check is still a successful open.
[NativeQQ]::gestures=0
[NativeQQ]::placements=0
[NativeQQ]::closeEarly=$true
$result=& $picture
if(!$result.opened -or [NativeQQ]::gestures -ne 1 -or [NativeQQ]::placements -ne 1){throw 'Early close'}
$script:lastMedia.age=@{ElapsedMilliseconds=300}
$script:delays=@()
function Start-Sleep($Milliseconds){$script:delays+=$Milliseconds}
Wait-RepeatMedia @{session='2';op='picture';mediaId='image-b'}
Wait-RepeatMedia @{session='3';op='picture';mediaId='image-a'}
Wait-RepeatMedia $pictureReq
$script:lastMedia.age.ElapsedMilliseconds=2500
Wait-RepeatMedia $pictureReq
if(($script:delays -join ',') -ne '1400' -or [NativeQQ]::gestures -ne 1){throw 'Repeat interval'}
'PASS: quick close, same-picture delay only, no automatic second gesture'
[NativeQQ]::gestures=0
[NativeQQ]::placements=0
[NativeQQ]::closeEarly=$false
$videoReq=@{session='2';title='current';op='video';mediaId='video-a'}
$result=Open-Media $videoReq @{Current=@{ProcessId=8}} 2 'current' @() 1 9
if(!$result.opened -or [NativeQQ]::gestures -ne 1 -or ![NativeQQ]::isVideo){throw 'Wrong video gesture'}
'PASS: simulated video click once and viewer recognition'

# Simulated attachment submission. All UIA / native calls are stubbed.
$env:QQ_WEB_CAPTION='test'
$script:clicked=0
$script:picks=0
$script:header='current'
$script:editor=[pscustomobject]@{Current=@{HasKeyboardFocus=$true;ClassName='is-empty'}}
$script:part=[pscustomobject]@{Cached=@{ControlType=[Windows.Automation.ControlType]::Image;Name='';ClassName='image'}}
$script:part | Add-Member ScriptMethod GetRuntimeId {return @(1,4)}
$script:accept=[pscustomobject]@{Current=@{IsEnabled=$true}}
$script:accept | Add-Member ScriptMethod GetCurrentPattern {return $this}
$script:accept | Add-Member ScriptMethod Invoke {
 $script:clicked++
 $script:editor.Current.ClassName='is-empty'
}
function Select-QQAttachment {
 $script:picks++
 if(!$script:immediate){$script:editor.Current.ClassName='draft'}
 if($script:lost){[NativeQQ]::active=4}
}
function Get-AttachmentTail {if($script:immediate -and $script:picks){return $script:part}}
function Read-MessageRow {return @{mine=$true;text=(('['+[string][char]0x6587+[char]0x4ef6+'] ')+[IO.Path]::GetFileName($script:sample))}}
function Get-Nodes {return $script:part}
function One {return $script:accept}
function Title {return $script:header}
function Draft {return $script:extra}
$script:sample=(Resolve-Path (Join-Path $base 'test_focus.ps1')).Path
$attachment=@{session='2';title='current';op='attachment';path=$script:sample;kind='image';source='picker'}
$submitAttachment={Send-QQAttachment 'window' $attachment 2 3 $script:editor}
[NativeQQ]::active=2
$result=& $submitAttachment
if(!$result.submitted -or $script:clicked -ne 1 -or $script:picks -ne 1){throw 'Image not submitted once'}
$script:extra='unexpected text'
Assert-Stopped $submitAttachment '*draft*'
$script:extra=''
$script:lost=$true
Assert-Stopped $submitAttachment '*Check QQ*'
$script:lost=$false
[NativeQQ]::active=2
$attachment.kind='file'
Assert-Stopped $submitAttachment '*draft*'
$script:immediate=$true
$script:editor.Current.ClassName='is-empty'
$script:picks=0
$result=& $submitAttachment
if(!$result.submitted -or $script:clicked -ne 1 -or $script:picks -ne 1){throw 'Duplicate file submit'}
'PASS: attachment draft, conflicting text, focus, wrong type and immediate file submission'

# A pasted draft must never fall back to the file dialog.
$script:immediate=$false
$script:clicked=$script:picks=$script:pasteCalls=$script:restores=0
function Confirm-AttachmentTarget {}
function New-AttachmentPaste($req){
 if($script:busyClipboard){throw 'Clipboard unavailable'}
 $stub=[pscustomobject]@{Unchanged=(!$script:changed)}
 $stub | Add-Member ScriptMethod Paste {
   param($handle,$replace)
   if($handle -ne 2){throw 'Wrong paste target'}
   $script:pasteCalls++
   if($replace){$script:replacements++}
   if($script:interrupted){return $script:interrupted}
   $script:editor.Current.ClassName='draft'
   return 'sent'
 }
 $stub | Add-Member ScriptMethod Dispose {$script:restores++}
 return $stub
}
$attachment.source='paste'
$attachment.kind='image'
$result=& $submitAttachment
if(!$result.submitted -or $script:clicked -ne 1 -or $script:restores -ne 1){throw 'Image paste'}
$attachment.kind='file'
$script:part.Cached.ClassName='file-element'
$script:part.Cached.Name=[IO.Path]::GetFileName($script:sample)
$result=& $submitAttachment
if(!$result.submitted -or $script:clicked -ne 2 -or $script:restores -ne 2){throw 'File paste'}
$script:changed=$true
Assert-Stopped $submitAttachment '*clipboard*'
$script:changed=$false
foreach($script:interrupted in @('keys','clipboard','foreground','blocked')){
 Assert-Stopped $submitAttachment "Paste stopped: $script:interrupted"
}
$script:busyClipboard=$true
Assert-Stopped $submitAttachment '*Clipboard unavailable*'
if($script:picks -or $script:clicked -ne 2 -or $script:pasteCalls -ne 7 -or $script:restores -ne 7){
 throw 'Paste retried, fell back to picker, or missed cleanup'
}
'PASS: direct paste, single submission, clipboard interruption and cleanup without picker'

$script:busyClipboard=$false
$script:interrupted=$null
$script:replacements=0
$attachment.source='picker'
$script:editor.Current.ClassName='draft'
$replaceAttachment={Send-QQAttachment 'window' $attachment 2 3 $script:editor @{} $true}
# QQ still exposes the old file after a paste: never submit it.
Assert-Stopped $replaceAttachment '*Attachment draft changed*'
if($script:clicked -ne 2 -or $script:picks -or $script:replacements -ne 1){throw 'Stale file submitted or picker opened'}
function Get-Nodes($parent){
 if($parent -eq 'window'){return 'snapshot'}
 if($script:replacements -eq 1){return @()}
 return $script:part
}
$result=& $replaceAttachment
if(!$result.submitted -or $script:clicked -ne 3 -or $script:picks -or $script:replacements -ne 2){throw 'File did not replace draft'}
$attachment.source='paste'
'PASS: picked file replaces an existing draft by paste, stale file rejected'

# Real QQNT paste shape: one inline group, a zero-width caret and a trailing break.
function New-DraftNode($number,$parent,$type,$cls,$name){
 $node=[pscustomobject]@{Number=$number;Parent=$parent;Cached=@{ClassName=$cls;ControlType=$type;Name=$name}}
 $node | Add-Member ScriptMethod GetRuntimeId {return @(42,$this.Number)}
 return $node
}
function Get-DraftParentId($node){return "42,$($node.Parent)"}
$group=[Windows.Automation.ControlType]::Group
$label=[Windows.Automation.ControlType]::Text
$script:editor | Add-Member ScriptMethod GetRuntimeId {return @(42,0)}
$script:shape=[Collections.ObjectModel.Collection[object]]::new()
$script:shape.Add((New-DraftNode 1 0 $group '' ''))
$script:shape.Add((New-DraftNode 2 1 $group 'editor-el--inline-block' ''))
$script:shape.Add((New-DraftNode 3 1 $label '' ([string][char]0x200b)))
$script:shape.Add((New-DraftNode 4 1 $label 'ProseMirror-trailingBreak' "`n"))
$script:marker=([string][char]0xfffc)+"`n"+[char]0x200b
function Draft($e){if($e.Current.ClassName -eq 'is-empty'){return ''};return $script:marker}
function Get-Nodes($parent){
 if($parent -eq 'window'){
   if($script:replaceBlock){$script:shape[1].Number++}
   return 'snapshot'
 }
 return ,$script:shape
}
$script:busyClipboard=$false
$script:interrupted=$null
$script:clicked=$script:picks=$script:pasteCalls=$script:restores=0
$attachment.kind='image'
$result=& $submitAttachment
if(!$result.submitted -or $script:clicked -ne 1 -or $script:pasteCalls -ne 1 -or
   $script:picks -or $script:restores -ne 1){throw 'Inline image did not submit exactly once'}
$script:replaceBlock=$true
Assert-Stopped $submitAttachment '*Attachment draft changed*'
$script:replaceBlock=$false
$attachment.kind='file'
Assert-Stopped $submitAttachment '*draft*'
$attachment.kind='image'
$script:shape[2].Parent=0
Assert-Stopped $submitAttachment '*draft*'
$script:shape[2].Parent=1
$script:shape[2].Cached.Name='text'
Assert-Stopped $submitAttachment '*draft*'
$script:shape[2].Cached.Name=[string][char]0x200b
$script:marker+='extra'
Assert-Stopped $submitAttachment '*draft*'
$script:marker=([string][char]0xfffc)+"`n"+[char]0x200b
$script:shape.Add((New-DraftNode 5 1 $group 'editor-el--inline-block' ''))
Assert-Stopped $submitAttachment '*draft*'
if($script:clicked -ne 1 -or $script:picks){throw 'Unexpected inline submission'}
'PASS: inline image and guards for changed ID, wrong kind, nesting, extra text or multiple objects'

# Add text after an inline image. The single Send must follow both writes.
$script:shape.RemoveAt(4)
$script:clicked=$script:picks=$script:pasteCalls=$script:restores=0
$attachment.text=' '+[char]0x56fe+[char]0x6587+[char]::ConvertFromUtf32(0x1F642)+' 100% '
$script:accept | Add-Member -Force ScriptMethod Invoke {
 if(![string]::Equals([NativeQQ]::posted,$script:attachment.text,[StringComparison]::Ordinal)){throw 'Premature submit'}
 $script:clicked++
 $script:editor.Current.ClassName='is-empty'
}
function Draft($e){
 if($e.Current.ClassName -eq 'is-empty'){return ''}
 return $script:marker+[NativeQQ]::posted
}
function Get-Nodes($parent){
 if($parent -eq 'window'){
   if($script:swapAfterWrite){$script:shape[1].Number++}
   if($script:extraAfterWrite){[NativeQQ]::posted+='X'}
   return 'snapshot'
 }
 $script:shape[2].Cached.Name=([string][char]0x200b)+[NativeQQ]::posted
 return ,$script:shape
}
[NativeQQ]::posted=''
[NativeQQ]::loseAfter=-1
$result=& $submitAttachment
if(!$result.submitted -or $script:clicked -ne 1 -or $script:pasteCalls -ne 1 -or
   $script:picks -or $script:restores -ne 1){throw 'Expected a single mixed submission'}
$attachment.source='picker'
[NativeQQ]::posted=''
$result=& $submitAttachment
if(!$result.submitted -or $script:clicked -ne 2 -or $script:picks -ne 1){throw 'Picker mixed submission'}
[NativeQQ]::posted=''
$script:swapAfterWrite=$true
Assert-Stopped $submitAttachment '*Attachment draft changed*'
$script:swapAfterWrite=$false
[NativeQQ]::posted=''
$script:extraAfterWrite=$true
Assert-Stopped $submitAttachment '*Mixed draft mismatch*'
$script:extraAfterWrite=$false
[NativeQQ]::posted=''
[NativeQQ]::loseAfter=2
Assert-Stopped $submitAttachment '*Lost focus*'
[NativeQQ]::active=2
[NativeQQ]::loseAfter=-1
[NativeQQ]::posted=''
$script:immediate=$true
$script:picks=0
$script:editor.Current.ClassName='is-empty'
$attachment.kind='file'
Assert-Stopped $submitAttachment '*Attachment submitted separately*'
if($script:clicked -ne 2 -or [NativeQQ]::posted){throw 'Mixed message sent partially or retried'}
'PASS: image with caption, one invocation, changed media or text, lost focus and no split retry'

# Each successful paste appends one more block to the same group. The last
# two children remain the zero-width caret and the editor's trailing break.
$script:immediate=$false
$script:part2=(Resolve-Path (Join-Path $base 'test_chat.py')).Path
$script:part3=(Resolve-Path (Join-Path $base 'test_bridge.py')).Path
$attachment.kind='image'
$attachment.source='paste'
$attachment.additional=@($script:part2,$script:part3)
$script:note=$attachment.text
function Reset-ImageBatch {
 $script:clicked=$script:pasteCalls=$script:restores=0
 $script:textPastes=0
 $script:swapOrder=$script:interrupted=$false
 $script:loaded=@()
 [NativeQQ]::posted=''
 $script:editor.Current.ClassName='is-empty'
 while($script:shape.Count -gt 4){$script:shape.RemoveAt(2)}
 $script:shape[1].Number=2
}
function New-AttachmentPaste($req){
 $stub=[pscustomobject]@{Unchanged=$true;Text=''}
 $stub | Add-Member ScriptMethod SetText {param($value) $this.Text=$value}
 $stub | Add-Member ScriptMethod NextImage {
   param($path)
   $script:loaded+=$path
   if($script:interrupted){$this.Unchanged=$false}
 }
 $stub | Add-Member ScriptMethod Paste {
   param($target,$replace)
   if(!$this.Unchanged){return 'clipboard'}
   if($replace){
     $script:replacements++
     $script:shape[1].Number=77
   }
   if($this.Text){
     $script:textPastes++
     [NativeQQ]::posted=$this.Text
     return 'sent'
   }
   $script:pasteCalls++
   $script:editor.Current.ClassName='draft'
   if($script:pasteCalls -gt 1){
     $script:shape.Insert($script:pasteCalls,(New-DraftNode (10+$script:pasteCalls) 1 $group 'editor-el--inline-block' ''))
     if($script:swapOrder){$script:shape[1].Number=70}
   }
   return 'sent'
 }
 $stub | Add-Member ScriptMethod Dispose {$script:restores++}
 return $stub
}
function Draft($e){
 if($e.Current.ClassName -eq 'is-empty'){return ''}
 $count=$script:shape.Count-3
 return ((([string][char]0xfffc)+"`n")*$count)+[char]0x200b+[NativeQQ]::posted
}
function Get-Nodes($parent){
 if($parent -eq 'window'){return 'snapshot'}
 $script:shape[$script:shape.Count-2].Cached.Name=([string][char]0x200b)+[NativeQQ]::posted
 return ,$script:shape
}
foreach($caption in @('',$script:note)){
 Reset-ImageBatch
 $attachment.text=$caption
 $result=& $submitAttachment
 if(!$result.submitted -or $script:clicked -ne 1 -or $script:pasteCalls -ne 3 -or
    $script:restores -ne 1 -or ($script:loaded -join '|') -cne ($attachment.additional -join '|')){
   throw 'Wrong image order, incomplete batch or multiple submissions'
 }
}
Reset-ImageBatch
$script:swapOrder=$true
Assert-Stopped $submitAttachment '*Attachment draft changed*'
if($script:clicked -or $script:pasteCalls -ne 2 -or $script:restores -ne 1){throw 'Replaced image accepted'}
Reset-ImageBatch
$script:interrupted=$true
Assert-Stopped $submitAttachment '*Next image unavailable*'
if($script:clicked -or $script:pasteCalls -ne 1 -or $script:restores -ne 1){throw 'Partial batch sent'}
'PASS: three ordered images with/without caption, single submit, replaced prefix and interrupted clipboard'

# Real two-image caption layout: typing removes both the caret and trailing
# break and replaces them with a text node. UIA can retire a node during this read.
$attachment.additional=@($script:part2)
$attachment.text=$script:note
function Draft($e){
 if($e.Current.ClassName -eq 'is-empty'){return ''}
 $count=$script:shape.Count-3
 $objects=(([string][char]0xfffc)+"`n")*$count
 if(![NativeQQ]::posted){return $objects+[char]0x200b}
 return $objects+[NativeQQ]::posted
}
function Get-Nodes($parent){
 if($parent -eq 'window'){return 'snapshot'}
 if(![NativeQQ]::posted){return ,$script:shape}
 if($script:staleReads -gt 0){
   $script:staleReads--
   throw [Windows.Automation.ElementNotAvailableException]::new()
 }
 $tree=[Collections.ObjectModel.Collection[object]]::new()
 foreach($node in $script:shape){
   if($node.Cached.ControlType -eq $group){$tree.Add($node)}
 }
 $tree.Add((New-DraftNode 42 1 $label '' ([NativeQQ]::posted)))
 return ,$tree
}
Reset-ImageBatch
$script:staleReads=1
$result=& $submitAttachment
if(!$result.submitted -or $script:clicked -ne 1 -or $script:pasteCalls -ne 2 -or
   $script:restores -ne 1 -or [NativeQQ]::posted -cne $attachment.text){throw 'Caption redraw failed'}
'PASS: two images and text after UIA replaces the caret, no second paste or submit'

Reset-ImageBatch
$attachment.text=$script:note+"`n`n  last"
$result=& $submitAttachment
if(!$result.submitted -or $script:clicked -ne 1 -or $script:pasteCalls -ne 2 -or
   $script:textPastes -ne 1 -or $script:restores -ne 1){throw 'Multiline mixed submission'}
$paragraphs=@((New-DraftNode 10 1 $label '' 'first'),(New-DraftNode 11 0 $group '' ''),
 (New-DraftNode 12 11 $label 'ProseMirror-trailingBreak' "`n"),(New-DraftNode 13 0 $group '' ''),
 (New-DraftNode 14 13 $label '' '  last'))
$expected="first`n`n  last"
Confirm-AttachmentText $paragraphs 0 '42,1' $expected $expected '42,0'
$paragraphs[4].Cached.Name='last'
Assert-Stopped {Confirm-AttachmentText $paragraphs 0 '42,1' $expected $expected '42,0'} '*mismatch*'
'PASS: multiline caption, one paste after two images, paragraph boundaries and indentation'

Reset-ImageBatch
$script:editor.Current.ClassName='draft'
$script:replacements=0
$result=& $replaceAttachment
if(!$result.submitted -or $script:clicked -ne 1 -or $script:replacements -ne 1 -or
   $script:pasteCalls -ne 2 -or $script:textPastes -ne 1 -or $script:restores -ne 1){
 throw 'Expected first image to replace, next image and caption to append'
}
'PASS: replace once for two images and a multiline caption, then submit once'


