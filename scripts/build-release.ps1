# Run from Windows PowerShell 5.1. Python is only required on the build machine.
[CmdletBinding()]
param([switch]$Offline)
$ErrorActionPreference='Stop'
$builder=Join-Path $PSScriptRoot 'build_release.py'
$options=@()
if($Offline){$options+='--offline'}
if(Get-Command python.exe -ErrorAction SilentlyContinue){
    & python.exe -B $builder @options
}else{
    & py.exe -3 -B $builder @options
}
if($LASTEXITCODE -ne 0){throw 'Release build failed.'}
