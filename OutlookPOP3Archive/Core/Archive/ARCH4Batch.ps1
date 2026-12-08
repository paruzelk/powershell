#requires -Version 5.1
# ARCH4 controlled test batch: original selection, mover, witness and verifier.
# One pending batch per shared-index directory. Resume only reconciles receipts.
. (Join-Path $PSScriptRoot 'OperationJournal.ps1')
. (Join-Path $PSScriptRoot 'ARCH6Deferred.ps1')
. (Join-Path $PSScriptRoot 'ARCH7bLiveVerification.ps1')
. (Join-Path $PSScriptRoot 'ARCH7cRecovery.ps1')

function Assert-OPAARCH4Candidate {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Item,
          [Parameter(Mandatory=$true)][object]$SourceFolder,
          [Parameter(Mandatory=$true)][object]$Candidate,
          [Nullable[datetime]]$Cutoff)
    $parent=$null
    try {
        $parent=$Item.Parent
        if($null -eq $parent -or [int]$Item.Class -ne 43 -or
           [string]$Item.EntryID -ine [string]$Candidate.EntryID -or
           [string]$parent.EntryID -ine [string]$SourceFolder.EntryID -or
           [string]$parent.StoreID -ine [string]$SourceFolder.StoreID -or
           [string]$Item.Subject -cne [string]$Candidate.Subject -or
           [string](Get-OPAInternetMessageId -Item $Item) -cne [string]$Candidate.InternetMessageId){
            throw 'ARCH4 selected mail no longer matches source identity/folder.'
        }
        $store=$SourceFolder.Store
        $map=Get-OPAWellKnownFolderEntryIds -Store $store
        $sent=Test-OPASentLikeFolder -Name ([string]$SourceFolder.Name) -EntryID ([string]$SourceFolder.EntryID) -WellKnownEntryIdMap $map -FolderPath ([string]$SourceFolder.FolderPath) -Store $store
        $date=Get-OPAArchiveItemDate -Item $Item -PreferSentOn:$sent
        if($null -eq $date -or ([datetime]$date).Ticks -ne ([datetime]$Candidate.ReceivedTime).Ticks -or
           ($null -ne $Cutoff -and $date -ge $Cutoff)){
            throw 'ARCH4 selected mail date/cutoff changed before claim.'
        }
    } finally { Release-OPAComObject -Object $parent }
}

function Assert-OPAARCH4Destination {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Namespace,
          [Parameter(Mandatory=$true)][object]$SourceFolder,
          [Parameter(Mandatory=$true)][object]$Destination)
    $id=[string]$Destination.Store.StoreID
    if(-not $id -or $id -ieq [string]$SourceFolder.StoreID -or
       $id -ine [string]$Destination.Folder.StoreID -or
       [IO.Path]::GetFullPath([string]$Destination.Store.FilePath) -ine [IO.Path]::GetFullPath([string]$Destination.Path) -or
       $id -ieq [string]$Namespace.DefaultStore.StoreID){
        throw 'ARCH4 destination is not a distinct archive store.'
    }
    foreach($account in @($Namespace.Accounts)){
        $delivery=$account.DeliveryStore
        if($null -ne $delivery -and [string]$delivery.StoreID -ieq $id){
            throw 'ARCH4 destination is an account delivery store.'
        }
    }
}

function Assert-OPAARCH5Route {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$SourcePst,
          [Parameter(Mandatory=$true)][datetime]$ArchiveDate,
          [Parameter(Mandatory=$true)][string]$SourceFolderPath,
          [Parameter(Mandatory=$true)][string]$TargetFolderPath,
          [Parameter(Mandatory=$true)][string]$ArchivePst,
          [Parameter(Mandatory=$true)][string]$Grouping,[switch]$AllowLocalFolderDeferral)
    $parts=@($TargetFolderPath -split '\\' | Where-Object {$_})
    $relative=($parts | Select-Object -Skip 1) -join '\'
    $expected=Get-OPAArchiveTargetPath -ReceivedTime $ArchiveDate -SourceFolderPath $SourceFolderPath -Grouping $Grouping
    $base=[regex]::Escape([IO.Path]::GetFileNameWithoutExtension($SourcePst))
    $year=$ArchiveDate.Year
    if([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($ArchivePst)) -ine [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($SourcePst)) -or
       [IO.Path]::GetFileName($ArchivePst) -inotmatch ('^'+$base+'\.Archive-'+$year+'(?:-\d{2,})?\.pst$')){
        throw 'ARCH5 ArchiveRouteMismatch: destination year/part or folder hierarchy differs from selected source.'
    }
    if($parts.Count -lt 2 -or $relative -ine $expected){
        $groupParts=@(Get-OPAArchiveGroupParts -Date $ArchiveDate -Grouping $Grouping)
        $prefix=[string]::Join('\',[string[]]$groupParts)
        if($AllowLocalFolderDeferral -and $prefix -and $relative.StartsWith($prefix+'\',[StringComparison]::OrdinalIgnoreCase)){
            throw 'ARCH8c6 FolderRouteUnavailable: destination folder hierarchy differs before Move.'
        }
        throw 'ARCH5 ArchiveRouteMismatch: destination year/part or folder hierarchy differs from selected source.'
    }
}

function Select-OPAARCH5SourceFolders {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$EligibleFolders,[string[]]$IncludeFolderPath)
    if(@($IncludeFolderPath | Where-Object {$_}).Count -eq 0){return $EligibleFolders}
    foreach($path in $IncludeFolderPath){
        if([string]::IsNullOrWhiteSpace($path) -or @($EligibleFolders | Where-Object {[string]$_.FolderPath -ieq $path}).Count -ne 1){
            throw ('ARCH5 source folder not uniquely eligible: '+$path)
        }
    }
    return @($EligibleFolders | Where-Object {$IncludeFolderPath -icontains [string]$_.FolderPath})
}

function Get-OPAARCH4OperationPath {
    param([Parameter(Mandatory=$true)][object]$Transaction)
    return ([string]$Transaction.Path -replace '\.json$','.arch4.operations.jsonl')
}

function Read-OPAARCH4StepRecords {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Path)
    if(-not [IO.File]::Exists($Path)){throw 'ARCH4 step journal missing; preserve pending batch.'}
    $bytes=[IO.File]::ReadAllBytes($Path)
    if($bytes.Length -eq 0 -or $bytes[$bytes.Length-1] -ne 10){
        throw 'ARCH4 step journal has an incomplete tail; no automatic recovery.'
    }
    $lines=([Text.UTF8Encoding]::new($false,$true)).GetString($bytes) -split '\r?\n'
    for($i=0;$i -lt ($lines.Count-1);$i++){
        if([string]::IsNullOrWhiteSpace($lines[$i])){throw 'ARCH4 empty step record.'}
        $row=ConvertFrom-Json -InputObject $lines[$i] -ErrorAction Stop
        if($null -eq $row -or $row -is [array] -or -not $row.Step){throw 'ARCH4 invalid step record.'}
        $row
    }
}

function Get-OPAARCH4ReturnedState {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Steps,
          [Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Events,
          [Parameter(Mandatory=$true)][string]$SourceStoreId,[switch]$AllowIndeterminateItem)
    $planned=@{};$claims=@{};$returns=@{};$done=@{};$ordered=New-Object 'System.Collections.Generic.List[object]'
    $claimOrder=New-Object 'System.Collections.Generic.List[object]';$unknown=@{}
    $archiveIds=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach($p in @($Transaction.State.PlannedItems)){
        $id=[string]$p.EntryId
        if(-not $id -or $planned.ContainsKey($id)){throw 'ARCH4 invalid planned identity.'}
        $planned[$id]=$p
    }
    if($planned.Count -ne [int]$Transaction.State.Planned -or $planned.Count -gt [int]$Transaction.State.Limit){
        throw 'ARCH4 invalid durable plan.'
    }
    foreach($s in $Steps){
        $id=[string]$s.EntryId
        switch -CaseSensitive ([string]$s.Step){
            'Move Started' {
                if(-not $planned.ContainsKey($id) -or $claims.ContainsKey($id) -or
                   [string]$s.SourceFolderPath -ine [string]$planned[$id].SourceFolderPath -or
                   -not $s.ArchivePst -or -not $s.TargetFolderPath -or
                   -not (Test-OPA265ARCH2bWitnessSchema -Witness $s.SourceSemanticWitness)){
                    throw 'ARCH4 invalid or repeated pre-Move claim.'
                }
                $claims[$id]=$s;[void]$claimOrder.Add($s)
            }
            'Move Indeterminate' {
                if(-not $AllowIndeterminateItem){throw 'ARCH4 indeterminate COM Move; manual reconciliation required; no retry.'}
                if(-not $claims.ContainsKey($id) -or $returns.ContainsKey($id) -or $unknown.ContainsKey($id) -or $claimOrder[$claimOrder.Count-1].EntryId -ine $id){throw 'ARCH8c3 invalid indeterminate claim.'}
                $c=$claims[$id]
                if($s.ArchivePst -ine $c.ArchivePst -or $s.SourceFolderPath -ine $c.SourceFolderPath -or $s.TargetFolderPath -ine $c.TargetFolderPath){throw 'ARCH8c3 indeterminate route mismatch.'}
                $unknown[$id]=$s
            }
            'ARCH4 Move Returned' {
                if(-not $claims.ContainsKey($id) -or $returns.ContainsKey($id) -or $unknown.ContainsKey($id) -or
                   -not $s.ArchiveEntryId -or -not $archiveIds.Add([string]$s.ArchiveEntryId)){
                    throw 'ARCH4 missing claim or duplicate provider return.'
                }
                $c=$claims[$id];$p=$planned[$id]
                if([string]$s.ArchivePst -ine [string]$c.ArchivePst -or
                   [string]$s.TargetFolderPath -ine [string]$c.TargetFolderPath -or
                   [string]$s.SourceFolderPath -ine [string]$c.SourceFolderPath){
                    throw 'ARCH4 provider receipt differs from original claim route.'
                }
                $r=[pscustomobject]@{
                    SourceEntryId=$id;ArchiveEntryId=[string]$s.ArchiveEntryId
                    ArchivePst=[string]$s.ArchivePst;TargetFolderPath=[string]$s.TargetFolderPath
                    SourceFolderPath=[string]$s.SourceFolderPath
                    InternetMessageId=[string]$p.InternetMessageId;Subject=[string]$p.Subject;Sender=[string]$p.Sender
                    Size=$p.Size;ReceivedTime=$c.ReceivedTime
                    SourceSemanticWitness=$c.SourceSemanticWitness
                }
                $returns[$id]=$r
                [void]$ordered.Add($r)
            }
            'Move Completed' {throw 'ARCH4 unexpected legacy completion; manual review.'}
            'Move Reconciled' {throw 'ARCH4 unexpected legacy reconciliation; manual review.'}
        }
    }
    # Only the terminal claimed item may be abandoned; every Intent must still
    # match its original claim. No return, Reconciled or index row is invented.
    $unreturned=@($claimOrder | Where-Object {-not $returns.ContainsKey([string]$_.EntryId)})
    if($unreturned.Count -gt 0){
        if(-not $AllowIndeterminateItem -or $unreturned.Count -ne 1 -or $claimOrder[$claimOrder.Count-1].EntryId -ine $unreturned[0].EntryId){throw 'ARCH4 unresolved claim; no automatic retry or index mutation.'}
    }
    $count=$claimOrder.Count;$seq=0
    $held=@(Get-OPAARCH8a3HoldRows -Transaction $Transaction -Rows @($ordered.ToArray()) -SourceStoreId $SourceStoreId)
    $heldIds=@($held | ForEach-Object {[string]$_.SourceEntryId})
    $commitRows=@($ordered.ToArray() | Where-Object {$heldIds -inotcontains [string]$_.SourceEntryId})
    foreach($e in $Events){
        $seq++
        if([long]$e.Sequence -ne $seq -or [string]$e.TransactionId -cne [string]$Transaction.TransactionId -or
           [string]$e.OperationKind -cne 'MailMove' -or
           [string]$e.OperationId -cne [string]$e.SourceEntryId -or
           [string]$e.SourceStoreId -ine $SourceStoreId){
            throw 'ARCH4 invalid operation journal sequence/identity.'
        }
        $id=[string]$e.SourceEntryId
        if(-not $claims.ContainsKey($id)){throw 'ARCH4 operation journal lacks an original claim.'}
        $r=$claims[$id]
        if([string]$e.ArchivePst -ine $r.ArchivePst -or [string]$e.TargetFolderPath -ine $r.TargetFolderPath -or
           [string]$e.SourceFolderPath -ine $r.SourceFolderPath){throw 'ARCH4 original operation route mismatch.'}
        if($seq -le $count){
            if($e.Phase -cne 'Intent' -or $id -ine $claimOrder[$seq-1].EntryId){throw 'ARCH4 invalid Intent prefix.'}
        }else{
            $i=$seq-$count-1
            if($i -ge $commitRows.Count -or $e.Phase -cne 'Reconciled' -or $id -ine $commitRows[$i].SourceEntryId -or
               [string]$e.ArchiveEntryId -ine $commitRows[$i].ArchiveEntryId){throw 'ARCH4 invalid Reconciled prefix.'}
            $done[$id]=$true
        }
    }
    if($seq -lt $count){throw 'ARCH4 original OperationJournal Intent missing.'}
    return [pscustomobject]@{Rows=@($ordered.ToArray());HeldRows=$held;IndeterminateRows=$unreturned;Claimed=$count;Returned=$ordered.Count;Reconciled=$done.Count;Planned=$planned.Count;AwaitingRestart=(@($Steps | Where-Object {$_.Step -ceq 'ARCH4 Awaiting Restart'}).Count -eq 1);OperationEventCount=$Events.Count}
}

function Get-OPAARCH4OutlookProcess {
    [CmdletBinding()]
    param()
    $sessionId=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $p=@(Get-Process -Name OUTLOOK -ErrorAction Stop | Where-Object {$_.SessionId -eq $sessionId})
    if($p.Count -ne 1){throw 'ARCH4 requires one identifiable Outlook process in this Windows session.'}
    return [pscustomobject]@{Id=[int]$p[0].Id;StartUtcTicks=[long]$p[0].StartTime.ToUniversalTime().Ticks}
}

function Write-OPAARCH4Pending {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Path,[Parameter(Mandatory=$true)][object]$Record)
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $Record -Depth 8 -Compress))
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
    try { $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true) }
    finally { $stream.Dispose() }
}

function Get-OPAARCH4ReturnedFromDisk {
    param([Parameter(Mandatory=$true)][object]$Transaction,[Parameter(Mandatory=$true)][string]$SourceStoreId,[switch]$AllowIndeterminateItem,[switch]$IncludeSteps)
    # ReadAllBytes opens a new Windows handle; flush and close the original
    # append stream first, then re-open on the next append if necessary.
    Sync-OPAStepJournalStreams
    Close-OPAStepJournalStreams
    $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $Transaction))
    $events=@();$op=Get-OPAARCH4OperationPath -Transaction $Transaction
    if([IO.File]::Exists($op)){
        $journal=Read-OPAOperationJournal -Path $op
        if($journal.TrailingPartial){throw 'ARCH4 operation journal incomplete tail; no retry.'}
        $events=@($journal.Events)
    }
    $state=Get-OPAARCH4ReturnedState -Transaction $Transaction -Steps $steps -Events $events -SourceStoreId $SourceStoreId -AllowIndeterminateItem:$AllowIndeterminateItem
    if($IncludeSteps){$state | Add-Member -NotePropertyName DiskSteps -NotePropertyValue $steps}
    return $state
}

# In-memory lookup built only from a freshly imported index. No persistent
# cache or changed last-wins import policy; preserve the old first-match lookup.
function Get-OPAARCH8e2IndexLookup {
    [CmdletBinding()]
    param([object]$Index)
    $lookup=[System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($entry in @($Index.Entries)){
        if($null -eq $entry){continue}
        $id=[string]$entry.SourceEntryId
        if(-not [string]::IsNullOrWhiteSpace($id) -and -not $lookup.ContainsKey($id)){$lookup.Add($id,$entry)}
    }
    return ,$lookup
}

function Complete-OPAARCH4VerifiedBatch {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][object]$State,
          [Parameter(Mandatory=$true)][object]$Verification,
          [Parameter(Mandatory=$true)][string]$SourceStoreId,[switch]$AllowItemHold,[System.Collections.IDictionary]$ARCH8eMetrics)
    if(-not $Verification.Verified -or -not $Verification.EntryIdsVerified -or
       -not $Verification.SemanticWitnessRequired -or -not $Verification.AllRequiredOriginalSemanticWitnessesPresent -or
       [int]$Verification.ExpectedMoved -ne $State.Returned -or
       [int]$Verification.ExpectedEntryIdsChecked -ne $State.Returned -or
       @($Verification.MissingEntryIds).Count -gt 0 -or @($Verification.WarningEntryIds).Count -gt 0){
        # Diagnostic only: no witness payloads, no commit on a failed gate.
        $diagnostic=[ordered]@{TransactionId=[string]$Transaction.TransactionId;Returned=[int]$State.Returned;Verified=[bool]$Verification.Verified;EntryIdsVerified=[bool]$Verification.EntryIdsVerified;SemanticWitnessRequired=[bool]$Verification.SemanticWitnessRequired;AllRequiredOriginalSemanticWitnessesPresent=[bool]$Verification.AllRequiredOriginalSemanticWitnessesPresent;ExpectedMoved=$Verification.ExpectedMoved;ExpectedEntryIdsChecked=$Verification.ExpectedEntryIdsChecked;MissingEntryIds=@($Verification.MissingEntryIds);WarningEntryIds=@($Verification.WarningEntryIds)}
        Write-Host ('ARCH8a2 VERIFICATION_FAILURE '+(ConvertTo-Json -InputObject $diagnostic -Depth 5 -Compress))
        if(-not $AllowItemHold){throw 'ARCH4 independent full verification failed; no journal/index commit.'}
    }
    $held=@(Get-OPAARCH8a3StateHeldRows -State $State)
    if($AllowItemHold){
        $failures=@(Get-OPAARCH8a3ItemFailures -State $State -Verification $Verification)
        $held=@(Save-OPAARCH8a3Hold -Transaction $Transaction -State $State -Failures $failures -SourceStoreId $SourceStoreId)
    }elseif($held.Count -gt 0){throw 'ARCH8a3 held batch requires explicit long recovery.'}
    $heldIds=@($held | ForEach-Object {[string]$_.SourceEntryId})
    $rows=@($State.Rows | Where-Object {$heldIds -inotcontains [string]$_.SourceEntryId});$source=[string]$Transaction.State.SourcePst
    # All archive parts share the directory index. Reuse ONE fresh import
    # for Held fences and normal conflict checks in explicit long recovery.
    $idx=$null;$writeLookup=$null;$appendBuffer=$null
    $useBatchIndex=([bool]$AllowItemHold)
    if($useBatchIndex -and ($rows.Count -gt 0 -or $held.Count -gt 0)){
        $indexTick=[Diagnostics.Stopwatch]::GetTimestamp()
        $idx=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $State.Rows[0].ArchivePst -ARCH8eMetrics $ARCH8eMetrics
        $writeLookup=Get-OPAARCH8e2IndexLookup -Index $idx
        $appendBuffer=[System.Collections.Generic.List[object]]::new()
        if($null -ne $ARCH8eMetrics){$ARCH8eMetrics.CommitIndexPrepareTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$indexTick}
    }
    if($held.Count -gt 0){
        if($useBatchIndex){
            foreach($h in $held){if($writeLookup.ContainsKey([string]$h.SourceEntryId)){throw 'ARCH8a3 held identity already indexed; preserve pending.'}}
        }else{
            $holdIndex=Import-OPADuplicateIndex -ArchivePst $State.Rows[0].ArchivePst
            foreach($h in $held){if($null -ne (Test-OPADuplicateEntry -Index $holdIndex -SourceEntryId $h.SourceEntryId)){throw 'ARCH8a3 held identity already indexed; preserve pending.'}}
        }
    }
    if($rows.Count -gt 0){
        if(-not $useBatchIndex){$idx=Import-OPADuplicateIndex -ArchivePst $rows[0].ArchivePst}
        # Validate all conflicts before appending any Reconciled or index row.
        foreach($r in $rows){
            $e=$null
            if($useBatchIndex){
                if($writeLookup.ContainsKey([string]$r.SourceEntryId)){$e=$writeLookup[[string]$r.SourceEntryId]}
            }else{$e=Test-OPADuplicateEntry -Index $idx -SourceEntryId $r.SourceEntryId}
            if($null -ne $e -and ([string]$e.ArchiveEntryId -ine $r.ArchiveEntryId -or
                [string]$e.ArchivePst -ine $r.ArchivePst -or [string]$e.TargetFolderPath -ine $r.TargetFolderPath -or
                [string]$e.SourcePst -ine $source -or [string]$e.TransactionId -cne [string]$Transaction.TransactionId)){
                throw 'ARCH4 conflicting shared DuplicateIndex record; no commit.'
            }
        }
        for($i=[int]$State.Reconciled;$i -lt $rows.Count;$i++){
            $r=$rows[$i]
            [void](Write-OPAOperationJournalEvent -Path (Get-OPAARCH4OperationPath -Transaction $Transaction) -TransactionId $Transaction.TransactionId -OperationId $r.SourceEntryId -Sequence ([long]($State.Claimed+$i+1)) -Phase Reconciled -SourceEntryId $r.SourceEntryId -ArchiveEntryId $r.ArchiveEntryId -ArchivePst $r.ArchivePst -SourceStoreId $SourceStoreId -SourceFolderPath $r.SourceFolderPath -TargetFolderPath $r.TargetFolderPath -Message 'Independent original full semantic ArchiveVerifier passed')
        }
        $check=Get-OPAARCH4ReturnedFromDisk -Transaction $Transaction -SourceStoreId $SourceStoreId -AllowIndeterminateItem:$AllowItemHold
        if($check.Reconciled -ne $rows.Count){throw 'ARCH4 Reconciled readback incomplete.'}
        $indexTick=[Diagnostics.Stopwatch]::GetTimestamp()
        $appendOptions=@{}
        if($useBatchIndex){$appendOptions=@{ARCH8e4Lookup=$writeLookup;ARCH8e4AppendBuffer=$appendBuffer}}
        foreach($r in $rows){
            $present=if($useBatchIndex){$writeLookup.ContainsKey([string]$r.SourceEntryId)}else{$null -ne (Test-OPADuplicateEntry -Index $idx -SourceEntryId $r.SourceEntryId)}
            if(-not $present){
                Add-OPADuplicateEntry @appendOptions -Index $idx -SourceEntryId $r.SourceEntryId -ArchiveEntryId $r.ArchiveEntryId -ArchivePst $r.ArchivePst -SourceFolderPath $r.SourceFolderPath -TargetFolderPath $r.TargetFolderPath -ReceivedTime ([datetime]$r.ReceivedTime) -Subject $r.Subject -TransactionId $Transaction.TransactionId -TransactionLimit ([int]$Transaction.State.Limit) -ArchiveGrouping ([string]$Transaction.State.ArchiveGrouping) -SourcePst $source -OlderThanMonths ([int]$Transaction.State.OlderThanMonths) -ArchiveCutoff ([string]$Transaction.State.ArchiveCutoff)
                Sync-OPADuplicateJournalStreams
            }
        }
        if($useBatchIndex -and $appendBuffer.Count -gt 0){
            # Materialize once, rather than copy the historical array per row.
            $idx.Entries=@($idx.Entries)+$appendBuffer.ToArray()
        }
        if($null -ne $ARCH8eMetrics){$ARCH8eMetrics.CommitIndexAppendTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$indexTick}
        Close-OPADuplicateJournalStreams
        $arch8eIndexTick=[Diagnostics.Stopwatch]::GetTimestamp()
        if($useBatchIndex){
            $readback=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $rows[0].ArchivePst -ARCH8eMetrics $ARCH8eMetrics
        }else{$readback=Import-OPADuplicateIndex -ArchivePst $rows[0].ArchivePst}
        if($null -ne $ARCH8eMetrics){$ARCH8eMetrics.CommitIndexReadbackTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$arch8eIndexTick}
        $arch8eIndexTick=[Diagnostics.Stopwatch]::GetTimestamp()
        # Independently read the original disk index. Long DEV validates
        # the complete cached prefix by SHA256 and parses the actual suffix;
        # original full import remains the fallback. Never use appended RAM.
        $readbackLookup=Get-OPAARCH8e2IndexLookup -Index $readback
        foreach($r in $rows){
            $e=$null
            if($readbackLookup.ContainsKey([string]$r.SourceEntryId)){$e=$readbackLookup[[string]$r.SourceEntryId]}
            if($null -eq $e -or [string]$e.ArchiveEntryId -ine $r.ArchiveEntryId -or
               [string]$e.ArchivePst -ine $r.ArchivePst -or [string]$e.TransactionId -cne [string]$Transaction.TransactionId){
                throw 'ARCH4 shared DuplicateIndex readback incomplete.'
            }
        }
        if($null -ne $ARCH8eMetrics){$ARCH8eMetrics.CommitIndexLookupTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$arch8eIndexTick}
    }
    $logical=[long]0
    foreach($r in $rows){$logical+=[long]$r.Size}
    Set-OPAArchiveTransactionCount -Transaction $Transaction -Planned $State.Planned -Executed $State.Returned -Verified $rows.Count
    Set-OPAArchiveTransactionStorageStats -Transaction $Transaction -LogicalFreedBytes $logical
    Save-OPAArchiveTransaction -Transaction $Transaction -Status Completed -Step 'ARCH4 Batch Verified' -Message ('Verified='+$rows.Count+'; Indexed='+$rows.Count) -WriteCheckpoint
    Sync-OPAStepJournalStreams
    return [pscustomobject]@{
        Schema='2.6.5-ARCH4.Completed.1';Status='BatchVerifiedReconciledAndIndexed';TransactionId=[string]$Transaction.TransactionId
        Planned=$State.Planned;Verified=$rows.Count;Reconciled=$rows.Count;Indexed=$rows.Count;VerificationHeld=$held.Count;HeldItems=$held
        NotMoved=($State.Planned-$State.Returned);LogicalBytes=$logical
        SkipReasons=@($Transaction.State.SkippedItems | Group-Object Reason | ForEach-Object {[pscustomobject]@{Reason=$_.Name;Count=$_.Count}})
        SkippedItems=@($Transaction.State.SkippedItems)
        SkipDetailsTruncated=([int]$Transaction.State.Skipped -gt @($Transaction.State.SkippedItems).Count)
        AutomaticMoveRetryAllowed=$false;ProductionReady=$false
    }
}

function Complete-OPAARCH5aZeroMoveBatch {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][object]$State,
          [Parameter(Mandatory=$true)][string]$SourceStoreId)
    if($State.Claimed -ne 0 -or $State.Returned -ne 0 -or $State.Reconciled -ne 0 -or
       $State.OperationEventCount -ne 0 -or -not $State.AwaitingRestart -or
       @($State.Rows).Count -ne 0 -or [int]$Transaction.State.Executed -ne 0){
        throw 'ARCH5a no-Move completion requires a durable finished selection and zero claims, returns and operation events.'
    }
    # Vacuous verification: there is no destination item to verify and no
    # journal/index row to append. The original replay has checked the journal.
    $verification=[pscustomobject]@{Verified=$true;EntryIdsVerified=$true;SemanticWitnessRequired=$true;AllRequiredOriginalSemanticWitnessesPresent=$true;ExpectedMoved=0;ExpectedEntryIdsChecked=0;MissingEntryIds=@();WarningEntryIds=@()}
    $result=Complete-OPAARCH4VerifiedBatch -Transaction $Transaction -State $State -Verification $verification -SourceStoreId $SourceStoreId
    $result.Status='BatchCompletedNoMoves'
    $result | Add-Member -NotePropertyName RestartRequired -NotePropertyValue $false
    return $result
}

# ARCH6f3c1: narrow recovery of a completely paired, skip-free prefix.
# All original claims, receipts and operation envelopes must already pass ARCH4 replay.
function Assert-OPAARCH6InterruptedState {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][object]$State,
          [Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Steps,
          [ValidateRange(1,500)][int]$ExpectedPlanned,
          [ValidateRange(1,500)][int]$ExpectedReturned)
    if($ExpectedPlanned -lt 1 -or $ExpectedReturned -lt 1 -or $ExpectedReturned -ge $ExpectedPlanned -or
       $State.Planned -ne $ExpectedPlanned -or $State.Returned -ne $ExpectedReturned -or $State.Claimed -ne $ExpectedReturned -or
       $State.AwaitingRestart -or $State.Reconciled -lt 0 -or $State.Reconciled -gt $ExpectedReturned -or
       $State.OperationEventCount -ne ($ExpectedReturned+$State.Reconciled)){
        throw 'ARCH6f3c1 interrupted counts or termination evidence mismatch.'
    }
    $checkpoint=$Transaction.State
    if($checkpoint.Status -cnotin @('Running','Completed') -or [int]$checkpoint.Skipped -ne 0 -or
       @($checkpoint.SkippedItems | Where-Object {$_}).Count -ne 0 -or
       @($checkpoint.SkippedEntryIds | Where-Object {$_}).Count -ne 0 -or
       [int]$checkpoint.Executed -lt 0 -or [int]$checkpoint.Executed -gt $ExpectedReturned){
        throw 'ARCH6f3c1 requires a skip-free interrupted checkpoint.'
    }
    if($checkpoint.Status -ceq 'Running' -and [int]$checkpoint.Verified -ne 0){throw 'ARCH6f3c1 inconsistent running verification.'}
    if($checkpoint.Status -ceq 'Completed' -and ([int]$checkpoint.Executed -ne $ExpectedReturned -or
       [int]$checkpoint.Verified -ne $ExpectedReturned -or $State.Reconciled -ne $ExpectedReturned)){
        throw 'ARCH6f3c1 inconsistent completed recovery checkpoint.'
    }
    $prefixLength=2+2*$ExpectedReturned
    if($Steps.Count -lt $prefixLength -or $Steps[0].Step -cne 'ARCH4 Batch Started' -or $Steps[1].Step -cne 'Candidates'){
        throw 'ARCH6f3c1 missing exact batch/selection prefix.'
    }
    $plan=@($checkpoint.PlannedItems)
    $rows=@($State.Rows)
    if($plan.Count -ne $ExpectedPlanned -or $rows.Count -ne $ExpectedReturned){throw 'ARCH6f3c1 invalid plan/receipt coverage.'}
    for($i=0;$i -lt $ExpectedReturned;$i++){
        $claim=$Steps[2+2*$i];$receipt=$Steps[3+2*$i]
        $id=[string]$plan[$i].EntryId
        if($claim.Step -cne 'Move Started' -or $receipt.Step -cne 'ARCH4 Move Returned' -or
           [string]$claim.EntryId -ine $id -or [string]$receipt.EntryId -ine $id -or
           [string]$rows[$i].SourceEntryId -ine $id){
            throw 'ARCH6f3c1 returned items are not an exact planned prefix.'
        }
    }
    # A crash during reconciliation can leave a verified terminal marker.
    # Permit only original completion and the explicit recovery marker, never
    # a skipped item, an extra claim, a synthetic Awaiting Restart, or an unknown step.
    $markerCount=0
    for($i=$prefixLength;$i -lt $Steps.Count;$i++){
        if($State.Reconciled -ne $ExpectedReturned -or $Steps[$i].Step -cnotin @('ARCH4 Batch Verified','ARCH6f3c1 Interrupted Batch Verified')){
            throw 'ARCH6f3c1 unexpected interrupted journal suffix.'
        }
        if($Steps[$i].Step -ceq 'ARCH6f3c1 Interrupted Batch Verified'){$markerCount++}
    }
    if($markerCount -gt 1){throw 'ARCH6f3c1 repeated recovery marker.'}
    return [pscustomobject]@{Unprocessed=($ExpectedPlanned-$ExpectedReturned);RecoveryMarkerPresent=($markerCount -eq 1)}
}
function Complete-OPAARCH6InterruptedBatch {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][object]$State,
          [Parameter(Mandatory=$true)][object]$Verification,
          [Parameter(Mandatory=$true)][string]$SourceStoreId,
          [ValidateRange(1,500)][int]$ExpectedPlanned,
          [ValidateRange(1,500)][int]$ExpectedReturned)
    $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $Transaction))
    $review=Assert-OPAARCH6InterruptedState -Transaction $Transaction -State $State -Steps $steps -ExpectedPlanned $ExpectedPlanned -ExpectedReturned $ExpectedReturned
    # The original completion requires independent semantic verification,
    # checks conflicts, appends only missing Reconciled/index rows and reads back.
    $r=Complete-OPAARCH4VerifiedBatch -Transaction $Transaction -State $State -Verification $Verification -SourceStoreId $SourceStoreId
    if(-not $review.RecoveryMarkerPresent){
        Save-OPAArchiveTransaction -Transaction $Transaction -Status Completed -Step 'ARCH6f3c1 Interrupted Batch Verified' -Message ('Verified='+$ExpectedReturned+'; Unprocessed='+$review.Unprocessed+'; MoveInvocations=0') -WriteCheckpoint
        Sync-OPAStepJournalStreams
    }
    Close-OPAStepJournalStreams
    $final=Get-OPAARCH4ReturnedFromDisk -Transaction $Transaction -SourceStoreId $SourceStoreId
    $finalSteps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $Transaction))
    $readback=Assert-OPAARCH6InterruptedState -Transaction $Transaction -State $final -Steps $finalSteps -ExpectedPlanned $ExpectedPlanned -ExpectedReturned $ExpectedReturned
    if(-not $readback.RecoveryMarkerPresent -or $final.Reconciled -ne $ExpectedReturned){throw 'ARCH6f3c1 recovery readback incomplete.'}
    $r.Status='InterruptedBatchRecovered'
    $r | Add-Member -NotePropertyName Unprocessed -NotePropertyValue $review.Unprocessed
    $r | Add-Member -NotePropertyName Deferred -NotePropertyValue 0
    $r | Add-Member -NotePropertyName MoveInvocations -NotePropertyValue 0
    return $r
}

# ARCH8e1 metrics are diagnostic only: never part of a Move or recovery proof.
function New-OPAARCH8eMetrics {
    [CmdletBinding()]
    param()
    return [ordered]@{FolderDiscoveryTicks=0L;DeferredHistoryTicks=0L;IndexPreparationTicks=0L;SelectionTicks=0L;ItemOpenTicks=0L;DestinationResolveTicks=0L;SemanticWitnessTicks=0L;IntentWriteTicks=0L;MoveTicks=0L;ReceiptWriteTicks=0L;MoveLoopTicks=0L;SourceVerificationTicks=0L;ArchiveVerificationTicks=0L;VerificationTotalTicks=0L;CommitTicks=0L;MoveCalls=0;MoveReturns=0;SourceItemsVisited=0;SourceTableFolders=0;SourceTableFallbackFolders=0;SourceTableBlocks=0;SourceTableRowsVisited=0;SourceLegacyItemsVisited=0;CommitIndexReadbackTicks=0L;CommitIndexLookupTicks=0L;DeferredProofCacheHits=0;DeferredProofCacheMisses=0;DeferredProofCacheWrites=0;DeferredProofFingerprintTicks=0L;IndexImportTicks=0L;IndexSourceFilterTicks=0L;ClaimCheckpointWrites=0;ClaimJournalOnlyWrites=0;ClaimCheckpointSaveTicks=0L;CommitIndexPrepareTicks=0L;CommitIndexAppendTicks=0L;WorkerCpuMs=0.0;WorkerPeakWorkingSetBytes=0L;WorkerWorkingSetBytes=0L;OutlookCpuDeltaMs=0.0;OutlookWorkingSetStartBytes=0L;OutlookWorkingSetEndBytes=0L;OutlookResourceSampleValid=$false;IndexCacheHits=0;IndexCacheMisses=0;IndexCacheFallbacks=0;IndexCacheWrites=0;IndexCacheParsedRows=0L;IndexCacheHashedBytes=0L;IndexCacheReadTicks=0L;IndexCacheTailTicks=0L;IndexCacheHashTicks=0L;IndexCacheWriteTicks=0L;RouteCacheHits=0;RouteCacheMisses=0;RouteCacheInvalidations=0;RouteCacheBypasses=0;EmptyAttachmentWorkspacesSkipped=0;SelectionTableFolders=0;SelectionTableFallbackFolders=0;SelectionTableRows=0L;SelectionTableBlocks=0;SelectionTableExceptionalRows=0;SelectionHydratedItems=0;SelectionFullLegacyPasses=0;WitnessTextReadTicks=0L;WitnessRecipientTicks=0L;WitnessAttachmentTicks=0L;WitnessFinalizeTicks=0L}
}
function ConvertTo-OPAARCH8eMetrics {
    [CmdletBinding()]
    param([System.Collections.IDictionary]$Metrics,[long]$TotalTicks,[string]$Mode,[string]$TransactionId,[bool]$Completed)
    $row=[ordered]@{Schema='2.6.5-ARCH8e1.Performance.1';Mode=$Mode;TransactionId=$TransactionId;Completed=$Completed;TotalMs=[math]::Round(1000.0*$TotalTicks/[Diagnostics.Stopwatch]::Frequency,3)}
    foreach($key in $Metrics.Keys){
        if($key -clike '*Ticks'){
            $row[($key.Substring(0,$key.Length-5)+'Ms')]=[math]::Round(1000.0*[long]$Metrics[$key]/[Diagnostics.Stopwatch]::Frequency,3)
        }else{$row[$key]=$Metrics[$key]}
    }
    return [pscustomobject]$row
}
function Invoke-OPAARCH4Batch {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][ValidateSet('Archive','Resume')][string]$Mode,
          [Parameter(Mandatory=$true)][object]$Session,
          [Parameter(Mandatory=$true)][object]$Discovery,
          [Parameter(Mandatory=$true)][string]$SourcePst,
          [string]$TransactionId,
          [int]$Limit=100,[int]$OlderThanMonths=12,[string]$ArchiveGrouping='Year',
          [double]$MaxArchivePstSizeGB=10,[double]$SafetyMarginGB=0.5,
          [switch]$ARCH5Batch,[switch]$ConfirmComplexAttachments,[string[]]$IncludeFolderPath,[switch]$IncludeRootMail,[switch]$ARCH6DeferredPolicy,[string]$ImportDeferredTransaction,[switch]$RecoverInterrupted,[int]$ExpectedInterruptedPlanned,[int]$ExpectedInterruptedReturned,[string]$HistoricalThreatEntryId,[string]$HistoricalDetectionId,[string]$HistoricalAttachmentName,[switch]$ConfirmLiveOutlookVerification,[switch]$RecoverLiveInterrupted,[ValidateRange(0,9)][int]$ARCH7dInterruptAfterReturned=0,[switch]$ConfirmDevLongArchive)
    $devLiveCap=if($ConfirmDevLongArchive){500}else{10}
    if($ConfirmDevLongArchive -and (-not $ConfirmLiveOutlookVerification -or -not $ARCH6DeferredPolicy -or $ARCH7dInterruptAfterReturned -gt 0)){throw 'ARCH8a requires explicit live deferred-policy worker.'}
    if($ARCH7dInterruptAfterReturned -gt 0 -and (-not $ConfirmLiveOutlookVerification -or -not $ARCH6DeferredPolicy -or $Mode -ne 'Archive' -or $Limit -le $ARCH7dInterruptAfterReturned -or $Limit -gt 10)){throw 'ARCH7d invalid controlled interruption scope.'}
    if($RecoverLiveInterrupted -and (-not $ConfirmLiveOutlookVerification -or $Mode -ne 'Resume')){throw 'ARCH7c requires explicit live Resume.'}
    if($ConfirmLiveOutlookVerification -and (-not $ARCH5Batch -or -not $Session.Attached -or $RecoverInterrupted -or $ImportDeferredTransaction -or ($Mode -eq 'Archive' -and ($Limit -lt 1 -or $Limit -gt $devLiveCap)) -or ($Mode -eq 'Resume' -and $TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$'))){throw 'ARCH7b requires attached Outlook, exact Resume or bounded 1..10 test Archive; no historical import/recovery.'}
    if($RecoverInterrupted -and ($Mode -ne 'Resume' -or -not $ARCH5Batch -or $TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or $ExpectedInterruptedReturned -lt 1 -or $ExpectedInterruptedPlanned -gt 500 -or $ExpectedInterruptedReturned -ge $ExpectedInterruptedPlanned)){throw 'ARCH6f3c1 explicit interrupted Resume identity/counts required.'}
    if($IncludeRootMail -and ($Mode -ne 'Archive' -or -not $ARCH5Batch)){throw 'ARCH6f2 root mail requires explicit controlled Archive.'}
    $source=[IO.Path]::GetFullPath($SourcePst)
    if($source.StartsWith('\\') -or -not [IO.File]::Exists($source) -or [IO.Path]::GetExtension($source) -ine '.pst' -or
       (([IO.File]::GetAttributes($source) -band [IO.FileAttributes]::ReparsePoint) -ne 0)){
        throw 'ARCH4 explicit existing non-reparse local test PST required.'
    }
    $matches=@($Discovery.Pop3Sources | Where-Object {[IO.Path]::GetFullPath([string]$_.FilePath) -ieq $source -and $_.Protocol -eq 'POP3'})
    if($matches.Count -ne 1){throw 'ARCH4 source must identify exactly one discovered POP3 delivery PST.'}
    $s=$matches[0];$storeId=[string]$s.StoreHandle.StoreID
    $accounts=@($Session.Namespace.Accounts | Where-Object {[int]$_.AccountType -eq 2 -and [string]$_.DeliveryStore.StoreID -ieq $storeId})
    if(-not $storeId -or $accounts.Count -ne 1 -or [string]$Session.Namespace.CurrentProfileName -ne [string]$Discovery.Profile){
        throw 'ARCH4 live POP3 account/profile/store identity failed.'
    }
    $arch8eWorkerStart=[Diagnostics.Stopwatch]::GetTimestamp()
    $arch8eMetrics=$null;$arch8eCompleted=$false;$arch8eTransactionId=$TransactionId
    $arch8eOutlookResource=$null
    if($ConfirmDevLongArchive){$arch8eMetrics=New-OPAARCH8eMetrics}
    $folders=@(Get-OPAPop3SourceFolders -StoreHandle $s.StoreHandle -IncludeEmptyFolders:($Mode -eq 'Resume' -or @($IncludeFolderPath | Where-Object {$_}).Count -gt 0) -IncludeRootForVerification:($Mode -eq 'Resume') -IncludeRootMail:$IncludeRootMail)
    if($folders.Count -eq 0){
        if($Mode -eq 'Archive' -and $ARCH5Batch -and @($IncludeFolderPath | Where-Object {$_}).Count -eq 0){
            # Still go through the pending lease before returning exhaustion.
            $folders=@()
        }else{throw 'ARCH4 no eligible POP3 folders.'}
    }
    if($Mode -eq 'Archive' -and $ARCH5Batch){
        $folders=@(Select-OPAARCH5SourceFolders -EligibleFolders $folders -IncludeFolderPath $IncludeFolderPath)
        foreach($folder in $folders){
            $path=[string]$folder.FolderPath
            if($path -match '^\\\\[^\\]+$' -and -not $IncludeRootMail){throw 'ARCH6f2 root selection requires -IncludeRootMail.'}
            # Reject reserved route collisions before creating a transaction.
            [void](Get-OPAArchiveTargetPath -ReceivedTime ([datetime]'2020-01-01') -SourceFolderPath $path -SourceFolderName ([string]$folder.Name) -Grouping $ArchiveGrouping)
        }
        Write-Host ('Выбрано папок POP3: '+$folders.Count)
        foreach($f in $folders){Write-Host ('  '+[string]$f.FolderPath)}
    }
    foreach($f in $folders){if([string]$f.StoreID -ine $storeId){throw 'ARCH4 foreign source folder.'}}
    if($null -ne $arch8eMetrics){$arch8eMetrics.FolderDiscoveryTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$arch8eWorkerStart}
    $dir=Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions'
    [void][IO.Directory]::CreateDirectory($dir)
    if(([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH4 transaction directory redirected.'}
    $pending=Join-Path $dir 'ARCH4.pending'
    $lease=[IO.FileStream]::new((Join-Path $dir 'ARCH4.lease'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        $proc=Get-OPAARCH4OutlookProcess
        if($null -ne $arch8eMetrics){
            try{
                $sample=Get-Process -Id $proc.Id -ErrorAction Stop
                if($sample.StartTime.ToUniversalTime().Ticks -eq $proc.StartUtcTicks){
                    $arch8eOutlookResource=[pscustomobject]@{Id=$proc.Id;StartUtcTicks=$proc.StartUtcTicks;CpuMs=$sample.TotalProcessorTime.TotalMilliseconds}
                    $arch8eMetrics.OutlookWorkingSetStartBytes=[long]$sample.WorkingSet64
                }
            }catch{}
        }
        $worker=$null
        if($ConfirmLiveOutlookVerification){$worker=Get-OPAARCH7bWorkerIdentity}
        $global:OPADurabilityMode='Safe'
        if($Mode -eq 'Archive'){
            if([IO.File]::Exists($pending)){throw 'ARCH4 unfinished batch exists. Use Resume, never a new Archive.'}
            if($ImportDeferredTransaction){
                if($ImportDeferredTransaction -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$'){throw 'ARCH6f3a invalid historical transaction ID.'}
                $old=Get-OPAArchiveTransaction -SourcePst $source -TransactionId $ImportDeferredTransaction
                if([string]$old.State.SourcePst -ine $source -or [int]$old.State.Verified -lt 1){throw 'ARCH6f3a historical import requires completed same-source reconciled moves.'}
                if($HistoricalThreatEntryId){
                    return (Save-OPAARCH6HistoricalThreat -Transaction $old -SourceStoreId $storeId -ProfileName ([string]$Discovery.Profile) -Namespace $Session.Namespace -Folders $folders -EntryId $HistoricalThreatEntryId -DetectionId $HistoricalDetectionId -AttachmentName $HistoricalAttachmentName)
                }
                $n=Save-OPAARCH6DeferredEvidence -Transaction $old -SourceStoreId $storeId -ProfileName ([string]$Discovery.Profile)
                return [pscustomobject]@{Status='DeferredImportCompleted';TransactionId=$ImportDeferredTransaction;Deferred=[int]$n;ProductionReady=$false}
            }
            $deferredIds=@();$deferredRetryIds=@()
            $arch8ePhaseStart=[Diagnostics.Stopwatch]::GetTimestamp()
            if($ARCH6DeferredPolicy){
                if($ConfirmDevLongArchive){
                    $retryPlan=Get-OPAARCH6DeferredIds -SourcePst $source -SourceStoreId $storeId -ProfileName ([string]$Discovery.Profile) -Directory $dir -IncludeRetryPlan -UseARCH8e3ProofCache -ARCH8eMetrics $arch8eMetrics
                    $deferredIds=@($retryPlan.ExcludedIds);$deferredRetryIds=@($retryPlan.RetryIds)
                }else{$deferredIds=@(Get-OPAARCH6DeferredIds -SourcePst $source -SourceStoreId $storeId -ProfileName ([string]$Discovery.Profile) -Directory $dir)}
            }
            if($null -ne $arch8eMetrics){$arch8eMetrics.DeferredHistoryTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$arch8ePhaseStart}
            if($folders.Count -eq 0){$arch8eCompleted=$true;return [pscustomobject]@{Schema='2.6.5-ARCH4.Status.1';Status='NoEligibleFolders';SourcePst=$source;RestartRequired=$false;AutomaticMoveRetryAllowed=$false;ProductionReady=$false}}
            # Check existing archive paths before the original destination planner can mount one.
            foreach($part in @(Get-OPAArchivePstPartsOnDiskAll -SourcePst $source)){
                $path=[string]$part.Path
                if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH4 archive part redirected.'}
                foreach($account in @($Session.Namespace.Accounts)){
                    $ds=$account.DeliveryStore
                    if($null -ne $ds -and [string]$ds.FilePath -ieq $path){throw 'ARCH4 archive path is already an account delivery PST.'}
                }
            }
            $cutoff=Get-OPAArchiveCutoff -OlderThanMonths $OlderThanMonths
            $tx=New-OPAArchiveTransaction -SourcePst $source -ArchivePst '' -Limit $Limit -ArchiveGrouping $ArchiveGrouping -OlderThanMonths $OlderThanMonths -ArchiveCutoff $cutoff -AccountEmail ([string]$s.AccountEmail) -DurabilityMode Safe
            $arch8eTransactionId=$tx.TransactionId
            $pendingRecord=[pscustomobject]@{Schema='2.6.5-ARCH4.Pending.1';TransactionId=$tx.TransactionId;SourcePst=$source;SourceStoreId=$storeId;Profile=[string]$Discovery.Profile;MoveProcessId=$proc.Id;MoveProcessStartUtcTicks=$proc.StartUtcTicks;DeferredPolicy=[bool]$ARCH6DeferredPolicy}
            if($ConfirmLiveOutlookVerification){
                $pendingRecord | Add-Member -NotePropertyMembers @{VerificationPolicy='ARCH7bFreshWorkerSameOutlook';MoveWorkerId=$worker.Id;MoveWorkerStartUtcTicks=$worker.StartUtcTicks;MoveWorkerSessionId=$worker.SessionId}
                Assert-OPAARCH7bOutlookIdentity -Pending $pendingRecord -Outlook (Get-OPAARCH4OutlookProcess)
            }
            Write-OPAARCH4Pending -Path $pending -Record $pendingRecord
            Save-OPAArchiveTransaction -Transaction $tx -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint
            $moved=Move-OPAItemsWithLimit -Namespace $Session.Namespace -SourceFolders $folders -Transaction $tx -Limit $Limit -ArchiveGrouping $ArchiveGrouping -OlderThanCutoff $cutoff -MaxArchivePstSizeGB $MaxArchivePstSizeGB -SafetyMarginGB $SafetyMarginGB -ARCH4Batch -ARCH5Batch:$ARCH5Batch -ConfirmComplexAttachments:$ConfirmComplexAttachments -ARCH6DeferredPolicy:$ARCH6DeferredPolicy -DeferredEntryIds $deferredIds -DeferredRetryEntryIds $deferredRetryIds -ConfirmDevLongArchive:$ConfirmDevLongArchive -ARCH7dInterruptAfterReturned $ARCH7dInterruptAfterReturned -ARCH8eMetrics $arch8eMetrics
            Save-OPAArchiveTransaction -Transaction $tx -Status Running -Step 'ARCH4 Awaiting Restart' -WriteCheckpoint
            Sync-OPAStepJournalStreams
            $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId $storeId
            if($state.Returned -ne [int]$moved){throw 'ARCH4 batch receipt count mismatch.'}
            if($ConfirmLiveOutlookVerification){Assert-OPAARCH7bOutlookIdentity -Pending $pendingRecord -Outlook (Get-OPAARCH4OutlookProcess)}
            if($ARCH5Batch -and $state.Returned -eq 0){
                $completed=Complete-OPAARCH5aZeroMoveBatch -Transaction $tx -State $state -SourceStoreId $storeId
                if($ARCH6DeferredPolicy){$n=Save-OPAARCH6DeferredEvidence -Transaction $tx -SourceStoreId $storeId -ProfileName ([string]$Discovery.Profile);$completed | Add-Member -NotePropertyName DeferredRecorded -NotePropertyValue ([int]$n)}
                [IO.File]::Delete($pending)
                $arch8eCompleted=$true
                return $completed
            }
            $returned=[pscustomobject]@{Schema='2.6.5-ARCH4.Returned.1';Status='BatchReturnedRestartAndResumeRequired';TransactionId=$tx.TransactionId;Planned=$state.Planned;Returned=$state.Returned;NotMoved=($state.Planned-$state.Returned);OutlookProcessId=$proc.Id;SkipReasons=@($tx.State.SkippedItems | Group-Object Reason | ForEach-Object {[pscustomobject]@{Reason=$_.Name;Count=$_.Count}});SkippedItems=@($tx.State.SkippedItems);SkipDetailsTruncated=([int]$tx.State.Skipped -gt @($tx.State.SkippedItems).Count);OriginalIndexWritten=$false;AutomaticMoveRetryAllowed=$false;ProductionReady=$false}
            if($ConfirmLiveOutlookVerification){
                $returned.Status='BatchReturnedFreshWorkerResumeRequired'
                $returned | Add-Member -NotePropertyMembers @{VerificationPolicy=$pendingRecord.VerificationPolicy;MoveWorkerId=$worker.Id;MoveWorkerStartUtcTicks=$worker.StartUtcTicks;OutlookProcessStartUtcTicks=$proc.StartUtcTicks;OutlookRestartRequired=$false}
            }
            $arch8eCompleted=$true
            return $returned
        }
        if(-not [IO.File]::Exists($pending)){
            return [pscustomobject]@{Schema='2.6.5-ARCH4.Status.1';Status='NoPendingBatch';SourcePst=$source;RestartRequired=$false;AutomaticMoveRetryAllowed=$false;ProductionReady=$false}
        }
        if(([IO.File]::GetAttributes($pending) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH4 redirected pending marker.'}
        $p=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($pending,[Text.Encoding]::UTF8)) -ErrorAction Stop
        if($p.Schema -cne '2.6.5-ARCH4.Pending.1' -or [string]$p.SourcePst -ine $source -or [string]$p.SourceStoreId -ine $storeId -or
           [string]$p.Profile -ine [string]$Discovery.Profile -or [string]$p.TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or
           ($TransactionId -and $TransactionId -cne [string]$p.TransactionId)){
            throw 'ARCH4 pending transaction identity mismatch.'
        }
        Assert-OPAARCH7bPendingPolicy -Pending $p -ConfirmLiveOutlookVerification:$ConfirmLiveOutlookVerification
        if($ConfirmLiveOutlookVerification){Assert-OPAARCH7bLiveFence -Pending $p -Outlook $proc -Worker $worker -AllowNaturalOutlookRestart:$RecoverLiveInterrupted}
        $tx=Get-OPAArchiveTransaction -SourcePst $source -TransactionId ([string]$p.TransactionId)
        if([string]$tx.State.SourcePst -ine $source -or [string]$tx.TransactionId -cne [string]$p.TransactionId){throw 'ARCH4 transaction identity changed.'}
        if($ARCH5Batch){
            Write-Host ('Транзакция: '+$tx.TransactionId)
            Write-Host ('Размер партии: '+$tx.State.Limit+'; группировка: '+$tx.State.ArchiveGrouping+'; возраст: '+$tx.State.OlderThanMonths+' мес.; режим записи: Safe')
        }
        if($ConfirmLiveOutlookVerification -and ([int]$tx.State.Limit -lt 1 -or [int]$tx.State.Limit -gt $devLiveCap)){throw 'ARCH8a pending limit exceeds explicit live worker scope; preserve pending.'}
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId $storeId -AllowIndeterminateItem:($ConfirmDevLongArchive -and $RecoverLiveInterrupted) -IncludeSteps:$RecoverLiveInterrupted
        if((@(Get-OPAARCH8a3StateHeldRows -State $state).Count -gt 0 -or @(Get-OPAARCH8c3UnknownRows -State $state).Count -gt 0) -and (-not $RecoverLiveInterrupted -or -not $ConfirmDevLongArchive)){throw 'ARCH8a3 explicit long recovery required.'}
        if($RecoverLiveInterrupted){
            if($p.PSObject.Properties.Name -notcontains 'DeferredPolicy' -or $p.DeferredPolicy -ne $true){throw 'ARCH7c requires original deferred-policy batch.'}
            $steps=@($state.DiskSteps)
            [void](Get-OPAARCH7cInterruptedReview -Transaction $tx -State $state -Steps $steps -ConfirmDevLongArchive:$ConfirmDevLongArchive)
        }elseif($RecoverInterrupted){
            $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx))
            [void](Assert-OPAARCH6InterruptedState -Transaction $tx -State $state -Steps $steps -ExpectedPlanned $ExpectedInterruptedPlanned -ExpectedReturned $ExpectedInterruptedReturned)
        }elseif(-not $state.AwaitingRestart){throw 'ARCH6f3c1 unfinished selection requires explicit interrupted recovery; no normal Resume.'}
        if(-not $RecoverLiveInterrupted -and $ARCH5Batch -and $state.Returned -eq 0){
            $completed=Complete-OPAARCH5aZeroMoveBatch -Transaction $tx -State $state -SourceStoreId $storeId
            if($p.PSObject.Properties.Name -contains 'DeferredPolicy' -and $p.DeferredPolicy -eq $true){$n=Save-OPAARCH6DeferredEvidence -Transaction $tx -SourceStoreId $storeId -ProfileName ([string]$Discovery.Profile);$completed | Add-Member -NotePropertyName DeferredRecorded -NotePropertyValue ([int]$n)}
            [IO.File]::Delete($pending)
            return $completed
        }
        if(-not $ConfirmLiveOutlookVerification){
            if($proc.StartUtcTicks -le [long]$p.MoveProcessStartUtcTicks){throw 'ARCH4 fully restart Outlook before Resume.'}
        }
        $stores=@()
        foreach($path in @($state.Rows | ForEach-Object {$_.ArchivePst} | Sort-Object -Unique)){
            if(-not [IO.File]::Exists($path)){throw 'ARCH4 archive PST missing; never recreate on Resume.'}
            $found=@($Session.Namespace.Stores | Where-Object {[string]$_.FilePath -ieq $path})
            if($found.Count -ne 1 -or [string]$found[0].StoreID -ieq $storeId){throw 'ARCH4 reconnect the existing archive PST to Outlook before Resume.'}
            foreach($account in @($Session.Namespace.Accounts)){
                if([string]$account.DeliveryStore.StoreID -ieq [string]$found[0].StoreID){throw 'ARCH4 archive store is an account delivery store.'}
            }
            $stores+=$found[0]
        }
        # Check absence across all eligible source folders, not a fixed inbox count.
        $arch8ePhaseStart=[Diagnostics.Stopwatch]::GetTimestamp()
        if($RecoverLiveInterrupted -and $state.Returned -eq 0){
            $result=[pscustomobject]@{Verified=$true;EntryIdsVerified=$true;SemanticWitnessRequired=$true;AllRequiredOriginalSemanticWitnessesPresent=$true;ExpectedMoved=0;ExpectedEntryIdsChecked=0;MissingEntryIds=@();WarningEntryIds=@()}
        }else{
        $result=Test-OPAArchiveMoves -Namespace $Session.Namespace -SourceFolder $folders -ArchiveStores $stores -ExpectedMoved $state.Returned -ExpectedMoves @($state.Rows) -RequireSemanticWitness -RequireSourceAbsentAcrossFolders -BoundedSourceIdMemory:$ARCH5Batch -AllowDirectItemHold:$ConfirmDevLongArchive -ARCH8eMetrics $arch8eMetrics -UseARCH8e2SourceTable:$ConfirmDevLongArchive
        }
        if($null -ne $arch8eMetrics){$arch8eMetrics.VerificationTotalTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$arch8ePhaseStart}
        $arch8ePhaseStart=[Diagnostics.Stopwatch]::GetTimestamp()
        if($ARCH5Batch){
            foreach($r in @($state.Rows)){
                if([string]$r.SourceSemanticWitness.Schema -cin @('2.6.5-ARCH5.MailSemanticWitness.2','2.6.5-ARCH5a.MailSemanticWitness.3')){
                    Assert-OPAARCH5Route -SourcePst $source -ArchiveDate ([datetime]$r.ReceivedTime) -SourceFolderPath $r.SourceFolderPath -TargetFolderPath $r.TargetFolderPath -ArchivePst $r.ArchivePst -Grouping ([string]$tx.State.ArchiveGrouping)
                }
            }
        }
        if($RecoverLiveInterrupted){
            # The Outlook process may have changed naturally BEFORE this worker,
            # but must remain identical throughout this verification.
            $verificationProcess=[pscustomobject]@{MoveProcessId=$proc.Id;MoveProcessStartUtcTicks=$proc.StartUtcTicks}
            Assert-OPAARCH7bOutlookIdentity -Pending $verificationProcess -Outlook (Get-OPAARCH4OutlookProcess)
            $completed=Complete-OPAARCH7cInterruptedBatch -Transaction $tx -State $state -Verification $result -SourceStoreId $storeId -ProfileName ([string]$Discovery.Profile) -ConfirmDevLongArchive:$ConfirmDevLongArchive -ARCH8eMetrics $arch8eMetrics
            Assert-OPAARCH7bOutlookIdentity -Pending $verificationProcess -Outlook (Get-OPAARCH4OutlookProcess)
            $proof='OutlookPID='+$proc.Id+'; OutlookStartTicks='+$proc.StartUtcTicks+'; VerifyWorkerPID='+$worker.Id+'; VerifyWorkerStartTicks='+$worker.StartUtcTicks
            $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx))
            if(@($steps | Where-Object {$_.Step -ceq 'ARCH7c Recovery Worker Verified' -and $_.Message -ceq $proof}).Count -eq 0){
                Save-OPAArchiveTransaction -Transaction $tx -Status Completed -Step 'ARCH7c Recovery Worker Verified' -Message $proof -WriteCheckpoint
            }
            Sync-OPAStepJournalStreams
            Close-OPAStepJournalStreams
            $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx))
            if(@($steps | Where-Object {$_.Step -ceq 'ARCH7c Recovery Worker Verified' -and $_.Message -ceq $proof}).Count -ne 1){throw 'ARCH7c worker proof readback failed.'}
            Assert-OPAARCH7bOutlookIdentity -Pending $verificationProcess -Outlook (Get-OPAARCH4OutlookProcess)
            [IO.File]::Delete($pending)
            if([IO.File]::Exists($pending)){throw 'ARCH7c pending marker remains.'}
            $completed | Add-Member -NotePropertyMembers @{PendingCleared=$true;OriginalOutlookProcessId=$p.MoveProcessId;OutlookProcessId=$proc.Id;OutlookProcessStartUtcTicks=$proc.StartUtcTicks;MoveWorkerId=$p.MoveWorkerId;VerifyWorkerId=$worker.Id;OutlookRestartRequired=$false;NaturalOutlookRestart=([long]$proc.StartUtcTicks -ne [long]$p.MoveProcessStartUtcTicks);SelectionInterrupted=(-not $state.AwaitingRestart)}
            if($null -ne $arch8eMetrics){$arch8eMetrics.CommitTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$arch8ePhaseStart}
            $arch8eCompleted=$true
            return $completed
        }
        if($RecoverInterrupted){
            $completed=Complete-OPAARCH6InterruptedBatch -Transaction $tx -State $state -Verification $result -SourceStoreId $storeId -ExpectedPlanned $ExpectedInterruptedPlanned -ExpectedReturned $ExpectedInterruptedReturned
            [IO.File]::Delete($pending)
            if([IO.File]::Exists($pending)){throw 'ARCH6f3c1 pending marker remains.'}
            $completed | Add-Member -NotePropertyName PendingCleared -NotePropertyValue $true
            return $completed
        }
        if($ConfirmLiveOutlookVerification){Assert-OPAARCH7bOutlookIdentity -Pending $p -Outlook (Get-OPAARCH4OutlookProcess)}
        $completed=Complete-OPAARCH4VerifiedBatch -Transaction $tx -State $state -Verification $result -SourceStoreId $storeId
        if($p.PSObject.Properties.Name -contains 'DeferredPolicy' -and $p.DeferredPolicy -eq $true){$n=Save-OPAARCH6DeferredEvidence -Transaction $tx -SourceStoreId $storeId -ProfileName ([string]$Discovery.Profile);$completed | Add-Member -NotePropertyName DeferredRecorded -NotePropertyValue ([int]$n)}
        if($ConfirmLiveOutlookVerification){
            Assert-OPAARCH7bOutlookIdentity -Pending $p -Outlook (Get-OPAARCH4OutlookProcess)
            $proof='OutlookPID='+$proc.Id+'; OutlookStartTicks='+$proc.StartUtcTicks+'; MoveWorkerPID='+$p.MoveWorkerId+'; MoveWorkerStartTicks='+$p.MoveWorkerStartUtcTicks+'; VerifyWorkerPID='+$worker.Id+'; VerifyWorkerStartTicks='+$worker.StartUtcTicks+'; Verified='+$completed.Verified
            Save-OPAArchiveTransaction -Transaction $tx -Status Completed -Step 'ARCH7b Fresh Worker Verified' -Message $proof -WriteCheckpoint
            Sync-OPAStepJournalStreams
            Close-OPAStepJournalStreams
            $records=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx) | Where-Object {$_.Step -ceq 'ARCH7b Fresh Worker Verified' -and $_.Message -ceq $proof})
            if($records.Count -ne 1){throw 'ARCH7b verification proof readback failed.'}
            Assert-OPAARCH7bOutlookIdentity -Pending $p -Outlook (Get-OPAARCH4OutlookProcess)
            $completed | Add-Member -NotePropertyMembers @{VerificationPolicy='ARCH7bFreshWorkerSameOutlook';OutlookProcessId=$proc.Id;OutlookProcessStartUtcTicks=$proc.StartUtcTicks;MoveWorkerId=$p.MoveWorkerId;MoveWorkerStartUtcTicks=$p.MoveWorkerStartUtcTicks;VerifyWorkerId=$worker.Id;VerifyWorkerStartUtcTicks=$worker.StartUtcTicks;OutlookRestartRequired=$false;MoveInvocations=0;LiveVerificationDev=$true}
        }
        [IO.File]::Delete($pending)
        if($ConfirmLiveOutlookVerification){
            if([IO.File]::Exists($pending)){throw 'ARCH7b pending marker remains.'}
            $completed | Add-Member -NotePropertyName PendingCleared -NotePropertyValue $true
        }
        if($null -ne $arch8eMetrics){$arch8eMetrics.CommitTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$arch8ePhaseStart}
        $arch8eCompleted=$true
        return $completed
    } finally {
        $lease.Dispose()
        if($null -ne $arch8eMetrics){
            try{
                try{
                    $self=[Diagnostics.Process]::GetCurrentProcess()
                    $arch8eMetrics.WorkerCpuMs=[math]::Round($self.TotalProcessorTime.TotalMilliseconds,3)
                    $arch8eMetrics.WorkerPeakWorkingSetBytes=[long]$self.PeakWorkingSet64
                    $arch8eMetrics.WorkerWorkingSetBytes=[long]$self.WorkingSet64
                    if($null -ne $arch8eOutlookResource){
                        $sample=Get-Process -Id $arch8eOutlookResource.Id -ErrorAction Stop
                        if($sample.StartTime.ToUniversalTime().Ticks -eq $arch8eOutlookResource.StartUtcTicks){
                            $arch8eMetrics.OutlookCpuDeltaMs=[math]::Round($sample.TotalProcessorTime.TotalMilliseconds-$arch8eOutlookResource.CpuMs,3)
                            $arch8eMetrics.OutlookWorkingSetEndBytes=[long]$sample.WorkingSet64
                            $arch8eMetrics.OutlookResourceSampleValid=$true
                        }
                    }
                }catch{}
                $arch8eRow=ConvertTo-OPAARCH8eMetrics -Metrics $arch8eMetrics -TotalTicks ([Diagnostics.Stopwatch]::GetTimestamp()-$arch8eWorkerStart) -Mode $Mode -TransactionId $arch8eTransactionId -Completed $arch8eCompleted
                Write-Host ('ARCH8e1 PERFORMANCE '+(ConvertTo-Json -InputObject $arch8eRow -Compress))
            }catch{
                # Telemetry failure is never an archive failure.
            }
        }
    }
}
