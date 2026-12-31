# Run in a fresh PowerShell process. Only -ProbeQQ reads live window dimensions.
param([switch]$ProbeQQ)
$ErrorActionPreference='Stop'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class DpiCheck {
 [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr value);
 [DllImport("user32.dll")] static extern IntPtr GetThreadDpiAwarenessContext();
 [DllImport("user32.dll")] static extern bool AreDpiAwarenessContextsEqual(IntPtr a, IntPtr b);
 [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
 [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, [Out] int[] bounds);
 public static bool IsV2(){
  return AreDpiAwarenessContextsEqual(GetThreadDpiAwarenessContext(),new IntPtr(-4));
 }
 public static int WindowWidth(IntPtr h){
  int[] r=new int[4];
  if(!GetWindowRect(h,r))throw new InvalidOperationException("Window bounds unavailable");
  return r[2]-r[0];
 }
}
"@
$source=Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\worker.ps1') -Raw -Encoding UTF8
$init=[scriptblock]::Create($source.Substring(0,$source.IndexOf('while($null -ne ($line=')))
$original=[DpiCheck]::SetThreadDpiAwarenessContext([IntPtr](-1))
if($original -eq [IntPtr]::Zero){throw 'Cannot set up DPI-unaware test thread'}
try {
 $output=. $init
 if($null -ne $output){throw 'Worker initialization wrote to stdout'}
 if(![DpiCheck]::IsV2()){throw 'Worker did not enable Per-Monitor V2'}
 if($ProbeQQ){
   $win=Get-QQWindow
   $h=[IntPtr]$win.Current.NativeWindowHandle
   $width=[DpiCheck]::WindowWidth($h)
   $uia=$win.Current.BoundingRectangle.Width
   $dpi=[DpiCheck]::GetDpiForWindow($h)
   $v2=[DpiCheck]::SetThreadDpiAwarenessContext([IntPtr](-1))
   if($v2 -eq [IntPtr]::Zero){throw 'Cannot obtain comparison context'}
   try {$logical=[DpiCheck]::WindowWidth($h)}
   finally {[void][DpiCheck]::SetThreadDpiAwarenessContext($v2)}
   "QQ window DPI=$dpi, unaware width=$logical, PMv2 width=$width, UIA width=$uia"
 }
 # Simulate an intervening DPI override. Stop before any desktop lookup.
 function Get-QQWindow {
   if(![DpiCheck]::IsV2()){throw 'Request started UIA lookup in the wrong context'}
   throw 'DPI checked'
 }
 foreach($op in 'read','thumbnail'){
   [void][DpiCheck]::SetThreadDpiAwarenessContext([IntPtr](-1))
   if([DpiCheck]::IsV2()){throw 'Failed to reset test thread'}
   try {ProcessRequest @{op=$op};throw 'Missing lookup'}
   catch {if($_.Exception.Message -ne 'DPI checked'){throw}}
 }
 # UIA coordinates are already physical, including negative monitor origins.
 foreach($left in 0,-3840,3839){
   $view=@{Current=@{BoundingRectangle=@{Left=$left;Top=0;Right=$left+1991;Bottom=2160}}}
   $img=@{Current=@{BoundingRectangle=@{Left=$left+1564;Top=104;Width=300;Height=200}}}
   $point=Get-MediaPoint $img $view
   if($point.x -ne ($left+1714) -or $point.y -ne 204){throw 'Media center was rescaled'}
 }
 'PASS: PMv2 initialization, request context, physical media centers'
} finally {
 [void][DpiCheck]::SetThreadDpiAwarenessContext($original)
}
