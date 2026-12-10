# FAST1f: structural history projection, not proof replay or a writer permit.
. (Join-Path $PSScriptRoot 'Fast1CandidateComparison.ps1')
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
    $cmp=Compare-Fast1CandidateSets -Safe $safeRows -Native $nativeRows -BatchSize $BatchSize -AllowDateTolerance
    $metadata=$cmp.DateMismatch+$cmp.RouteMismatch+$cmp.CutoffMismatch
    $intersection=@($NativeCandidates | Where-Object {$blocked.Contains([string]$_.EntryID)}).Count
    $eligibleRetry=@($NativeCandidates | Where-Object {$retry.Contains([string]$_.EntryID)}).Count
    [pscustomobject]@{ReferenceIndexMatches=$indexEqual;HistoryIntersectionCount=$intersection;RetryCandidates=$eligibleRetry;SafeProjectedPhase=$safePhase;NativeProjectedPhase=$nativePhase;SafeProjectedCandidates=$safeRows.Count;NativeProjectedCandidates=$nativeRows.Count;SafeProjectedBatch=[Math]::Min($safeRows.Count,$BatchSize);NativeProjectedBatch=[Math]::Min($nativeRows.Count,$BatchSize);HistorySafeOnly=$cmp.SafeOnly;HistoryNativeOnly=$cmp.NativeOnly;HistoryMetadataMismatch=$metadata;HistoryRankMismatch=$cmp.RankMismatch;HistoryDateToleranceAccepted=$cmp.DateToleranceAccepted;HistoryNearTieRankAccepted=$cmp.NearTieRankAccepted;ProjectedSetsMatch=($indexEqual -and $safePhase -ceq $nativePhase -and $cmp.Equal)}
}
