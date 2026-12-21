#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$HistoryDirectory,
    [Parameter(Mandatory=$true)][string]$OriginalSourcePst,
    [Parameter(Mandatory=$true)][string]$SourceStoreId,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][ValidateRange(0,2147483647)][int]$ExistingArchiveParts,
    [Parameter(Mandatory=$true)]$LiveLease,
    [Parameter(Mandatory=$true)]$SourceContext,
    [ValidateRange(5,120)][int]$TimeoutSeconds=120,
    [switch]$CompareCandidates,
    [switch]$ReplayProofs,
    [AllowEmptyCollection()][object[]]$SafeCandidates=@(),
    [AllowEmptyCollection()][object[]]$NativeCandidates=@(),
    [ValidateRange(1,500)][int]$BatchSize=500,
    [object[]]$RouteFolders=@(),
    [object[]]$RouteArchiveParts=@(),
    [datetime]$RouteCutoff,
    [object]$RouteNamespace,
    [hashtable]$NativeMetadata,
    [hashtable]$NativeKeyCounts,
    [hashtable]$PlanSink,
    [hashtable]$Meter,
    [hashtable]$ImportSink,
    [switch]$HistoryOnly
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$exporting=$null -ne $ImportSink
if($exporting){
    if(-not $HistoryOnly -or -not $ReplayProofs -or $ImportSink.Count){throw 'ImportScope'}
    $retryTicks=@{}
}else{. (Join-Path $PSScriptRoot 'Fast6e1Pop3.ps1')}
function Assert-LocalPath([string]$Path) {
    if($Path -notmatch '^[A-Za-z]:\\'){throw 'LocalAbsolutePathRequired'}
    $full=[IO.Path]::GetFullPath($Path)
    for($d=[IO.DirectoryInfo]::new($full);$null -ne $d;$d=$d.Parent){
        if(-not $d.Exists -or ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'MissingOrRedirectedDirectory'}
    }
    $full
}
function Snapshot([string]$Directory) {
    if($null -eq $Meter){return (Get-Fast6e1HistorySnapshot $LiveLease $source $Directory)}
    $prior=$Meter.Phase
    Set-OPAFast6e2aPhase $Meter HistorySnapshotMs
    try{Get-Fast6e1HistorySnapshot $LiveLease $source $Directory}
    finally{Set-OPAFast6e2aPhase $Meter $prior}
}
function Read-Object([string]$Text) {
    if(-not $Text.TrimStart().StartsWith('{')){throw 'ExpectedJsonObject'}
    try{$v=ConvertFrom-Json -InputObject $Text -ErrorAction Stop}catch{throw 'InvalidJson'}
    if($null -eq $v -or $v -isnot [pscustomobject]){throw 'ExpectedJsonObject'}
    return $v
}
function Field($Object,[string]$Name) {
    $p=$Object.PSObject.Properties[$Name]
    if($null -ne $p){return $p.Value}
    return $null
}
function TextFile([string]$Name) {
    $path=Join-Path $dir $Name
    if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)){throw 'RedirectedHistoryEntry'}
    $s=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if($s.Length -gt 256MB){throw 'HistoryFileLimit'}
        $r=[IO.StreamReader]::new($s,[Text.UTF8Encoding]::new($false,$true),$false)
        try{$r.ReadToEnd().TrimStart([char]0xfeff)}finally{$r.Dispose()}
    }finally{$s.Dispose()}
}
function Read-Lines([string]$Name) {
    $raw=TextFile $Name
    if(-not $raw){return}
    if(-not $raw.EndsWith([string][char]10)){throw 'TornJsonl'}
    $rows=$raw -split '\r?\n'
    for($i=0;$i -lt $rows.Count-1;$i++){Read-Object $rows[$i]}
}
function Add-IndexRow($Row) {
    $id=[string](Field $Row 'SourceEntryId');$src=[string](Field $Row 'SourcePst')
    $tx=[string](Field $Row 'TransactionId');$aid=[string](Field $Row 'ArchiveEntryId')
    $ap=[string](Field $Row 'ArchivePst');$route=[string](Field $Row 'TargetFolderPath')
    if(-not $id -or -not $src -or $tx -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$'){throw 'IndexIdentityMissing'}
    if($aid -and (-not $ap -or -not $route)){throw 'IndexRouteMissing'}
    if($index.ContainsKey($id)){
        $old=$index[$id]
        if($old.SourcePst -ine $src -or $old.TransactionId -cne $tx){throw 'IndexIdentityConflict'}
        # Legacy enrichment only fills a missing archive identity, never replaces one.
        foreach($k in @('SourceFolderPath','ReceivedTime','ArchiveGrouping','OlderThanMonths','ArchiveCutoff','TransactionLimit')){
            if([string](Field $old.Raw $k) -cne [string](Field $Row $k)){throw 'IndexEnrichmentConflict'}
        }
        if($old.ArchiveEntryId -and ($old.ArchiveEntryId -ine $aid -or $old.ArchivePst -ine $ap -or $old.TargetFolderPath -ine $route)){throw 'IndexDestinationConflict'}
        if(-not $old.ArchiveEntryId -and -not $aid -and ($old.ArchivePst -ine $ap -or $old.TargetFolderPath -ine $route)){throw 'IndexRouteConflict'}
    }
    $index[$id]=[pscustomobject]@{SourcePst=$src;TransactionId=$tx;ArchiveEntryId=$aid;ArchivePst=$ap;TargetFolderPath=$route;Raw=$Row}
}
$status='Blocked';$reason='Input';$unchanged=$false;$before=$null;$dir=$null
$index=@{};$checkpoints=@{};$excluded=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$held=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$deferred=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$threat=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$ownIndex=0;$unknown=0;$projection=$null;$projectedRetryCount=0;$cooldownCount=0;$terminalDeferredCount=0
$deferredRows=@{};$heldStarted=@{};$ownIndexIds=[Collections.Generic.List[string]]::new();$unknownMode=$false
$inventoryCategories=@{};$replayResult=$null
try{
    if(-not $ReplayProofs -or ($HistoryOnly -and ($CompareCandidates -or $null -ne $PlanSink)) -or (-not $HistoryOnly -and (-not $CompareCandidates -or $null -eq $RouteNamespace))){throw 'Fast6c1RouteProofRequired'}
    if($OriginalSourcePst -notmatch '^[A-Za-z]:\\' -or [IO.Path]::GetExtension($OriginalSourcePst) -ine '.pst' -or -not $SourceStoreId.Trim() -or -not $ProfileName.Trim()){throw 'ExplicitOfflineScopeRequired'}
    $source=[IO.Path]::GetFullPath($OriginalSourcePst)
    $dir=Assert-LocalPath $HistoryDirectory
    Assert-Fast6e1LiveLease $LiveLease $source $dir
    if($SourceContext.Store -cne $SourceStoreId){throw 'Fast6e1SourceChanged'}
    if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter HistoryParsingMs}
    $before=Snapshot $dir
    if($ReplayProofs){. (Join-Path $PSScriptRoot 'Fast1ProofReplay.ps1')}
    $safePending=$before.ContainsKey('ARCH4.pending')
    $fastPending=$before.ContainsKey('Fast.pending')
    if($safePending -and ($fastPending -or $before.ContainsKey('FastHistory'))){throw 'MultipleOrUnknownModeOwners'}
    if($fastPending){throw 'UnknownFastPendingSchema'}
    elseif($safePending){
        $p=Read-Object (TextFile 'ARCH4.pending')
        if((Field $p 'Schema') -cne '2.6.5-ARCH4.Pending.1' -or (Field $p 'TransactionId') -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or (Field $p 'SourcePst') -ine $source -or (Field $p 'SourceStoreId') -ine $SourceStoreId -or (Field $p 'Profile') -ine $ProfileName -or -not $before.ContainsKey(([string](Field $p 'TransactionId')+'.json'))){throw 'UnknownOrForeignSafePending'}
        $status='NeedsSafeRecovery';$reason='SafePendingPresent'
    }else{
        if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter DuplicateIndexLoadMs}
        if($before.ContainsKey('DuplicateIndex.json')){
            $base=Read-Object (TextFile 'DuplicateIndex.json')
            $schema=[string](Field $base 'SchemaVersion');if(-not $schema){$schema='1.0'}
            if($schema -cnotin @('1.0','1.1','1.2') -or $null -eq $base.PSObject.Properties['Entries']){throw 'UnknownIndexSchema'}
            foreach($row in @((Field $base 'Entries'))){if($null -ne $row){Add-IndexRow $row}}
        }
        if($before.ContainsKey('DuplicateIndex.jsonl')){foreach($row in @(Read-Lines 'DuplicateIndex.jsonl')){Add-IndexRow $row}}
        if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter HistoryParsingMs}
        foreach($name in @($before.Keys)){
            if($name -like 'Fast*'){$unknownMode=$true}
            if($name -cmatch '^(\d{8}-\d{6}-[a-f0-9]{8})\.json$'){
                $id=$Matches[1];$tx=Read-Object (TextFile $name)
                if((Field $tx 'TransactionId') -cne $id -or -not (Field $tx 'SourcePst') -or (Field $tx 'SchemaVersion') -cne '2.5.4'){throw 'UnknownCheckpoint'}
                if((Field $tx 'Status') -cne 'Completed'){throw 'UnfinishedCheckpointWithoutPending'}
                $v=Field $tx 'Verified'
                if($null -eq $v -or $v -isnot [ValueType] -or [long]$v -lt 0){throw 'InvalidVerifiedCount'}
                if([long]$v -gt 0 -and (-not $before.ContainsKey($id+'.steps.jsonl') -or -not $before.ContainsKey($id+'.arch4.operations.jsonl'))){throw 'MissingOriginalProof'}
                $checkpoints[$id]=[pscustomobject]@{SourcePst=[string](Field $tx 'SourcePst');Verified=[long]$v;IndexCount=0}
            }elseif($name -cmatch '^\d{8}-\d{6}-[a-f0-9]{8}\.(steps|arch4\.operations)\.jsonl$'){
                $id=$name.Substring(0,24) # 8 + 1 + 6 + 1 + 8
                if(-not $before.ContainsKey($id+'.json')){throw 'OrphanOriginalProof'}
                foreach($row in @(Read-Lines $name)){if($null -eq $row){throw 'InvalidProofRecord'}}
            }elseif($name -cmatch '^ARCH6-deferred-(\d{8}-\d{6}-[a-f0-9]{8})\.jsonl$' -or $name -cmatch '^ARCH8a3-held-(\d{8}-\d{6}-[a-f0-9]{8})\.json$' -or $name -cmatch '^ARCH6-threat-(\d{8}-\d{6}-[a-f0-9]{8})\.jsonl$'){
                $id=$Matches[1];$raw=TextFile $name
                if($name.EndsWith('.jsonl') -and -not $raw.EndsWith([string][char]10)){throw 'TornLedger'}
                $ledger=Read-Object $raw
                $kind='Deferred';$expected='2.6.5-ARCH6f3a.Deferred.1';$key='EntryId';$set=$deferred
                if($name.StartsWith('ARCH8a3-held-')){$kind='Held';$expected='2.6.5-ARCH8a3.Held.1';$key='SourceEntryId';$set=$held}
                elseif($name.StartsWith('ARCH6-threat-')){$kind='Threat';$expected='2.6.5-ARCH6f3c2.HistoricalThreat.1';$set=$threat}
                if((Field $ledger 'Schema') -cne $expected -or (Field $ledger 'TransactionId') -cne $id -or -not $before.ContainsKey($id+'.json') -or -not (Field $ledger 'SourcePst') -or -not (Field $ledger 'StoreId')){throw 'InvalidLedger'}
                $tx=Read-Object (TextFile ($id+'.json'))
                if((Field $tx 'SourcePst') -ine (Field $ledger 'SourcePst')){throw 'LedgerSourceMismatch'}
                $own=(Field $ledger 'SourcePst') -ieq $source
                if($own -and ((Field $ledger 'StoreId') -ine $SourceStoreId -or ($kind -ne 'Held' -and (Field $ledger 'Profile') -ine $ProfileName))){throw 'LedgerScopeMismatch'}
                $rows=@((Field $ledger 'Rows'))
                if($rows.Count -eq 0 -or ($kind -eq 'Threat' -and $rows.Count -ne 1)){throw 'InvalidLedgerRows'}
                foreach($row in $rows){if($null -eq $row){throw 'InvalidLedgerRows'};$entry=[string](Field $row $key);if(-not $entry){throw 'MissingLedgerIdentity'};if($own){
                    if($CompareCandidates -or $exporting){
                        if($kind -ceq 'Deferred'){
                            if(-not $deferredRows.ContainsKey($entry)){$deferredRows[$entry]=[Collections.Generic.List[object]]::new()}
                            [void]$deferredRows[$entry].Add($row)
                        }elseif($kind -ceq 'Held'){
                            if($held.Contains($entry)){throw 'RepeatedHeldIdentity'}
                            $heldStarted[$entry]=Field $tx 'Started'
                        }elseif($threat.Contains($entry)){throw 'RepeatedThreatIdentity'}
                    }
                    [void]$set.Add($entry);[void]$excluded.Add($entry)
                }}
            }elseif($name -cnotin @('ARCH4.lease','ARCH7d.worker.lease','DuplicateIndex.json','DuplicateIndex.jsonl')){
                # Derived caches/other historical formats are not authoritative.
                $unknown++
                if($ReplayProofs){
                    $category=Get-Fast1gEntryCategory -Name $name -Directory ($before[$name] -ceq 'Directory')
                    if(-not $inventoryCategories.ContainsKey($category)){$inventoryCategories[$category]=0};$inventoryCategories[$category]++
                }
            }
        }
        if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter IndexValidationMs}
        $dest=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach($id in $index.Keys){
            $row=$index[$id]
            if(-not $checkpoints.ContainsKey($row.TransactionId)){throw 'IndexWithoutCheckpoint'}
            $tx=$checkpoints[$row.TransactionId]
            if($tx.SourcePst -ine $row.SourcePst){throw 'IndexCheckpointScopeMismatch'}
            $tx.IndexCount++
            if($row.ArchiveEntryId -and -not $dest.Add($row.ArchivePst+[char]0+$row.ArchiveEntryId)){throw 'DuplicateArchiveIdentity'}
            if($row.SourcePst -ieq $source){$ownIndex++;[void]$ownIndexIds.Add([string]$id);[void]$excluded.Add($id)}
        }
        foreach($tx in $checkpoints.Values){if($tx.IndexCount -ne $tx.Verified){throw 'CheckpointIndexCountMismatch'}}
        if($ExistingArchiveParts -gt 0 -and -not ($before.ContainsKey('DuplicateIndex.json') -or $before.ContainsKey('DuplicateIndex.jsonl'))){$status='NeedsReview';$reason='ExistingArchivesWithoutIndex'}
        elseif($before.ContainsKey('FastHistory') -or $unknown -gt 0 -or $checkpoints.Count -gt 0 -or $index.Count -gt 0 -or $excluded.Count -gt 0 -or $ExistingArchiveParts -gt 0){$status='NeedsProofReview';$reason='StructuralScanOnly'}
        else{$status='ReadOnlyCompatible';$reason='EmptyKnownHistory'}

        if($ReplayProofs -and $status -cin @('ReadOnlyCompatible','NeedsProofReview') -and -not $unknownMode){
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter ProofReplayMs}
            $replayResult=Invoke-Fast1gReplay -Directory $dir -SourcePst $source -SourceStoreId $SourceStoreId -ProfileName $ProfileName -Checkpoints $checkpoints -Index $index -Inventory $before -StructuralExclusions @($excluded) -Meter $Meter
        }
        if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter OtherMs}
        if($HistoryOnly -and $unknownMode){throw 'UnknownFastHistory'}
        if($CompareCandidates -or $exporting){
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter HistoryProjectionMs}
            if($unknownMode){throw 'UnknownFastHistory'}
            if($status -cin @('ReadOnlyCompatible','NeedsProofReview')){
                . (Join-Path $PSScriptRoot 'Fast1SafeHistoryPolicy.ps1')
                if($CompareCandidates){. (Join-Path $PSScriptRoot 'Fast1HistoryProjection.ps1')}
                $retry=[Collections.Generic.List[string]]::new()
                $now=[datetimeoffset]::UtcNow
                foreach($entry in $deferredRows.Keys){
                    # Original Safe policy is invoked only on structurally parsed ledger rows.
                    # It does not replay underlying completed transaction proof here.
                    foreach($row in $deferredRows[$entry]){
                        if($null -eq (Field $row 'Reason') -or $null -eq (Field $row 'Message') -or $null -eq (Field $row 'Time')){throw 'MissingDeferredPolicyFields'}
                    }
                    $decision=Get-OPAARCH8c7RetryDecision -Rows $deferredRows[$entry].ToArray() -NowUtc $now
                    if($held.Contains($entry)){
                        if(-not $decision.MayHaveLaterTerminalDisposition){throw 'ConflictingHeldDeferred'}
                        $stamp=[datetimeoffset]::MinValue
                        if(-not [datetimeoffset]::TryParse([string]$heldStarted[$entry],[ref]$stamp) -or $stamp -lt $decision.NextEligibleUtc){throw 'HeldBeforeEligibleRetry'}
                    }
                    if($threat.Contains($entry) -and (-not $decision.MayHaveLaterTerminalDisposition -or $held.Contains($entry))){throw 'ConflictingThreatDeferred'}
                    if($held.Contains($entry) -or $threat.Contains($entry) -or -not $decision.MayHaveLaterTerminalDisposition){$terminalDeferredCount++;continue}
                    if($exporting){$retryTicks[$entry]=$decision.NextEligibleUtc.UtcDateTime.Ticks}
                    if($decision.Eligible){[void]$retry.Add([string]$entry)}else{$cooldownCount++}
                }
                foreach($entry in $held){if($threat.Contains($entry)){throw 'ConflictingHeldThreat'}}
                $projectedRetryCount=$retry.Count
                $referenceIds=@(Get-OPAARCH8e3SourceIndexIds -Index ([pscustomobject]@{Entries=@($index.Values | ForEach-Object {$_.Raw})}) -SourcePst $source)
                if($exporting){
                    $referenceSet=[Collections.Generic.HashSet[string]]::new([string[]]$referenceIds,[StringComparer]::OrdinalIgnoreCase)
                    if(-not $referenceSet.SetEquals($ownIndexIds.ToArray())){throw 'SafeSourceIndexMismatch'}
                }else{
                    $projection=Compare-Fast1HistoryProjection -SafeCandidates $SafeCandidates -NativeCandidates $NativeCandidates -ReferenceIndexIds $referenceIds -FastIndexIds $ownIndexIds.ToArray() -DeferredIds @($deferred) -HeldIds @($held) -ThreatIds @($threat) -RetryIds $retry.ToArray() -BatchSize $BatchSize
                }
            }
        }
    }
}catch [IO.IOException]{$status='Inconclusive';$reason='HistoryUnavailableOrLocked'}
catch {$status='Blocked';$reason='InvalidOrUnsupportedHistory';if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}}
finally{
    if($null -ne $before){
        try{
            $after=Snapshot $dir;$unchanged=$before.Count -eq $after.Count
            foreach($k in $before.Keys){if(-not $after.ContainsKey($k) -or $before[$k] -cne $after[$k]){$unchanged=$false}}
        }catch{$unchanged=$false}
        if(-not $unchanged){$status='Inconclusive';$reason='HistoryChangedOrUnavailable'}
    }
}
if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter OtherMs}
$result=[pscustomobject]@{OriginalSafeHistoryRead=($null -ne $before);Schema='OPA.Fast1.History.1';Status=$status;Reason=$reason;SnapshotUnchanged=$unchanged;CheckpointCount=$checkpoints.Count;SourceIndexCount=$ownIndex;ExclusionCount=$excluded.Count;HeldCount=$held.Count;DeferredCount=$deferred.Count;ThreatCount=$threat.Count;UnknownEntries=$unknown;FullProofValidated=$false;WriterPermit=$false;MoveInvocations=0;ProductionReady=$false}

if($CompareCandidates){
    $result | Add-Member NoteProperty RetryEligibleLedgerIds $projectedRetryCount
    $result | Add-Member NoteProperty RetryCooldownLedgerIds $cooldownCount
    $result | Add-Member NoteProperty TerminalDeferredLedgerIds $terminalDeferredCount
    $valid=$unchanged -and $status -cin @('ReadOnlyCompatible','NeedsProofReview') -and $null -ne $projection
    $result | Add-Member NoteProperty HistoryProjectionStatus $(if(-not $valid){'NotEvaluated'}elseif(-not $projection.ProjectedSetsMatch){'Mismatch'}elseif($projection.SafeProjectedCandidates -eq 0){'EmptyMatched'}else{'Matched'})
    if($valid){foreach($prop in $projection.PSObject.Properties){$result | Add-Member NoteProperty $prop.Name $prop.Value}}
    $result | Add-Member NoteProperty FullProofReplayPerformed $false
    $result | Add-Member NoteProperty SafeRetrySelectorReplayed $false
}
if($ReplayProofs){
    $result | Add-Member NoteProperty UnknownEntryCategories (@(foreach($key in @($inventoryCategories.Keys | Sort-Object)){[string]$key+':'+$inventoryCategories[$key]}) -join ';')
    $unclassified=0;foreach($key in @('UnclassifiedDirectory','UnclassifiedFile')){if($inventoryCategories.ContainsKey($key)){$unclassified+=$inventoryCategories[$key]}}
    $result | Add-Member NoteProperty UnclassifiedEntries $unclassified
    if($null -ne $replayResult){foreach($prop in $replayResult.PSObject.Properties){$result | Add-Member NoteProperty $prop.Name $prop.Value}}
    $replayMatched=$unchanged -and $status -cin @('ReadOnlyCompatible','NeedsProofReview') -and $null -ne $replayResult -and $replayResult.RecordedProofReplayMatched
    if($null -ne $result.PSObject.Properties['RecordedProofReplayMatched']){$result.RecordedProofReplayMatched=$replayMatched}
    $result | Add-Member NoteProperty ProofReplayStatus $(if(-not $unchanged -or $null -eq $replayResult){'NotEvaluated'}elseif(-not $replayMatched){'NeedsReview'}elseif($unclassified -gt 0){'MatchedWithUnclassifiedEntries'}else{'RecordedProofMatched'})
    $result | Add-Member NoteProperty LiveContentRevalidated $false
    $result | Add-Member NoteProperty SafeRetrySelectorReplayed $false -Force
}
# No candidate identities leave this script. Only replay-validated selection
# may produce aggregate live route observations; no journal or PST mutations.
$result | Add-Member NoteProperty RouteHistoryFiltered $false
$result | Add-Member NoteProperty RoutePlanStatus 'Blocked'
$result | Add-Member NoteProperty RoutePlanReason 'HistoryProofOrProjectionNotAccepted'
$result | Add-Member NoteProperty SharedLeaseHeld ($null -ne $LiveLease -and -not $LiveLease.Closed)
$result | Add-Member NoteProperty HistorySnapshotDigest $(if($unchanged){Get-Fast6e1SnapshotHash $before}else{''})
# Private, in-process handoff only. Never include identities in the report.
if($exporting -and $replayMatched -and $unclassified -eq 0 -and $result.SharedLeaseHeld -and
   $replayResult.ReplayedUnknownClaims -eq 0 -and $replayResult.ReplayedVerifiedReceipts -eq $ownIndex -and
   $replayResult.ReplayedHeldReceipts -eq $held.Count){
    $ImportSink.Records=$index
    $ImportSink.Moved=$ownIndexIds
    $ImportSink.Held=$held
    $ImportSink.Threat=$threat
    $ImportSink.Deferred=$deferred
    $ImportSink.RetryTicks=$retryTicks
}
if(-not $HistoryOnly -and $unchanged -and $status -cin @('ReadOnlyCompatible','NeedsProofReview') -and $null -ne $projection -and $projection.ProjectedSetsMatch -and $replayMatched -and $unclassified -eq 0){
    . {
        try{
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter RoutePlanningMs}
            . (Join-Path $PSScriptRoot 'Fast6eHistoryRouting.ps1')
            $plan=New-Fast6eHistoryRoutePlan -SourcePst $source -Folders $RouteFolders -Candidates $NativeCandidates -ArchiveParts $RouteArchiveParts -Cutoff $RouteCutoff -BatchSize $BatchSize -ExcludedIds @($excluded) -RetryIds $retry.ToArray() -IndexIds $ownIndexIds.ToArray() -HeldIds @($held) -ThreatIds @($threat) -Projection $projection
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter MetadataAllocationMs}
            . (Join-Path $PSScriptRoot 'Fast6d1Metadata.ps1')
            $volume=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($source))
            $allocation=New-Fast6d1MetadataAllocation -SourcePst $source -RoutePlan $plan -ArchiveParts $RouteArchiveParts -Metadata $NativeMetadata -KeyCounts $NativeKeyCounts -FreeBytes $volume.AvailableFreeSpace
            $result | Add-Member NoteProperty MetadataAllocation (Get-Fast6d1MetadataSummary $allocation)
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter DestinationValidationMs}
            $authority=Get-Fast6e1ArchiveProofMap $index $source
            $dest=@(Get-Fast6e1PreclaimSummary $RouteNamespace $source $ProfileName $SourceContext $RouteFolders $allocation.Allocation $authority $RouteCutoff $TimeoutSeconds $Meter)
            if(-not (Test-Fast6e1SnapshotEqual $before (Snapshot $dir))){$result.SnapshotUnchanged=$false;$result.RecordedProofReplayMatched=$false;$result.HistorySnapshotDigest='';throw 'Fast6e1HistoryChangedDuringObservation'}
            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter OtherMs}
            $result | Add-Member NoteProperty IndexedArchivePaths $authority.Count
            $result | Add-Member NoteProperty NativePreclaimGroups @($dest | Where-Object NativeObserved).Count
            $ready=0;foreach($g in $dest){$ready+=$g.ReadyObserved}
            $result | Add-Member NoteProperty NativeReadyObserved $ready
            $summary=Get-Fast6cRouteSummary $plan
            $result | Add-Member NoteProperty RouteSummary $summary
            $result | Add-Member NoteProperty DestinationStates $dest
            $result | Add-Member NoteProperty AttachedFolderObservedGroups @($dest | Where-Object NativeObserved).Count
            if($null -ne $PlanSink -and $projection.NativeProjectedPhase -ceq 'Ordinary' -and $projection.SafeProjectedPhase -ceq 'Ordinary'){
                $PlanSink.Allocation=$allocation.Allocation
                $PlanSink.Proof=$authority
                $PlanSink.Index=$index
            }
            $result.RouteHistoryFiltered=$true;$result.RoutePlanStatus='PlannedReadOnly';$result.RoutePlanReason='RecordedProofAndSelectionPhaseMatched'
        }catch{$result.RoutePlanReason='RouteObservationFailed';if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$result.RoutePlanReason=$_.Exception.Message}}
    }
}

if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter OtherMs}
$result
