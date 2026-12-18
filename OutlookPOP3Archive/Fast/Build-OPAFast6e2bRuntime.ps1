#requires -Version 5.1
# CI-only assembly. Import selected function definitions, never their script
# initializers or dot-sourced dependencies. SystemFolders also needs constants.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$dest=Join-Path $OutputDirectory 'Fast6e2bRuntime.ps1'
if(Test-Path -LiteralPath $dest){throw 'RuntimeAlreadyExists'}
$include=[ordered]@{
    '../Core/Archive/ArchiveGrouping.ps1'=@('Get-OPAArchiveGroupParts','Get-OPAArchiveTargetPath','Get-OPAARCH8c6FolderNames')
    'Fast2cCommon.ps1'=@('Get-Fast2cLocalPath','Assert-Fast2cHex')
    'Fast5bPerformance.ps1'=@('Invoke-Fast5bNative')
    'Fast5dHost.ps1'=@('Get-Fast5dRemainingMs','Wait-Fast5dTask','Read-Fast5dHeader','Close-Fast5dChannel')
    'Fast6c1HistoryRouting.ps1'=@('Release-Fast6c1Com')
    'Fast6cRouting.ps1'=@('Get-Fast6cRouteSegments','New-Fast6cRoutePlan')
    'Fast6c2Preparation.ps1'=@('New-Fast6c2AllocationPlan')
    'Fast6d1Metadata.ps1'=@('ConvertFrom-Fast6d1MetadataRow','New-Fast6d1MetadataAllocation','Get-Fast6d1MetadataSummary')
    'Fast6d3Live.ps1'=@('Open-Fast6d3Binary')
    'Fast6e1Pop3.ps1'=@('Get-Fast6e1SourceIdentity','Assert-Fast6e1SourceContext')
    'Fast6e1Parity.ps1'=@('Release-OPAComObject','Close-Fast1ParityContext','Get-Fast1ParityRequest')
    'Fast6e2Live.ps1'=@('Release-OPAFast6e2Com','Get-Fast6e2Context')
    'Fast6e2aDiagnostics.ps1'=@('Open-OPAFast6e2aSession')
}
$scriptText=[Text.StringBuilder]::new()
[void]$scriptText.AppendLine('#requires -Version 5.1')
[void]$scriptText.AppendLine([IO.File]::ReadAllText((Join-Path $PSScriptRoot '../Core/Archive/SystemFolders.ps1')))
foreach($file in $include.Keys){
    $tokens=$null;$parseErrors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $file),[ref]$tokens,[ref]$parseErrors)
    if($parseErrors.Count){throw "Parse failed $file"}
    foreach($wanted in $include[$file]){
        $defs=@($ast.EndBlock.Statements | Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $wanted})
        if($defs.Count -ne 1){throw "Expected one definition of $wanted"}
        [void]$scriptText.AppendLine($defs[0].Extent.Text)
    }
}
[IO.File]::WriteAllText($dest,$scriptText.ToString(),[Text.UTF8Encoding]::new($true))
