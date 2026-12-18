#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][switch]$ConfirmTestPst,
    [ValidateSet('Clean','Benchmark')][string]$Mode='Clean',
    [ValidateRange(1,120)][int]$OlderThanMonths=12,
    [ValidateRange(1,500)][int]$BatchSize=500,
    [ValidateRange(5,120)][int]$TimeoutSeconds=120
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6e2bRuntime.ps1')
. (Join-Path $PSScriptRoot 'Fast6e2bStandalone.ps1')
Invoke-OPAFast6e2bPlan -SourcePst $SourcePst -ProfileName $ProfileName -TestConfirmed ([bool]$ConfirmTestPst) -Mode $Mode -Cutoff (Get-Date).AddMonths(-$OlderThanMonths) -BatchSize $BatchSize -TimeoutSeconds $TimeoutSeconds
