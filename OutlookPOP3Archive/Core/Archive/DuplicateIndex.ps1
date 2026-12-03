# DuplicateIndex.ps1 -- append-only journal (schema 1.2+).
#
# Layout under OutlookPOP3Archive-Transactions\:
#   DuplicateIndex.json      legacy base, read-only, may be absent
#   DuplicateIndex.jsonl     append-only delta journal, authoritative
#
# Reads merge both files, last-wins by SourceEntryId. Writes append one
# JSON object per line. No full-file rewrite on flush, so per-move cost is
# O(1) independent of index size. Legacy .json is preserved on disk and
# never modified by this module.

function Get-OPADuplicateIndexPath {
    param([Parameter(Mandatory=$true)][string]$ArchivePst)
    $dir = Join-Path ([IO.Path]::GetDirectoryName($ArchivePst)) 'OutlookPOP3Archive-Transactions'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    Join-Path $dir 'DuplicateIndex.json'
}

function Get-OPADuplicateIndexJournalPath {
    param([Parameter(Mandatory=$true)][string]$ArchivePst)
    $dir = Join-Path ([IO.Path]::GetDirectoryName($ArchivePst)) 'OutlookPOP3Archive-Transactions'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    Join-Path $dir 'DuplicateIndex.jsonl'
}

# -------- journal streams --------------------------------------------------

# Process-wide map of open DuplicateIndex journal streams. Must be
# $global: for the same reason as $global:OPAStepJournalStreams:
# Pester 5/6 scopes $script: per block, so a $script: hashtable
# populated in one scope is invisible in another and the file handle
# leaks past cleanup.
$global:OPADuplicateJournalStreams = @{}

function Get-OPADuplicateJournalStream {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Path)
    if ($global:OPADuplicateJournalStreams.ContainsKey($Path)) {
        $stream = $global:OPADuplicateJournalStreams[$Path]
        try { if ($stream.CanWrite) { return $stream } } catch {}
        try { $stream.Dispose() } catch {}
        $global:OPADuplicateJournalStreams.Remove($Path)
    }
    $dir = [IO.Path]::GetDirectoryName($Path)
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $fs = New-Object System.IO.FileStream(
        $Path,
        [System.IO.FileMode]::OpenOrCreate,
        [System.IO.FileAccess]::ReadWrite,
        [System.IO.FileShare]::ReadWrite
    )
    $fs.Position = $fs.Length
    # Preserve valid unterminated JSON; quarantine and trim only a broken tail.
    # Never turn a partial record into a malformed middle record.
    if ($fs.Length -gt 0) {
        $fs.Position = $fs.Length - 1
        $lastByte = $fs.ReadByte()
        if ($lastByte -ne 10 -and $lastByte -ne 13) {
            $start = [long]0
            $pos = $fs.Length - 1
            while ($pos -ge 0) {
                $fs.Position = $pos
                $b = $fs.ReadByte()
                if ($b -eq 10 -or $b -eq 13) { $start = $pos + 1; break }
                $pos--
            }
            $tailSize = [int]($fs.Length - $start)
            $tailBytes = New-Object byte[] $tailSize
            $fs.Position = $start
            [void]$fs.Read($tailBytes, 0, $tailBytes.Length)
            $raw = [System.Text.Encoding]::UTF8.GetString($tailBytes)
            $valid = $false
            try {
                $parsed = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
                $valid = ($null -ne $parsed)
            } catch {}
            if ($valid) {
                $nl = [byte[]]@(10)
                $fs.Position = $fs.Length
                $fs.Write($nl, 0, $nl.Length)
                $fs.Flush($true)
            }
            else {
                $backup = '{0}.corrupt-{1}-{2}.bin' -f $Path, (Get-Date -Format 'yyyyMMddHHmmss'), [guid]::NewGuid().ToString('N').Substring(0,8)
                [IO.File]::WriteAllBytes($backup, $tailBytes)
                $fs.SetLength($start)
                $fs.Flush($true)
                Write-Warning ("Quarantined truncated JSONL tail ({0} bytes) to '{1}'." -f $tailSize, $backup)
            }
        }
    }
    $fs.Position = $fs.Length
    $global:OPADuplicateJournalStreams[$Path] = $fs
    return $fs
}

function Sync-OPADuplicateJournalStreams {
    [CmdletBinding()]
    param()
    foreach ($key in @($global:OPADuplicateJournalStreams.Keys)) {
        $s = $global:OPADuplicateJournalStreams[$key]
        if ($null -eq $s) { continue }
        try { if ($s.CanWrite) { $s.Flush($true) } }
        catch { throw ("Failed to flush DuplicateIndex journal '{0}': {1}" -f [string]$key, $_.Exception.Message) }
    }
}

function Close-OPADuplicateJournalStreams {
    [CmdletBinding()]
    param()
    if ($global:OPADuplicateJournalStreams.Count -eq 0) { return }
    foreach ($key in @($global:OPADuplicateJournalStreams.Keys)) {
        $s = $global:OPADuplicateJournalStreams[$key]
        try { if ($null -ne $s) { $s.Flush($true); $s.Dispose() } } catch {}
    }
    # Process-wide map of open DuplicateIndex journal streams. Must be
# $global: for the same reason as $global:OPAStepJournalStreams:
# Pester 5/6 scopes $script: per block, so a $script: hashtable
# populated in one scope is invisible in another and the file handle
# leaks past cleanup.
$global:OPADuplicateJournalStreams = @{}
}

function Append-OPADuplicateEntryLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$ArchivePst,
        [Parameter(Mandatory=$true)][object]$Entry
    )
    $path = Get-OPADuplicateIndexJournalPath -ArchivePst $ArchivePst
    $fs = Get-OPADuplicateJournalStream -Path $path
    # -InputObject (not pipeline) is critical on PS 5.1: piping an
    # OrderedDictionary enumerates it into DictionaryEntry values and
    # produces a JSON array per line instead of an object.
    $line = ConvertTo-Json -InputObject $Entry -Depth 6 -Compress
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $bytes = $utf8.GetBytes($line + [Environment]::NewLine)
    $fs.Write($bytes, 0, $bytes.Length)
    # Durability mode: Safe force-flushes on every append, minimizing the
    # window of journal loss on OS/power failure. Fast flushes to OS cache
    # and relies on Sync-OPADuplicateJournalStreams at batch boundaries.
    $isSafe = ($global:OPADurabilityMode -eq 'Safe')
    $fs.Flush($isSafe)
}

# -------- fast lookup ------------------------------------------------------

function Initialize-OPADuplicateSourceIdSet {
    param([Parameter(Mandatory=$true)][object]$Index)
    $sourceIdSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in @($Index.Entries)) {
        if ($null -ne $entry -and -not [string]::IsNullOrWhiteSpace([string]$entry.SourceEntryId)) {
            [void]$sourceIdSet.Add([string]$entry.SourceEntryId)
        }
    }
    if ($Index.PSObject.Properties.Name -contains 'SourceIdSet') {
        $Index.SourceIdSet = $sourceIdSet
    }
    else {
        $Index | Add-Member -NotePropertyName SourceIdSet -NotePropertyValue $sourceIdSet -Force
    }
    return $Index
}

# -------- load -------------------------------------------------------------

function Import-OPADuplicateIndex {
    param([Parameter(Mandatory=$true)][string]$ArchivePst)

    $legacyPath  = Get-OPADuplicateIndexPath -ArchivePst $ArchivePst
    $journalPath = Get-OPADuplicateIndexJournalPath -ArchivePst $ArchivePst

    # SourceEntryId -> entry, last-wins.
    $byId = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([System.StringComparer]::OrdinalIgnoreCase)

    # 1. Legacy base .json (if present).
    if (Test-Path -LiteralPath $legacyPath) {
        try {
            $legacy = Read-OPAJsonFile -Path $legacyPath
            $legacySchema = if ($legacy.PSObject.Properties.Name -contains 'SchemaVersion') {
                [string]$legacy.SchemaVersion
            } else { '1.0' }
            if ($script:OPADuplicateIndexSchemasSupported -notcontains $legacySchema) {
                throw "Unsupported DuplicateIndex schema '$legacySchema'."
            }
            foreach ($e in @($legacy.Entries)) {
                if ($null -eq $e) { continue }
                $sid = [string]$e.SourceEntryId
                if (-not [string]::IsNullOrWhiteSpace($sid)) {
                    $byId[$sid] = $e
                }
            }
        }
        catch {
            throw "Legacy DuplicateIndex is unreadable or unsupported: $legacyPath. $($_.Exception.Message)"
        }
    }

    # 2. Append-only journal on top of the base. Last line for a given
    # SourceEntryId wins, which is how enrichment entries take effect.
    if (Test-Path -LiteralPath $journalPath) {
        $entries = @(Read-OPAJsonlEntries -Path $journalPath -Context 'DuplicateIndex journal')
        foreach ($e in $entries) {
            if ($null -eq $e) { continue }
            $sid = [string]$e.SourceEntryId
            if (-not [string]::IsNullOrWhiteSpace($sid)) {
                $byId[$sid] = $e
            }
        }
    }

    $index = [pscustomobject]@{
        Version       = $script:OPADuplicateIndexSchemaVersion
        SchemaVersion = $script:OPADuplicateIndexSchemaVersion
        ArchivePst    = $ArchivePst
        Entries       = @($byId.Values)
    }
    return (Initialize-OPADuplicateSourceIdSet -Index $index)
}

# -------- ARCH8e4b long DEV projected index ----------------------------------
# The six fields below are sufficient ONLY for fresh long candidate exclusion,
# Held/conflict fences and verified commit readback. No legacy/report caller
# receives this projection. Original JSONL remains authoritative.
function Get-OPAARCH8e4bIndexPrefixHash {
    param([IO.FileStream]$Stream,[long]$Length)
    if($Length -lt 0 -or $Length -gt $Stream.Length){throw 'ARCH8e4b invalid prefix length.'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{
        $Stream.Position=0L
        $buffer=New-Object byte[] 65536
        $left=$Length
        while($left -gt 0){
            $n=$Stream.Read($buffer,0,[int][math]::Min([long]$buffer.Length,$left))
            if($n -le 0){throw 'ARCH8e4b short original index read.'}
            [void]$sha.TransformBlock($buffer,0,$n,$buffer,0)
            $left-=$n
        }
        [void]$sha.TransformFinalBlock([byte[]]@(),0,0)
        return [BitConverter]::ToString($sha.Hash).Replace('-','')
    }finally{$sha.Dispose()}
}

function Read-OPAARCH8e4bIndexCache {
    param([string]$Path,[string]$JournalPath)
    $ms=$null;$reader=$null;$sha=$null
    try{
        if(-not [IO.File]::Exists($Path)){return}
        $info=[IO.FileInfo]::new($Path)
        if(($info.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or $info.Length -lt 32 -or $info.Length -gt 268435456){return}
        $bytes=[IO.File]::ReadAllBytes($Path)
        if($bytes.Length -lt 32 -or $bytes.Length -gt 268435456){return}
        $bodyLength=$bytes.Length-32
        $sha=[Security.Cryptography.SHA256]::Create()
        $actual=[BitConverter]::ToString($sha.ComputeHash($bytes,0,$bodyLength))
        $expected=[BitConverter]::ToString($bytes,$bodyLength,32)
        if($actual -cne $expected){return}
        $ms=[IO.MemoryStream]::new($bytes,0,$bodyLength,$false)
        $reader=[IO.BinaryReader]::new($ms,[Text.UTF8Encoding]::new($false,$true),$true)
        if($reader.ReadString() -cne 'OPA-ARCH8e4b-Projection-1' -or $reader.ReadString() -ine $JournalPath){return}
        $offset=$reader.ReadInt64();$hash=$reader.ReadString();$count=$reader.ReadInt32()
        if($offset -le 0 -or $hash -cnotmatch '^[A-F0-9]{64}$' -or $count -lt 0 -or $count -gt 1000000){return}
        $map=[System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::OrdinalIgnoreCase)
        for($i=0;$i -lt $count;$i++){
            $id=$reader.ReadString()
            if([string]::IsNullOrWhiteSpace($id) -or $map.ContainsKey($id)){return}
            $map.Add($id,[pscustomobject]@{SourceEntryId=$id;SourcePst=$reader.ReadString();ArchiveEntryId=$reader.ReadString();ArchivePst=$reader.ReadString();TargetFolderPath=$reader.ReadString();TransactionId=$reader.ReadString()})
        }
        if($ms.Position -ne $bodyLength){return}
        return [pscustomobject]@{Offset=$offset;Hash=$hash;Map=$map}
    }catch{return}
    finally{if($reader){$reader.Dispose()};if($ms){$ms.Dispose()};if($sha){$sha.Dispose()}}
}

function Save-OPAARCH8e4bIndexCache {
    param([string]$Path,[string]$JournalPath,[long]$Offset,[string]$Hash,[System.Collections.Generic.Dictionary[string,object]]$Map)
    $ms=$null;$writer=$null;$sha=$null;$fs=$null
    $tmp=$Path+'.tmp.'+[guid]::NewGuid().ToString('N')
    $backup=$tmp+'.bak'
    try{
        if($Map.Count -gt 1000000 -or ([IO.File]::Exists($Path) -and ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) -ne 0)){return $false}
        $ms=[IO.MemoryStream]::new()
        $writer=[IO.BinaryWriter]::new($ms,[Text.UTF8Encoding]::new($false,$true),$true)
        $writer.Write([string]'OPA-ARCH8e4b-Projection-1')
        $writer.Write([string]$JournalPath)
        $writer.Write([long]$Offset)
        $writer.Write([string]$Hash)
        $writer.Write([int]$Map.Count)
        foreach($e in $Map.Values){
            $writer.Write([string]$e.SourceEntryId);$writer.Write([string]$e.SourcePst)
            $writer.Write([string]$e.ArchiveEntryId);$writer.Write([string]$e.ArchivePst)
            $writer.Write([string]$e.TargetFolderPath);$writer.Write([string]$e.TransactionId)
            if($ms.Length -gt 268435424){return $false}
        }
        $writer.Flush()
        $bytes=$ms.ToArray()
        $sha=[Security.Cryptography.SHA256]::Create()
        $digest=$sha.ComputeHash($bytes)
        $fs=[IO.FileStream]::new($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $fs.Write($bytes,0,$bytes.Length);$fs.Write($digest,0,$digest.Length)
        $fs.Flush($true);$fs.Dispose();$fs=$null
        # Windows PowerShell 5.1 can coerce a null string backup argument
        # to an empty path. Use the same unique backup pattern as ARCH8e3.
        if([IO.File]::Exists($Path)){[IO.File]::Replace($tmp,$Path,$backup)}
        else{[IO.File]::Move($tmp,$Path)}
        # Count success only after reopening the published bytes. No extra
        # JSON parsing or rebuilding of the projection is needed.
        $fs=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        if($fs.Length -ne ([long]$bytes.Length+32)){return $false}
        $actual=Get-OPAARCH8e4bIndexPrefixHash -Stream $fs -Length $bytes.Length
        if($actual -cne [BitConverter]::ToString($digest).Replace('-','')){return $false}
        $tail=New-Object byte[] 32
        $read=0
        while($read -lt $tail.Length){
            $n=$fs.Read($tail,$read,$tail.Length-$read)
            if($n -le 0){return $false}
            $read+=$n
        }
        return ([BitConverter]::ToString($tail) -ceq [BitConverter]::ToString($digest))
    }catch{return $false}
    finally{
        if($fs){$fs.Dispose()};if($writer){$writer.Dispose()};if($ms){$ms.Dispose()};if($sha){$sha.Dispose()}
        # Only these uniquely named derived cache files may be removed.
        foreach($p in @($tmp,$backup)){try{if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}catch{}}
    }
}

function Read-OPAARCH8e4bIndexTail {
    param([IO.FileStream]$Stream,[long]$Offset,[System.Collections.Generic.Dictionary[string,object]]$Map)
    # Narrow fast path: complete UTF-8 object records with string/null fields.
    # Unusual/legacy/partial records use the original reader, never a cache.
    $Stream.Position=$Offset
    $reader=[IO.StreamReader]::new($Stream,[Text.UTF8Encoding]::new($false,$true),($Offset -eq 0),4096,$true)
    $count=0
    try{
        while($null -ne ($line=$reader.ReadLine())){
            if([string]::IsNullOrWhiteSpace($line)){continue}
            if(-not $line.TrimStart().StartsWith('{')){throw 'ARCH8e4b non-object index row.'}
            $e=ConvertFrom-Json -InputObject $line -ErrorAction Stop
            if($null -eq $e -or $e -is [array]){throw 'ARCH8e4b unusual index row.'}
            foreach($name in @('SourceEntryId','SourcePst','ArchiveEntryId','ArchivePst','TargetFolderPath','TransactionId')){
                $prop=$e.PSObject.Properties[$name]
                if($null -eq $prop -or ($null -ne $prop.Value -and $prop.Value -isnot [string])){throw 'ARCH8e4b unsupported index projection.'}
            }
            $id=[string]$e.SourceEntryId
            if(-not [string]::IsNullOrWhiteSpace($id)){
                $Map[$id]=[pscustomobject]@{SourceEntryId=$id;SourcePst=[string]$e.SourcePst;ArchiveEntryId=[string]$e.ArchiveEntryId;ArchivePst=[string]$e.ArchivePst;TargetFolderPath=[string]$e.TargetFolderPath;TransactionId=[string]$e.TransactionId}
            }
            $count++
        }
        return $count
    }finally{$reader.Dispose()}
}

function Import-OPAARCH8e4bDuplicateIndex {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ArchivePst,[System.Collections.IDictionary]$ARCH8eMetrics)
    $legacy=Get-OPADuplicateIndexPath -ArchivePst $ArchivePst
    $journal=[IO.Path]::GetFullPath((Get-OPADuplicateIndexJournalPath -ArchivePst $ArchivePst))
    $dir=[IO.Path]::GetDirectoryName($journal)
    $cache=Join-Path $dir 'DuplicateIndex.ARCH8e4b.cache.bin'
    $fs=$null;$result=$null
    $measure=($null -ne $ARCH8eMetrics -and $ARCH8eMetrics.Contains('IndexCacheHits'))
    try{
        if([IO.File]::Exists($legacy) -or -not [IO.File]::Exists($journal) -or
           ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
           ([IO.File]::GetAttributes($journal) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8e4b original full import required.'}
        # Deny writes/deletes during the complete prefix validation and tail
        # replay. No length/mtime-only shortcut, no trust in previous RAM.
        $fs=[IO.FileStream]::new($journal,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        $length=$fs.Length
        if($length -le 0){throw 'ARCH8e4b empty index.'}
        $fs.Position=$length-1
        if($fs.ReadByte() -ne 10){throw 'ARCH8e4b unterminated original index.'}
        $fs.Position=0
        $first=$fs.ReadByte();$second=$fs.ReadByte()
        if(($first -eq 255 -and $second -eq 254) -or ($first -eq 254 -and $second -eq 255) -or $first -eq 0){throw 'ARCH8e4b non UTF-8 index.'}
        $tick=[Diagnostics.Stopwatch]::GetTimestamp()
        $memo=Read-OPAARCH8e4bIndexCache -Path $cache -JournalPath $journal
        if($measure){$ARCH8eMetrics.IndexCacheReadTicks += [Diagnostics.Stopwatch]::GetTimestamp()-$tick}
        $offset=0L;$map=$null;$hash=''
        if($null -ne $memo -and $memo.Offset -le $length){
            $fs.Position=$memo.Offset-1
            if($fs.ReadByte() -eq 10){
                $tick=[Diagnostics.Stopwatch]::GetTimestamp()
                $hash=Get-OPAARCH8e4bIndexPrefixHash -Stream $fs -Length $memo.Offset
                if($measure){$ARCH8eMetrics.IndexCacheHashTicks += [Diagnostics.Stopwatch]::GetTimestamp()-$tick;$ARCH8eMetrics.IndexCacheHashedBytes += $memo.Offset}
                if($hash -ceq $memo.Hash){$map=$memo.Map;$offset=$memo.Offset}
            }
        }
        if($null -eq $map){
            if($measure){$ARCH8eMetrics.IndexCacheMisses++}
            $map=[System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::OrdinalIgnoreCase)
        }else{if($measure){$ARCH8eMetrics.IndexCacheHits++}}
        if($offset -lt $length){
            $tick=[Diagnostics.Stopwatch]::GetTimestamp()
            $n=Read-OPAARCH8e4bIndexTail -Stream $fs -Offset $offset -Map $map
            if($measure){$ARCH8eMetrics.IndexCacheParsedRows += $n;$ARCH8eMetrics.IndexCacheTailTicks += [Diagnostics.Stopwatch]::GetTimestamp()-$tick}
            $tick=[Diagnostics.Stopwatch]::GetTimestamp()
            $hash=Get-OPAARCH8e4bIndexPrefixHash -Stream $fs -Length $length
            if($measure){$ARCH8eMetrics.IndexCacheHashTicks += [Diagnostics.Stopwatch]::GetTimestamp()-$tick;$ARCH8eMetrics.IndexCacheHashedBytes += $length}
            $tick=[Diagnostics.Stopwatch]::GetTimestamp()
            $saved=Save-OPAARCH8e4bIndexCache -Path $cache -JournalPath $journal -Offset $length -Hash $hash -Map $map
            if($measure){$ARCH8eMetrics.IndexCacheWriteTicks += [Diagnostics.Stopwatch]::GetTimestamp()-$tick;if($saved){$ARCH8eMetrics.IndexCacheWrites++}}
        }
        $index=[pscustomobject]@{Version=$script:OPADuplicateIndexSchemaVersion;SchemaVersion=$script:OPADuplicateIndexSchemaVersion;ArchivePst=$ArchivePst;Entries=@($map.Values);ARCH8e4bProjection=$true}
        $result=Initialize-OPADuplicateSourceIdSet -Index $index
    }catch{
        if($measure){$ARCH8eMetrics.IndexCacheFallbacks++}
        # No partial result escapes; original reader controls legacy and
        # corrupt-tail semantics. Never repair/delete the original here.
    }finally{if($fs){$fs.Dispose()}}
    if($null -ne $result){return $result}
    return (Import-OPADuplicateIndex -ArchivePst $ArchivePst)
}

# -------- write ------------------------------------------------------------

function Save-OPADuplicateIndex {
    <#
    .SYNOPSIS
        Kept for backward compatibility with the previous batched-flush
        design. Under the append-only journal every entry is written
        durably by Add-OPADuplicateEntry, so this is a no-op. It exists
        only so Save-OPAFlushDirtyIndexes and legacy test callers still
        work without changes.
    #>
    param(
        [Parameter(Mandatory=$true)][object]$Index,
        [Parameter(Mandatory=$true)][string]$ArchivePst
    )
    return
}

function Test-OPADuplicateEntry {
    param(
        [Parameter(Mandatory=$true)][object]$Index,
        [Parameter(Mandatory=$true)][string]$SourceEntryId
    )
    if ([string]::IsNullOrWhiteSpace($SourceEntryId)) { return $null }
    if ($Index.PSObject.Properties.Name -contains 'SourceIdSet' -and $null -ne $Index.SourceIdSet) {
        if (-not $Index.SourceIdSet.Contains($SourceEntryId)) { return $null }
    }
    @($Index.Entries) |
        Where-Object { [string]$_.SourceEntryId -eq $SourceEntryId } |
        Select-Object -First 1
}

function Add-OPADuplicateEntry {
    param(
        [Parameter(Mandatory=$true)][object]$Index,
        [Parameter(Mandatory=$true)][string]$SourceEntryId,
        [string]$ArchiveEntryId,
        [string]$SourceFolderPath,
        [string]$TargetFolderPath,
        [System.Nullable[datetime]]$ReceivedTime,
        [string]$Subject,
        [string]$TransactionId,
        [int]$TransactionLimit,
        [string]$ArchiveGrouping,
        [string]$SourcePst,
        [int]$OlderThanMonths,
        [string]$ArchiveCutoff,
        [string]$ArchivePst,
        [System.Collections.Generic.Dictionary[string,object]]$ARCH8e4Lookup,
        [AllowEmptyCollection()][System.Collections.Generic.List[object]]$ARCH8e4AppendBuffer
    )

    # Long verified commit owns both objects. Legacy callers retain the
    # original collection/update/enrichment path.
    $batchAppend=($null -ne $ARCH8e4Lookup -and $null -ne $ARCH8e4AppendBuffer)
    if(($null -ne $ARCH8e4Lookup) -ne ($null -ne $ARCH8e4AppendBuffer)){throw 'ARCH8e4 incomplete index append context.'}
    $existing=$null
    if($batchAppend){
        if($ARCH8e4Lookup.ContainsKey($SourceEntryId)){$existing=$ARCH8e4Lookup[$SourceEntryId]}
    }else{$existing = Test-OPADuplicateEntry -Index $Index -SourceEntryId $SourceEntryId}
    if ($existing) {
        # Enrich empty fields on the existing entry. This path is used when
        # recovery reconstructed a record without a destination EntryID and
        # a later pass has the real one. Append the enriched entry to the
        # journal so last-wins dedup picks it up on the next load.
        if ([string]::IsNullOrWhiteSpace([string]$existing.ArchiveEntryId) -and
            -not [string]::IsNullOrWhiteSpace($ArchiveEntryId)) {
            $existing.ArchiveEntryId = $ArchiveEntryId
            $existing.ArchivePst = $ArchivePst
            $existing.TargetFolderPath = $TargetFolderPath
            $existing.ArchivedAt = (Get-Date).ToString('o')

            try {
                $targetPst = $ArchivePst
                if ([string]::IsNullOrWhiteSpace($targetPst)) { $targetPst = [string]$Index.ArchivePst }
                if (-not [string]::IsNullOrWhiteSpace($targetPst)) {
                    Append-OPADuplicateEntryLine -ArchivePst $targetPst -Entry $existing
                }
            }
            catch {
                throw ("Failed to append enriched DuplicateIndex journal line for '{0}': {1}" -f $SourceEntryId, $_.Exception.Message)
            }
        }
        return
    }

    $entry = [pscustomobject]@{
        SourceEntryId    = $SourceEntryId
        ArchiveEntryId   = $ArchiveEntryId
        SourceFolderPath = $SourceFolderPath
        TargetFolderPath = $TargetFolderPath
        ReceivedTime     = if ($PSBoundParameters.ContainsKey('ReceivedTime') -and $null -ne $ReceivedTime) { $ReceivedTime.ToString('o') } else { $null }
        Subject          = $Subject
        TransactionId    = $TransactionId
        TransactionLimit = if ($PSBoundParameters.ContainsKey('TransactionLimit')) { $TransactionLimit } else { $null }
        ArchiveGrouping  = $ArchiveGrouping
        SourcePst        = $SourcePst
        OlderThanMonths  = if ($PSBoundParameters.ContainsKey('OlderThanMonths')) { $OlderThanMonths } else { $null }
        ArchiveCutoff    = $ArchiveCutoff
        ArchivePst       = $ArchivePst
        ArchivedAt       = (Get-Date).ToString('o')
    }

    if(-not $batchAppend){
        $entries = @($Index.Entries)
        $entries += $entry
        $Index.Entries = $entries
    }

    if ($Index.PSObject.Properties.Name -contains 'SourceIdSet' -and $null -ne $Index.SourceIdSet) {
        [void]$Index.SourceIdSet.Add($SourceEntryId)
    }
    else {
        [void](Initialize-OPADuplicateSourceIdSet -Index $Index)
    }

    # Durably append to the journal. A failure here is not fatal: the
    # caller writes the transaction step journal right after, and on the
    # next run Sync-OPADuplicateIndexFromJournal heals the gap.
    try {
        $targetPst = $ArchivePst
        if ([string]::IsNullOrWhiteSpace($targetPst)) { $targetPst = [string]$Index.ArchivePst }
        if (-not [string]::IsNullOrWhiteSpace($targetPst)) {
            Append-OPADuplicateEntryLine -ArchivePst $targetPst -Entry $entry
        }
    }
    catch {
        throw ("Failed to append DuplicateIndex journal line for '{0}': {1}" -f $SourceEntryId, $_.Exception.Message)
    }
    if($batchAppend){
        # Only after the original durable append succeeds. The caller
        # materializes Index.Entries once, then reads back from disk.
        $ARCH8e4Lookup.Add($SourceEntryId,$entry)
        $ARCH8e4AppendBuffer.Add($entry)
    }
}

function Sync-OPADuplicateIndexFromJournal {
    <#
    .SYNOPSIS
        Heal the DuplicateIndex from the transaction step journal. Under
        the append-only design, this appends any journaled Move the index
        journal has not yet seen. Idempotent.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][object]$Transaction,
        [Parameter(Mandatory=$true)][object]$Index,
        [Parameter(Mandatory=$true)][string]$ArchivePst
    )

    $added = 0
    foreach ($step in @(Read-OPAStepJournal -Transaction $Transaction)) {
        if (-not (Test-OPAMoveCompletionStep -Step $step)) { continue }
        $sourceId = [string]$step.EntryId
        $archiveId = [string]$step.ArchiveEntryId
        if ([string]::IsNullOrWhiteSpace($sourceId) -or [string]::IsNullOrWhiteSpace($archiveId)) { continue }
        if ($null -ne (Test-OPADuplicateEntry -Index $Index -SourceEntryId $sourceId)) { continue }

        $rt = $null
        try { $rt = [datetime]$step.ReceivedTime } catch {}

        Add-OPADuplicateEntry -Index $Index `
            -SourceEntryId $sourceId -ArchiveEntryId $archiveId `
            -SourceFolderPath ([string]$step.SourceFolderPath) `
            -TargetFolderPath ([string]$step.TargetFolderPath) `
            -ReceivedTime $rt -Subject $null `
            -TransactionId ([string]$Transaction.TransactionId) `
            -TransactionLimit ([int]$Transaction.State.Limit) `
            -ArchiveGrouping ([string]$Transaction.State.ArchiveGrouping) `
            -SourcePst ([string]$Transaction.State.SourcePst) `
            -OlderThanMonths ([int]$Transaction.State.OlderThanMonths) `
            -ArchiveCutoff ([string]$Transaction.State.ArchiveCutoff) `
            -ArchivePst $(if ([string]::IsNullOrWhiteSpace([string]$step.ArchivePst)) { $ArchivePst } else { [string]$step.ArchivePst })
        $added++
    }

    if ($added -gt 0) {
        Write-Host ("Healed DuplicateIndex from step journal: +{0} entr(ies)" -f $added)
    }
    return $added
}
# Compatibility alias. New callers should use Import-OPADuplicateIndex.
Set-Alias -Name Load-OPADuplicateIndex -Value Import-OPADuplicateIndex -Scope Script
