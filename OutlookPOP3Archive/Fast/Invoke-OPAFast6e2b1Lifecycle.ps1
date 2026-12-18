#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][switch]$ConfirmTestPst,
    [ValidateRange(5,300)][int]$TimeoutSeconds=180,
    [switch]$SharedFirst
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6e2bRuntime.ps1')
. (Join-Path $PSScriptRoot 'Fast6e2bStandalone.ps1')
. (Join-Path $PSScriptRoot 'Fast6e2b1Lifecycle.ps1')
Invoke-OPAFast6e2b1Comparison -SourcePst $SourcePst -ProfileName $ProfileName -TestConfirmed ([bool]$ConfirmTestPst) -TimeoutSeconds $TimeoutSeconds -SharedFirst ([bool]$SharedFirst)
