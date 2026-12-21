#requires -Version 5.1
# No transactions, history, attachment, creation or writer. Clean is a
# point-in-time observation, never a reservation. Benchmark ignores ownership.
function Assert-OPAFast6e2bClean([string]$Source){
    $parent=[IO.Path]::GetDirectoryName($Source)
    $prefix=[IO.Path]::GetFileNameWithoutExtension($Source)+'.Archive-'
    foreach($path in [IO.Directory]::EnumerateFileSystemEntries($parent)){
        $name=[IO.Path]::GetFileName($path)
        if($name -in @('OutlookPOP3Archive-Transactions','FastHistory','ARCH4.pending','Fast.pending','DuplicateIndex.json','DuplicateIndex.jsonl')){
            throw 'HistoryPresent'
        }
        if($name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $name.EndsWith('.pst',[StringComparison]::OrdinalIgnoreCase)){
            throw 'ArchivePresent'
        }
    }
}

function Get-OPAFast6e2bFolders($Session){
    Clear-OPAWellKnownFolderCache
    $map=Get-OPAWellKnownFolderEntryIds -Store $Session.Store
    $queue=[Collections.Generic.Queue[object]]::new()
    $seen=@{}
    $queue.Enqueue(@{Node=$Session.Root;Root=$true;Sent=$false})
    while($queue.Count){
        $next=$queue.Dequeue()
        $folder=$next.Node
        $id=[string]$folder.EntryID
        Assert-Fast2cHex $id
        if($seen.ContainsKey($id) -or [string]$folder.StoreID -ine $Session.Context.Store){throw 'FolderIdentity'}
        $seen[$id]=$true
        $name=[string]$folder.Name
        if(-not $next.Root -and (Test-OPAExcludedSystemFolder -Name $name -EntryID $id -WellKnownEntryIdMap $map)){continue}
        $path=[string]$folder.FolderPath
        if($next.Root -and $path -notmatch '^\\\\[^\\]+$'){throw 'InvalidRootPath'}
        $sent=$next.Sent -or (Test-OPASentLikeFolder -Name $name -EntryID $id -WellKnownEntryIdMap $map)
        # The reader supplies row counts. Never open Items or GetTable here.
        if($next.Root -or [int]$folder.DefaultItemType -eq 0){
            [pscustomobject]@{Id=$id;Name=$name;Path=$path;Sent=$sent;Folder=$folder}
        }
        foreach($child in $folder.Folders){
            if($seen.Count+$queue.Count -ge 4096){throw 'FolderLimit'}
            $queue.Enqueue(@{Node=$child;Root=$false;Sent=$sent})
        }
    }
}

function Read-OPAFast6e2bRows([string]$Text,[string]$Nonce,[object[]]$Folders,[datetime]$Cutoff){
    if($Nonce -cnotmatch '^[0-9a-f]{32}$' -or $Text.Length -gt 33555000 -or $Folders.Count -lt 1 -or $Folders.Count -gt 4096){throw 'InvalidNativeScope'}
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines.Count -lt 3 -or $lines[0] -cnotmatch ('^OPA-FAST6D1/1 '+$Nonce+' ParityRows (32|64) ([0-9]{1,6})$')){throw 'NativeHeaderMismatch'}
    $bits=[int]$Matches[1];$hierarchy=[int]$Matches[2]
    $ids=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $keys=@{};$older=[Collections.Generic.List[object]]::new()
    $pos=1;$total=0;$exceptional=0
    for($i=0;$i -lt $Folders.Count;$i++){
        if($pos -ge $lines.Count-1 -or $lines[$pos] -cnotmatch '^F ([0-9]{1,4}) ([0-9]{1,6})$'){throw 'NativeFolderResponse'}
        $index=[int]$Matches[1];$count=[int]$Matches[2];$pos++
        if($index -ne $i -or $total+$count -gt 250000){throw 'NativeFolderCount'}
        $folder=$Folders[$i]
        $dateMode=if($folder.Sent){'S'}else{'R'}
        for($j=0;$j -lt $count;$j++){
            if($pos -ge $lines.Count-1){throw 'NativeRowTruncated'}
            $m=ConvertFrom-Fast6d1MetadataRow $lines[$pos]
            $pos++
            if(-not $ids.Add($m.EntryID)){throw 'DuplicateNativeIdentity'}
            # Include newer and exceptional rows in the uniqueness domain.
            if($m.SearchKey){
                if($keys.ContainsKey($m.SearchKey)){$keys[$m.SearchKey]++}else{$keys[$m.SearchKey]=1}
            }
            if(-not $m.Ordinary){$exceptional++;continue}
            $date=[datetime]::FromFileTimeUtc($m.DateFileTime).ToLocalTime()
            if($date.Year -ge 4500){throw 'NativeDateInvalid'}
            if($date -ge $Cutoff){continue}
            $older.Add([pscustomobject]@{
                EntryID=$m.EntryID;FolderId=$folder.Id;ArchiveDate=$date;DateMode=$dateMode
                SearchKey=$m.SearchKey;SizeBytes=$m.SizeBytes;Ordinary=$true;DateFileTime=$m.DateFileTime
            })
        }
        $total+=$count
    }
    if($pos -ne $lines.Count-1 -or $lines[$pos] -cnotmatch '^Z ([0-9]{1,6})$' -or [int]$Matches[1] -ne $total){throw 'NativeTotalMismatch'}
    [pscustomobject]@{Rows=$total;Bits=$bits;Hierarchy=$hierarchy;Exceptional=$exceptional;Older=$older;KeyCounts=$keys}
}

function Select-OPAFast6e2bBatch($Decoded,[ValidateRange(1,500)][int]$BatchSize,$History=$null){
    # Fixed-width local ticks plus uppercase hex EntryID give the existing
    # ArchiveDate,EntryID order. Only the first BatchSize keys are kept.
    $rank=[Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
    $byRank=@{};$missing=0;$duplicate=0;$unknown=0;$eligible=0
    $safe=$null
    $safeMoved=0;$safeHeld=0;$safeThreat=0;$safeDeferred=0
    $retryRows=[Collections.Generic.List[object]]::new()
    $moved=0;$conflict=0;$cooldown=0;$due=0
    if($null -ne $History){
        if($History.ContainsKey('Safe')){$safe=$History.Safe}
        $index=$History.Index
        if(-not $index.Compact -or $index.Invalid -or $null -ne $index.Pending){throw 'IndexNotReady'}
    }
    foreach($m in $Decoded.Older){
        if(-not $m.SearchKey){$missing++;continue}
        if($Decoded.KeyCounts[$m.SearchKey] -ne 1){$duplicate++;continue}
        if($m.SizeBytes -le 0){$unknown++;continue}
        # Apply history before the bounded rank so exclusions cannot starve a batch.
        if($null -ne $History){
            if($index.Ids.ContainsKey($m.EntryID)){
                if($index.Ids[$m.EntryID] -ine $m.SearchKey){$conflict++;continue}
                if(-not $index.Last.ContainsKey($m.EntryID)){$moved++;continue}
                $retry=$index.Last[$m.EntryID]
                if($retry.Disposition -cne 'NotMovedObserved' -or $retry.SearchKey -cne $m.SearchKey){$conflict++;continue}
                if($History.AsOf -lt $retry.Time.AddMinutes(30)){$cooldown++;continue}
                $due++
            }elseif($index.Keys.ContainsKey($m.SearchKey)){$conflict++;continue}
        }
        if($null -ne $safe){
            $id=$m.EntryID
            if($safe.Moved.ContainsKey($id)){$safeMoved++;continue}
            if($safe.Held.ContainsKey($id)){$safeHeld++;continue}
            if($safe.Threat.ContainsKey($id)){$safeThreat++;continue}
            if($safe.Deferred.ContainsKey($id)){
                $safeDeferred++
                $ticks=$safe.Deferred[$id]
                if($ticks -gt 0 -and $History.AsOf.UtcDateTime.Ticks -ge $ticks){$retryRows.Add($m)}
                continue
            }
        }
        $eligible++
        $key=$m.ArchiveDate.Ticks.ToString('D19',[Globalization.CultureInfo]::InvariantCulture)+$m.EntryID
        if($rank.Count -eq $BatchSize){
            $last=$rank.Max
            if([string]::CompareOrdinal($key,$last) -ge 0){continue}
            [void]$rank.Remove($last)
            $byRank.Remove($last)
        }
        if(-not $rank.Add($key)){throw 'DuplicateRank'}
        $byRank[$key]=$m
    }
    $metadata=@{}
    $batch=@(foreach($key in $rank){
        $candidate=$byRank[$key]
        $metadata[$candidate.EntryID]=$candidate
        $candidate
    })
    $phase=if($eligible){'Ordinary'}else{'None'}
    # These rows already passed Fast identity and metadata checks.
    if(-not $eligible -and $retryRows.Count){
        $phase='Retry'
        $eligible=$retryRows.Count
        $safeDeferred-=$eligible
        $retryBatch=Select-OPAFast6e2bBatch @{Older=$retryRows;KeyCounts=$Decoded.KeyCounts} $BatchSize
        $metadata=$retryBatch.Metadata
        $batch=$retryBatch.Candidates
    }
    $safeExcluded=$safeMoved+$safeHeld+$safeThreat+$safeDeferred
    $skipped=$missing+$duplicate+$unknown
    if($eligible+$safeExcluded+$skipped+$moved+$conflict+$cooldown -ne $Decoded.Older.Count -or $batch.Count -ne [math]::Min($BatchSize,$eligible)){throw 'StandaloneSelectionAccounting'}
    [pscustomobject]@{Candidates=$batch;Metadata=$metadata;Eligible=$eligible;Skipped=$skipped;Missing=$missing;Duplicate=$duplicate;Unknown=$unknown;MovedExcluded=$moved;IdentityConflicts=$conflict;RetryCooldown=$cooldown;RetryDue=$due
        SafeExcluded=$safeExcluded;SafeMovedExcluded=$safeMoved;SafeHeldExcluded=$safeHeld;SafeThreatExcluded=$safeThreat
        SafeDeferredExcluded=$safeDeferred;SafeRetryCandidates=$retryRows.Count;SelectionPhase=$phase}
}

function Set-OPAFast6e2bPhase($Clock,[string]$Name){
    $now=$Clock.Watch.Elapsed.TotalMilliseconds
    $Clock.Times[$Clock.Phase]=[math]::Round(($now-$Clock.Last),3)
    $Clock.Phase=$Name;$Clock.Last=$now
}

function Invoke-OPAFast6e2bPlan {
    param([string]$SourcePst,[string]$ProfileName,[bool]$TestConfirmed,
          [ValidateSet('Clean','Benchmark')][string]$Mode,[datetime]$Cutoff,
          [ValidateRange(1,500)][int]$BatchSize,[ValidateRange(5,300)][int]$TimeoutSeconds,$ReaderChannel=$null,$History=$null)
    $clock=@{Watch=[Diagnostics.Stopwatch]::StartNew();Phase='InputMs';Last=0.0;Times=[ordered]@{}}
    $session=$null;$reader=$null
    $r=[pscustomobject]@{
        Schema='OPA.Fast6e2b.Standalone.1';Mode=$Mode;Status='Blocked';Reason='Input';Stage='Input'
        CleanLayoutObserved=$false;HistoryRead=$false;HistoryFiltered=$false;SafeScans=0;NativeScans=0
        Cutoff=$Cutoff;BatchSize=$BatchSize;NativeBits=0;Folders=0;Rows=0;ExceptionalRows=0;OlderOrdinary=0
        Eligible=0;MissingSearchKey=0;DuplicateSourceKey=0;UnknownSize=0;MetadataSkipped=0;Selected=0
        Planned=0;CapacityDeferred=0;NewArchiveParts=0;Groups=@();EstimatedReservedBytes=0
        WriterPermit=$false;WriterLaunches=0;MoveInvocations=0;CreatedFolders=0;JournalWrites=0;ProductionReady=$false
        Timings=$null;TotalMs=0.0
    }
    try{
        if(-not $TestConfirmed -or -not $ProfileName.Trim() -or $ProfileName -ieq 'OPA-FAST2C'){throw 'ExplicitTestOnly'}
        $source=Get-Fast2cLocalPath $SourcePst
        if([IO.Path]::GetExtension($source) -ine '.pst'){throw 'LocalPstRequired'}
        if($Mode -eq 'Clean'){Assert-OPAFast6e2bClean $source}
        Set-OPAFast6e2bPhase $clock OutlookConnectMs
        $ctx=Get-Fast6e2Context $source $ProfileName
        if($null -ne $History){
            if($Mode -ne 'Benchmark' -or $null -eq $ReaderChannel){throw 'IndexRequiresReader'}
            Assert-OPAFast6e2cScope $History $ctx
            $r.HistoryRead=$History.Enrolled
        }
        $session=Open-OPAFast6e2aSession $ctx $ProfileName
        Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
        if($session.Store.StoreID -ine $ctx.Store -or $session.Store.FilePath -ine $source -or $session.Root.EntryID -ine $ctx.Root){throw 'SourceRootMismatch'}
        Set-OPAFast6e2bPhase $clock FolderInventoryMs
        $folders=@(Get-OPAFast6e2bFolders $session)
        if(-not $folders.Count -or $folders[0].Id -ine $ctx.Root){throw 'RootMissing'}
        $r.Folders=$folders.Count
        $session.Snapshot=[pscustomobject]@{Folders=$folders}
        Set-OPAFast6e2bPhase $clock ReaderSetupMs
        if($null -eq $ReaderChannel){$reader=Open-Fast6d3Binary 'OPAFast6d1Reader.exe'}
        elseif($Mode -cne 'Benchmark'){throw 'HostBenchmarkOnly'}
        $nonce=[guid]::NewGuid().ToString('N')
        $wire=(@('OPA-FAST1/3',$nonce,[string]$ctx.Pid,[string]$ctx.Start,$ctx.Store,$ctx.Root,$ctx.ProfileHex) -join [char]10)+[char]10
        $wire+=Get-Fast1ParityRequest $session
        Set-OPAFast6e2bPhase $clock NativeScanMs
        $r.NativeScans++
        if($null -eq $ReaderChannel){
            $native=Invoke-Fast5bNative $reader.Path '--parity' $wire $TimeoutSeconds
            if($native.ExitCode -ne 0){throw 'ReaderFailed'}
        }else{
            $native=Invoke-OPAFast6e2b2Scan $ReaderChannel $nonce $wire
        }
        Set-OPAFast6e2bPhase $clock NativeDecodeMs
        $d=Read-OPAFast6e2bRows $native.Output $nonce $folders $Cutoff
        if($null -ne $ReaderChannel -and $d.Bits -ne $ReaderChannel.Bits){throw 'HostArchitectureChanged'}
        $r.NativeBits=$d.Bits;$r.Rows=$d.Rows;$r.ExceptionalRows=$d.Exceptional;$r.OlderOrdinary=$d.Older.Count
        Set-OPAFast6e2bPhase $clock SelectionMs
        $s=Select-OPAFast6e2bBatch $d $BatchSize $History
        if($null -ne $History){
            $r.HistoryFiltered=$true
            foreach($field in @('MovedExcluded','IdentityConflicts','RetryCooldown','RetryDue','SafeExcluded','SafeMovedExcluded','SafeHeldExcluded','SafeThreatExcluded','SafeDeferredExcluded','SafeRetryCandidates','SelectionPhase')){
                $r | Add-Member NoteProperty $field $s.$field
            }
        }
        $r.Eligible=$s.Eligible;$r.MissingSearchKey=$s.Missing;$r.DuplicateSourceKey=$s.Duplicate
        $r.UnknownSize=$s.Unknown;$r.MetadataSkipped=$s.Skipped
        Set-OPAFast6e2bPhase $clock RoutePlanningMs
        $checkRoutes=$null -ne $History -and $History.ContainsKey('Routes')
        $archiveParts=@()
        if($checkRoutes){$archiveParts=$History.Routes.Parts}
        $plan=New-Fast6cRoutePlan -SourcePst $source -Folders $folders -Candidates $s.Candidates -ArchiveParts $archiveParts -Cutoff $Cutoff -BatchSize $BatchSize
        Set-OPAFast6e2bPhase $clock MetadataAllocationMs
        $disk=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($source))
        $allocation=New-Fast6d1MetadataAllocation -SourcePst $source -RoutePlan $plan -ArchiveParts $archiveParts -Metadata $s.Metadata -KeyCounts $d.KeyCounts -FreeBytes $disk.AvailableFreeSpace
        $summary=Get-Fast6d1MetadataSummary $allocation
        if($summary.MetadataSkipped -or $summary.Selected -ne $s.Candidates.Count -or $summary.Selected -ne ($summary.Allocated+$summary.CapacityDeferred)){throw 'StandaloneAllocationAccounting'}
        if($null -ne $ReaderChannel){
            Set-OPAFast6e2bPhase $clock PlanComparisonMs
            $ReaderChannel.PlanHash=Get-OPAFast6e2b2PlanHash $s.Candidates $allocation.Allocation
            $ReaderChannel.SnapshotHash=[string]$d.Hierarchy+'/'+$native.Digest
        }
        if($checkRoutes){
            Set-OPAFast6e2bPhase $clock DestinationMs
            Invoke-OPAFast6e2eProbe $History $session $folders $allocation.Allocation $Cutoff $TimeoutSeconds $ReaderChannel
        }
        Set-OPAFast6e2bPhase $clock RecheckMs
        Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
        if($Mode -eq 'Clean'){
            Assert-OPAFast6e2bClean $source
            $r.CleanLayoutObserved=$true
        }
        $r.Selected=$summary.Selected;$r.Planned=$summary.Allocated;$r.CapacityDeferred=$summary.CapacityDeferred
        $r.NewArchiveParts=$summary.NewArchiveParts;$r.Groups=$summary.Groups;$r.EstimatedReservedBytes=$summary.EstimatedReservedBytes
        $r.Status=if($Mode -eq 'Clean'){'CleanPlanReady'}else{'BenchmarkCompleted'}
        $r.Reason=if($Mode -eq 'Benchmark'){'HypotheticalNewArchives'}else{'ReadOnlyCleanLayout'}
        $r.Stage='Completed'
    }catch{
        $r.Stage=$clock.Phase -replace 'Ms$',''
        $r.Reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$_.Exception.Message}else{'StandaloneFailure'}
    }finally{
        Set-OPAFast6e2bPhase $clock CleanupMs
        try{if($null -ne $reader){$reader.Lease.Dispose()}}
        finally{if($null -ne $session){Close-Fast1ParityContext $session}}
        $clock.Watch.Stop()
        Set-OPAFast6e2bPhase $clock Done
        $r.Timings=[pscustomobject]$clock.Times
        $r.TotalMs=[math]::Round($clock.Last,3)
    }
    return $r
}
