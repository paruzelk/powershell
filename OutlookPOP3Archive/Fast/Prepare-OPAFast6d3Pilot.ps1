#requires -Version 5.1
[CmdletBinding()]param([Parameter(Mandatory=$true)][string]$OriginalSourcePst,[Parameter(Mandatory=$true)][string]$PilotParent)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast2cCommon.ps1')
$original=Get-Fast2cLocalPath $OriginalSourcePst
if([IO.Path]::GetExtension($original) -ine '.pst'){throw 'PilotPstRequired'}
$parent=Get-Fast2cLocalPath $PilotParent $true
if(Get-Process OUTLOOK -ErrorAction SilentlyContinue){throw 'CloseOutlookBeforePreparingPilot'}
$root=Join-Path $parent ('OPA-FAST6D3-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$source=Join-Path $root 'Fast2c-source.pst';$backup=Join-Path $root 'Fast2c-source.backup.pst'
# Exclusive read of the closed original, two independent create-new copies.
$inputStream=[IO.FileStream]::new($original,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
try{
    foreach($path in @($source,$backup)){
        $inputStream.Position=0
        $output=[IO.FileStream]::new($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$inputStream.CopyTo($output);$output.Flush($true)}finally{$output.Dispose()}
    }
    $inputStream.Position=0;$sha=[Security.Cryptography.SHA256]::Create()
    try{$hash=([BitConverter]::ToString($sha.ComputeHash($inputStream))).Replace('-','')}finally{$sha.Dispose()}
    if((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ine $hash -or (Get-FileHash -LiteralPath $backup -Algorithm SHA256).Hash -ine $hash){throw 'PilotBackupMismatch'}
    Write-Fast2cEvidence (Join-Path $root 'Fast2c.backup.json') ([ordered]@{Schema='OPA.Fast2c.Backup.1';SourceName='Fast2c-source.pst';BackupName='Fast2c-source.backup.pst';OriginalSha256=$hash;Length=$inputStream.Length;Utc=[datetime]::UtcNow.ToString('o')})
}finally{$inputStream.Dispose()}
$lease=[IO.FileStream]::new((Join-Path $root 'Fast6d3.lease'),[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try{$lease.Flush($true)}finally{$lease.Dispose()}
[pscustomobject]@{Status='Fast6d3CopyPrepared';PilotRoot=$root;SourcePst=$source;BackupPst=$backup;ArchiveDirectory=$root;BackupVerified=$true;MoveInvocations=0}
