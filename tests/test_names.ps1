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

$walker | Add-Member ScriptMethod GetLastChild {param($node) $node.Last}
$walker | Add-Member ScriptMethod GetFirstChild {param($node) $node.Child}
$number=@{Current=@{Name='8'}}
$pill=@{Current=@{ClassName='q-badge-sub q-badge-num q-badge__grey'};Child=@{Child=$number;Current=@{Name=''}}}
$wrap=@{Current=@{Name='6条未读'};Child=$pill}
$info=@{Last=$wrap}
if((Get-RecentUnread $info $walker) -ne 8){throw 'Stale accessible count replaced the displayed number'}
$number.Current.Name='99+'
if((Get-RecentUnread $info $walker) -ne 100){throw 'Lost capped badge'}
$number.Current.Name=''
if((Get-RecentUnread $info $walker) -ne 6){throw 'Accessible count fallback missing'}
$wrap.Current.Name=''
if((Get-RecentUnread $info $walker) -ne -1){throw 'Unknown count cleared the badge'}
$pill.Current.ClassName='summary-main text-ellipsis'
$pill.Current.Name='123'
if((Get-RecentUnread $info $walker) -ne 0){throw 'Numeric summary mistaken for unread count'}
'PASS: recent unread number, 99+, fallback and numeric summary'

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
$walker | Add-Member ScriptMethod GetParent {
 param($node)
 if($node.Parent){return $node.Parent}
 @{Current=@{ClassName=$node.ParentClass}}
}
$row=Get-MessageRow $nodes $walker
if($row.text -cne 'hello world' -or !$row.mine){throw 'Text or outer message direction'}
if((Get-MessageRow $nodes[1..4] $walker).mine){throw 'Other direction'}
if((Get-MessageRow $nodes[3..4] $walker).mine){throw 'Unknown direction'}
'PASS: cached text and message direction'

$lines=@(
 New-TestNode $text "first " ''
 New-TestNode $text "`r`n" ''
 New-TestNode $text "`n  second`rthird" ''
)
$multi=Get-MessageRow $lines $walker
if(!$multi.text.Equals("first `n`n  second`nthird") -or !$multi.raw.Equals($multi.text)){
 throw 'Newline, spacing or indentation changed'
}
'PASS: split and embedded line breaks, unchanged message spacing'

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
if(!$row.mine -or $row.sender -or $row.badge -or $row.stamp -or !$row.text){throw 'Private fields'}
'PASS: group and private message fields'

function New-TestPicture($number){
 $pic=[pscustomobject](New-TestNode ([Windows.Automation.ControlType]::Image) '' 'foo pic-element')
 $pic | Add-Member NoteProperty Number $number
 $pic | Add-Member ScriptMethod GetRuntimeId {return @(42,$this.Number)}
 return $pic
}
$first=New-TestPicture 1
$second=New-TestPicture 2
$message=[pscustomobject](New-TestNode $group '' 'message')
$message | Add-Member ScriptMethod GetRuntimeId {return @(42,3)}
$plain=Get-MessageRow $groupRow $walker $message
if($plain.rowId -ne '42,3' -or $plain.pictures){throw 'Missing text row identity'}
$single=Get-MessageRow @($first) $walker $message
if($single.raw -cne '[图片]' -or $single.text -or $single.parts.Count -ne 1 -or
   $single.parts[0] -ne 0 -or $single.rowId -ne '42,3'){throw 'Lost standalone picture'}
$children=@($groupRow[7],$first,$groupRow[8],$second)
$mixed=Get-MessageRow $children $walker $message
if(($mixed.parts -join '|') -cne '0|12:45 LV.7 hello|1' -or
   ($mixed.pictures -join '|') -cne '42,1|42,2'){throw 'Lost picture order'}
$start=$source.IndexOf('function Find-Media')
Invoke-Expression $source.Substring($start,$source.IndexOf('function Get-ViewerWindows')-$start)
function Get-Nodes {return ,$script:children}
$request=@{rowId='42,3';parts=$mixed.parts;mine=$mixed.mine;op='picture';mediaId='42,2';index=1}
if((Find-Media @($message) $request) -ne $second){throw 'Wrong picture'}
$request.op='thumbnail'
$request.kind='picture'
if((Find-Media @($message) $request) -ne $second){throw 'Wrong thumbnail target'}
$item=New-TestNode $group '' 'ml-item'
$item.Cached.AutomationId='1234567890123456789'
$item.Current=$item.Cached
$message | Add-Member NoteProperty Parent $item
$identified=Get-MessageRow $children $walker $message
if($identified.itemId -cne $item.Cached.AutomationId){throw 'Lost outer message ID'}
$rebuilt=$request.Clone()
$rebuilt.itemId=$identified.itemId
$rebuilt.rowId='expired'
$rebuilt.mediaId='expired'
if((Find-Media @($item,$message) $rebuilt) -ne $second){throw 'Rebuilt thumbnail target lost'}
if((Find-Media @($message) $rebuilt)){throw 'Used a row with no matching item'}
try{Find-Media @($item,$message,$item,$message) $rebuilt;throw 'Ambiguous message accepted'}
catch{if($_.Exception.Message -ne 'Media expired'){throw}}
$rebuilt.op='picture'
try{Find-Media @($item,$message) $rebuilt;throw 'Relaxed viewer gesture validation'}
catch{if($_.Exception.Message -ne 'Media expired'){throw}}
$request.op='picture'
foreach($bad in @(@{rowId='gone'},@{index=0},@{parts=@(0,'changed',1)},@{mediaId='gone'},
                  @{parts=@('0','12:45 LV.7 hello',1)},@{mine=(!$mixed.mine)})){
 $stale=$request.Clone()
 foreach($key in $bad.Keys){$stale[$key]=$bad[$key]}
 try{Find-Media @($message) $stale;throw 'Accepted stale picture'}
 catch{if($_.Exception.Message -ne 'Media expired'){throw}}
}
'PASS: picture-only, mixed text, individual picture targets and stale rows'

# The cached nickname is stale when the viewer closes. Use a JSON round trip,
# including the single numeric image slot, as the real worker receives it.
$children=@($groupRow[2],$groupRow[5],$groupRow[7],$first)
$cached=Get-MessageRow $children $walker $message
$request=ConvertFrom-Json (ConvertTo-Json -Compress -InputObject @{
 rowId=$cached.rowId;parts=$cached.parts;mine=$cached.mine;op='picture';mediaId='42,1';index=0
})
$children[1].Cached.Name='A'
$live=Get-MessageRow $children $walker $message
# Resolve header parents through the same fake UIA walker inside Find-Media.
$parseRow=(Get-Command Get-MessageRow).ScriptBlock
function Get-MessageRow($nodes,$targets,$row){& $script:parseRow $nodes $script:walker -targets $targets -row $row}
if($cached.raw -ceq $live.raw -or (Find-Media $message $request) -ne $first){throw 'Changed nickname blocked image'}
'PASS: same picture after closing viewer with updated nickname'

# QQNT's flattened list can omit the parent that identifies a video.
$preview=New-TestPicture 9
$preview.Cached.ClassName='msg-preview msg-preview--video video-element'
$preview | Add-Member NoteProperty Current $preview.Cached
$cover=New-TestNode ([Windows.Automation.ControlType]::Image) '' 'image pic-no-drag'
$mask=New-TestNode $group '' 'file-status-mask file-status-mask--show'
$cover.Parent=$mask.Parent=$preview
$children=@($cover,$mask)
$video=Get-MessageRow $children
if($video.raw -cne '[视频]' -or $video.parts.Count -ne 1 -or $video.parts[0].video -ne 0 -or
   $video.videos[0] -ne '42,9' -or $video.pictures){throw 'Video missing or doubled'}
$request=ConvertFrom-Json (ConvertTo-Json -Depth 5 -Compress -InputObject @{
 rowId='42,3';parts=$video.parts;mine=$video.mine;op='video';mediaId='42,9';index=0
})
if((Find-Media $message $request) -ne $preview){throw 'Wrong video'}
$videoRow=Get-MessageRow $children -row $message
if($videoRow.itemId -cne $item.Cached.AutomationId){throw 'Lost video history ID'}
$thumb=@{op='thumbnail';kind='video';index=0;rowId='42,3';mediaId='42,9';parts=$video.parts;mine=$video.mine}
if((Find-Media $message $thumb) -ne $preview){throw 'Wrong video cover'}
$thumb.itemId=$videoRow.itemId
$thumb.rowId=$thumb.mediaId='rebuilt'
if((Find-Media @($item,$message) $thumb) -ne $preview){throw 'Lost older video cover'}
$thumb.kind='picture'
try{Find-Media @($item,$message) $thumb;throw 'Used video as picture thumbnail'}
catch{if($_.Exception.Message -ne 'Media expired'){throw}}
$others=New-TestNode $group '' 'message-container message-container--others'
$avatar=New-TestNode $group '头像昵称' 'avatar-span'
$children=@($others,$avatar,$cover,$mask)
$compact=Get-MessageRow $children
if($compact.sender -cne '头像昵称' -or $compact.badge -or $compact.stamp -or $compact.text -or
   $compact.parts.Count -ne 1 -or $compact.mine){throw 'Compact video header'}
if((Find-Media $message $request) -ne $preview){throw 'Avatar label affected video target'}
$header=Get-MessageRow @($groupRow[0],$groupRow[1],$others,$avatar,$groupRow[3],$groupRow[5],$cover,$mask)
if($header.sender -cne 'A' -or $header.badge -cne 'LV.12' -or $header.stamp -cne '12:35'){
 throw 'Explicit video metadata lost'
}
# QQ puts file-message on the outer container, ahead of the avatar.
$fileOuter=New-TestNode $group '' 'message-container message-container--others file-message'
$fileAvatar=New-TestNode $group '群昵称' 'avatar-span'
$fileAvatar.Parent=$fileOuter
$fileBody=New-TestNode $group '' 'message-content__wrapper'
$fileVideo=New-TestPicture 10
$fileVideo.Cached.ClassName='msg-preview msg-preview--video file-element'
$filenameText=New-TestNode $text 'clip.mp4' ''
$fileRow=Get-MessageRow @($groupRow[0],$groupRow[1],$fileOuter,$fileAvatar,$fileBody,$fileVideo,$filenameText)
if($fileRow.sender -cne '群昵称' -or $fileRow.stamp -cne '12:35' -or $fileRow.mine -or
   $fileRow.parts[0] -cne '[文件]' -or $fileRow.parts[1].video -ne 0 -or $fileRow.parts[2] -cne 'clip.mp4' -or
   $fileRow.videos.Count -ne 1 -or $fileRow.videos[0] -cne '42,10'){throw 'Missing file-video sender or content'}
if((Get-MessageRow @($fileOuter,$fileAvatar,$groupRow[5],$fileVideo)).sender -cne 'A'){throw 'Avatar replaced explicit name'}
$nested=New-TestNode $group 'nested' 'avatar-span'
$nested.Parent=$fileBody
if((Get-MessageRow @($fileOuter,$fileBody,$nested,$fileVideo)).sender){throw 'Nested file avatar became sender'}
'PASS: file-video header, explicit name priority and nested avatar exclusion'
if((Get-MessageRow @($groupRow[2],$avatar,$cover)).sender){throw 'Self avatar used as sender'}
if((Get-MessageRow @($others,$avatar,$avatar,$cover)).sender){throw 'Ambiguous avatars'}
if((Get-MessageRow @($others,$groupRow[7],$avatar,$cover)).sender){throw 'Nested avatar used as sender'}
if((Get-MessageRow @($others,$avatar,$first)).sender -cne '头像昵称'){throw 'Picture sender missing'}
$avatar.Cached.Name='头像'
if((Get-MessageRow @($others,$avatar,$cover)).sender){throw 'Generic avatar label used as sender'}
'PASS: compact video sender, explicit metadata, self and ambiguous avatar guards'
$request.op='picture'
try{Find-Media $message $request;throw 'Video accepted as picture'}
catch{if($_.Exception.Message -ne 'Media expired'){throw}}
$both=Get-MessageRow @($first,$preview,$cover,$mask,$groupRow[8])
if($both.parts.Count -ne 3 -or $both.parts[0] -ne 0 -or $both.parts[1].video -ne 0 -or
   $both.parts[2] -ne $groupRow[8].Cached.Name){throw 'Mixed media order'}
$cover.Parent=$mask.Parent=@{Current=@{ClassName='other-file'}}
$transfer=Get-MessageRow @($cover,$mask)
if($transfer.videos -or $transfer.text -cne '[未识别消息]'){throw 'Download mistaken for video or discarded'}
'PASS: video parent lookup, no duplicate preview, mixed media, no playback'

$empty=Get-MessageRow @()
if($empty.text -cne '[未识别消息]' -or !$empty.preview -or $empty.raw -cne $empty.text){throw 'Empty row'}
$custom=New-TestNode ([Windows.Automation.ControlType]::Custom) 'Readable detail' 'future-control'
$action=New-TestNode ([Windows.Automation.ControlType]::Button) 'Do not copy' 'action'
$named=Get-MessageRow @($groupRow[7],$custom,$action)
if(!$named.preview -or $named.text -cne 'Readable detail' -or $named.raw -cne $named.text){throw 'Custom content'}
$avatar.Cached.Name='member'
$cardAvatar=New-TestNode $group 'group member' 'avatar-span'
$levelGroup=New-TestNode $group 'LV.12' 'group-member-label'
$titleGroup=New-TestNode $group 'Admin' 'q-tag q-tag--blue'
foreach($class in @($messageKinds.Keys)+@('future-element')){
 # The type may be on the message container itself, before its avatar.
 $outer=New-TestNode $group '' "message-container message-container--others $class"
 $cardAvatar.Parent=$outer
 $parsed=Get-MessageRow @($outer,$cardAvatar,$fileBody)
 if($parsed.sender -cne 'group member' -or $parsed.raw.Contains('group member')){
   throw "Wrong outer sender for $class"
 }
 $full=Get-MessageRow @($outer,$cardAvatar,$titleGroup,$levelGroup,$groupRow[4],$groupRow[5],$fileBody)
 if($full.sender -cne 'A' -or $full.badge -cne 'LV.12 Admin' -or $full.text -cne $parsed.text){
   throw "Lost or duplicated level/title for $class"
 }
}
$combined=New-TestNode $group 'LV.12 Admin' 'group-member-label q-tag'
$prefix=New-TestNode $text 'LV.' ''
$digits=New-TestNode $text '12' ''
$prefix.ParentClass=$digits.ParentClass='group-member-label q-tag'
$splitTags=Get-MessageRow @($others,$cardAvatar,$groupRow[4],$prefix,$digits,$groupRow[5],$first)
if($splitTags.badge -cne 'LV.12 Admin' -or $splitTags.sender -cne 'A'){throw 'Split level and title'}
$onlyTitle=Get-MessageRow @($others,$cardAvatar,$prefix,$groupRow[4],$first)
if($onlyTitle.badge -cne 'Admin'){throw 'Incomplete level became a title'}
foreach($media in @($first,$preview)){
 $full=Get-MessageRow @($others,$combined,$groupRow[3],$groupRow[4],$groupRow[5],$media)
 if($full.badge -cne 'LV.12 Admin' -or $full.sender -cne 'A'){throw 'Media header tags'}
}
$card=New-TestNode $group 'Mini app' 'mini-program-element'
$cardAvatar.Parent=$others
$innerAvatar=New-TestNode $group 'card avatar' 'avatar-span'
$innerAvatar.Parent=$card
$cardTitle=New-TestNode $text 'Mini app' ''
$innerName=New-TestNode $text 'quoted name' ''
$innerName.ParentClass='user-name'
$parsed=Get-MessageRow @($others,$cardAvatar,$card,$innerAvatar,$innerName,$combined,$cardTitle)
if($parsed.sender -cne 'group member' -or $parsed.badge -or $parsed.text -cnotlike '*Mini app*'){
 throw 'Card content replaced sender'
}
if((Get-MessageRow @($others,$card,$innerAvatar,$innerName)).sender){throw 'Nested name used as sender'}
$explicit=New-TestNode $group 'explicit name' 'user-name no-copy'
if((Get-MessageRow @($others,$cardAvatar,$explicit,$card)).sender -cne 'explicit name'){
 throw 'Accessible header name missing'
}
if((Get-MessageRow @($others,$cardAvatar,$groupRow[3],$groupRow[5],$card)).sender -cne 'A'){
 throw 'Card avatar replaced explicit text'
}
if((Get-MessageRow @($others,$cardAvatar,$fileName)).sender -cne 'group member'){throw 'Text sender missing'}
'PASS: level, title and sender across all outer message types, media and nested card guards'
$headerOnly=Get-MessageRow @($others,$avatar,$groupRow[3],$groupRow[5])
if($headerOnly.sender -cne 'A' -or $headerOnly.badge -cne 'LV.12' -or
   $headerOnly.text -cne '[未识别消息]'){throw 'Header-only row'}
foreach($example in @(
 @('ptt-element','语音'),@('file-element','文件'),@('face-element','表情'),
 @('reply-element','引用'),@('ark-element','卡片'),@('multi-forward-element','聊天记录'),
 @('link-element','链接'),@('mini-program-element','小程序'),@('gray-tip-message','系统提示'),
 @('location-element','位置'),@('red-packet-element','红包'),@('call-element','通话'),
 @('future-element','未识别内容')
)){
 $control=New-TestNode $group '' $example[0]
 $parsed=Get-MessageRow @($others,$avatar,$control)
 if(!$parsed.preview -or $parsed.text -cne "[$($example[1])]" -or $parsed.sender -cne 'member'){
   throw "Missing preview for $($example[0])"
 }
}
$file=New-TestNode $group 'example.txt' 'file-element'
$fileName=New-TestNode $text 'example.txt' ''
$details=New-TestNode $text '24 KB' ''
foreach($body in @(@($file,$fileName,$details),@($file,$details))){
 $parsed=Get-MessageRow $body
 if(($parsed.text -split 'example.txt').Count -ne 2 -or $parsed.text -notlike '*24 KB*'){throw 'Lost or duplicated file details'}
}
$icon=New-TestNode $group 'Decoration' 'msg-qzone-feed'
$tip=New-TestNode $group '' 'gray-tip-message no-copy'
$tipInner=New-TestNode $group '' 'gray-tip-element'
$parsed=Get-MessageRow @($icon,$tip,$tipInner,$fileName)
if($parsed.text -cne '[系统提示] example.txt'){throw 'Duplicated system tip or leaked decoration'}
$reply=New-TestNode $group '' 'reply-element no-copy'
$face=New-TestNode $group '' 'face-element'
$parsed=Get-MessageRow @($reply,$first,$fileName,$face,$face)
if(($parsed.parts -join '|') -cne '[引用]|0|example.txt|[表情]|[表情]'){throw 'Mixed control ordering'}
$quotedAuthor=New-TestNode $text 'Alice' ''
$quotedText=New-TestNode $text 'Hi @Bob' ''
$mention=New-TestNode $group '' 'text-element--at'
$mentionText=New-TestNode $text '@Alice' ''
$answer=New-TestNode $text 'Thanks' ''
$reply.Next=$mention
$parsed=Get-MessageRow @($others,$reply,$quotedAuthor,$quotedText,$mention,$mentionText,$answer)
if($parsed.quoteCount -ne 3 -or ($parsed.parts -join '|') -cne '[引用]|Alice|Hi @Bob|@Alice|Thanks' -or
   $parsed.text -cne '[引用] Alice Hi @Bob @Alice Thanks'){throw 'Reply and mention boundary'}
$reply.Next=$answer
$plain=Get-MessageRow @($others,$reply,$quotedAuthor,$quotedText,$answer)
if($plain.quoteCount -ne 3 -or $plain.parts[3] -cne 'Thanks'){throw 'Reply without mention'}
$reply.Next=$second
$mixedReply=Get-MessageRow @($others,$reply,$quotedAuthor,$first,$second,$answer)
if($mixedReply.quoteCount -ne 3 -or $mixedReply.parts[3] -ne 1 -or
   ($mixedReply.pictures -join '|') -cne '42,1|42,2'){throw 'Media indices across quote'}
$unresolved=Get-MessageRow @($others,$reply,$quotedText,$answer)
if($unresolved.quoteCount -or $unresolved.text -cne '[引用] Hi @Bob Thanks'){throw 'Stale quote lost content'}
if((Get-MessageRow @((New-TestNode $text '[引用] literal @text' ''))).quoteCount){throw 'Split literal quote'}
'PASS: native quote boundary, optional mention, media ordering and stale fallback'
$reply.Current=$reply.Cached
$reply.Next=$answer
$thumbnail=New-TestNode $group '' 'thumbnail'
$thumbnail.Current=$thumbnail.Cached
$thumbnail.Parent=$reply
$image=New-TestNode ([Windows.Automation.ControlType]::Image) '' 'preview'
$flag1=New-TestNode $text 'false' ''
$flag2=New-TestNode $text 'false' ''
foreach($flag in @($flag1,$flag2)){
 $flag.Current=@{IsOffscreen=$true}
 $flag.Parent=$thumbnail
}
$children=@($image,$flag1,$flag2)
$quoteRow=@($others,$reply,$quotedAuthor,$thumbnail,$image,$flag1,$flag2,$answer)
$parsed=Get-MessageRow $quoteRow
if($parsed.text -cne '[引用] Alice [图片] Thanks' -or $parsed.raw -cne $parsed.text -or
   $parsed.quoteCount -ne 3 -or $parsed.parts[2] -cne '[图片]' -or $parsed.pictures){
 throw 'Quoted thumbnail flags leaked or became a clickable picture'
}
$flag1.Current.IsOffscreen=$false
if((Get-MessageRow $quoteRow).text -cne '[引用] Alice false false Thanks'){throw 'Visible text hidden'}
$literal=New-TestNode $text 'false' ''
$literal.Parent=$reply
if((Get-MessageRow @($others,$reply,$quotedAuthor,$literal,$answer,$literal)).text -cne '[引用] Alice false Thanks false'){
 throw 'Literal false in quoted or ordinary text removed'
}
'PASS: quoted thumbnail placeholder, unchanged visible and literal false text'
$wrapper=New-TestNode $group '' 'ml-item'
$extra=New-TestNode $group '' 'ml-item'
$selected=@(Get-MessageRows @($wrapper,$message,$extra))
if($selected.Count -ne 2 -or $selected[0] -ne $message -or $selected[1] -ne $extra){throw 'Wrapper count'}
$selected=@(Get-MessageRows @($item,$message,$message,$extra) -withItemId)
if($selected.Count -ne 3 -or $selected[0].node -ne $message -or $selected[0].itemId -cne $item.Cached.AutomationId -or
   $selected[1].itemId -or $selected[2].node -ne $extra){throw 'Wrapper identity leaked between messages'}
$children=@($others,$cardAvatar,$card)
$identified=Read-MessageRow $selected[0].node $selected[0].itemId
if($identified.itemId -cne $item.Cached.AutomationId -or $identified.badge -or
   (Read-MessageRow $message 'invalid').itemId){throw 'Card history identity or unexpected badge'}
function Get-Nodes {throw 'Simulated stale UIA row'}
$failed=Read-MessageRow $message
if(!$failed.preview -or $failed.rowId -ne '42,3' -or !$failed.text){throw 'Lost unreadable row'}
'PASS: text previews, header-only and unknown rows, mixed order, wrapper and UIA error isolation'
