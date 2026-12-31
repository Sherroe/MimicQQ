# Read-only QQNT attachment probe. Run in a fresh PowerShell process.
# Do not print chat titles, control names, draft contents or paths.
$ErrorActionPreference='Stop'
$source=Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\worker.ps1') -Raw -Encoding UTF8
# Load the worker helpers without starting its request loop.
. ([scriptblock]::Create($source.Substring(0,$source.IndexOf('function ProcessRequest'))))

function Get-AttachmentReport {
 $win=Get-QQWindow
 $tree=Get-View $win $true
 $editor=One $tree 'ExEditor-qq-msg-editor'
 $walker=[Windows.Automation.TreeWalker]::RawViewWalker
 $area=$editor
 for($i=0;$i -lt 6 -and $area.Current.ClassName -notmatch '(^| )chat-input-area( |$)';$i++){
   $area=$walker.GetParent($area)
   if(!$area){throw 'Input area missing'}
 }
 if($area.Current.ClassName -notmatch '(^| )chat-input-area( |$)'){throw 'Unknown input area'}
 $controls=Get-Nodes $area $viewCache
 $bar=One $controls 'chat-func-bar'
 $children=Get-Nodes $editor $viewCache
 $result=[ordered]@{
   emptyText=(!(Draft $editor))
   emptyClass=($editor.Current.ClassName -cmatch '(^| )is-empty( |$)')
   editorNodes=$children.Count
   trailingBreakOnly=($children.Count -eq 1 -and $children[0].Cached.ClassName -ceq 'ProseMirror-trailingBreak')
   sendDisabled=($walker.GetParent((One $controls 'send-msg')).Current.ClassName -cmatch '(^| )send--disabled( |$)')
 }
 foreach($kind in 'image','folder'){
   try{
     $button=Find-AttachmentButton $bar $kind
     $result[$kind]=@{enabled=$button.Current.IsEnabled;invoke=$button.GetCurrentPropertyValue([Windows.Automation.AutomationElement]::IsInvokePatternAvailableProperty)}
   }catch{$result[$kind]=@{unavailable=$true}}
 }
 return $result
}

try {
 Get-AttachmentReport | ConvertTo-Json -Compress
} catch {
 [Console]::Error.WriteLine('Attachment probe failed. Check the QQ window and input area.')
 exit 1
}
