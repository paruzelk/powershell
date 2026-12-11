#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6c1HistoryRouting.ps1')
function New-Fast6eHistoryRoutePlan {
    param([string]$SourcePst,[object[]]$Folders,[AllowEmptyCollection()][object[]]$Candidates,[AllowEmptyCollection()][object[]]$ArchiveParts,[datetime]$Cutoff,[int]$BatchSize,[AllowEmptyCollection()][string[]]$ExcludedIds,[AllowEmptyCollection()][string[]]$RetryIds,[AllowEmptyCollection()][string[]]$IndexIds,[AllowEmptyCollection()][string[]]$HeldIds,[AllowEmptyCollection()][string[]]$ThreatIds,$Projection)
    if(-not $Projection.ProjectedSetsMatch){throw 'Fast6eHistoryProjectionRequired'}
    if($Projection.NativeProjectedPhase -cne 'Retry'){
        return (New-Fast6c1OrdinaryRoutePlan -SourcePst $SourcePst -Folders $Folders -Candidates $Candidates -ArchiveParts $ArchiveParts -Cutoff $Cutoff -BatchSize $BatchSize -ExcludedIds $ExcludedIds -Projection $Projection)
    }
    $allowed=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($id in $RetryIds){[void]$allowed.Add($id)}
    foreach($id in @($IndexIds)+@($HeldIds)+@($ThreatIds)){[void]$allowed.Remove($id)}
    $retryCandidates=@($Candidates | Where-Object {$allowed.Contains([string]$_.EntryID)})
    $plan=New-Fast6cRoutePlan -SourcePst $SourcePst -Folders $Folders -Candidates $retryCandidates -ArchiveParts $ArchiveParts -Cutoff $Cutoff -BatchSize $BatchSize
    if($plan.Eligible -ne $Projection.NativeProjectedCandidates -or $plan.Selected -ne $Projection.NativeProjectedBatch){throw 'Fast6eRetryProjectionCountMismatch'}
    return $plan
}
