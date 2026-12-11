#requires -Version 5.1
[CmdletBinding()]param(
    [Parameter(Mandatory=$true)][string]$PilotRoot,
    [ValidateSet('Safe','Fast')][string]$RequestedMode='Fast'
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6aIntegration.ps1')
$watch=[Diagnostics.Stopwatch]::StartNew()
$root=$null;$snapshot=$null;$lease=$null;$backupLease=$null;$ledger=$null;$dir=$null
$journalBefore=$null;$metadataBefore=$null;$originalUnchanged=$false;$ledgerUnchanged=$false;$metadataUnchanged=$false
$status='Blocked';$stage='Preflight';$reason='Fast6aPreflight';$failureType=$null;$decision=$null
try{
    $root=Get-Fast2cLocalPath $PilotRoot $true
    if([IO.Path]::GetFileName($root) -cnotmatch '^OPA-FAST2C-[a-f0-9]{32}$'){throw 'PilotRootName'}
    if(Test-Path -LiteralPath (Join-Path $root 'OutlookPOP3Archive-Transactions')){throw 'GroupSafeHistory'}
    $leasePath=Get-Fast2cLocalPath (Join-Path $root 'Fast2c.pilot.lease')
    $lease=[IO.FileStream]::new($leasePath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
    $snapshot=Read-Fast3aSnapshot $root
    $state=Get-Fast3aJournalState -Records $snapshot.Records -Root $root
    if($state.JournalStatus -cne 'RecordedComplete'){throw 'GroupRequiresCompletedOriginalPilot'}
    $backup=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.backup.pst')
    $backupLease=[IO.FileStream]::new($backup,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    if($backupLease.Length -ne $state.Backup.Length){throw 'GroupBackupLength'}
    $dir=Get-Fast2cLocalPath (Join-Path $root 'Fast3b') $true
    $stage='ReplayLedger'
    $journalBefore=Get-Fast5iLedgerDigest $dir
    $metadataBefore=Get-Fast5cJournalMetadata $dir
    $ledger=Get-Fast6aLedger $dir $snapshot $state
    if($null -eq $ledger -or -not $ledger.Fast5Present -or -not $ledger.ReceiptProvenanceReplayValidated){throw 'Fast6aLedgerUnvalidated'}
    $stage='ModePolicy'
    # Pilot lease is NOT a compatible live shared Safe/Fast lease.
    $decision=Get-Fast6aModeDecision -RequestedMode $RequestedMode -HistoryValidated $true -FastHistoryPresent $true -FastPending ($null -ne $ledger.Pending) -SharedLeaseHeld $false -PersistentFenceProven $false
    $stage='EvidenceReadback'
    $originalUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root
    $ledgerUnchanged=(Get-Fast5iLedgerDigest $dir) -ceq $journalBefore
    $metadataUnchanged=(Get-Fast5cJournalMetadata $dir) -ceq $metadataBefore
    if(-not $originalUnchanged -or -not $ledgerUnchanged -or -not $metadataUnchanged){throw 'Fast6aEvidenceChanged'}
    $status='PreflightCompleted';$stage='Completed';$reason='ReplayValidatedWriterStillBlocked'
}catch{
    $failureType=$_.Exception.GetType().Name;$reason='Fast6aFailure'
    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
    if($null -ne $snapshot){try{$originalUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root}catch{$originalUnchanged=$false}}
    if($null -ne $journalBefore){try{$ledgerUnchanged=(Get-Fast5iLedgerDigest $dir) -ceq $journalBefore}catch{$ledgerUnchanged=$false}}
    if($null -ne $metadataBefore){try{$metadataUnchanged=(Get-Fast5cJournalMetadata $dir) -ceq $metadataBefore}catch{$metadataUnchanged=$false}}
}finally{
    if($backupLease){$backupLease.Dispose()};Close-Fast3aSnapshot $snapshot;if($lease){$lease.Dispose()}
}
$watch.Stop()
[pscustomobject][ordered]@{
    Schema='OPA.Fast6a.Preflight.1';Status=$status;Reason=$reason;Stage=$stage;FailureType=$failureType
    RequestedMode=$RequestedMode;ModeDecision='Blocked';ModeDecisionReason=$(if($decision){$decision.Reason}else{'PreflightUnvalidated'})
    ReceiptProvenanceReplayValidated=($status -ceq 'PreflightCompleted' -and $ledger.ReceiptProvenanceReplayValidated)
    LegacyReceiptCount=$(if($ledger){$ledger.LegacyReceiptCount}else{0})
    IndependentReceiptCount=$(if($ledger){$ledger.IndependentReceiptCount}else{0})
    HostReceiptCount=$(if($ledger){$ledger.HostReceiptCount}else{0})
    GroupsCompletedTotal=$(if($ledger){$ledger.Completed}else{0});MovedObservedTotal=$(if($ledger){$ledger.Moved}else{0})
    PendingGroup=$(if($ledger -and $ledger.Pending){$ledger.Pending.Record.Sequence}else{$null})
    OriginalSnapshotUnchanged=$originalUnchanged;LedgerContentUnchanged=$ledgerUnchanged;LedgerMetadataUnchanged=$metadataUnchanged
    TotalMs=[Math]::Round($watch.Elapsed.TotalMilliseconds,2);PilotLeaseAcquired=($null -ne $lease);SharedLeaseHeld=$false;PersistentLegacyWriterFenceProven=$false
    NativeProcesses=0;MoveInvocations=0;WriterPermit=$false;JournalWrites=0;ProductionReady=$false
}
