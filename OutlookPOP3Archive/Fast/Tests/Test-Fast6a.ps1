#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast6aIntegration.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast6aIntegration.ps1','Invoke-OPAFast6aPreflight.ps1','Tests/Test-Fast6a.ps1')){
    $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$ready=@{HistoryValidated=$true;SharedLeaseHeld=$true;PersistentFenceProven=$true}
Check ((Get-Fast6aModeDecision).Reason -ceq 'HistoryUnvalidated') 'default blocked'
Check ((Get-Fast6aModeDecision -SafePending $true -FastPending $true).Reason -ceq 'ConflictingPendingOwners') 'dual pending blocked'
Check ((Get-Fast6aModeDecision -HistoryValidated $true).Reason -ceq 'SharedLeaseNotHeld') 'missing shared lease blocked'
Check ((Get-Fast6aModeDecision -HistoryValidated $true -SharedLeaseHeld $true).Reason -ceq 'PersistentWriterFenceUnproven') 'transient lease alone insufficient'
Check ((Get-Fast6aModeDecision @ready -RequestedMode Fast -SafePending $true).Action -ceq 'RecoverSafe') 'safe pending takes precedence'
Check ((Get-Fast6aModeDecision @ready -RequestedMode Safe -FastPending $true).Action -ceq 'RecoverFast') 'fast pending takes precedence'
Check ((Get-Fast6aModeDecision @ready -RequestedMode Fast -SafeHistoryPresent $true).Action -ceq 'Blocked') 'safe to fast requires transition'
Check ((Get-Fast6aModeDecision @ready -RequestedMode Safe -FastHistoryPresent $true).Action -ceq 'Blocked') 'fast to safe requires transition'
Check ((Get-Fast6aModeDecision @ready -RequestedMode Fast -SafeHistoryPresent $true -TransitionValidated $true).Action -ceq 'PlanFast') 'validated transition plans only'
Check ((Get-Fast6aModeDecision @ready -RequestedMode Safe).Action -ceq 'PlanSafe') 'safe planning decision'
Check (-not (Get-Fast6aModeDecision @ready -RequestedMode Fast).WriterPermit) 'pure policy never grants writer'
function Receipt($r){[pscustomobject]@{Record=[pscustomobject]$r}}
Check ((Get-Fast6aReceiptSource (Receipt @{Kind='Normal'})) -ceq 'Legacy') 'legacy receipt unchanged'
Check ((Get-Fast6aReceiptSource (Receipt @{ObservationSource='IndependentProcess'})) -ceq 'IndependentProcess') 'independent receipt classified'
$hostRecord=@{ObservationSource='ReusableHost';HostPreObservation=@{};HostShutdown=@{};HostReceiptConsent=$true;HostReceiptStage='FAST5h'}
Check ((Get-Fast6aReceiptSource (Receipt $hostRecord)) -ceq 'ReusableHost') 'host provenance classified'
Reject {Get-Fast6aReceiptSource (Receipt @{ObservationSource='Other'})} 'unknown source rejected'
Reject {Get-Fast6aReceiptSource (Receipt @{HostReceiptConsent=$true})} 'orphan provenance rejected'
Reject {Get-Fast6aReceiptSource (Receipt @{ObservationSource='IndependentProcess';HostShutdown=@{}})} 'independent with host fields rejected'
Reject {Get-Fast6aReceiptSource (Receipt @{ObservationSource='ReusableHost'})} 'incomplete host provenance rejected'
Reject {Assert-Fast6aHostReceipt (Receipt @{RunId='a'*32}) $null (Receipt $hostRecord) (Receipt @{RunId='b'*32}) (Receipt @{ObservationSource='IndependentProcess'})} 'cross-run calibration rejected'
$c=[IO.File]::ReadAllText((Join-Path (Split-Path $PSScriptRoot -Parent) 'Invoke-OPAFast6aPreflight.ps1'))
Check ($c.Contains('Get-Fast6aLedger') -and $c.Contains('Get-Fast6aModeDecision')) 'preflight invokes replay and policy'
Check ($c.Contains('-SharedLeaseHeld $false -PersistentFenceProven $false') -and $c.Contains("ModeDecision='Blocked'")) 'pilot not a live shared fence'
Check ($c.Contains('NativeProcesses=0;MoveInvocations=0;WriterPermit=$false;JournalWrites=0') -and -not $c.Contains('Write-Fast5Record')) 'no native process or writes'
# Exercise the actual replay loop in a child scope with synthetic readers.
& {
    function Get-Fast5Ledger { [pscustomobject]@{Completed=3} }
    function Get-Fast3bPath($Directory,$Sequence,$Kind){ "$Sequence.$Kind" }
    function Read-Fast5Record($Path){
        $parts=$Path.Split('.');$n=[int]$parts[0]
        if($parts[1] -ceq 'intent'){return (Receipt @{Sequence=$n})}
        if($parts[1] -ceq 'return'){return (Receipt @{Sequence=$n})}
        if($n -eq 1){return (Receipt @{Kind='Normal'})}
        if($n -eq 2){return (Receipt @{ObservationSource='IndependentProcess'})}
        return (Receipt $hostRecord)
    }
    function Assert-Fast6aHostReceipt($Intent,$Returned,$Receipt,$PreviousIntent,$PreviousReceipt){
        if($Intent.Record.Sequence -ne 3 -or $PreviousIntent.Record.Sequence -ne 2 -or $Returned.Record.Sequence -ne 3){throw 'FixtureReplayCorrelation'}
    }
    $replay=Get-Fast6aLedger 'synthetic' $null $null
    Check ($replay.ReceiptProvenanceReplayValidated -and $replay.LegacyReceiptCount -eq 1 -and $replay.IndependentReceiptCount -eq 1 -and $replay.HostReceiptCount -eq 1) 'actual replay loop counts all sources'
}
Write-Host "FAST6a PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
