#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][switch]$ConfirmTestPst,
    [ValidateRange(1,120)][int]$OlderThanMonths=12,
    [ValidateRange(1,500)][int]$BatchSize=10,
    [ValidateRange(5,120)][int]$TimeoutSeconds=120,
    [ValidateRange(1,5)][int]$MaxAttempts=3,
    [ValidateRange(0,60)][int]$RetryDelaySeconds=5,
    [switch]$Execute,[switch]$RecoverOnly,
    [switch]$ConfirmBackup,[switch]$AcceptReducedVerification,
    [switch]$ConfirmDirectoryFence,[string]$ExpectedHistoryDigest
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6e2Live.ps1')

. (Join-Path $PSScriptRoot 'Fast6e2Controller.ps1')
$cutoff=(Get-Date).AddMonths(-$OlderThanMonths)
for($attempt=1;$attempt -le $MaxAttempts;$attempt++){
    $result=Invoke-OPAFast6e2Attempt
    if($result.Status -cne 'Inconclusive' -or $result.Reason -cne 'SafeSnapshotChanged' -or $attempt -eq $MaxAttempts){break}
    if($RetryDelaySeconds){Start-Sleep -Seconds $RetryDelaySeconds}
}
$result | Add-Member NoteProperty AttemptCount $attempt
$result
