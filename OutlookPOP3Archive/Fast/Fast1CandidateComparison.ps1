# FAST1f2: one comparison contract for raw and history-projected candidates.
# Actual candidate timestamps remain unchanged. Exact mode is used for the
# before/after Safe drift check. Tolerant mode is only a comparison policy.
function Compare-Fast1CandidateSets {
    param([AllowEmptyCollection()][object[]]$Safe,[AllowEmptyCollection()][object[]]$Native,
          [int]$BatchSize,[switch]$AllowDateTolerance,[Nullable[datetime]]$Cutoff)
    $a=@{};$b=@{}
    foreach($c in $Safe){if(-not $c.EntryID -or $a.ContainsKey($c.EntryID)){throw 'ParityDuplicateCandidate'};$a[$c.EntryID]=$c}
    foreach($c in $Native){if(-not $c.EntryID -or $b.ContainsKey($c.EntryID)){throw 'ParityDuplicateCandidate'};$b[$c.EntryID]=$c}
    $sa=0;$nb=0;$dates=0;$routes=0;$rawDates=0;$acceptedDates=0;$maxDelta=0L;$maxRemaining=0L;$subMs=0;$subSecond=0;$cutoffMismatch=0
    $eligible=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($id in $a.Keys){
        if(-not $b.ContainsKey($id)){$sa++;continue}
        $s=$a[$id];$n=$b[$id]
        $sd=[datetime]$s.ArchiveDate;$nd=[datetime]$n.ArchiveDate
        $delta=[Math]::Abs([long]($sd.Ticks-$nd.Ticks))
        $routeOk=$s.FolderId -ieq $n.FolderId -and $s.Route -ceq $n.Route
        $quarterOk=$sd.Year -eq $nd.Year -and [Math]::Floor(($sd.Month-1)/3) -eq [Math]::Floor(($nd.Month-1)/3)
        $ageOk=$null -eq $Cutoff -or ($sd -lt $Cutoff -and $nd -lt $Cutoff)
        if(-not $routeOk -or -not $quarterOk){$routes++}
        if(-not $ageOk){$cutoffMismatch++}
        $dateOk=$delta -eq 0
        if($delta -ne 0){
            $rawDates++;$maxDelta=[Math]::Max($maxDelta,$delta)
            if($delta -lt [TimeSpan]::TicksPerMillisecond){$subMs++}
            if($delta -lt [TimeSpan]::TicksPerSecond){$subSecond++}
            if($AllowDateTolerance -and $delta -le [TimeSpan]::TicksPerSecond -and $routeOk -and $quarterOk -and $ageOk){
                $acceptedDates++;$dateOk=$true
            }else{$dates++;$maxRemaining=[Math]::Max($maxRemaining,$delta)}
        }
        if($dateOk -and $routeOk -and $quarterOk -and $ageOk){[void]$eligible.Add([string]$id)}
    }
    foreach($id in $b.Keys){if(-not $a.ContainsKey($id)){$nb++}}
    $aa=@($Safe | Sort-Object ArchiveDate,EntryID | Select-Object -First $BatchSize)
    $bb=@($Native | Sort-Object ArchiveDate,EntryID | Select-Object -First $BatchSize)
    $rank=0;$rawRank=0;$nearRank=0
    for($i=0;$i -lt [Math]::Max($aa.Count,$bb.Count);$i++){
        if($i -lt $aa.Count -and $i -lt $bb.Count -and $aa[$i].EntryID -ieq $bb[$i].EntryID){continue}
        $rawRank++
        if($AllowDateTolerance -and $i -lt $aa.Count -and $i -lt $bb.Count){
            $x=[string]$aa[$i].EntryID;$y=[string]$bb[$i].EntryID
            # Both identities must exist and be individually valid. Compare
            # the two entries in BOTH clocks, not only the selected positions.
            # This also allows a near tie straddling the batch boundary.
            if($eligible.Contains($x) -and $eligible.Contains($y) -and
               [Math]::Abs([long]($a[$x].ArchiveDate.Ticks-$a[$y].ArchiveDate.Ticks)) -le [TimeSpan]::TicksPerSecond -and
               [Math]::Abs([long]($b[$x].ArchiveDate.Ticks-$b[$y].ArchiveDate.Ticks)) -le [TimeSpan]::TicksPerSecond){
                $nearRank++;continue
            }
        }
        $rank++
    }
    [pscustomobject]@{SafeOnly=$sa;NativeOnly=$nb;DateMismatch=$dates;RouteMismatch=$routes;RankMismatch=$rank;CutoffMismatch=$cutoffMismatch;
        NativeUnadjustedDateMismatch=$rawDates;DateToleranceAccepted=$acceptedDates;DateDeltaMaxTicks=$maxDelta;DateDeltaSubMillisecond=$subMs;DateDeltaSubSecond=$subSecond;UnresolvedDateDeltaMaxTicks=$maxRemaining;
        UnadjustedRankMismatch=$rawRank;NearTieRankAccepted=$nearRank;
        Equal=($sa+$nb+$dates+$routes+$rank+$cutoffMismatch -eq 0)}
}
