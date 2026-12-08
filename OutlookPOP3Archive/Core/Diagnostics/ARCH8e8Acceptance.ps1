#requires -Version 5.1
# Independent read-only acceptance helpers, never used by the archive writer.
function Get-OPAARCH8e8FolderParity {
    param([object]$Folder)
    $items=$null
    $legacyCount=0;$tableCount=0;$matched=0;$status='LegacyReadIncomplete';$reason=''
    try{
        $items=$Folder.Items
        $count=[int]$items.Count
        $ids=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        for($i=1;$i -le $count;$i++){
            $item=$null
            try{
                $item=$items.Item($i)
                $id=[string]$item.EntryID
                if([string]::IsNullOrWhiteSpace($id) -or -not $ids.Add($id)){throw 'ARCH8e8 invalid or duplicate legacy ID.'}
                $legacyCount++
            }finally{Release-OPAComObject -Object $item}
        }
        if([int]$items.Count -ne $count){throw 'ARCH8e8 legacy count changed.'}
        $status='TableReadIncomplete'
        $observation=Get-OPAARCH8e2SourceTable -Folder $Folder -Items $items -ExpectedCount $count -ExpectedSourceIds $ids
        $tableCount=[int]$observation.Count;$matched=[int]$observation.Ids.Count
        if([int]$items.Count -ne $count){throw 'ARCH8e8 folder count changed after Table.'}
        # A second legacy pass detects same-count mutations around the Table scan.
        $status='LegacyReadIncomplete'
        $after=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        for($i=1;$i -le $count;$i++){
            $item=$null
            try{
                $item=$items.Item($i)
                $id=[string]$item.EntryID
                if([string]::IsNullOrWhiteSpace($id) -or -not $after.Add($id)){throw 'ARCH8e8 invalid second legacy ID.'}
            }finally{Release-OPAComObject -Object $item}
        }
        if([int]$items.Count -ne $count -or -not $ids.SetEquals($after)){$status='FolderChanged'}
        elseif($tableCount -ne $legacyCount -or -not $ids.SetEquals($observation.Ids)){$status='DifferentEntryIds'}
        else{$status='EqualObservedEntryIds'}
    }catch{$reason=$_.Exception.GetType().Name+'; HResult='+$_.Exception.HResult}
    finally{Release-OPAComObject -Object $items}
    [pscustomobject]@{Status=$status;LegacyCount=$legacyCount;TableCount=$tableCount;Matched=$matched;Reason=$reason}
}
function Get-OPAARCH8e8RecoveryEvidence {
    param([object[]]$Records,[string]$TransactionId)
    if($TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$'){throw 'ARCH8e8 exact transaction ID required.'}
    $completed=@($Records | Where-Object Phase -ceq 'SupervisorCompleted')
    $matches=@($Records | Where-Object {$_.Phase -ceq 'ResumeWorker' -and $_.Data.Result.TransactionId -ceq $TransactionId -and $_.Data.Result.Status -ceq 'LiveInterruptedBatchRecovered'})
    $status='RecoveryEvidenceIncomplete';$verified=0;$deferred=0;$unprocessed=0;$archives=0;$moveWorker=0;$verifyWorker=0;$restart=$false
    if($completed.Count -eq 1 -and $Records[-1].Phase -ceq 'SupervisorCompleted' -and $matches.Count -eq 1){
        $worker=$matches[0].Data;$r=$worker.Result;$final=$completed[0].Data
        $required=@('Schema','TransactionId','Status','Planned','Verified','Reconciled','Indexed','Deferred','DeferredRecorded','Unprocessed','MoveInvocations','PendingCleared','OutlookRestartRequired','MoveWorkerId','VerifyWorkerId')
        $missing=@($required | Where-Object {$_ -cnotin $r.PSObject.Properties.Name})
        $finalRequired=@('Schema','Status','ArchiveWorkers','ResumeWorkers','LastRecovery')
        $missingFinal=@($finalRequired | Where-Object {$_ -cnotin $final.PSObject.Properties.Name})
        if($missing.Count -eq 0 -and $missingFinal.Count -eq 0){
            $status='RecoveryEvidenceMismatch'
            $verified=[int]$r.Verified;$deferred=[int]$r.Deferred;$unprocessed=[int]$r.Unprocessed
            $moveWorker=[int]$r.MoveWorkerId;$verifyWorker=[int]$r.VerifyWorkerId
            $archives=@($Records | Where-Object Phase -ceq 'ArchiveWorker').Count
            $resumes=@($Records | Where-Object Phase -ceq 'ResumeWorker').Count
            $restart=$r.NaturalOutlookRestart -eq $true
            if($worker.Exited -eq $true -and $worker.ExitCode -is [ValueType] -and [int]$worker.ExitCode -eq 0 -and
               $r.Schema -ceq '2.6.5-ARCH4.Completed.1' -and $final.Schema -ceq '2.6.5-ARCH7d.Supervisor.1' -and
               $final.LastRecovery.TransactionId -ceq $TransactionId -and
               $r.PendingCleared -eq $true -and $r.OutlookRestartRequired -eq $false -and
               $r.MoveInvocations -eq 0 -and $moveWorker -gt 0 -and $verifyWorker -gt 0 -and $moveWorker -ne $verifyWorker -and
               $verifyWorker -eq [int]$worker.WorkerId -and $verified -ge 0 -and $deferred -ge 0 -and $unprocessed -ge 0 -and
               $r.Planned -ge 0 -and $r.Planned -le 500 -and $r.Planned -eq ($verified+$deferred+$unprocessed) -and
               $r.Reconciled -eq $verified -and $r.Indexed -eq $verified -and $r.DeferredRecorded -eq $deferred -and
               $final.ArchiveWorkers -eq $archives -and $final.ResumeWorkers -eq $resumes -and
               $final.LastRecovery.MoveInvocations -eq 0 -and $final.LastRecovery.Verified -eq $verified -and
               $final.LastRecovery.PendingCleared -eq $true){
                $status='RecoveryTraceConsistent'
            }
        }
    }
    [pscustomobject]@{Schema='2.6.5-ARCH8e8.RecoveryTrace.1';Status=$status;TransactionId=$TransactionId;Verified=$verified;Deferred=$deferred;Unprocessed=$unprocessed;ArchiveWorkers=$archives;MoveWorkerId=$moveWorker;VerifyWorkerId=$verifyWorker;NaturalOutlookRestart=$restart;JournalOnly=$true;ProductionReady=$false}
}
