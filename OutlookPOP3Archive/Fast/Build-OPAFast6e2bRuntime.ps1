#requires -Version 5.1
# CI-only assembly. Import selected function definitions, never their script
# initializers or dot-sourced dependencies. SystemFolders also needs constants.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$OutputDirectory,[switch]$PilotOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$dest=Join-Path $OutputDirectory 'Fast6e2bRuntime.ps1'
if(-not $PilotOnly -and (Test-Path -LiteralPath $dest)){throw 'RuntimeAlreadyExists'}
$include=[ordered]@{
    '../Core/Archive/ArchiveGrouping.ps1'=@('Get-OPAArchiveGroupParts','Get-OPAArchiveTargetPath','Get-OPAARCH8c6FolderNames')
    'Fast2cCommon.ps1'=@('Get-Fast2cLocalPath','Assert-Fast2cHex')
    'Fast5bPerformance.ps1'=@('Invoke-Fast5bNative')
    'Fast5dHost.ps1'=@('Get-Fast5dRemainingMs','Wait-Fast5dTask','Read-Fast5dHeader','Close-Fast5dChannel')
    'Fast6c1HistoryRouting.ps1'=@('Release-Fast6c1Com')
    'Fast6cRouting.ps1'=@('Get-Fast6cRouteSegments','New-Fast6cRoutePlan')
    'Fast6c2Preparation.ps1'=@('New-Fast6c2AllocationPlan')
    'Fast6d1Metadata.ps1'=@('ConvertFrom-Fast6d1MetadataRow','New-Fast6d1MetadataAllocation','Get-Fast6d1MetadataSummary')
    'Fast6d3Live.ps1'=@('Open-Fast6d3Binary','Get-Fast6d3Store')
    'Fast6e1Pop3.ps1'=@('Get-Fast6e1SourceIdentity','Assert-Fast6e1SourceContext')
    'Fast6e1Parity.ps1'=@('Release-OPAComObject','Close-Fast1ParityContext','Get-Fast1ParityRequest')
    'Fast6e2Live.ps1'=@('Release-OPAFast6e2Com','Get-Fast6e2Context')
    'Fast6e2aDiagnostics.ps1'=@('Open-OPAFast6e2aSession')
}
# Keep all FastHistory support outside the original standalone runtime.
$indexInclude=[ordered]@{
    'Fast6cRouting.ps1'=@('Get-Fast6cArchiveInventory')
    'Fast2cCommon.ps1'=@('Get-Fast2cHash')
    'Fast3aRecovery.ps1'=@('ConvertTo-Fast3aInteger','Assert-Fast3aObservation')
    'Fast5Policy.ps1'=@('Read-Fast5Record','New-Fast5Request','ConvertFrom-Fast5Observation')
    'Fast5bPerformance.ps1'=@('ConvertFrom-Fast5bLifecycle')
    'Fast6e2Live.ps1'=@('Read-Fast6e2Observation')
    'Fast6d3Journal.ps1'=@('Get-Fast6d3GroupPaths')
    'Fast6eJournal.ps1'=@('ConvertTo-Fast6eStamp','Assert-Fast6eRetryEvidence','Add-Fast6eReceiptState')
    'Fast6e1Pop3.ps1'=@('Get-Fast6e1LeaseNames','Open-Fast6e1LiveLease','Close-Fast6e1LiveLease','Assert-Fast6e1LiveLease','Get-Fast6e1HistorySnapshot','Get-Fast6e1SnapshotHash','Get-Fast6e1DestinationBinding','Get-Fast6e1ArchiveWitness')
    'Fast6e1Transport.ps1'=@('Assert-Fast6e1Context','New-Fast6e1GroupRequest')
    'Fast6e2Fence.ps1'=@('Assert-Fast6e2Owner','Assert-Fast6e2Fence','Get-Fast6e2EnrolledOwner')
    'Fast6e2Ledger.ps1'=@('Convert-Fast6e2ClaimRequest','Get-Fast6e2Wire','Assert-Fast6e2Claim','New-Fast6e2LedgerState','Add-Fast6e2LedgerGroup','Read-Fast6e2Ledger')
}
function Write-OPAFastRuntime($Path,$Definitions,[bool]$SystemFolders){
    if(Test-Path -LiteralPath $Path){throw 'RuntimeAlreadyExists'}
    $scriptText=[Text.StringBuilder]::new()
    [void]$scriptText.AppendLine('#requires -Version 5.1')
    if($SystemFolders){[void]$scriptText.AppendLine([IO.File]::ReadAllText((Join-Path $PSScriptRoot '../Core/Archive/SystemFolders.ps1')))}
    foreach($file in $Definitions.Keys){
        $tokens=$null;$parseErrors=$null
        $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $file),[ref]$tokens,[ref]$parseErrors)
        if($parseErrors.Count){throw "Parse failed $file"}
        foreach($wanted in $Definitions[$file]){
            $defs=@($ast.EndBlock.Statements | Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $wanted})
            if($defs.Count -ne 1){throw "Expected one definition of $wanted"}
            [void]$scriptText.AppendLine($defs[0].Extent.Text)
        }
    }
    [IO.File]::WriteAllText($Path,$scriptText.ToString(),[Text.UTF8Encoding]::new($true))
}
if($PilotOnly){
    $pilot=[ordered]@{
        'Fast5Policy.ps1'=@('Write-Fast5Record')
        'Fast6d3Journal.ps1'=@('Open-Fast6d3RecoveryGuard','Write-Fast6d3Receipt')
        'Fast6eJournal.ps1'=@('Add-Fast6eRetryEvidence')
        'Fast6e2Ledger.ps1'=@('New-Fast6e2Claim')
        'Fast6e2Live.ps1'=@('New-Fast6e2Folders','Get-Fast6e2RouteContext','Confirm-Fast6e2Pending')
    }
    Write-OPAFastRuntime (Join-Path $OutputDirectory 'Fast6e2fRuntime.ps1') $pilot $false
    return
}
Write-OPAFastRuntime $dest $include $true
Write-OPAFastRuntime (Join-Path $OutputDirectory 'Fast6e2cRuntime.ps1') $indexInclude $false
