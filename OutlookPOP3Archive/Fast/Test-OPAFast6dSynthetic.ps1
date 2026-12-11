#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6dController.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast6dController.ps1','Test-OPAFast6dSynthetic.ps1')){
    $p=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
function New-FixturePlan([int]$Start,[int]$Count){
    $items=@(for($i=$Start;$i -lt $Start+$Count;$i++){[pscustomobject]@{EntryID=('SIM-E'+$i);CorrelationId=('SIM-C'+$i);FolderId='SIM-IN';ArchiveDate=[datetime]'2026-04-01'}})
    $source=Join-Path ([IO.Path]::GetTempPath()) 'fixture.pst'
    $path=Join-Path ([IO.Path]::GetDirectoryName($source)) 'fixture.Archive-2026.pst'
    $logical=[pscustomobject]@{Selected=$Count;Groups=@([pscustomobject]@{Year=2026;Quarter='Q2';SourceFolderId='SIM-IN';TargetSegments=@('2026','Q2','Inbox');Items=$items})}
    $growth=@{};foreach($item in $items){$growth[$item.EntryID]=1024}
    $allocation=New-Fast6c2AllocationPlan -SourcePst $source -RoutePlan $logical -GrowthByEntryId $growth -FreeBytes 10GB
    $bindings=@{}
    $g=$allocation.Groups[0]
    $key=$g.ArchivePst+'|'+$g.SourceFolderId+'|'+(@($g.TargetSegments | ForEach-Object {([string]$_.Length)+':'+$_}) -join '|')
    $bindings[$key]=[pscustomobject]@{State='FolderBound';StoreId='SIM-ARCH';FolderId='SIM-Q2';WriterPermit=$false}
    New-Fast6dBoundPlan $allocation $bindings 'SIM-SOURCE' ([datetime]'2026-10-01')
}
function New-Root {
    $dir=Join-Path ([IO.Path]::GetTempPath()) ('OPA-FAST6B-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($dir);$dir
}
$plans=@((New-FixturePlan 1 500),(New-FixturePlan 501 500),(New-FixturePlan 1001 17))
Check ($plans[0].Selected -eq 500 -and $plans[2].Selected -eq 17) 'bound allocation 500 500 17'
$dir=New-Root;$lease=$null
try{
    $lease=Open-Fast6bFixtureLease $dir
    Reject {Initialize-Fast6dFixtureRun $lease @($plans[0],$plans[0])} 'cross-batch duplicate rejected'
    $null=Initialize-Fast6dFixtureRun $lease $plans -NotMovedIds @('SIM-E501')
    $a=Invoke-Fast6dFixtureRun $lease -Interrupt AfterProvider
    Check ($a.Status -ceq 'SimulatedInterruption' -and $a.SimulatedMoveCalls -eq 1 -and $a.Unknown -eq 500 -and $a.FixtureOwnerState -ceq 'FastPending') 'durable claim interruption after simulated provider'
    Reject {Assert-OPAIntegratedSafeAdmission -Directory $dir} 'integrated Safe blocked during pending'
    Close-Fast6bFixtureLease $lease;$lease=Open-Fast6bFixtureLease $dir
    $b=Invoke-Fast6dFixtureRun $lease -MaxBatches 1
    Check ($b.RecoveredGroups -eq 1 -and $b.SimulatedMoveCalls -eq 0 -and $b.MovedObserved -eq 500 -and $b.Status -ceq 'BatchLimitReached') 'resume observes before any new provider call'
    $c=Invoke-Fast6dFixtureRun $lease
    Check ($c.Status -ceq 'AllBatchesCompleted' -and $c.BatchesCompletedTotal -eq 3 -and $c.SimulatedMoveCalls -eq 2) 'unlimited continuation'
    Check ($c.MovedObserved -eq 1016 -and $c.NotMovedObserved -eq 1 -and $c.Unknown -eq 0 -and $c.SelectedTotal -eq 1017) 'known nonmove continues other batches'
    Check ($c.FixtureOwnerState -ceq 'FastSettled') 'owner settled only after all batches'
    Close-Fast6bFixtureLease $lease;$lease=Open-Fast6bFixtureLease $dir
    $d=Invoke-Fast6dFixtureRun $lease
    Check ($d.SimulatedMoveCalls -eq 0 -and $d.MovedObserved -eq 1016 -and $d.BatchesCompletedThisRun -eq 0) 'settled replay idempotent'
    Reject {Assert-OPAIntegratedSafeAdmission -Directory $dir} 'owner still fences integrated Safe'
    Check (-not $d.WriterPermit -and $d.MoveInvocations -eq 0) 'no live writer'
}finally{Close-Fast6bFixtureLease $lease;Remove-Item -LiteralPath $dir -Recurse -Force}
$dir=New-Root;$lease=$null
try{
    $lease=Open-Fast6bFixtureLease $dir
    $null=Initialize-Fast6dFixtureRun $lease @((New-FixturePlan 1 3),(New-FixturePlan 4 2))
    $a=Invoke-Fast6dFixtureRun $lease -Interrupt AfterIntent
    Check ($a.SimulatedMoveCalls -eq 0 -and $a.Unknown -eq 3) 'interrupt before provider'
    Close-Fast6bFixtureLease $lease;$lease=Open-Fast6bFixtureLease $dir
    $b=Invoke-Fast6dFixtureRun $lease
    Check ($b.NotMovedObserved -eq 3 -and $b.MovedObserved -eq 2 -and $b.RecoveredGroups -eq 1 -and $b.SimulatedMoveCalls -eq 1) 'observe no effect and continue no repeat'
}finally{Close-Fast6bFixtureLease $lease;Remove-Item -LiteralPath $dir -Recurse -Force}
$dir=New-Root;$lease=$null
try{
    $lease=Open-Fast6bFixtureLease $dir
    $null=Initialize-Fast6dFixtureRun $lease @((New-FixturePlan 1 3),(New-FixturePlan 4 2)) -UnknownIds @('SIM-E2')
    $a=Invoke-Fast6dFixtureRun $lease
    Check ($a.Status -ceq 'RecoveryBlockedUnknown' -and $a.Unknown -eq 1 -and $a.SimulatedMoveCalls -eq 1 -and $a.FixtureOwnerState -ceq 'FastPending') 'unknown outcome blocks next batch'
    Close-Fast6bFixtureLease $lease;$lease=Open-Fast6bFixtureLease $dir
    $b=Invoke-Fast6dFixtureRun $lease
    Check ($b.Status -ceq 'RecoveryBlockedUnknown' -and $b.SimulatedMoveCalls -eq 0) 'unknown never blindly repeated'
    $pp=Join-Path (Get-Fast6dFixturePaths $lease 1).Provider 'G0001.provider.synthetic.json'
    [IO.File]::WriteAllText($pp,'{}')
    Reject {Invoke-Fast6dFixtureRun $lease} 'corrupt provider evidence fails closed'
}finally{Close-Fast6bFixtureLease $lease;Remove-Item -LiteralPath $dir -Recurse -Force}
Write-Host "FAST6d PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
[pscustomobject]@{Schema='OPA.Fast6d.Synthetic.1';Status='SyntheticTestsPassed';Checks=$passed;MultiBatchFixtureProven=$true;RecoveryFixtureProven=$true;PersistentLegacyWriterFenceProven=$false;MoveInvocations=0;WriterPermit=$false;ProductionReady=$false}
