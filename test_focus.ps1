$ErrorActionPreference='Stop'
$source=Get-Content ".\worker.ps1" -Raw
Invoke-Expression $source.Substring($source.IndexOf('function Restore-Editor'),$source.IndexOf('function ProcessRequest')-$source.IndexOf('function Restore-Editor'))
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
Add-Type @"
public class NativeQQ{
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
 public static bool allow=false,interrupt=false;
 public static int Front(){return active;}
 public static int Owner(int x){return 9;}
 public static bool IsIconic(int x){return false;}
 public static bool IsWindowVisible(int x){return true;}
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
 [NativeQQ]::posted=''
}
function Get-Nodes($window){return 'snapshot'}
function One($tree,$cls){return $script:button}
function Title($tree){return $script:header}
function Draft($e){
 if($script:pendingRead){$script:pendingRead=$false;return ''}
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


