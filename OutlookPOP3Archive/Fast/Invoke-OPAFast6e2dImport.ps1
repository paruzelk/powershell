#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][switch]$ConfirmTestPst,
    [switch]$ImportSafeHistory,
    [ValidateRange(1,120)][int]$OlderThanMonths=12,
    [ValidateRange(1,500)][int]$BatchSize=500,
    [ValidateRange(5,300)][int]$TimeoutSeconds=180
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6e2bRuntime.ps1')
. (Join-Path $PSScriptRoot 'Fast6e2bStandalone.ps1')
. (Join-Path $PSScriptRoot 'Fast6e2b2Host.ps1')
. (Join-Path $PSScriptRoot 'Fast6e2cRuntime.ps1')
. (Join-Path $PSScriptRoot 'Fast6e2cIndex.ps1')
. (Join-Path $PSScriptRoot 'Fast6e2dImport.ps1')
$cutoff=(Get-Date).AddMonths(-$OlderThanMonths)
Invoke-OPAFast6e2cIndex -SourcePst $SourcePst -ProfileName $ProfileName -TestConfirmed ([bool]$ConfirmTestPst) -Cutoff $cutoff -BatchSize $BatchSize -TimeoutSeconds $TimeoutSeconds -UseSafeIndex -ImportSafeHistory:$ImportSafeHistory
