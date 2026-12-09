#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$HistoryDirectory,
    [Parameter(Mandatory=$true)][string]$OriginalSourcePst,
    [Parameter(Mandatory=$true)][string]$SourceStoreId,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][ValidateRange(0,2147483647)][int]$ExistingArchiveParts,
    [Parameter(Mandatory=$true)][switch]$ConfirmOfflineCopy
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert-LocalPath([string]$Path) {
    if($Path -notmatch '^[A-Za-z]:\\'){throw 'LocalAbsolutePathRequired'}
    $full=[IO.Path]::GetFullPath($Path)
    for($d=[IO.DirectoryInfo]::new($full);$null -ne $d;$d=$d.Parent){
        if(-not $d.Exists -or ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'MissingOrRedirectedDirectory'}
    }
    $full
}
function Snapshot([string]$Directory) {
    $result=@{}
    foreach($f in @(Get-ChildItem -LiteralPath $Directory -Force -ErrorAction Stop)){
        if($f.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'RedirectedHistoryEntry'}
        if($f.PSIsContainer){$result[$f.Name]='Directory';continue}
        if($f.Length -gt 256MB){throw 'HistoryFileLimit'}
        $stream=[IO.FileStream]::new($f.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$result[$f.Name]=[Convert]::ToBase64String($sha.ComputeHash($stream))}
        finally{$sha.Dispose();$stream.Dispose()}
    }
    return $result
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
$ownIndex=0;$unknown=0
try{
    if(-not $ConfirmOfflineCopy -or $OriginalSourcePst -notmatch '^[A-Za-z]:\\' -or [IO.Path]::GetExtension($OriginalSourcePst) -ine '.pst' -or -not $SourceStoreId.Trim() -or -not $ProfileName.Trim()){throw 'ExplicitOfflineScopeRequired'}
    $source=[IO.Path]::GetFullPath($OriginalSourcePst)
    $dir=Assert-LocalPath $HistoryDirectory
    if($dir.TrimEnd('\') -ieq (Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions').TrimEnd('\')){throw 'OriginalHistoryNotAllowed'}
    $before=Snapshot $dir
    $safePending=$before.ContainsKey('ARCH4.pending')
    $fastPending=$before.ContainsKey('Fast.pending')
    if($safePending -and ($fastPending -or $before.ContainsKey('FastHistory'))){throw 'MultipleOrUnknownModeOwners'}
    if($fastPending){$status='NeedsFastRecovery';$reason='UnvalidatedFastPending'}
    elseif($safePending){
        $p=Read-Object (TextFile 'ARCH4.pending')
        if((Field $p 'Schema') -cne '2.6.5-ARCH4.Pending.1' -or (Field $p 'TransactionId') -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or (Field $p 'SourcePst') -ine $source -or (Field $p 'SourceStoreId') -ine $SourceStoreId -or (Field $p 'Profile') -ine $ProfileName -or -not $before.ContainsKey(([string](Field $p 'TransactionId')+'.json'))){throw 'UnknownOrForeignSafePending'}
        $status='NeedsSafeRecovery';$reason='SafePendingPresent'
    }else{
        if($before.ContainsKey('DuplicateIndex.json')){
            $base=Read-Object (TextFile 'DuplicateIndex.json')
            $schema=[string](Field $base 'SchemaVersion');if(-not $schema){$schema='1.0'}
            if($schema -cnotin @('1.0','1.1','1.2') -or $null -eq $base.PSObject.Properties['Entries']){throw 'UnknownIndexSchema'}
            foreach($row in @((Field $base 'Entries'))){if($null -ne $row){Add-IndexRow $row}}
        }
        if($before.ContainsKey('DuplicateIndex.jsonl')){foreach($row in @(Read-Lines 'DuplicateIndex.jsonl')){Add-IndexRow $row}}
        foreach($name in @($before.Keys)){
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
                foreach($row in $rows){if($null -eq $row){throw 'InvalidLedgerRows'};$entry=[string](Field $row $key);if(-not $entry){throw 'MissingLedgerIdentity'};if($own){[void]$set.Add($entry);[void]$excluded.Add($entry)}}
            }elseif($name -cnotin @('ARCH4.lease','ARCH7d.worker.lease','DuplicateIndex.json','DuplicateIndex.jsonl')){
                # Derived caches/other historical formats are not authoritative.
                $unknown++
            }
        }
        $dest=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach($id in $index.Keys){
            $row=$index[$id]
            if(-not $checkpoints.ContainsKey($row.TransactionId)){throw 'IndexWithoutCheckpoint'}
            $tx=$checkpoints[$row.TransactionId]
            if($tx.SourcePst -ine $row.SourcePst){throw 'IndexCheckpointScopeMismatch'}
            $tx.IndexCount++
            if($row.ArchiveEntryId -and -not $dest.Add($row.ArchivePst+[char]0+$row.ArchiveEntryId)){throw 'DuplicateArchiveIdentity'}
            if($row.SourcePst -ieq $source){$ownIndex++;[void]$excluded.Add($id)}
        }
        foreach($tx in $checkpoints.Values){if($tx.IndexCount -ne $tx.Verified){throw 'CheckpointIndexCountMismatch'}}
        if($ExistingArchiveParts -gt 0 -and -not ($before.ContainsKey('DuplicateIndex.json') -or $before.ContainsKey('DuplicateIndex.jsonl'))){$status='NeedsReview';$reason='ExistingArchivesWithoutIndex'}
        elseif($before.ContainsKey('FastHistory') -or $unknown -gt 0 -or $checkpoints.Count -gt 0 -or $index.Count -gt 0 -or $excluded.Count -gt 0 -or $ExistingArchiveParts -gt 0){$status='NeedsProofReview';$reason='StructuralScanOnly'}
        else{$status='ReadOnlyCompatible';$reason='EmptyKnownHistory'}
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
[pscustomobject]@{Schema='OPA.Fast1.History.1';Status=$status;Reason=$reason;SnapshotUnchanged=$unchanged;CheckpointCount=$checkpoints.Count;SourceIndexCount=$ownIndex;ExclusionCount=$excluded.Count;HeldCount=$held.Count;DeferredCount=$deferred.Count;ThreatCount=$threat.Count;UnknownEntries=$unknown;FullProofValidated=$false;WriterPermit=$false;MoveInvocations=0;ProductionReady=$false}
