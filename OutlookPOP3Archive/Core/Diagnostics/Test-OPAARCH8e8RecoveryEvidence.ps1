#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$LogDirectory,[Parameter(Mandatory=$true)][string]$TransactionId)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ARCH8e8Acceptance.ps1')
$dir=[IO.Path]::GetFullPath($LogDirectory)
if($dir.StartsWith('\\') -or [IO.Path]::GetFileName($dir.TrimEnd('\')) -cnotmatch '^ARCH7d-run-[a-f0-9]{32}$' -or -not [IO.Directory]::Exists($dir)){throw 'ARCH8e8 exact supervisor run directory required.'}
$path=Join-Path $dir 'supervisor.jsonl'
foreach($p in @($dir,$path)){if(([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8e8 redirected journal.'}}
$fs=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
$reader=$null
try{
    if($fs.Length -gt 64MB){throw 'ARCH8e8 supervisor journal exceeds diagnostic bound.'}
    $reader=[IO.StreamReader]::new($fs,[Text.UTF8Encoding]::new($false,$true))
    $rows=@(while(-not $reader.EndOfStream){$line=$reader.ReadLine();if(-not [string]::IsNullOrWhiteSpace($line)){ConvertFrom-Json -InputObject $line -ErrorAction Stop}})
    Get-OPAARCH8e8RecoveryEvidence -Records $rows -TransactionId $TransactionId
}finally{if($reader){$reader.Dispose()}else{$fs.Dispose()}}
