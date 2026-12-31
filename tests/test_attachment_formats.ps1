# Offline format checks. Does not open the clipboard or deliver any keystrokes.
$ErrorActionPreference='Stop'
$base=if($PSScriptRoot){$PSScriptRoot}else{'.\tests'}
Add-Type -Path (Resolve-Path (Join-Path $base '..\AttachmentPaste.cs')) -ReferencedAssemblies System.Drawing,System.Windows.Forms
$private=[Reflection.BindingFlags]'Static,NonPublic'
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
$expected=if([IntPtr]::Size -eq 8){40}else{28}
if([Runtime.InteropServices.Marshal]::SizeOf([type]$layout) -ne $expected){throw 'Wrong INPUT size'}
'PASS: clipboard DIB, Unicode DROPFILES and native keyboard input layout'
