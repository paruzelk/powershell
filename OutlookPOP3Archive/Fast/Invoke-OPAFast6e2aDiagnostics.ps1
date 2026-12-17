#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][switch]$ConfirmTestPst,
    [ValidateRange(1,120)][int]$OlderThanMonths=12,
    [ValidateRange(1,500)][int]$BatchSize=500,
    [ValidateRange(5,120)][int]$TimeoutSeconds=120,
    [ValidateRange(1,5)][int]$MaxAttempts=3,
    [ValidateRange(0,60)][int]$RetryDelaySeconds=5,
    [ValidateSet('All','FastOnly','HistoryOnly','Integrated')][string]$Mode='All'
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6e2aDiagnostics.ps1')
$cutoff=(Get-Date).AddMonths(-$OlderThanMonths)
$modes=if($Mode -eq 'All'){@('FastOnly','HistoryOnly','Integrated')}else{$Mode}
foreach($case in $modes){
    Write-Verbose "FAST6e2a $case"
    Invoke-OPAFast6e2aMode $case $SourcePst $ProfileName $ConfirmTestPst $cutoff $BatchSize $TimeoutSeconds $MaxAttempts $RetryDelaySeconds
}
