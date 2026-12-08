# FIX9: verification reads actual Outlook source and archive items. A journal
# entry or DuplicateIndex entry is evidence of intent, not proof of location.
function Get-OPAFolderByPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][object]$Root,
        [Parameter(Mandatory=$true)][string]$RelativePath
    )
    $parts = @($RelativePath -split '\\' | Where-Object { $_ })
    if ($parts.Count -eq 0) { return $Root }
    if ([string]$parts[0] -ieq [string]$Root.Name) {
        if ($parts.Count -eq 1) { return $Root }
        $parts = @($parts | Select-Object -Skip 1)
    }
    $cur = $Root
    foreach ($part in $parts) {
        $next = $null
        $folders = $null
        try {
            $folders = $cur.Folders
            foreach ($f in @($folders)) {
                try {
                    # A stored FolderPath segment is not necessarily Folder.Name.
                    # For percent sequences compare the provider's encoded path
                    # segment, never a decoded string or a literal lookalike.
                    $matchesPart=if($part -match '%[0-9a-fA-F]{2}'){
                        $childPathParts=@(([string]$f.FolderPath) -split '\\' | Where-Object {$_})
                        $childPathParts.Count -gt 0 -and [string]$childPathParts[-1] -ieq [string]$part
                    }else{[string]$f.Name -ieq [string]$part}
                    if ($null -eq $next -and $matchesPart) { $next = $f }
                    else { Release-OPAComObject -Object $f }
                }
                catch { Release-OPAComObject -Object $f }
            }
        }
        finally { Release-OPAComObject -Object $folders }
        if ($null -eq $next) { return $null }
        $previous = $cur
        $cur = $next
        if ($previous -ne $Root) { Release-OPAComObject -Object $previous }
    }
    return $cur
}

function Get-OPAExpectedMovesFromTransaction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][object]$Transaction,
        [Parameter(Mandatory=$true)][object]$DuplicateIndex
    )
    $planned = @{}
    foreach ($p in @($Transaction.State.PlannedItems)) {
        $id = [string]$p.EntryId
        if ([string]::IsNullOrWhiteSpace($id) -or $planned.ContainsKey($id)) {
            throw 'FIX9 Verify: PlannedItems has an empty or duplicate EntryId.'
        }
        $planned[$id] = $p
    }
    $completed = @{}
    # ARCH2b: a separate pre-Move semantic witness is paired with each
    # completion. Never derive content integrity from DuplicateIndex alone.
    $sourceWitnessById = @{}
    $txStub = [pscustomobject]@{ Path = $Transaction.Path }
    foreach ($step in @(Read-OPAStepJournal -Transaction $txStub)) {
        if ($null -ne $step -and [string]$step.Step -ceq 'Move Started') {
            $sourceId = [string]$step.EntryId
            if ($planned.ContainsKey($sourceId)) {
                if ($sourceWitnessById.ContainsKey($sourceId)) {
                    throw ("ARCH2b multiple original Move Started claims for '{0}'." -f $sourceId)
                }
                if ($null -ne $step.SourceSemanticWitness -and
                    -not (Test-OPA265ARCH2bWitnessSchema -Witness $step.SourceSemanticWitness)) {
                    throw ("ARCH2b invalid original semantic witness for '{0}'." -f $sourceId)
                }
                $sourceWitnessById[$sourceId] = $step.SourceSemanticWitness
            }
        }
        if ($null -eq $step -or -not (Test-OPAMoveCompletionStep -Step $step)) { continue }
        $id = [string]$step.EntryId
        if (-not $planned.ContainsKey($id)) { continue }
        $archiveId = [string]$step.ArchiveEntryId
        if ([string]::IsNullOrWhiteSpace($archiveId)) { continue }
        if (-not $completed.ContainsKey($id)) { $completed[$id] = [pscustomobject]@{ ArchiveEntryId=''; ArchivePst=''; TargetFolderPath='' } }
        $record = $completed[$id]
        if ($record.ArchiveEntryId -and $record.ArchiveEntryId -ine $archiveId) { throw "FIX9 Verify: conflicting destination EntryIDs for '$id'." }
        $record.ArchiveEntryId = $archiveId
        if ($step.ArchivePst) {
            if ($record.ArchivePst -and $record.ArchivePst -ine [string]$step.ArchivePst) { throw "FIX9 Verify: conflicting archive PST paths for '$id'." }
            $record.ArchivePst = [string]$step.ArchivePst
        }
        if ($step.TargetFolderPath) {
            if ($record.TargetFolderPath -and $record.TargetFolderPath -ine [string]$step.TargetFolderPath) { throw "FIX9 Verify: conflicting archive folders for '$id'." }
            $record.TargetFolderPath = [string]$step.TargetFolderPath
        }
    }
    foreach ($entry in @($DuplicateIndex.Entries)) {
        if ([string]$entry.TransactionId -ne [string]$Transaction.TransactionId) { continue }
        $id = [string]$entry.SourceEntryId
        if (-not $planned.ContainsKey($id)) { continue }
        $archiveId = [string]$entry.ArchiveEntryId
        if ([string]::IsNullOrWhiteSpace($archiveId)) { continue }
        if (-not $completed.ContainsKey($id)) { $completed[$id] = [pscustomobject]@{ ArchiveEntryId=''; ArchivePst=''; TargetFolderPath='' } }
        $record = $completed[$id]
        if ($record.ArchiveEntryId -and $record.ArchiveEntryId -ine $archiveId) { throw "FIX9 Verify: journal/index destination ID mismatch for '$id'." }
        $record.ArchiveEntryId = $archiveId
        if ($entry.ArchivePst) {
            if ($record.ArchivePst -and $record.ArchivePst -ine [string]$entry.ArchivePst) { throw "FIX9 Verify: journal/index archive path mismatch for '$id'." }
            $record.ArchivePst = [string]$entry.ArchivePst
        }
        if ($entry.TargetFolderPath) {
            if ($record.TargetFolderPath -and $record.TargetFolderPath -ine [string]$entry.TargetFolderPath) { throw "FIX9 Verify: journal/index target folder mismatch for '$id'." }
            $record.TargetFolderPath = [string]$entry.TargetFolderPath
        }
    }
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($id in @($completed.Keys | Sort-Object)) {
        $record = $completed[$id]
        $p = $planned[$id]
        $rows.Add([pscustomobject]@{
            SourceEntryId = $id
            ArchiveEntryId = [string]$record.ArchiveEntryId
            ArchivePst = [string]$record.ArchivePst
            TargetFolderPath = [string]$record.TargetFolderPath
            SourceFolderPath = [string]$p.SourceFolderPath
            InternetMessageId = [string]$p.InternetMessageId
            Subject = [string]$p.Subject
            Sender = [string]$p.Sender
            Size = $p.Size
            SourceSemanticWitness = if($sourceWitnessById.ContainsKey($id)){$sourceWitnessById[$id]}else{$null}
        }) | Out-Null
    }
    return $rows.ToArray()
}

function Get-OPACompletedLogicalBytes {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][object]$Transaction,
        [Parameter(Mandatory=$true)][object[]]$CompletedMoves
    )
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $total = [int64]0
    foreach ($move in $CompletedMoves) {
        $id = [string]$move.SourceEntryId
        if ([string]::IsNullOrWhiteSpace($id) -or -not $seen.Add($id)) { throw "FIX9 Accounting: missing or duplicated completed source ID '$id'." }
        if ($null -eq $move.Size) { continue }
        $size = [int64]$move.Size
        if ($size -lt 0) { throw "FIX9 Accounting: negative item size for '$id'." }
        $total = [int64]([decimal]$total + [decimal]$size)
    }
    return $total
}

function Set-OPAArchiveLogicalTelemetryFromMoves {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][object]$Transaction,
        [Parameter(Mandatory=$true)][object[]]$CompletedMoves
    )
    $sizeByPst = @{}
    foreach ($move in $CompletedMoves) {
        $path = [string]$move.ArchivePst
        if ([string]::IsNullOrWhiteSpace($path)) { continue }
        $path = [IO.Path]::GetFullPath($path)
        if (-not $sizeByPst.ContainsKey($path)) { $sizeByPst[$path] = [int64]0 }
        if ($null -ne $move.Size) {
            $sizeByPst[$path] = [int64]([decimal]$sizeByPst[$path] + [decimal][int64]$move.Size)
        }
    }
    foreach ($ap in @($Transaction.State.ArchivePsts)) {
        $key = [IO.Path]::GetFullPath([string]$ap.Path)
        $size = [int64]0
        if ($sizeByPst.ContainsKey($key)) { $size = [int64]$sizeByPst[$key] }
        if (Test-OPAStateHasKey -State $ap -Name 'LogicalAddedBytes') {
            $ap.LogicalAddedBytes = $size
        }
        else {
            $ap | Add-Member -NotePropertyName LogicalAddedBytes -NotePropertyValue $size -Force
        }
    }
}

function Test-OPAArchiveItemFingerprint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][object]$Item,
        [Parameter(Mandatory=$true)][object]$Expected,
        [switch]$ReportDirectFailure,
        [switch]$DiagnoseSenderMismatch,
        [switch]$SkipEmptyAttachmentWorkspace,
        [System.Collections.IDictionary]$ARCH8eMetrics
    )
    # Only the direct recorded-ID probe reports reasons, not fallback scans.
    $reportFailure = {
        param([string]$Reason,[string[]]$IssueCodes=@())
        if($ReportDirectFailure){
            Write-Host ('ARCH8a2 FINGERPRINT_FAILURE '+(ConvertTo-Json -InputObject ([ordered]@{SourceEntryId=[string]$Expected.SourceEntryId;ArchiveEntryId=[string]$Expected.ArchiveEntryId;Reason=$Reason;IssueCodes=@($IssueCodes)}) -Compress -Depth 4))
        }
    }
    if ([int]$Item.Class -ne 43) { & $reportFailure 'ClassMismatch'; return $false }
    # Cheap identity checks precede any attachment SaveAsFile/read/hash work.
    if ([string]$Item.Subject -cne [string]$Expected.Subject) { & $reportFailure 'SubjectMismatch'; return $false }
    if (-not [string]::IsNullOrWhiteSpace([string]$Expected.Sender)) {
        $actualSender=[string]$Item.SenderEmailAddress
        if($actualSender -ine [string]$Expected.Sender){
            $codes=@()
            if($DiagnoseSenderMismatch -and $ReportDirectFailure){
                # Privacy-safe metadata only. No raw sender addresses, no
                # relaxed identity equality and no fabricated witness.
                $kind=if([string]::IsNullOrWhiteSpace($actualSender)){'DestinationSenderEmpty'}elseif($actualSender.Trim() -ieq ([string]$Expected.Sender).Trim()){'TrimEquivalent'}elseif($actualSender.StartsWith('/O=',[StringComparison]::OrdinalIgnoreCase)){'DestinationExchangeStyle'}elseif($actualSender.Contains('@')){'DestinationAddressLike'}else{'DestinationOtherRepresentation'}
                $codes=@($kind)
                if($null -ne $Expected.SourceSemanticWitness -and (Test-OPA265ARCH2bWitnessSchema -Witness $Expected.SourceSemanticWitness)){
                    $planHash=Get-OPA265ARCH2bTextSha256 -Text ([string]$Expected.Sender)
                    $actualHash=Get-OPA265ARCH2bTextSha256 -Text $actualSender
                    $codes+=if($planHash -ceq [string]$Expected.SourceSemanticWitness.SenderSha256){'PlanMatchesSourceWitness'}else{'PlanDiffersFromSourceWitness'}
                    $codes+=if($actualHash -ceq [string]$Expected.SourceSemanticWitness.SenderSha256){'DestinationMatchesSourceWitness'}else{'DestinationDiffersFromSourceWitness'}
                }
            }
            & $reportFailure 'SenderMismatch' $codes
            return $false
        }
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Expected.InternetMessageId)) {
        $actualMessageId = [string](Get-OPAInternetMessageId -Item $Item)
        if ($actualMessageId -cne [string]$Expected.InternetMessageId) { & $reportFailure 'InternetMessageIdMismatch'; return $false }
    }
    # Legacy Size fingerprints remain supported for older read-only tests.
    # For ARCH2b the ORIGINAL source semantic witness is authoritative:
    # provider-controlled MailItem.Size is diagnostic, NOT a data hash.
    if ($null -ne $Expected.SourceSemanticWitness) {
        if (-not (Test-OPA265ARCH2bWitnessSchema -Witness $Expected.SourceSemanticWitness)) { & $reportFailure 'SourceWitnessInvalid'; return $false }
        try {
            $arch8e5WitnessArgs=@{}
            if($SkipEmptyAttachmentWorkspace){$arch8e5WitnessArgs=@{SkipEmptyAttachmentWorkspace=$true;ARCH8eMetrics=$ARCH8eMetrics}}
            if([string]$Expected.SourceSemanticWitness.Schema -cin @('2.6.5-ARCH5.MailSemanticWitness.2','2.6.5-ARCH5a.MailSemanticWitness.3')){
                $recursive=[string]$Expected.SourceSemanticWitness.Schema -ceq '2.6.5-ARCH5a.MailSemanticWitness.3'
                $allowComplex=@($Expected.SourceSemanticWitness.Attachments | Where-Object {[int]$_.Type -in @(5,6)}).Count -gt 0
                if($recursive){
                    $destinationWitness = Get-OPA265ARCH2bMailSemanticWitness -Mail $Item -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -AllowComplexAttachments:$allowComplex @arch8e5WitnessArgs
                }else{
                    $destinationWitness = Get-OPA265ARCH2bMailSemanticWitness -Mail $Item -ExtendedAttachmentWitness -AllowComplexAttachments:$allowComplex @arch8e5WitnessArgs
                }
            }else{
                $destinationWitness = Get-OPA265ARCH2bMailSemanticWitness -Mail $Item @arch8e5WitnessArgs
            }
            $semanticComparison = Compare-OPA265ARCH2bMailSemanticWitness -Source $Expected.SourceSemanticWitness -Destination $destinationWitness
            if (-not $semanticComparison.CriticalContentMatches) { & $reportFailure 'SemanticMismatch' @($semanticComparison.IssueCodes); return $false }
        }
        catch { & $reportFailure 'WitnessCaptureException' @($_.Exception.GetType().FullName,('HResult='+$_.Exception.HResult)); return $false }
    }
    elseif ($null -ne $Expected.Size -and [int64]$Item.Size -ne [int64]$Expected.Size) { & $reportFailure 'LegacySizeMismatch'; return $false }
    return $true
}

# ARCH8e2: read only the visible EntryID table, in bounded COM array blocks.
# A count mismatch, invalid/duplicate row, unexpected shape or provider failure
# is NOT evidence of absence. The caller discards the whole partial observation
# and uses the original Items traversal. Table and Items are not atomic snapshots.
function Get-OPAARCH8e2SourceTable {
    [CmdletBinding()]
    param([object]$Folder,[object]$Items,[int]$ExpectedCount,
          [System.Collections.Generic.HashSet[string]]$ExpectedSourceIds)
    $table=$null;$columns=$null;$column=$null
    $seen=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $matched=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $visited=0;$blocks=0
    try{
        # olUserItems=0, no filter. Do not inspect associated/hidden items.
        $table=$Folder.GetTable('',0)
        if($null -eq $table){throw 'ARCH8e2 source table unavailable.'}
        $columns=$table.Columns
        [void]$columns.RemoveAll()
        $column=$columns.Add('EntryID')
        if([int]$columns.Count -ne 1 -or [string]$column.Name -ine 'EntryID'){throw 'ARCH8e2 unexpected source table columns.'}
        if([int]$Items.Count -ne $ExpectedCount -or [int]$table.GetRowCount() -ne $ExpectedCount){throw 'ARCH8e2 source table count mismatch.'}
        while(-not [bool]$table.EndOfTable){
            $remaining=$ExpectedCount-$visited
            if($remaining -le 0){throw 'ARCH8e2 source table returned excess rows.'}
            $requested=[Math]::Min(512,$remaining)
            $block=$table.GetArray($requested)
            if($block -isnot [Array] -or $block.Rank -ne 2 -or $block.GetLength(1) -ne 1 -or
               $block.GetLength(0) -lt 1 -or $block.GetLength(0) -gt $requested){
                throw 'ARCH8e2 invalid source table array.'
            }
            $blocks++
            $col=$block.GetLowerBound(1)
            for($row=$block.GetLowerBound(0);$row -le $block.GetUpperBound(0);$row++){
                $value=$block.GetValue($row,$col)
                if($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value) -or -not $seen.Add($value)){
                    throw 'ARCH8e2 missing or duplicate source table EntryID.'
                }
                if($ExpectedSourceIds.Contains($value)){[void]$matched.Add($value)}
                $visited++
            }
        }
        if($visited -ne $ExpectedCount -or $seen.Count -ne $ExpectedCount -or
           [int]$Items.Count -ne $ExpectedCount -or [int]$table.GetRowCount() -ne $ExpectedCount){
            throw 'ARCH8e2 incomplete or changed source table.'
        }
        return [pscustomobject]@{Ids=$matched;Count=$visited;Blocks=$blocks}
    }finally{
        Release-OPAComObject -Object $column
        Release-OPAComObject -Object $columns
        Release-OPAComObject -Object $table
    }
}

function Test-OPAArchiveMoves {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][object]$Namespace,
        [Parameter(Mandatory=$true)][object]$SourceFolder,
        [object]$ArchiveStore,
        [object[]]$ArchiveStores=@(),
        [Parameter(Mandatory=$true)][int]$ExpectedMoved,
        [int]$SourceItemsBefore = -1,
        [object[]]$ExpectedMoves=@(),
        [switch]$RequireSemanticWitness,
        [switch]$RequireSourceAbsentAcrossFolders,
        [switch]$BoundedSourceIdMemory,
        [switch]$AllowDirectItemHold,
        [System.Collections.IDictionary]$ARCH8eMetrics,
        [switch]$UseARCH8e2SourceTable,
        # Kept as optional legacy parameters; FIX9 callers must pass ExpectedMoves.
        [string[]]$ExpectedEntryIds=@(),
        [string[]]$ExpectedArchiveEntryIds=@(),
        [string[]]$ExpectedTargetPaths=@()
    )
    $missing = New-Object System.Collections.Generic.List[string]
    $warnings = New-Object System.Collections.Generic.List[string]
    $targets = @{}
    $observedSource = 0
    $sourceIdsByFolder = @{}
    $sourceFoldersByPath = @{}

    $expectedRows = @($ExpectedMoves)
    $arch5Progress = @($expectedRows | Where-Object { $_.SourceSemanticWitness.Schema -in @('2.6.5-ARCH5.MailSemanticWitness.2','2.6.5-ARCH5a.MailSemanticWitness.3') }).Count -gt 0
    $verifyClock=[Diagnostics.Stopwatch]::StartNew()
    $verifyOrdinal=0
    if ($ExpectedMoved -ne $expectedRows.Count) {
        $missing.Add("COUNT:ExpectedMoved=$ExpectedMoved;ExpectedMoves=$($expectedRows.Count)")
    }
    $seenSource = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $seenArchive = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($m in $expectedRows) {
        if ($RequireSemanticWitness -and
            ($null -eq $m -or $null -eq $m.SourceSemanticWitness -or
             -not (Test-OPA265ARCH2bWitnessSchema -Witness $m.SourceSemanticWitness))) {
            $missing.Add('ARCH2b_PREMOVE_SEMANTIC_WITNESS_MISSING_OR_INVALID')
        }
        if (-not $m -or [string]::IsNullOrWhiteSpace([string]$m.SourceEntryId) -or -not $seenSource.Add([string]$m.SourceEntryId)) {
            $missing.Add('DUPLICATE_OR_EMPTY_SOURCE_ID')
        }
        if ([string]::IsNullOrWhiteSpace([string]$m.ArchiveEntryId) -or -not $seenArchive.Add([string]$m.ArchiveEntryId)) {
            $missing.Add("DUPLICATE_OR_EMPTY_ARCHIVE_ID:$([string]$m.SourceEntryId)")
        }
    }

    # Keep only IDs relevant to the sealed batch when explicitly requested.
    # Still enumerate every identity in every observed folder; no negative lookup shortcut.
    # Explicit long DEV can use the read-only Table path with original fallback.
    # Observe the source folders, rather than deriving remaining count as
    # 'SourceItemsBefore - ExpectedMoved'. One source folder is traversed once.
    $arch8eVerifyTick=[Diagnostics.Stopwatch]::GetTimestamp()
    foreach ($sf in @($SourceFolder)) {
        if ($null -eq $sf) { continue }
        $path = [string]$sf.FolderPath
        if ([string]::IsNullOrWhiteSpace($path)) { $missing.Add('SOURCE_FOLDER_WITHOUT_PATH'); continue }
        if ($sourceFoldersByPath.ContainsKey($path)) { continue }
        $sourceFoldersByPath[$path] = $sf
        $ids = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        $items = $null
        try {
            $items = $sf.Items
            $count = [int]$items.Count
            if($UseARCH8e2SourceTable -and $BoundedSourceIdMemory){
                $tableObservation=$null
                try{
                    $tableObservation=Get-OPAARCH8e2SourceTable -Folder $sf -Items $items -ExpectedCount $count -ExpectedSourceIds $seenSource
                }catch{
                    if($null -ne $ARCH8eMetrics){$ARCH8eMetrics.SourceTableFallbackFolders++}
                    Write-Verbose ('ARCH8e2 source table fallback: '+$_.Exception.GetType().Name)
                }
                if($null -ne $tableObservation){
                    $sourceIdsByFolder[$path]=$tableObservation.Ids
                    $observedSource += $tableObservation.Count
                    if($null -ne $ARCH8eMetrics){
                        $ARCH8eMetrics.SourceTableFolders++
                        $ARCH8eMetrics.SourceTableBlocks += $tableObservation.Blocks
                        $ARCH8eMetrics.SourceTableRowsVisited += $tableObservation.Count
                        $ARCH8eMetrics.SourceItemsVisited += $tableObservation.Count
                    }
                    continue
                }
                # Reacquire the collection/count after a failed or stale table.
                # Never merge partial Table matches with the original scan.
                Release-OPAComObject -Object $items
                $items=$null
                $items=$sf.Items
                $count=[int]$items.Count
            }
            $observedSource += $count
            for ($i = 1; $i -le $count; $i++) {
                $probe = $null
                try {
                    $probe = $items.Item($i)
                    if($null -ne $ARCH8eMetrics){
                        $ARCH8eMetrics.SourceItemsVisited++
                        if($ARCH8eMetrics.Contains('SourceLegacyItemsVisited')){$ARCH8eMetrics.SourceLegacyItemsVisited++}
                    }
                    if ($null -ne $probe -and $probe.EntryID) {
                        $probeId=[string]$probe.EntryID
                        if(-not $BoundedSourceIdMemory -or $seenSource.Contains($probeId)){[void]$ids.Add($probeId)}
                    }elseif($BoundedSourceIdMemory){throw 'ARCH6 source item identity unavailable; absence not proven.'}
                }
                finally { Release-OPAComObject -Object $probe }
            }
            if($BoundedSourceIdMemory -and [int]$items.Count -ne $count){throw 'ARCH6 source folder count changed during verification.'}
            $sourceIdsByFolder[$path] = $ids
        }
        catch { $missing.Add("SOURCE_FOLDER_UNREADABLE:${path}:$($_.Exception.Message)") }
        finally { Release-OPAComObject -Object $items }
    }
    foreach ($m in $expectedRows) {
        $sourcePath = [string]$m.SourceFolderPath
        if (-not $sourceIdsByFolder.ContainsKey($sourcePath)) { $missing.Add("SOURCE_FOLDER_UNKNOWN:$sourcePath"); continue }
        $stillPresent=$sourceIdsByFolder[$sourcePath].Contains([string]$m.SourceEntryId)
        if($RequireSourceAbsentAcrossFolders -and -not $stillPresent){
            foreach($ids in $sourceIdsByFolder.Values){
                if($ids.Contains([string]$m.SourceEntryId)){$stillPresent=$true;break}
            }
        }
        if ($stillPresent) {
            $missing.Add("STILL_IN_SOURCE:$([string]$m.SourceEntryId)")
        }
    }

    if($null -ne $ARCH8eMetrics){$ARCH8eMetrics.SourceVerificationTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$arch8eVerifyTick}
    $arch8eVerifyTick=[Diagnostics.Stopwatch]::GetTimestamp()
    $stores = @()
    if ($ArchiveStore) { $stores += $ArchiveStore }
    $stores += @($ArchiveStores)
    $storeByPath = @{}
    foreach ($s in $stores) {
        if ($null -eq $s) { continue }
        $path = [string]$s.FilePath
        if ($path) { $storeByPath[[IO.Path]::GetFullPath($path)] = $s }
    }
    # Cache resolved destination folders; all target counts are observed once.
    $targetFolders = @{}
    $targetRoots = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($m in $expectedRows) {
            if($arch5Progress){
                $verifyOrdinal++
                $rate=if($verifyClock.Elapsed.TotalSeconds -gt 0){$verifyOrdinal/$verifyClock.Elapsed.TotalSeconds}else{0}
                $eta=if($rate -gt 0){[int][math]::Ceiling(($expectedRows.Count-$verifyOrdinal)/$rate)}else{-1}
                Write-Progress -Id 51 -Activity 'Проверка архива' -Status ('{0}/{1}; {2:N1} писем/с' -f $verifyOrdinal,$expectedRows.Count,$rate) -PercentComplete ([int](100*$verifyOrdinal/$expectedRows.Count)) -SecondsRemaining $eta
            }
            # An existing archive without a durable ORIGINAL pre-Move witness
            # must NEVER be promoted to verified by subject/Size/index alone.
            if ($RequireSemanticWitness -and
                ($null -eq $m.SourceSemanticWitness -or
                 -not (Test-OPA265ARCH2bWitnessSchema -Witness $m.SourceSemanticWitness))) {
                continue
            }
            $archivePst = [string]$m.ArchivePst
            $targetPath = [string]$m.TargetFolderPath
            $id = [string]$m.SourceEntryId
            if ([string]::IsNullOrWhiteSpace($archivePst) -or [string]::IsNullOrWhiteSpace($targetPath)) {
                $missing.Add("DESTINATION_METADATA_MISSING:$id"); continue
            }
            $keyPath = [IO.Path]::GetFullPath($archivePst)
            if (-not $storeByPath.ContainsKey($keyPath)) {
                $missing.Add("ARCHIVE_STORE_MISSING:$archivePst"); continue
            }
            $folderKey = $keyPath + '|' + $targetPath
            if (-not $targetFolders.ContainsKey($folderKey)) {
                $store = $storeByPath[$keyPath]
                $root = $null
                $folder = $null
                try {
                    $root = $store.GetRootFolder()
                    $targetRoots.Add($root) | Out-Null
                    $pieces = @($targetPath -split '\\' | Where-Object { $_ })
                    if ($pieces.Count -lt 2) { throw "Invalid destination path '$targetPath'." }
                    $relativePath = [string]::Join('\', [string[]]@($pieces | Select-Object -Skip 1))
                    $folder = Get-OPAFolderByPath -Root $root -RelativePath $relativePath
                    if ($null -eq $folder) { throw "Destination folder '$targetPath' does not exist." }
                    $count = [int]$folder.Items.Count
                    $targets[$folderKey] = $count
                    $targetFolders[$folderKey] = $folder
                }
                catch { $missing.Add("ARCHIVE_FOLDER_UNREADABLE:${folderKey}:$($_.Exception.Message)") }
            }
            if (-not $targetFolders.ContainsKey($folderKey)) { continue }
            $store = $storeByPath[$keyPath]
            $target = $targetFolders[$folderKey]
            $archiveId = [string]$m.ArchiveEntryId
            $verified = $false
            $direct = $null
            $exactRecordedRoute=$false
            try {
                $direct = $Namespace.GetItemFromID($archiveId, [string]$store.StoreID)
                if ($null -ne $direct -and [string]$direct.EntryID -ieq $archiveId) {
                    if($AllowDirectItemHold -and $RequireSemanticWitness){
                        $parent=$null
                        try{
                            $parent=$direct.Parent
                            $exactRecordedRoute=($null -ne $parent -and [string]$parent.FolderPath -ieq [string]$target.FolderPath -and [string]$parent.StoreID -ieq [string]$store.StoreID)
                        }finally{Release-OPAComObject -Object $parent}
                        if($exactRecordedRoute){
                            $arch8e5VerifyArgs=@{}
                            if($UseARCH8e2SourceTable){$arch8e5VerifyArgs=@{SkipEmptyAttachmentWorkspace=$true;ARCH8eMetrics=$ARCH8eMetrics}}
                            $verified=Test-OPAArchiveItemFingerprint -Item $direct -Expected $m -ReportDirectFailure -DiagnoseSenderMismatch @arch8e5VerifyArgs
                        }
                    }
                    if(-not $exactRecordedRoute -and (Test-OPAArchiveItemFingerprint -Item $direct -Expected $m -ReportDirectFailure:$RequireSemanticWitness)){
                        $parent=$null
                        try{
                            $parent=$direct.Parent
                            $verified=($null -ne $parent -and [string]$parent.FolderPath -ieq [string]$target.FolderPath)
                        }finally{Release-OPAComObject -Object $parent}
                    }
                }
            }
            catch { $verified = $false }
            finally { Release-OPAComObject -Object $direct }
            # Exact recorded ID + folder + store was found, but content failed.
            # Do not search thousands of unrelated items for a different match.
            if (-not $verified -and -not $exactRecordedRoute -and -not [string]::IsNullOrWhiteSpace([string]$m.InternetMessageId)) {
                # EntryIDs can become stale across Outlook sessions. A unique
                # fingerprint in the recorded destination folder is required.
                $matches = 0
                $items = $null
                try {
                    $items = $target.Items
                    $count = [int]$items.Count
                    for ($i = 1; $i -le $count; $i++) {
                        $probe = $null
                        try {
                            $probe = $items.Item($i)
                            if ($null -ne $probe -and (Test-OPAArchiveItemFingerprint -Item $probe -Expected $m)) { $matches++ }
                            if ($matches -gt 1) { break }
                        }
                        finally { Release-OPAComObject -Object $probe }
                    }
                    if ($matches -eq 1) {
                        $verified = $true
                        $warnings.Add("STALE_ARCHIVE_ENTRYID_VERIFIED_BY_FINGERPRINT:$id")
                    }
                }
                catch { $missing.Add("ARCHIVE_SCAN_FAILED:${id}:$($_.Exception.Message)") }
                finally { Release-OPAComObject -Object $items }
            }
            if (-not $verified) { $missing.Add("ARCHIVE_ITEM_NOT_VERIFIED:$id") }
        }
    }
    finally {
        if($arch5Progress){Write-Progress -Id 51 -Activity 'Проверка архива' -Completed}
        foreach ($key in @($targetFolders.Keys)) { Release-OPAComObject -Object $targetFolders[$key] }
        foreach ($r in $targetRoots.ToArray()) { Release-OPAComObject -Object $r }
    }
    if($null -ne $ARCH8eMetrics){$ARCH8eMetrics.ArchiveVerificationTicks=[Diagnostics.Stopwatch]::GetTimestamp()-$arch8eVerifyTick}
    $targetCount = 0
    foreach ($v in @($targets.Values)) { $targetCount += [int]$v }
    [pscustomobject]@{
        ExpectedMoved = $ExpectedMoved
        SourceRemaining = $observedSource
        ObservedSourceCount = $observedSource
        TargetCount = $targetCount
        TargetFolders = $targets
        ExpectedEntryIdsChecked = $expectedRows.Count
        MissingEntryIds = $missing.ToArray()
        WarningEntryIds = $warnings.ToArray()
        EntryIdsVerified = ($missing.Count -eq 0)
        Verified = ($missing.Count -eq 0)
        SemanticWitnessRequired = [bool]$RequireSemanticWitness
        AllRequiredOriginalSemanticWitnessesPresent = (@($missing.ToArray() -match 'ARCH2b_PREMOVE_SEMANTIC_WITNESS_MISSING_OR_INVALID')).Count -eq 0
    }
}
