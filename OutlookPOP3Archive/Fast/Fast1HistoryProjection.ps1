# FAST1f: structural history projection, not proof replay or a writer permit.
function Compare-Fast1HistoryProjection {
    param([AllowEmptyCollection()][object[]]$SafeCandidates,[AllowEmptyCollection()][object[]]$NativeCandidates,
          [AllowEmptyCollection()][string[]]$ReferenceIndexIds,[AllowEmptyCollection()][string[]]$FastIndexIds,
          [AllowEmptyCollection()][string[]]$DeferredIds,[AllowEmptyCollection()][string[]]$HeldIds,
          [AllowEmptyCollection()][string[]]$ThreatIds,[AllowEmptyCollection()][string[]]$RetryIds,[int]$BatchSize)
    $idx=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $blocked=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $retry=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($id in $FastIndexIds){[void]$idx.Add($id);[void]$blocked.Add($id)}
    foreach($id in @($DeferredIds)+@($HeldIds)+@($ThreatIds)){[void]$blocked.Add($id)}
    foreach($id in $RetryIds){if(-not $idx.Contains($id) -and $id -notin $HeldIds -and $id -notin $ThreatIds){[void]$retry.Add($id)}}
    $referenceBlocked=@($ReferenceIndexIds)+@($DeferredIds)+@($HeldIds)+@($ThreatIds)
    $referenceOrdinary=@($SafeCandidates | Where-Object {$_.EntryID -notin $referenceBlocked})
    $nativeOrdinary=@($NativeCandidates | Where-Object {-not $blocked.Contains([string]$_.EntryID)})
    $safePhase='Ordinary';$nativePhase='Ordinary'
    $safeRows=$referenceOrdinary;$nativeRows=$nativeOrdinary
    if($safeRows.Count -eq 0){
        $safePhase='Retry'
        $safeRows=@($SafeCandidates | Where-Object {$_.EntryID -in $RetryIds -and $_.EntryID -notin $ReferenceIndexIds -and $_.EntryID -notin $HeldIds -and $_.EntryID -notin $ThreatIds})
    }
    if($nativeRows.Count -eq 0){
        $nativePhase='Retry'
        $nativeRows=@($NativeCandidates | Where-Object {$retry.Contains([string]$_.EntryID)})
    }
    if($safeRows.Count -eq 0){$safePhase='None'}
    if($nativeRows.Count -eq 0){$nativePhase='None'}
    $refIndex=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($id in $ReferenceIndexIds){[void]$refIndex.Add($id)}
    $indexEqual=$refIndex.SetEquals($idx)
    $a=@{};$b=@{}
    foreach($c in $safeRows){if($a.ContainsKey([string]$c.EntryID)){throw 'HistoryDuplicateCandidate'};$a[[string]$c.EntryID]=$c}
    foreach($c in $nativeRows){if($b.ContainsKey([string]$c.EntryID)){throw 'HistoryDuplicateCandidate'};$b[[string]$c.EntryID]=$c}
    $safeOnly=0;$nativeOnly=0;$metadata=0
    foreach($id in $a.Keys){
        if(-not $b.ContainsKey($id)){$safeOnly++;continue}
        if($a[$id].ArchiveDate.Ticks -ne $b[$id].ArchiveDate.Ticks -or $a[$id].FolderId -ine $b[$id].FolderId -or $a[$id].Route -cne $b[$id].Route){$metadata++}
    }
    foreach($id in $b.Keys){if(-not $a.ContainsKey($id)){$nativeOnly++}}
    $sa=@($safeRows | Sort-Object ArchiveDate,EntryID | Select-Object -First $BatchSize)
    $na=@($nativeRows | Sort-Object ArchiveDate,EntryID | Select-Object -First $BatchSize)
    $rank=0
    for($i=0;$i -lt [Math]::Max($sa.Count,$na.Count);$i++){
        if($i -ge $sa.Count -or $i -ge $na.Count -or $sa[$i].EntryID -ine $na[$i].EntryID){$rank++}
    }
    $intersection=@($NativeCandidates | Where-Object {$blocked.Contains([string]$_.EntryID)}).Count
    $eligibleRetry=@($NativeCandidates | Where-Object {$retry.Contains([string]$_.EntryID)}).Count
    [pscustomobject]@{ReferenceIndexMatches=$indexEqual;HistoryIntersectionCount=$intersection;RetryCandidates=$eligibleRetry;SafeProjectedPhase=$safePhase;NativeProjectedPhase=$nativePhase;SafeProjectedCandidates=$safeRows.Count;NativeProjectedCandidates=$nativeRows.Count;SafeProjectedBatch=$sa.Count;NativeProjectedBatch=$na.Count;HistorySafeOnly=$safeOnly;HistoryNativeOnly=$nativeOnly;HistoryMetadataMismatch=$metadata;HistoryRankMismatch=$rank;ProjectedSetsMatch=($indexEqual -and $safePhase -ceq $nativePhase -and ($safeOnly+$nativeOnly+$metadata+$rank) -eq 0)}
}
