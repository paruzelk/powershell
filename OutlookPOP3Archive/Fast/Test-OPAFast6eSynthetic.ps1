#requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$SafeSourcePath,[Parameter(Mandatory=$true)][string]$GuardedOutput)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6eShared.ps1')
. (Join-Path $PSScriptRoot 'Fast6eHistoryRouting.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$bad=$false;try{[void](& $Action)}catch{$bad=$true};Check $bad $Name}
foreach($name in @('Fast6eSafeGuard.ps1','Fast6eShared.ps1','Fast6eJournal.ps1','Fast6eHistoryRouting.ps1','Invoke-OPAFast6ePilot.ps1','Test-OPAFast6eHistory.ps1','Fast6eParity.ps1','Invoke-OPAFast6eDiscovery.ps1','Test-OPAFast6eSynthetic.ps1')){
    $path=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($path);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$source=[IO.File]::ReadAllText($SafeSourcePath)
$guard=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Fast6eSafeGuard.ps1'))
$candidate=New-Fast6eGuardedSafeSource $source $guard
$tok=$null;$err=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($candidate,[ref]$tok,[ref]$err)
Check (@($err).Count -eq 0) 'generated real Safe writer AST'
Check ($candidate.IndexOf('Assert-OPAFast6eSafeAdmission -Directory $dir') -gt $candidate.IndexOf("'ARCH4.lease'") -and $candidate.IndexOf('Assert-OPAFast6eSafeAdmission -Directory $dir') -lt $candidate.IndexOf('$proc=Get-OPAARCH4OutlookProcess')) 'guard inside original critical section'
[IO.File]::WriteAllText($GuardedOutput,$candidate,[Text.UTF8Encoding]::new($true))
$root=Join-Path ([IO.Path]::GetTempPath()) ('OPA-FAST6D3-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$lease=$null
try{
    $lease=Open-Fast6eSharedLease $root
    Reject {Open-Fast6eSharedLease $root} 'shared leases exclusive'
    $session=[pscustomobject]@{Context=[pscustomobject]@{Store='0101';Root='0102';ProfileHex='0103'}}
    $manifest=[pscustomobject]@{Hash=('A'*64)}
    Assert-OPAFast6eSafeAdmission -Directory $lease.Directory
    Check $true 'unowned scope admits integrated Safe guard'
    $owner=Register-Fast6eOwner $lease $session $manifest
    Check ($owner.Record.Mode -ceq 'Fast') 'durable common owner'
    Reject {Assert-OPAFast6eSafeAdmission -Directory $lease.Directory} 'integrated Safe guard refuses Fast owner'
    Close-Fast6eSharedLease $lease;$lease=$null
    $lease=Open-Fast6eSharedLease $root
    $again=Register-Fast6eOwner $lease $session $manifest
    Check ($again.Hash -ceq $owner.Hash) 'persistent owner across lease reopen'
    $session.Context.Root='0104'
    Reject {Register-Fast6eOwner $lease $session $manifest} 'foreign root rejected'
    $session.Context.Root='0102'
    [IO.File]::WriteAllText((Join-Path $lease.Directory 'ARCH4.pending'),'fixture')
    Reject {Register-Fast6eOwner $lease $session $manifest} 'Safe pending blocks Fast'
    Remove-Item -LiteralPath (Join-Path $lease.Directory 'ARCH4.pending')
    $now=[datetimeoffset]::UtcNow
    $ids=@{AA01=$true;AA02=$true};$keys=@{BB01=$true;BB02=$true}
    $last=@{AA01=[pscustomobject]@{SearchKey='BB01';Disposition='NotMovedObserved';IntentHash=('C'*64);Time=$now.AddMinutes(-31)};AA02=[pscustomobject]@{SearchKey='BB02';Disposition='MovedObserved';IntentHash=('D'*64);Time=$now.AddMinutes(-31)}}
    $ledger=[pscustomobject]@{Ids=$ids;Keys=$keys;Last=$last}
    $scan=[pscustomobject]@{Candidates=@([pscustomobject]@{EntryID='AA01'},[pscustomobject]@{EntryID='AA02'},[pscustomobject]@{EntryID='AA03'});Metadata=@{AA01=[pscustomobject]@{SearchKey='BB01'};AA02=[pscustomobject]@{SearchKey='BB02'};AA03=[pscustomobject]@{SearchKey='BB03'}}}
    $selection=Get-Fast6eSelection $scan $ledger $now
    Check ($selection.Ordinary.Count -eq 1 -and $selection.Retry.Count -eq 1 -and $selection.HistoricalExcluded -eq 1) 'ordinary and known nonmove retry only'
    $claim=[pscustomobject]@{Items=@([pscustomobject]@{EntryId='AA01';SearchKey='BB01'})}
    Add-Fast6eRetryEvidence $claim $ledger $now
    Check ($claim.RetryOf.Count -eq 1 -and $claim.RetryOf[0].PriorIntentHash -ceq ('C'*64)) 'exact prior intent retry link'
    $last.AA01.Time=$now.AddMinutes(-1)
    Reject {Assert-Fast6eRetryEvidence $claim $ids $keys $last} 'cooldown enforced during replay'
    $selection=Get-Fast6eSelection $scan $ledger $now
    Check ($selection.Retry.Count -eq 0 -and $selection.Cooldown -eq 1) 'cooldown selection'
    $last.AA01.Time=$now.AddMinutes(-31);$last.AA01.Disposition='MovedObserved'
    Reject {Assert-Fast6eRetryEvidence $claim $ids $keys $last} 'confirmed moved never retried'
    $last.AA01.Disposition='NotMovedObserved';$claim.RetryOf[0].PriorIntentHash=('E'*64)
    Reject {Assert-Fast6eRetryEvidence $claim $ids $keys $last} 'wrong prior intent rejected'
}finally{Close-Fast6eSharedLease $lease;Remove-Item -LiteralPath $root -Recurse -Force}
Write-Host "FAST6e PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
