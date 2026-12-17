# FAST1e: read-only candidate parity against frozen Safe functions.
# Dot-sourced only when -CompareSelection is explicit. No history mutation.
function Release-OPAComObject {param([object]$Object) if($null -ne $Object -and [Runtime.InteropServices.Marshal]::IsComObject($Object)){try{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($Object)}catch{}}}
$reference=Join-Path $PSScriptRoot 'SafeReference'
. (Join-Path $reference 'SystemFolders.ps1')
. (Join-Path $reference 'ArchivePlanner.ps1')
. (Join-Path $reference 'ArchiveGrouping.ps1')
. (Join-Path $PSScriptRoot 'Fast1CandidateComparison.ps1')
. (Join-Path $PSScriptRoot 'Fast6e1aSelector.ps1')
. (Join-Path $PSScriptRoot 'Fast6e1aStability.ps1')
function Get-Fast1SafeSnapshot {
    param($Namespace,$Store,$Root,[datetime]$Cutoff)
    Clear-OPAWellKnownFolderCache
    $map=Get-OPAWellKnownFolderEntryIds -Store $Store
    $folders=@(Get-OPAEligiblePop3MailFolders -RootFolder $Root -WellKnownEntryIdMap $map -IncludeRootMail -IncludeEmptyFolders)
    if($folders.Count -gt 4096){throw 'ParityLimit'}
    $allIds=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $byId=@{};$rows=0;$meta=[Collections.Generic.List[object]]::new();$all=[Collections.Generic.List[object]]::new()
    foreach($f in $folders){
        $id=[string]$f.EntryID;$path=[string]$f.FolderPath
        if($id -notmatch '^(?:[0-9A-Fa-f]{2}){1,4096}$' -or $byId.ContainsKey($id) -or [string]$f.StoreID -ine [string]$Store.StoreID){throw 'ParityFolderIdentity'}
        $sent=Test-OPASentLikeFolder -Name ([string]$f.Name) -EntryID $id -WellKnownEntryIdMap $map -FolderPath $path -Store $Store
        [void](Get-OPAArchiveTargetPath -ReceivedTime ([datetime]'2020-01-01') -SourceFolderPath $path -SourceFolderName ([string]$f.Name) -Grouping YearQuarter)
        try{
            $r=Get-Fast6e1aFolderRows -Folder $f -Limit 250000 -OlderThanCutoff $Cutoff -PreferSentOn:$sent -Namespace $Namespace
        }catch{
            if($_.Exception.Message -cin @('ARCH8e5a table count mismatch.','ARCH8e5a excess table rows.','ARCH8e5a incomplete or changed folder table.')){throw 'SafeSnapshotChanged'}
            throw
        }
        $rows+=[int]$r.Rows;if($rows -gt 250000){throw 'ParityLimit'}
        $allIds.UnionWith($r.SeenIds)
        if($allIds.Count -ne $rows){throw 'ParityDuplicateRow'}
        $m=[pscustomobject]@{Id=$id;Folder=$f;Path=$path;Name=[string]$f.Name;Sent=[bool]$sent;Count=[int]$r.Rows;SeenIds=$r.SeenIds}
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
    }catch{Release-OPAComObject $root;Release-OPAComObject $store;Release-OPAComObject $ns;Release-OPAComObject $app
        if($_.Exception.Message -ceq 'SafeSnapshotChanged'){throw}
        throw 'SafeSnapshotIncomplete'}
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
function ConvertFrom-Fast6e1NativeRows {
    param($Snapshot,[string]$Output,[string]$Nonce,[datetime]$Cutoff,[switch]$DeferRoutes)
    . (Join-Path $PSScriptRoot 'Fast6d1Metadata.ps1')
    $metadata=@{};$keyCounts=@{}
    if($Output.Length -gt 33555000){throw 'ParityLimit'}
    $lines=$Output.TrimEnd([char]13,[char]10) -split '\r?\n'
    if($lines.Count -lt 2 -or $lines[0] -cnotmatch ('^OPA-FAST6D1/1 '+$Nonce+' ParityRows (32|64) ([0-9]{1,6})$')){throw 'InvalidHelperResponse'}
    $bits=[int]$Matches[1];$hier=[int]$Matches[2]
    $first=$Snapshot.Snapshot;$native=[Collections.Generic.List[object]]::new();$seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $index=0;$rows=0;$exceptional=0;$cursor=1;$folderCountMismatch=0
    foreach($meta in $first.Folders){
        if($cursor -ge $lines.Count-1 -or $lines[$cursor] -cnotmatch '^F ([0-9]{1,4}) ([0-9]{1,6})$'){throw 'InvalidParityResponse'}
        $idx=[int]$Matches[1];$count=[int]$Matches[2];$cursor++
        if($idx -ne $index -or $count -gt 250000 -or $rows+$count -gt 250000){throw 'InvalidParityResponse'}
        $index++;if(-not $DeferRoutes -and $count -ne $meta.Count){$folderCountMismatch++}
        for($i=0;$i -lt $count;$i++){
            if($cursor -ge $lines.Count-1){throw 'InvalidParityResponse'}
            $line=$lines[$cursor];$cursor++;$date=$null
            $m=ConvertFrom-Fast6d1MetadataRow $line;$id=$m.EntryID
            $m | Add-Member NoteProperty FolderId $meta.Id
            $m | Add-Member NoteProperty DateMode $(if($meta.Sent){'S'}else{'R'})
            if($metadata.ContainsKey($id)){throw 'ParityDuplicateCandidate'}
            $metadata[$id]=$m
            if($m.SearchKey){if(-not $keyCounts.ContainsKey($m.SearchKey)){$keyCounts[$m.SearchKey]=0};$keyCounts[$m.SearchKey]++}
            if($m.Ordinary){
                try{$date=[datetime]::FromFileTimeUtc($m.DateFileTime).ToLocalTime()}catch{throw 'InvalidParityDate'}
                if($date.Year -ge 4500){throw 'InvalidParityDate'}
            }else{
                $exceptional++
                if($exceptional -gt 4096){throw 'ParityExceptionalLimit'}
                $live=Get-OPAARCH8e5ab1ExceptionalRow -Namespace $Snapshot.Namespace -EntryId $id -FolderId $meta.Id -StoreId ([string]$Snapshot.Store.StoreID) -FolderPath $meta.Path -PreferSentOn:$meta.Sent
                if($live.IsMail){$date=$live.Date}
            }
            if(-not $seen.Add($id)){throw 'ParityDuplicateCandidate'}
            if($null -ne $date -and $date -lt $Cutoff){[void]$native.Add([pscustomobject]@{EntryID=$id;FolderId=$meta.Id;ArchiveDate=$date;Route=$(if(-not $DeferRoutes){Get-Fast1Route $meta $date})})}
        }
        $rows+=$count
    }
    if($cursor -ne $lines.Count-1 -or $lines[$cursor] -cnotmatch '^Z ([0-9]{1,6})$' -or [int]$Matches[1] -ne $rows){throw 'InvalidParityResponse'}
    [pscustomobject]@{Native=$native;Metadata=$metadata;KeyCounts=$keyCounts;Bits=$bits;Hierarchy=$hier;Rows=$rows;Exceptional=$exceptional;FolderMismatch=$folderCountMismatch}
}
function Compare-Fast1Parity {param($Snapshot,[string]$Output,[string]$Nonce,[datetime]$Cutoff,[int]$BatchSize,[string]$HistoryDirectory,[string]$SourcePst,[string]$ProfileName,$LiveLease,$SourceContext,[int]$TimeoutSeconds,[switch]$PlanRoutes,[switch]$RequireStableRows,[hashtable]$PlanSink,[hashtable]$Meter)
    if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter NativeDecodeMs}
    $decoded=ConvertFrom-Fast6e1NativeRows $Snapshot $Output $Nonce $Cutoff
    $first=$Snapshot.Snapshot
    $native=$decoded.Native
    $metadata=$decoded.Metadata
    $keyCounts=$decoded.KeyCounts
    $bits=$decoded.Bits
    $hier=$decoded.Hierarchy
    $rows=$decoded.Rows
    $exceptional=$decoded.Exceptional
    $folderCountMismatch=$decoded.FolderMismatch
    if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter SafeSecondScanMs}
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $second=Get-Fast1SafeSnapshot $Snapshot.Namespace $Snapshot.Store $Snapshot.Root $Cutoff
    $watch.Stop()
    if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter SelectionComparisonMs}
    $decision=Compare-Fast6e1aSnapshots -First $first -Second $second -Metadata $metadata -NativeCandidates $native.ToArray() -BatchSize $BatchSize -Cutoff $Cutoff -RequireStableRows:$RequireStableRows
    $stable=$decision.Stable
    $cmp=$decision.Comparison
    $match=$decision.Match
    $pass=$match -and $first.Candidates.Count -gt 0
    $status=if(-not $match -and -not $stable){'Inconclusive'}elseif($pass){'RawSelectionMatched'}elseif($match){'NoRawCandidates'}else{'SelectionMismatch'}
    $result=[pscustomobject]@{Status=$status;Reason=$(if(-not $match -and -not $stable){'SafeSnapshotChanged'}elseif($decision.Details.OutsideSelectionGrowthAccepted){'OutsideSelectionGrowth'}elseif($pass){'ReadOnlyRawCandidateParity'}elseif($match){'EmptyRawCandidateSet'}else{'CandidateOrCountMismatch'});Bits=$bits;HierarchyRows=$hier;SafeFolders=$first.Folders.Count;SafeRows=$first.Rows;NativeRows=$rows;SafeCandidates=$first.Candidates.Count;NativeCandidates=$native.Count;SafeOnly=$cmp.SafeOnly;NativeOnly=$cmp.NativeOnly;DateMismatch=$cmp.DateMismatch;RouteMismatch=$cmp.RouteMismatch;RankMismatch=$cmp.RankMismatch;ExceptionalNativeRows=$exceptional;FolderCountMismatch=$folderCountMismatch;SafeStable=$stable;RawSelectionParityProven=$pass}
    foreach($name in @('CutoffMismatch','NativeUnadjustedDateMismatch','DateToleranceAccepted','DateDeltaMaxTicks','DateDeltaSubMillisecond','DateDeltaSubSecond','UnresolvedDateDeltaMaxTicks','UnadjustedRankMismatch','NearTieRankAccepted')){$result | Add-Member NoteProperty $name $cmp.$name}
    $result | Add-Member NoteProperty DateToleranceSeconds 1
    $result | Add-Member NoteProperty Stability $decision.Details
    $result | Add-Member NoteProperty SafeSecondScanMs ([math]::Round($watch.Elapsed.TotalMilliseconds,1))
    $history=$null
    if($PlanRoutes -and $HistoryDirectory -and $match){
        . (Join-Path $PSScriptRoot 'Fast6cRouting.ps1')
        if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ArchiveInventoryMs}
        $inventory=@(Get-Fast6cArchiveInventory $SourcePst)
        if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter OtherMs}
        $history=& (Join-Path $PSScriptRoot 'Test-OPAFast6e1LiveHistory.ps1') -HistoryDirectory $HistoryDirectory -OriginalSourcePst $SourcePst -SourceStoreId ([string]$Snapshot.Store.StoreID) -ProfileName $ProfileName -ExistingArchiveParts $inventory.Count -LiveLease $LiveLease -SourceContext $SourceContext -TimeoutSeconds $TimeoutSeconds -CompareCandidates -ReplayProofs -SafeCandidates $first.Candidates -NativeCandidates $native.ToArray() -BatchSize $BatchSize -RouteFolders $first.Folders -RouteArchiveParts $inventory -RouteCutoff $Cutoff -RouteNamespace $Snapshot.Namespace -NativeMetadata $metadata -NativeKeyCounts $keyCounts -PlanSink $PlanSink -Meter $Meter
        if($history.RouteHistoryFiltered){$result | Add-Member NoteProperty RouteSummary $history.RouteSummary}
    }
    $result | Add-Member NoteProperty HistoryResult $history
    return $result
}
