# FAST1g offline evidence audit. No Outlook, PST open, cache writes, or writer.
function Get-Fast1gEntryCategory {
    param([string]$Name,[bool]$Directory)
    if($Directory){
        if($Name -cmatch '^ARCH7d-run-[a-f0-9]{32}$'){return 'AuxiliarySupervisorRun'}
        return 'UnclassifiedDirectory'
    }
    if($Name -ceq 'ARCH7d.supervisor.lease'){return 'SupervisorLease'}
    if($Name -cmatch '^ARCH8c6-recheck-[a-f0-9]{32}\.jsonl$'){return 'AuxiliaryHeldReview'}
    if($Name -ceq 'DuplicateIndex.ARCH8e4b.cache.bin'){return 'DerivedIndexCache'}
    if($Name -cmatch '^ARCH8e3-proof-(Deferred|Held)-\d{8}-\d{6}-[a-f0-9]{8}\.cache$'){return 'DerivedProofMemo'}
    if($Name -cmatch '^[a-f0-9]{32}\.(stdout|stderr)\.log$'){return 'AuxiliaryWorkerLog'}
    return 'UnclassifiedFile'
}
function Invoke-Fast1gReplay {
    param([string]$Directory,[string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,
          [hashtable]$Checkpoints,[hashtable]$Index,[hashtable]$Inventory,
          [AllowEmptyCollection()][string[]]$StructuralExclusions,[hashtable]$Meter)
    . (Join-Path $PSScriptRoot 'Fast1SafeHistoryPolicy.ps1')
    . (Join-Path $PSScriptRoot 'Fast1OriginalProofReaders.ps1')
    $txs=@{};$states=@{};$stepRows=@{}
    # Deliberately replace only the disk/context adapters. Original validators
    # see the persisted original source path, and a checkpoint Path on the COPY.
    function Get-OPAArchiveTransaction {
        param([string]$SourcePst,[string]$TransactionId)
        if($SourcePst -ine $replaySource -or -not $txs.ContainsKey($TransactionId)){throw 'ReplayTransactionScope'}
        return $txs[$TransactionId]
    }
    function Get-OPAARCH4ReturnedFromDisk {
        param($Transaction,[string]$SourceStoreId,[switch]$AllowIndeterminateItem,[switch]$IncludeSteps)
        $id=[string]$Transaction.TransactionId
        if($SourceStoreId -ine $replayStore -or -not $states.ContainsKey($id) -or $Transaction.Path -ine $txs[$id].Path){throw 'ReplayStateScope'}
        $state=$states[$id]
        if(-not $AllowIndeterminateItem -and @($state.IndeterminateRows).Count -gt 0){throw 'ReplayIndeterminate'}
        if($IncludeSteps){$state | Add-Member NoteProperty DiskSteps $stepRows[$id] -Force}
        return $state
    }
    $replaySource=$SourcePst;$replayStore=$SourceStoreId
    $good=0;$failed=0;$foreign=0;$verified=0;$held=0;$unknown=0;$deferred=0;$eventsChecked=0
    $errors=@{};$stage='Checkpoint'
    foreach($id in @($Checkpoints.Keys | Sort-Object)){
        if($Checkpoints[$id].SourcePst -ine $SourcePst){$foreign++;continue}
        try{
            $stage='Checkpoint'
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ProofReplayMs 'Checkpoint'}
            $path=Join-Path $Directory ($id+'.json')
            $cp=Read-Object (TextFile ($id+'.json'))
            if($cp.Status -cne 'Completed' -or [int]$cp.Limit -notin (1..500) -or [int]$cp.Planned -lt 0 -or [int]$cp.Planned -gt [int]$cp.Limit){throw 'ReplayCheckpointBounds'}
            $tx=[pscustomobject]@{TransactionId=$id;Path=$path;State=$cp}
            $txs[$id]=$tx
            $stage='StepJournal'
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ProofReplayMs 'StepJournal'}
            $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx))
            $stepRows[$id]=$steps
            $stage='OperationEnvelope'
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ProofReplayMs 'OperationEnvelope'}
            $ops=@()
            if($Inventory.ContainsKey($id+'.arch4.operations.jsonl')){
                $journal=Read-OPAOperationJournal -Path (Get-OPAARCH4OperationPath -Transaction $tx)
                if($journal.TrailingPartial){throw 'ReplayPartialOperation'}
                $ops=@($journal.Events)
            }
            $stage='OriginalReturnedState'
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ProofReplayMs 'OriginalReturnedState'}
            $state=Get-OPAARCH4ReturnedState -Transaction $tx -Steps $steps -Events $ops -SourceStoreId $SourceStoreId -AllowIndeterminateItem
            $states[$id]=$state
            $stage='OriginalCompletion'
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ProofReplayMs 'OriginalCompletion'}
            $heldRows=@(Get-OPAARCH8a3StateHeldRows -State $state)
            $unknownRows=@(Get-OPAARCH8c3UnknownRows -State $state)
            $commitRows=@($state.Rows | Where-Object {$_.SourceEntryId -notin @($heldRows | ForEach-Object {$_.SourceEntryId})})
            if($state.Reconciled -ne $commitRows.Count -or [int]$cp.Verified -ne $commitRows.Count -or [int]$cp.Executed -ne $state.Returned){throw 'ReplayCompletionCount'}
            if(@($steps | Where-Object {$_.Step -ceq 'ARCH7c Recovery Verified'}).Count -gt 0 -or $state.AwaitingRestart){
                $review=Get-OPAARCH7cInterruptedReview -Transaction $tx -State $state -Steps $steps -ConfirmDevLongArchive
                if(-not $state.AwaitingRestart -and -not $review.RecoveryMarkerPresent){throw 'ReplayRecoveryMarker'}
                if(($heldRows.Count+$unknownRows.Count) -gt 0 -and -not $review.RecoveryMarkerPresent){throw 'ReplayHeldMarker'}
                $skipRows=@(Get-OPAARCH6DeferredProof -Transaction $tx -SourceStoreId $SourceStoreId)
            }elseif(@($steps | Where-Object {$_.Step -ceq 'ARCH6f3c1 Interrupted Batch Verified'}).Count -eq 1){
                $review=Assert-OPAARCH6InterruptedState -Transaction $tx -State $state -Steps $steps -ExpectedPlanned $state.Planned -ExpectedReturned $state.Returned
                if(-not $review.RecoveryMarkerPresent){throw 'ReplayLegacyMarker'}
                $skipRows=@()
            }else{throw 'ReplayUnsupportedCompletion'}
            $stage='OriginalDeferredLedger'
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ProofReplayMs 'OriginalDeferredLedger'}
            $ledgerName='ARCH6-deferred-'+$id+'.jsonl'
            if($Inventory.ContainsKey($ledgerName)){
                $ledger=Read-Object (TextFile $ledgerName)
                if($skipRows.Count -eq 0 -or (ConvertTo-Json -InputObject $skipRows -Depth 8 -Compress) -cne (ConvertTo-Json -InputObject @($ledger.Rows) -Depth 8 -Compress)){throw 'ReplayDeferredMismatch'}
            }elseif($skipRows.Count -gt 0){throw 'ReplayDeferredMissing'}
            $stage='IndexReceipt'
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ProofReplayMs 'IndexReceipt'}
            foreach($row in $commitRows){
                $sid=[string]$row.SourceEntryId
                if(-not $Index.ContainsKey($sid)){throw 'ReplayIndexMissing'}
                $ix=$Index[$sid]
                if($ix.TransactionId -cne $id -or $ix.SourcePst -ine $SourcePst -or $ix.ArchiveEntryId -ine $row.ArchiveEntryId -or $ix.ArchivePst -ine $row.ArchivePst -or $ix.TargetFolderPath -ine $row.TargetFolderPath -or [string]$ix.Raw.SourceFolderPath -ine $row.SourceFolderPath){throw 'ReplayIndexReceiptMismatch'}
            }
            foreach($row in $heldRows){if($Index.ContainsKey([string]$row.SourceEntryId)){throw 'ReplayHeldAlreadyIndexed'}}
            foreach($row in $unknownRows){if($Index.ContainsKey([string]$row.EntryId)){throw 'ReplayUnknownAlreadyIndexed'}}
            $good++;$verified+=$commitRows.Count;$held+=$heldRows.Count;$unknown+=$unknownRows.Count;$deferred+=$skipRows.Count;$eventsChecked+=$ops.Count
        }catch{
            $failed++
            if(-not $errors.ContainsKey($stage)){$errors[$stage]=0};$errors[$stage]++
        }
    }
    if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ProofReplayMs 'OriginalLedgerPolicy'}
    $policyChecked=$false;$policyMatch=$false;$retry=0;$retryIndexed=0;$retryRemaining=0
    if($failed -eq 0){
        try{
            # Original ledger reader uses the offline directory and adapters.
            # Never request UseARCH8e3ProofCache: memo writers are not loaded.
            $plan=Get-OPAARCH6DeferredIds -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -Directory $Directory -IncludeRetryPlan
            $ids=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach($entry in @($plan.ExcludedIds)){[void]$ids.Add([string]$entry)}
            foreach($entry in $Index.Values){if($entry.SourcePst -ieq $SourcePst){[void]$ids.Add([string]$entry.Raw.SourceEntryId)}}
            $policyChecked=$true;$policyMatch=$ids.SetEquals([string[]]$StructuralExclusions)
            foreach($entry in @($plan.RetryIds)){
                $retry++
                if($Index.ContainsKey([string]$entry)){$retryIndexed++}else{$retryRemaining++}
            }
        }catch{$errors['OriginalLedgerPolicy']=1}
    }
    $errorSummary=@(foreach($key in @($errors.Keys | Sort-Object)){[string]$key+':'+$errors[$key]}) -join ';'
    [pscustomobject]@{ReplayedCheckpoints=$good;ReplayFailedCheckpoints=$failed;ForeignCheckpointsNotReplayed=$foreign;
        ReplayedVerifiedReceipts=$verified;ReplayedHeldReceipts=$held;ReplayedUnknownClaims=$unknown;ReplayedDeferredRows=$deferred;ReplayedOperationEvents=$eventsChecked;
        OriginalLedgerPolicyReplayed=$policyChecked;OriginalExclusionSetMatches=$policyMatch;OriginalRetryEligibleIds=$retry;RetryIdsAlreadyIndexed=$retryIndexed;RetryIdsNotIndexed=$retryRemaining;
        ProofReplayFailures=$errorSummary;RecordedProofReplayMatched=($failed -eq 0 -and $policyChecked -and $policyMatch -and $good -gt 0)}
}
