#requires -Version 5.1
# Compare every observed identity in order Safe -> native -> Safe. Row counts
# alone cannot distinguish delivery from replacement or a move across folders.
function Compare-Fast6e1aSnapshots {
    param($First,$Second,[hashtable]$Metadata,[object[]]$NativeCandidates,
          [int]$BatchSize,[datetime]$Cutoff,[switch]$RequireStableRows)
    $drift=Compare-Fast1CandidateSets -Safe $First.Candidates -Native $Second.Candidates -BatchSize $BatchSize -Cutoff $Cutoff
    $cmp=Compare-Fast1CandidateSets -Safe $First.Candidates -Native $NativeCandidates -BatchSize $BatchSize -Cutoff $Cutoff -AllowDateTolerance
    $later=@{}
    foreach($f in $Second.Folders){
        if($later.ContainsKey($f.Id) -or $f.SeenIds.Count -ne $f.Count){throw 'ParityFolderIdentity'}
        $later[$f.Id]=$f
    }
    $structure=($First.Folders.Count -eq $Second.Folders.Count)
    $missingNative=0
    $missingSecond=0
    $missingSafe=0
    $changed=0
    $n1=0
    $n2=0
    foreach($f in $First.Folders){
        if($f.SeenIds.Count -ne $f.Count){throw 'ParityFolderIdentity'}
        $n1+=$f.Count
        $next=$later[$f.Id]
        if($null -eq $next -or $next.Sent -ne $f.Sent -or $next.Path -cne $f.Path){$structure=$false}
        if($null -eq $next -or $next.Count -ne $f.Count -or -not $f.SeenIds.SetEquals($next.SeenIds)){$changed++}
        foreach($id in $f.SeenIds){
            if(-not $Metadata.ContainsKey($id) -or $Metadata[$id].FolderId -ine $f.Id){$missingNative++}
            if($null -eq $next -or -not $next.SeenIds.Contains($id)){$missingSafe++}
        }
    }
    foreach($f in $Second.Folders){$n2+=$f.Count}
    if($n1 -ne $First.Rows -or $n2 -ne $Second.Rows){throw 'ParityIncompleteSnapshot'}
    foreach($id in $Metadata.Keys){
        $next=$later[$Metadata[$id].FolderId]
        if($null -eq $next -or -not $next.SeenIds.Contains($id)){$missingSecond++}
    }
    $stable=$structure -and $drift.Equal -and $changed -eq 0
    $nested=$structure -and $missingNative -eq 0 -and $missingSecond -eq 0 -and $missingSafe -eq 0
    $growth=$nested -and $Second.Rows -gt $First.Rows
    $accepted=$growth -and $drift.Equal -and $cmp.Equal -and -not $RequireStableRows
    $match=$nested -and $drift.Equal -and $cmp.Equal -and ($stable -or $accepted)
    $kind=if(-not $structure){'FolderStructureChanged'}
          elseif(-not $drift.Equal){'SafeCandidatesChanged'}
          elseif($missingSafe){'SafeRowRemovedOrMoved'}
          elseif(-not $nested){'NativeRowRemovedOrMoved'}
          elseif(-not $cmp.Equal){'NativeCandidatesChanged'}
          elseif($growth){'OutsideSelectionGrowth'}
          else{'Stable'}
    $details=[pscustomobject]@{
        SafeSecondRows=$Second.Rows
        SafeSecondFolders=$Second.Folders.Count
        SafeSecondCandidates=$Second.Candidates.Count
        SafeChangedFolders=$changed
        SafeStructureStable=$structure
        SafeCandidatesStable=$drift.Equal
        SafeCandidatesRemoved=$drift.SafeOnly
        SafeCandidatesAdded=$drift.NativeOnly
        SafeDateChanges=$drift.DateMismatch
        SafeRouteChanges=$drift.RouteMismatch
        SafeRankChanges=$drift.RankMismatch
        FirstMissingAtNative=$missingNative
        NativeMissingAtSecond=$missingSecond
        FirstMissingAtSecond=$missingSafe
        NativeRowDelta=($Metadata.Count-$First.Rows)
        SecondRowDelta=($Second.Rows-$Metadata.Count)
        SnapshotChange=$kind
        OutsideSelectionGrowthAccepted=$accepted
    }
    [pscustomobject]@{Stable=$stable;Match=$match;Comparison=$cmp;Details=$details}
}

function Invoke-Fast6e1aAttempts {
    param([scriptblock]$Operation,[ValidateRange(1,5)][int]$MaxAttempts,
          [ValidateRange(0,60)][int]$DelaySeconds)
    $log=[Collections.Generic.List[object]]::new()
    for($i=1;$i -le $MaxAttempts;$i++){
        # Operation releases its own streams, handles and leases before returning.
        $attempt=& $Operation
        if($null -eq $attempt -or $attempt -is [array]){throw 'InvalidPreflightResult'}
        $retry=$attempt.Status -ceq 'Inconclusive' -and $attempt.Reason -ceq 'SafeSnapshotChanged' -and
            -not $attempt.OriginalSafeHistoryRead -and -not $attempt.WriterPermit -and
            $attempt.JournalWrites -eq 0 -and $attempt.MoveInvocations -eq 0
        $row=[ordered]@{Attempt=$i;Status=$attempt.Status;Reason=$attempt.Reason}
        foreach($key in @('SnapshotChange','SafeRows','NativeRows','SafeSecondRows','SafeCandidates','NativeCandidates','SafeSecondCandidates','SafeChangedFolders','SafeCandidatesStable','OutsideSelectionGrowthAccepted')){
            $prop=$attempt.PSObject.Properties[$key]
            if($null -ne $prop){$row[$key]=$prop.Value}
        }
        $log.Add([pscustomobject]$row)
        if(-not $retry -or $i -eq $MaxAttempts){break}
        if($DelaySeconds -gt 0){Start-Sleep -Seconds $DelaySeconds}
    }
    $attempt | Add-Member NoteProperty AttemptCount $log.Count
    $attempt | Add-Member NoteProperty RetryExhausted ([bool]$retry)
    $attempt | Add-Member NoteProperty Attempts ($log.ToArray())
    return $attempt
}
