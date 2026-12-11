#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast5iAudit.ps1')
# Pure policy decision, NOT a live writer authorization. Inputs in a future
# controller must be derived under the actual shared leases and persisted fence.
function Get-Fast6aModeDecision {
    param(
        [ValidateSet('Safe','Fast')][string]$RequestedMode='Safe',
        [bool]$HistoryValidated=$false,[bool]$SharedLeaseHeld=$false,
        [bool]$PersistentFenceProven=$false,[bool]$TransitionValidated=$false,
        [bool]$SafePending=$false,[bool]$FastPending=$false,
        [bool]$SafeHistoryPresent=$false,[bool]$FastHistoryPresent=$false
    )
    $action='Blocked';$reason='HistoryUnvalidated'
    if($SafePending -and $FastPending){$reason='ConflictingPendingOwners'}
    elseif(-not $HistoryValidated){$reason='HistoryUnvalidated'}
    elseif(-not $SharedLeaseHeld){$reason='SharedLeaseNotHeld'}
    elseif(-not $PersistentFenceProven){$reason='PersistentWriterFenceUnproven'}
    elseif($SafePending){$action='RecoverSafe';$reason='SafePendingOwnsScope'}
    elseif($FastPending){$action='RecoverFast';$reason='FastPendingOwnsScope'}
    elseif(-not $TransitionValidated -and (($RequestedMode -eq 'Fast' -and $SafeHistoryPresent) -or ($RequestedMode -eq 'Safe' -and $FastHistoryPresent))){$reason='ModeTransitionUnvalidated'}
    else{$action='Plan'+$RequestedMode;$reason='PolicyPreconditionsSatisfied'}
    [pscustomobject]@{RequestedMode=$RequestedMode;Action=$action;Reason=$reason;WriterPermit=$false;ProductionReady=$false}
}
function Get-Fast6aReceiptSource($Receipt){
    $r=$Receipt.Record
    $hostFields=@('HostPreObservation','HostShutdown','HostReceiptConsent','HostReceiptStage')
    $present=@($hostFields | Where-Object {$null -ne $r.PSObject.Properties[$_]})
    if($null -eq $r.PSObject.Properties['ObservationSource']){
        if($present.Count -ne 0){throw 'Fast6aOrphanHostProvenance'}
        return 'Legacy'
    }
    if($r.ObservationSource -isnot [string]){throw 'Fast6aUnknownReceiptSource'}
    switch -CaseSensitive ($r.ObservationSource){
        'IndependentProcess'{if($present.Count -ne 0){throw 'Fast6aOrphanHostProvenance'};return 'IndependentProcess'}
        'ReusableHost'{if($present.Count -ne $hostFields.Count){throw 'Fast6aIncompleteHostProvenance'};return 'ReusableHost'}
        default{throw 'Fast6aUnknownReceiptSource'}
    }
}
function Assert-Fast6aHostReceipt($Intent,$Returned,$Receipt,$PreviousIntent,$PreviousReceipt){
    if((Get-Fast6aReceiptSource $Receipt) -cne 'ReusableHost' -or (Get-Fast6aReceiptSource $PreviousReceipt) -cne 'IndependentProcess'){throw 'Fast6aHostCalibration'}
    if($Intent.Record.RunId -cnotmatch '^[a-f0-9]{32}$' -or $Intent.Record.RunId -cne $PreviousIntent.Record.RunId -or $PreviousIntent.Record.Sequence -ne ($Intent.Record.Sequence-1)){throw 'Fast6aHostRunCorrelation'}
    Assert-Fast3aContextEqual $PreviousIntent.Record.Context $Intent.Record.Context
    Assert-Fast5iReceipt $Intent $Returned $Receipt $PreviousReceipt
}
function Get-Fast6aLedger([string]$Directory,$Snapshot,$State){
    $ledger=Get-Fast5Ledger $Directory $Snapshot $State
    if($null -eq $ledger){return $null}
    $legacy=0;$independent=0;$hostCount=0;$previousIntent=$null;$previousReceipt=$null
    for($n=1;$n -le $ledger.Completed;$n++){
        $intent=Read-Fast5Record (Get-Fast3bPath $Directory $n 'intent')
        $receipt=Read-Fast5Record (Get-Fast3bPath $Directory $n 'receipt')
        $source=Get-Fast6aReceiptSource $receipt
        switch -CaseSensitive ($source){
            'Legacy'{$legacy++}
            'IndependentProcess'{$independent++}
            'ReusableHost'{
                if($null -eq $previousIntent -or $null -eq $previousReceipt){throw 'Fast6aMissingCalibration'}
                $returned=Read-Fast5Record (Get-Fast3bPath $Directory $n 'return')
                Assert-Fast6aHostReceipt $intent $returned $receipt $previousIntent $previousReceipt
                $hostCount++
            }
        }
        $previousIntent=$intent;$previousReceipt=$receipt
    }
    $ledger | Add-Member NoteProperty LegacyReceiptCount $legacy
    $ledger | Add-Member NoteProperty IndependentReceiptCount $independent
    $ledger | Add-Member NoteProperty HostReceiptCount $hostCount
    $ledger | Add-Member NoteProperty ReceiptProvenanceReplayValidated ($legacy+$independent+$hostCount -eq $ledger.Completed)
    return $ledger
}
