# Offline format checks. Does not open the clipboard or deliver any keystrokes.
$ErrorActionPreference='Stop'
$base=if($PSScriptRoot){$PSScriptRoot}else{'.\tests'}
Add-Type -Path (Resolve-Path (Join-Path $base '..\AttachmentPaste.cs')) -ReferencedAssemblies System.Drawing,System.Windows.Forms
$private=[Reflection.BindingFlags]'Static,NonPublic'
$format=[AttachmentPaste].GetMethod('TextBytes',$private)
$text=' '+[char]0x6587+"`n`r`n"+[char]::ConvertFromUtf32(0x1F642)+" `n"
$bytes=$format.Invoke($null,@($text))
$expected=' '+[char]0x6587+"`r`n`r`n"+[char]::ConvertFromUtf32(0x1F642)+" `r`n"+[char]0
if(![Text.Encoding]::Unicode.GetString($bytes).Equals($expected)){throw 'Invalid CF_UNICODETEXT'}
'PASS: clipboard Unicode text, CRLF, empty lines and terminator'
$format=[AttachmentPaste].GetMethod('FileList',$private)
$path='D:\test folder\'+[char]0x4e2d+'.txt'
$bytes=$format.Invoke($null,@($path))
if([BitConverter]::ToUInt32($bytes,0) -ne 20 -or [BitConverter]::ToUInt32($bytes,16) -ne 1 -or
   [Text.Encoding]::Unicode.GetString($bytes,20,$bytes.Length-20) -cne ($path+([string][char]0)*2)){
 throw 'Invalid DROPFILES'
}
$stream=New-Object IO.MemoryStream
$bitmap=[Drawing.Bitmap]::new(10,7)
try{
 $bitmap.Save($stream,[Drawing.Imaging.ImageFormat]::Png)
 $file=[IO.Path]::GetTempFileName()
 [IO.File]::WriteAllBytes($file,$stream.ToArray())
 $format=[AttachmentPaste].GetMethod('ImageDib',$private)
 $dib=$format.Invoke($null,@($file))
 if([BitConverter]::ToInt32($dib,0) -ne 40 -or [BitConverter]::ToInt32($dib,4) -ne 10 -or
    [BitConverter]::ToInt32($dib,8) -ne 7 -or [BitConverter]::ToInt16($dib,14) -ne 24){
    throw 'Invalid DIB'
 }
}finally{
 $bitmap.Dispose()
 $stream.Dispose()
 if($file){[IO.File]::Delete($file)}
}
$layout=[AttachmentPaste].GetNestedType('Input',[Reflection.BindingFlags]::NonPublic)
$keys=[AttachmentPaste].GetMethod('PasteKeys',$private)
foreach($replace in @($false,$true)){
 $inputs=$keys.Invoke($null,@($replace))
 $sequence=foreach($inputKey in $inputs){
   if($inputKey.type -ne 1){throw 'Non-keyboard input'}
   "$($inputKey.data.key)/$($inputKey.data.flags)"
 }
 $expectedKeys=if($replace){'17/0 65/0 65/2 86/0 86/2 17/2'}else{'17/0 86/0 86/2 17/2'}
 if(($sequence -join ' ') -cne $expectedKeys){throw 'Incorrect replace or append keys'}
}
'PASS: Ctrl+A followed by Ctrl+V for replacement only, no Delete or Return'
$expected=if([IntPtr]::Size -eq 8){40}else{28}
if([Runtime.InteropServices.Marshal]::SizeOf([type]$layout) -ne $expected){throw 'Wrong INPUT size'}
'PASS: clipboard DIB, Unicode DROPFILES and native keyboard input layout'
