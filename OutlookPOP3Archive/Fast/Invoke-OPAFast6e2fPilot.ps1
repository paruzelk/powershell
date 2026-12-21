#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][switch]$ConfirmTestPst,
    [ValidateRange(1,120)][int]$OlderThanMonths=12,
    [ValidateRange(1,500)][int]$BatchSize=500,
    [ValidateRange(5,300)][int]$TimeoutSeconds=180,
    [switch]$Execute,$ApprovedPlan,[switch]$ConfirmBackup,[switch]$ConfirmDirectoryFence,
    [switch]$AcceptReducedVerification,[switch]$RecoverOnly
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
foreach($file in @('Fast6e2bRuntime','Fast6e2bStandalone','Fast6e2b2Host','Fast6e2cRuntime',
                   'Fast6e2cIndex','Fast6e2dImport','Fast6e2eRoutes','Fast6e2fRuntime','Fast6e2fPilot')){
    . (Join-Path $PSScriptRoot ($file+'.ps1'))
}
Invoke-OPAFast6e2fPilot @PSBoundParameters
