# FAST1e: read-only candidate parity against frozen Safe functions.
# Dot-sourced only when -CompareSelection is explicit. No history mutation.
function Release-OPAComObject {param([object]$Object) if($null -ne $Object -and [Runtime.InteropServices.Marshal]::IsComObject($Object)){try{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($Object)}catch{}}}
$reference=Join-Path $PSScriptRoot 'SafeReference'
. (Join-Path $reference 'SystemFolders.ps1')
. (Join-Path $reference 'ArchivePlanner.ps1')
. (Join-Path $reference 'ArchiveGrouping.ps1')
function Get-Fast1SafeSnapshot {
    param($Namespace,$Store,$Root,[datetime]$Cutoff)
    Clear-OPAWellKnownFolderCache
    $map=Get-OPAWellKnownFolderEntryIds -Store $Store
    $folders=@(Get-OPAEligiblePop3MailFolders -RootFolder $Root -WellKnownEntryIdMap $map -IncludeRootMail -IncludeEmptyFolders)
    if($folders.Count -gt 4096){throw 'ParityLimit'}
    $byId=@{};$rows=0;$meta=[Collections.Generic.List[object]]::new();$all=[Collections.Generic.List[object]]::new()
    foreach($f in $folders){
        $id=[string]$f.EntryID;$path=[string]$f.FolderPath
        if($id -notmatch '^(?:[0-9A-Fa-f]{2}){1,4096}$' -or $byId.ContainsKey($id) -or [string]$f.StoreID -ine [string]$Store.StoreID){throw 'ParityFolderIdentity'}
        $sent=Test-OPASentLikeFolder -Name ([string]$f.Name) -EntryID $id -WellKnownEntryIdMap $map -FolderPath $path -Store $Store
        [void](Get-OPAArchiveTargetPath -ReceivedTime ([datetime]'2020-01-01') -SourceFolderPath $path -SourceFolderName ([string]$f.Name) -Grouping YearQuarter)
        $r=Get-OPAARCH8e5aRankedFolderRows -Folder $f -Limit 250000 -OlderThanCutoff $Cutoff -PreferSentOn:$sent -Namespace $Namespace
        $rows+=[int]$r.Rows;if($rows -gt 250000){throw 'ParityLimit'}
        $m=[pscustomobject]@{Id=$id;Folder=$f;Path=$path;Name=[string]$f.Name;Sent=[bool]$sent;Count=[int]$r.Rows}
        $byId[$id]=$m;[void]$meta.Add($m)
        foreach($c in @($r.Candidates)){
            [void]$all.Add([pscustomobject]@{EntryID=[string]$c.EntryID;FolderId=$id;ArchiveDate=[datetime]$c.ArchiveDate;Route=(Get-Fast1Route $m ([datetime]$c.ArchiveDate))})
        }
    }
    [pscustomobject]@{Folders=$meta.ToArray();Rows=$rows;Candidates=$all.ToArray()}
}
function Get-Fast1Route {param($Meta,[datetime]$Date)
    $route=Get-OPAArchiveTargetPath -ReceivedTime $Date -SourceFolderName $Meta.Name -SourceFolderPath $Meta.Path -Grouping YearQuarter
    $parts=@($Meta.Path -split '\\' | Where-Object {$_})
    if($parts.Count -gt 1 -and (($parts | Select-Object -Skip 1) -join '\') -match '%[0-9a-fA-F]{2}'){
        $route=(@(Get-OPAArchiveGroupParts -Date $Date -Grouping YearQuarter)+@(Get-OPAARCH8c6FolderNames -SourceFolderPath $Meta.Path -SourceFolderObject $Meta.Folder)) -join '\'
    }
    return [string]$route
}
function Get-Fast1ParityContext {param($Context,[datetime]$Cutoff,[string]$SourcePst)
    $app=$null;$ns=$null;$store=$null;$root=$null
    try{
        $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application');$ns=$app.Session
        $root=$ns.GetFolderFromID($Context.Root,$Context.Store);$store=$root.Store
        if([string]$store.StoreID -ine $Context.Store -or [string]$store.FilePath -ine $SourcePst -or [string]$root.EntryID -ine $Context.Root){throw 'ParityFolderIdentity'}
        $watch=[Diagnostics.Stopwatch]::StartNew()
        $snapshot=Get-Fast1SafeSnapshot $ns $store $root $Cutoff
        $watch.Stop()
        return [pscustomobject]@{App=$app;Namespace=$ns;Store=$store;Root=$root;Snapshot=$snapshot;ElapsedMs=[math]::Round($watch.Elapsed.TotalMilliseconds,1)}
    }catch{Release-OPAComObject $root;Release-OPAComObject $store;Release-OPAComObject $ns;Release-OPAComObject $app;throw 'SafeSnapshotIncomplete'}
}
function Close-Fast1ParityContext {param($Session)
    # Shared RCWs can be retained by Outlook; do not final-release or close Outlook.
    Release-OPAComObject $Session.Root;Release-OPAComObject $Session.Store;Release-OPAComObject $Session.Namespace;Release-OPAComObject $Session.App
}
function Get-Fast1ParityRequest {param($Snapshot)
    $lines=[Collections.Generic.List[string]]::new();[void]$lines.Add([string]$Snapshot.Snapshot.Folders.Count)
    foreach($f in $Snapshot.Snapshot.Folders){[void]$lines.Add($f.Id);[void]$lines.Add($(if($f.Sent){'S'}else{'R'}))}
    return ($lines -join [string][char]10)+[char]10
}
function Compare-Fast1CandidateSets {param([AllowEmptyCollection()][object[]]$Safe,[AllowEmptyCollection()][object[]]$Native,[int]$BatchSize)
    $a=@{};$b=@{}
    foreach($c in $Safe){if($a.ContainsKey($c.EntryID)){throw 'ParityDuplicateCandidate'};$a[$c.EntryID]=$c}
    foreach($c in $Native){if($b.ContainsKey($c.EntryID)){throw 'ParityDuplicateCandidate'};$b[$c.EntryID]=$c}
    $sa=0;$nb=0;$dates=0;$routes=0
    foreach($id in $a.Keys){
        if(-not $b.ContainsKey($id)){$sa++;continue}
        if($a[$id].ArchiveDate.Ticks -ne $b[$id].ArchiveDate.Ticks){$dates++}
        if($a[$id].FolderId -ine $b[$id].FolderId -or $a[$id].Route -cne $b[$id].Route){$routes++}
    }
    foreach($id in $b.Keys){if(-not $a.ContainsKey($id)){$nb++}}
    $aa=@($Safe | Sort-Object ArchiveDate,EntryID | Select-Object -First $BatchSize)
    $bb=@($Native | Sort-Object ArchiveDate,EntryID | Select-Object -First $BatchSize)
    $rank=0
    for($i=0;$i -lt [Math]::Max($aa.Count,$bb.Count);$i++){
        if($i -ge $aa.Count -or $i -ge $bb.Count -or $aa[$i].EntryID -ine $bb[$i].EntryID){$rank++}
    }
    [pscustomobject]@{SafeOnly=$sa;NativeOnly=$nb;DateMismatch=$dates;RouteMismatch=$routes;RankMismatch=$rank;Equal=($sa+$nb+$dates+$routes+$rank -eq 0)}
}
# Compare exact local clock values. OLE Automation conversion loses fractional
# millisecond ticks; never apply an arbitrary tolerance to different dates.
function Test-Fast1OleDateProjection {
    param([datetime]$NativeDate,[datetime]$SafeDate)
    if($NativeDate.Ticks -eq $SafeDate.Ticks){return $false}
    if([Math]::Abs($NativeDate.Ticks-$SafeDate.Ticks) -ge [TimeSpan]::TicksPerMillisecond){return $false}
    try{return ([datetime]::FromOADate($NativeDate.ToOADate()).Ticks -eq $SafeDate.Ticks)}catch{return $false}
}
function Resolve-Fast1DatePrecision {
    param([AllowEmptyCollection()][object[]]$Safe,[AllowEmptyCollection()][object[]]$Native,$Snapshot,[datetime]$Cutoff,[scriptblock]$ReadLiveDate)
    $map=@{};foreach($c in $Safe){$map[[string]$c.EntryID]=$c}
    $folders=@{};foreach($f in $Snapshot.Snapshot.Folders){$folders[[string]$f.Id]=$f}
    $count=0;$resolved=0;$failed=0;$maxDelta=0L;$subMs=0;$subSecond=0;$maxRemaining=0L
    foreach($c in $Native){
        $id=[string]$c.EntryID
        if(-not $map.ContainsKey($id)){continue}
        $s=$map[$id]
        $delta=[Math]::Abs([long]($c.ArchiveDate.Ticks-$s.ArchiveDate.Ticks))
        if($delta -eq 0){continue}
        $count++;$maxDelta=[Math]::Max($maxDelta,$delta)
        if($delta -lt [TimeSpan]::TicksPerMillisecond){$subMs++}
        if($delta -lt [TimeSpan]::TicksPerSecond){$subSecond++}
        $ok=$false
        if($count -le 32 -and $c.FolderId -ieq $s.FolderId -and $c.Route -ceq $s.Route -and
           $folders.ContainsKey([string]$c.FolderId) -and
           $c.ArchiveDate -lt $Cutoff -and $s.ArchiveDate -lt $Cutoff -and
           (Test-Fast1OleDateProjection -NativeDate $c.ArchiveDate -SafeDate $s.ArchiveDate)){
            try{
                $live=& $ReadLiveDate $id $folders[[string]$c.FolderId]
                if($live.IsMail -and $live.Date -is [datetime] -and $live.Date.Ticks -eq $s.ArchiveDate.Ticks){
                    $c.ArchiveDate=[datetime]$live.Date;$resolved++;$ok=$true
                }else{$failed++}
            }catch{$failed++}
        }
        if(-not $ok){$maxRemaining=[Math]::Max($maxRemaining,$delta)}
    }
    [pscustomobject]@{NativeUnadjustedDateMismatch=$count;DatePrecisionReconciled=$resolved;DatePrecisionReadFailed=$failed;DateDeltaMaxTicks=$maxDelta;DateDeltaSubMillisecond=$subMs;DateDeltaSubSecond=$subSecond;UnresolvedDateDeltaMaxTicks=$maxRemaining}
}
function Compare-Fast1Parity {param($Snapshot,[string]$Output,[string]$Nonce,[datetime]$Cutoff,[int]$BatchSize,[string]$HistoryDirectory,[string]$SourcePst,[string]$ProfileName,[switch]$ConfirmOfflineCopy)
    if($Output.Length -gt 33555000){throw 'ParityLimit'}
    $lines=$Output.TrimEnd([char]13,[char]10) -split '\r?\n'
    if($lines.Count -lt 2 -or $lines[0] -cnotmatch ('^OPA-FAST1/3 '+$Nonce+' ParityRows (32|64) ([0-9]{1,6})$')){throw 'InvalidHelperResponse'}
    $bits=[int]$Matches[1];$hier=[int]$Matches[2]
    $first=$Snapshot.Snapshot;$native=[Collections.Generic.List[object]]::new();$seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $index=0;$rows=0;$exceptional=0;$cursor=1;$folderCountMismatch=0
    foreach($meta in $first.Folders){
        if($cursor -ge $lines.Count-1 -or $lines[$cursor] -cnotmatch '^F ([0-9]{1,4}) ([0-9]{1,6})$'){throw 'InvalidParityResponse'}
        $idx=[int]$Matches[1];$count=[int]$Matches[2];$cursor++
        if($idx -ne $index -or $count -gt 250000 -or $rows+$count -gt 250000){throw 'InvalidParityResponse'}
        $index++;if($count -ne $meta.Count){$folderCountMismatch++}
        for($i=0;$i -lt $count;$i++){
            if($cursor -ge $lines.Count-1){throw 'InvalidParityResponse'}
            $line=$lines[$cursor];$cursor++;$date=$null
            if($line -cmatch '^R ((?:[A-F0-9]{2}){1,4096}) ([0-9]{1,19})$'){
                $id=$Matches[1];try{$date=[datetime]::FromFileTimeUtc([long]$Matches[2]).ToLocalTime()}catch{throw 'InvalidParityDate'}
                if($date.Year -ge 4500){throw 'InvalidParityDate'}
            }elseif($line -cmatch '^E ((?:[A-F0-9]{2}){1,4096})$'){
                $id=$Matches[1];$exceptional++
                if($exceptional -gt 4096){throw 'ParityExceptionalLimit'}
                $live=Get-OPAARCH8e5ab1ExceptionalRow -Namespace $Snapshot.Namespace -EntryId $id -FolderId $meta.Id -StoreId ([string]$Snapshot.Store.StoreID) -FolderPath $meta.Path -PreferSentOn:$meta.Sent
                if($live.IsMail){$date=$live.Date}
            }else{throw 'InvalidParityResponse'}
            if(-not $seen.Add($id)){throw 'ParityDuplicateCandidate'}
            if($null -ne $date -and $date -lt $Cutoff){[void]$native.Add([pscustomobject]@{EntryID=$id;FolderId=$meta.Id;ArchiveDate=$date;Route=(Get-Fast1Route $meta $date)})}
        }
        $rows+=$count
    }
    if($cursor -ne $lines.Count-1 -or $lines[$cursor] -cnotmatch '^Z ([0-9]{1,6})$' -or [int]$Matches[1] -ne $rows){throw 'InvalidParityResponse'}
    # Only mismatches that are exactly explained by OLE DATE precision
    # and corroborated by an identity-checked live item can be reconciled.
    $precision=Resolve-Fast1DatePrecision -Safe $first.Candidates -Native $native.ToArray() -Snapshot $Snapshot -Cutoff $Cutoff -ReadLiveDate {
        param($id,$meta)
        Get-OPAARCH8e5ab1ExceptionalRow -Namespace $Snapshot.Namespace -EntryId $id -FolderId $meta.Id -StoreId ([string]$Snapshot.Store.StoreID) -FolderPath $meta.Path -PreferSentOn:$meta.Sent
    }
    $second=Get-Fast1SafeSnapshot $Snapshot.Namespace $Snapshot.Store $Snapshot.Root $Cutoff
    $stable=($second.Rows -eq $first.Rows -and $second.Folders.Count -eq $first.Folders.Count)
    $folderMap=@{};foreach($f in $second.Folders){$folderMap[$f.Id]=$f}
    foreach($f in $first.Folders){if(-not $folderMap.ContainsKey($f.Id) -or $folderMap[$f.Id].Count -ne $f.Count -or $folderMap[$f.Id].Sent -ne $f.Sent -or $folderMap[$f.Id].Path -cne $f.Path){$stable=$false}}
    $drift=Compare-Fast1CandidateSets -Safe $first.Candidates -Native $second.Candidates -BatchSize $BatchSize
    $stable=$stable -and $drift.Equal
    $cmp=Compare-Fast1CandidateSets -Safe $first.Candidates -Native $native.ToArray() -BatchSize $BatchSize
    $match=$stable -and $cmp.Equal -and $rows -eq $first.Rows -and $folderCountMismatch -eq 0
    $pass=$match -and $first.Candidates.Count -gt 0
    $status=if(-not $stable){'Inconclusive'}elseif($pass){'RawSelectionMatched'}elseif($match){'NoRawCandidates'}else{'SelectionMismatch'}
    $result=[pscustomobject]@{Status=$status;Reason=$(if(-not $stable){'SafeSnapshotChanged'}elseif($pass){'ReadOnlyRawCandidateParity'}elseif($match){'EmptyRawCandidateSet'}else{'CandidateOrCountMismatch'});Bits=$bits;HierarchyRows=$hier;SafeFolders=$first.Folders.Count;SafeRows=$first.Rows;NativeRows=$rows;SafeCandidates=$first.Candidates.Count;NativeCandidates=$native.Count;SafeOnly=$cmp.SafeOnly;NativeOnly=$cmp.NativeOnly;DateMismatch=$cmp.DateMismatch;RouteMismatch=$cmp.RouteMismatch;RankMismatch=$cmp.RankMismatch;ExceptionalNativeRows=$exceptional;FolderCountMismatch=$folderCountMismatch;SafeStable=$stable;RawSelectionParityProven=$pass}
    foreach($prop in $precision.PSObject.Properties){$result | Add-Member NoteProperty $prop.Name $prop.Value}
    $history=$null
    if($HistoryDirectory -and $stable){
        $base=[regex]::Escape([IO.Path]::GetFileNameWithoutExtension($SourcePst))
        $parts=@(Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($SourcePst)) -File -ErrorAction Stop | Where-Object {$_.Name -match ('^'+$base+'\.Archive-\d{4}(?:-\d{2,})?\.pst$')})
        foreach($part in $parts){if($part.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'RedirectedArchivePart'}}
        $history=& (Join-Path $PSScriptRoot 'Test-OPAFastHistory.ps1') -HistoryDirectory $HistoryDirectory -OriginalSourcePst $SourcePst -SourceStoreId ([string]$Snapshot.Store.StoreID) -ProfileName $ProfileName -ExistingArchiveParts $parts.Count -ConfirmOfflineCopy:$ConfirmOfflineCopy -CompareCandidates -SafeCandidates $first.Candidates -NativeCandidates $native.ToArray() -BatchSize $BatchSize
    }
    $result | Add-Member NoteProperty HistoryResult $history
    return $result
}
