# Offline test. No window lookup, focus changes or input.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
# ScriptBlock.Create has no PSScriptRoot when run from the console.
$base=if($PSScriptRoot){$PSScriptRoot}elseif(Test-Path .\tests\test_names.ps1){'.\tests'}else{'.'}
$source=Get-Content -LiteralPath (Join-Path $base '..\worker.ps1') -Raw -Encoding UTF8
$start=$source.IndexOf('function Join-RecentName')
Invoke-Expression $source.Substring($start,$source.IndexOf('function Draft')-$start)
$walker=New-Object PSObject
$walker | Add-Member ScriptMethod GetNextSibling {param($node) $node.Next}
function Test-Name($pieces,$expected){
 $first=@{Current=@{Name='summary';ControlType=[Windows.Automation.ControlType]::Group}}
 for($i=$pieces.Count-1;$i -ge 0;$i--){
   $first=@{Current=@{Name=$pieces[$i];ControlType=[Windows.Automation.ControlType]::Text};Next=$first}
 }
 $name=Join-RecentName $first $walker
 if(!$expected.Equals($name,[StringComparison]::Ordinal)){throw 'Name changed'}
}
$heart=[string][char]0x2764
$vs=[string][char]0xfe0f
$a=[char]::ConvertFromUtf32(0x1f4a9)
$b=[char]::ConvertFromUtf32(0x1f4b5)
$expected=$heart+$vs+$a+$heart+$vs+$b+$heart+$vs
Test-Name @($heart,$vs,$a,$heart,$vs,$b,$heart,$vs) $expected
Test-Name @($heart,$vs,'team') ($heart+$vs+'team')
Test-Name @('plain') 'plain'
$script:count=0
function Title {
 $script:count++
 if($script:count -eq 1){throw 'header rebuilding'}
 if($script:count -eq 2){return $heart}
 return $expected
}
Wait-ChatTitle $expected
if($script:count -ne 3){throw 'Accepted a partial title'}
'PASS: segmented names, metadata boundary, exact title after reload'

function New-TestNode($type,$name,$class){
 return @{Cached=@{ControlType=$type;Name=$name;ClassName=$class}}
}
$group=[Windows.Automation.ControlType]::Group
$text=[Windows.Automation.ControlType]::Text
$nodes=@(
 New-TestNode $group 'ignore' 'message-container message-container--self'
 New-TestNode $text 'hello' ''
 New-TestNode $group '' 'msg-content-container container--others'
 New-TestNode $text '' ''
 New-TestNode $text 'world' ''
)
$walker | Add-Member ScriptMethod GetParent {param($node) @{Current=@{ClassName=$node.ParentClass}}}
if((Get-MessageRow $nodes $walker).text -cne 'hello world'){throw 'Text filtering'}
if((Get-MessageSide $nodes) -ne 'self'){throw 'Outer message direction'}
if((Get-MessageSide $nodes[1..4]) -ne 'other'){throw 'Other direction'}
if((Get-MessageSide $nodes[3..4]) -ne 'unknown'){throw 'Unknown direction'}
'PASS: cached text and message direction'

$groupRow=@(
 New-TestNode $group '' 'message__timestamp no-copy'
 New-TestNode $text '12:35' ''
 New-TestNode $group '' 'message-container message-container--self'
 New-TestNode $text 'LV.12' ''
 New-TestNode $text 'Admin' ''
 New-TestNode $text 'A B' ''
 New-TestNode $text $heart ''
 New-TestNode $group '' 'msg-content-container container--self'
 New-TestNode $text '12:45 LV.7 hello' ''
)
$groupRow[3].ParentClass='group-member-label q-tag'
$groupRow[4].ParentClass='q-tag'
$groupRow[5].ParentClass=$groupRow[6].ParentClass='user-name no-copy'
$row=Get-MessageRow $groupRow $walker
if(!$row.mine -or $row.stamp -cne '12:35' -or $row.badge -cne 'LV.12 Admin' -or
   $row.sender -cne ('A B'+$heart) -or $row.text -cne '12:45 LV.7 hello'){throw 'Group fields'}
$row=Get-MessageRow $groupRow[7..8] $walker
if($row.sender -or $row.badge -or $row.stamp -or !$row.text){throw 'Private fields'}
'PASS: group and private message fields'
