#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6c1HistoryRouting.ps1')
. (Join-Path $PSScriptRoot 'SafeReference/ArchiveGrouping.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast6c1HistoryRouting.ps1','Fast6c1Parity.ps1','Test-OPAFast6c1History.ps1','Invoke-OPAFast6c1Discovery.ps1','Test-OPAFast6c1Synthetic.ps1')){
    $p=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$folders=@([pscustomobject]@{Id='I';Name='Inbox';Path='\\Store\Inbox';Folder=$null})
$rows=@([pscustomobject]@{EntryID='a';FolderId='I';ArchiveDate=[datetime]'2020-01-01'},[pscustomobject]@{EntryID='b';FolderId='I';ArchiveDate=[datetime]'2021-01-01'})
$projection=[pscustomobject]@{ProjectedSetsMatch=$true;NativeProjectedPhase='Ordinary';NativeProjectedCandidates=1;NativeProjectedBatch=1}
$args6=@{SourcePst=(Join-Path ([IO.Path]::GetTempPath()) 'test.pst');Folders=$folders;Candidates=$rows;ArchiveParts=@();Cutoff=[datetime]'2025-01-01';BatchSize=500;ExcludedIds=@('a');Projection=$projection}
$plan=New-Fast6c1OrdinaryRoutePlan @args6
Check ($plan.Selected -eq 1 -and $plan.Groups[0].Items[0].EntryID -ceq 'b') 'excluded oldest candidate not planned'
$projection.NativeProjectedPhase='Retry';Reject {New-Fast6c1OrdinaryRoutePlan @args6} 'retry projection not silently authorized'
$projection.NativeProjectedPhase='Ordinary';$projection.ProjectedSetsMatch=$false
Reject {New-Fast6c1OrdinaryRoutePlan @args6} 'mismatch refused'
$projection.ProjectedSetsMatch=$true;$projection.NativeProjectedBatch=2
Reject {New-Fast6c1OrdinaryRoutePlan @args6} 'count mismatch refused'
function Folder($Name,$Store,$Id,$Children,[int]$Type=0){
    $collection=[pscustomobject]@{Count=@($Children).Count;Rows=@($Children)}
    $collection | Add-Member ScriptMethod Item {param($i) $this.Rows[$i-1]}
    [pscustomobject]@{Name=$Name;StoreID=$Store;EntryID=$Id;Folders=$collection;DefaultItemType=$Type}
}
$leaf=Folder 'Inbox' 'D' 'L' @()
$q=Folder 'Q1' 'D' 'Q' @($leaf)
$y=Folder '2021' 'D' 'Y' @($q)
$root=Folder 'Root' 'D' 'R' @($y)
Check ((Get-Fast6c1FolderState $root @('2021','Q1','Inbox') 'D') -ceq 'AttachedFolderObserved') 'existing exact folder observed'
Check ((Get-Fast6c1FolderState $root @('2021','Q2','Inbox') 'D') -ceq 'FolderMissing') 'missing folder not allocated'
Check ((Get-Fast6c1FolderState $root @('2021','Q1','Inbox') 'S') -ceq 'IdentityMismatch') 'wrong store blocked'
$leaf.DefaultItemType=1
Check ((Get-Fast6c1FolderState $root @('2021','Q1','Inbox') 'D') -ceq 'NotMailFolder') 'nonmail destination refused'
$c=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Test-OPAFast6c1History.ps1'))
Check ($c.Contains('$replayMatched -and $unclassified -eq 0') -and $c.Contains('-ExcludedIds @($excluded)')) 'proof gate and exact exclusion union'
Check ($c.Contains('OriginalHistoryNotAllowed') -and $c.Contains('RouteHistoryFiltered $false')) 'offline only default deny'
Write-Host "FAST6c1 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
