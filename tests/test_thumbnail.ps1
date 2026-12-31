# Synthetic pixels only. No QQ process, desktop capture, or image files.
$ErrorActionPreference='Stop'
Add-Type -Path (Resolve-Path (Join-Path $PSScriptRoot '..\PictureThumbnail.cs')) -ReferencedAssemblies System.Drawing
$encode=[PictureThumbnail].GetMethod('Encode',[Reflection.BindingFlags]'Static,NonPublic')
$frame=[Drawing.Bitmap]::new(800,600,[Drawing.Imaging.PixelFormat]::Format32bppRgb)
try {
 $crop=[Drawing.Rectangle]::new(80,100,640,320)
 $g=[Drawing.Graphics]::FromImage($frame)
 try {$g.Clear([Drawing.Color]::Red)} finally {$g.Dispose()}
 if($encode.Invoke($null,@($frame,$crop))){throw 'Uniform frame should not produce a thumbnail'}
 $g=[Drawing.Graphics]::FromImage($frame)
 try {
   $g.FillRectangle([Drawing.Brushes]::Blue,$crop)
   $g.FillRectangle([Drawing.Brushes]::Lime,400,100,320,320)
 } finally {$g.Dispose()}
 $jpeg=$encode.Invoke($null,@($frame,$crop))
 $stream=[IO.MemoryStream]::new([Convert]::FromBase64String($jpeg))
 try {
   $image=[Drawing.Bitmap]::new($stream)
   try {
     if($image.Width -ne 320 -or $image.Height -ne 160){throw 'Wrong thumbnail proportions'}
     if($image.GetPixel(0,0).B -lt 240 -or $image.GetPixel(319,159).G -lt 240){
       throw 'Wrong crop or adjacent pixels leaked'
     }
   } finally {$image.Dispose()}
 } finally {$stream.Dispose()}
 if($encode.Invoke($null,@($frame,[Drawing.Rectangle]::new(-1,0,640,320)))){throw 'Out-of-bounds crop'}
 'PASS: in-memory JPEG, crop isolation, aspect ratio, blank and out-of-bounds rejection'
} finally {$frame.Dispose()}
