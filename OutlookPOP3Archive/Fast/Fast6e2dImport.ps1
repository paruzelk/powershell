#requires -Version 5.1
# Derived user-local selection index. Original evidence stays authoritative.
function Get-OPAFast6e2dStamp($Lease){
    Assert-Fast6e1LiveLease $Lease $Lease.Source $Lease.Directory
    $stamp=@{}
    $locks=@(Get-Fast6e1LeaseNames)
    foreach($f in @(Get-ChildItem -LiteralPath $Lease.Directory -Force -ErrorAction Stop)){
        if($f.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'RedirectedHistoryEntry'}
        if($f.Name -ceq 'FastHistory' -and $f.PSIsContainer -and $f.FullName -ieq $Lease.Fast6e2Directory){continue}
        if($f.Name -in @('ARCH4.pending','Fast.pending')){throw 'Fast6e2PendingConflict'}
        if($f.Name -in $locks){
            if($f.PSIsContainer){throw 'LeaseChanged'}
            $stamp.Add($f.Name,'HeldLease')
        }elseif($f.PSIsContainer){$stamp.Add($f.Name,'Directory')}
        else{$stamp.Add($f.Name,([string]$f.Length+'/'+$f.LastWriteTimeUtc.Ticks))}
    }
    Get-Fast6e1SnapshotHash $stamp
}
function ConvertTo-OPAFast6e2dBytes($Data,$Owner,[string]$Stamp,[int]$Checkpoints){
    $paths=@{}
    $memory=[IO.MemoryStream]::new()
    $zip=[IO.Compression.DeflateStream]::new($memory,[IO.Compression.CompressionLevel]::Fastest,$true)
    $writer=[IO.BinaryWriter]::new($zip,[Text.UTF8Encoding]::new($false,$true))
    try{
        $writer.Write('OPA.Fast6e2d.SafeIndex.1')
        $writer.Write([string]$Owner.Hash)
        $writer.Write([string]$Owner.Record.HistoryDigest)
        $writer.Write($Stamp)
        $writer.Write($Checkpoints)
        $writer.Write([int]$Data.Moved.Count)
        foreach($id in $Data.Moved){
            $row=$Data.Records[$id]
            if($row.SourcePst -ine $Owner.Record.Source -or -not $row.ArchiveEntryId -or -not $row.ArchivePst){throw 'SafeReceiptScope'}
            $path=[IO.Path]::GetFullPath($row.ArchivePst)
            $writer.Write([string]$id)
            $writer.Write([string]$row.ArchiveEntryId)
            if(-not $paths.ContainsKey($path)){
                $paths.Add($path,$paths.Count)
                $writer.Write([int]$paths[$path])
                $writer.Write($path)
            }else{$writer.Write([int]$paths[$path])}
        }
        foreach($kind in @('Held','Threat','Deferred')){
            $writer.Write([int]$Data[$kind].Count)
            foreach($id in $Data[$kind]){
                $writer.Write([string]$id)
                if($kind -ceq 'Deferred'){
                    # Zero is terminal. Keep absolute UTC ticks, never freeze eligibility.
                    $writer.Write([long]$Data.RetryTicks[$id])
                }
            }
        }
        $writer.Write('End')
    }finally{$writer.Dispose();$memory.Dispose()}
    $entropy=[Text.Encoding]::ASCII.GetBytes('OPA.Fast6e2d/'+$Owner.Hash)
    $protected=[Security.Cryptography.ProtectedData]::Protect($memory.ToArray(),$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    if($protected.Length -gt 128MB){throw 'SafeIndexSize'}
    return ,$protected
}
function Read-OPAFast6e2dCache([string]$Path,$Owner,[string]$Stamp){
    $file=Get-Fast2cLocalPath $Path
    $stream=[IO.FileStream]::new($file,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        $length=$stream.Length
        if($length -lt 1 -or $length -gt 128MB){throw 'SafeIndexSize'}
        $inputReader=[IO.BinaryReader]::new($stream)
        $bytes=$inputReader.ReadBytes([int]$length)
        if($bytes.Length -ne $length){throw 'SafeIndexTruncated'}
    }finally{$stream.Dispose()}
    $entropy=[Text.Encoding]::ASCII.GetBytes('OPA.Fast6e2d/'+$Owner.Hash)
    try{$plain=[Security.Cryptography.ProtectedData]::Unprotect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}
    catch{throw 'SafeIndexProtection'}
    $memory=[IO.MemoryStream]::new($plain,$false)
    $zip=[IO.Compression.DeflateStream]::new($memory,[IO.Compression.CompressionMode]::Decompress)
    $reader=[IO.BinaryReader]::new($zip,[Text.UTF8Encoding]::new($false,$true))
    try{
        if($reader.ReadString() -cne 'OPA.Fast6e2d.SafeIndex.1' -or $reader.ReadString() -cne $Owner.Hash -or
           $reader.ReadString() -cne $Owner.Record.HistoryDigest){throw 'SafeIndexScope'}
        if($reader.ReadString() -cne $Stamp){throw 'SafeInventoryChanged'}
        $view=@{Moved=@{};Proof=@{};Archives=[Collections.Generic.List[string]]::new();Held=@{};Threat=@{};Deferred=@{}
                Checkpoints=$reader.ReadInt32();Bytes=$length;FileHash=(Get-Fast2cHash $bytes)}
        if($view.Checkpoints -lt 1){throw 'SafeIndexCheckpoints'}
        $excluded=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($kind in @('Moved','Held','Threat','Deferred')){
            $count=$reader.ReadInt32()
            if($count -lt 0){throw 'SafeIndexCount'}
            for($i=0;$i -lt $count;$i++){
                $id=$reader.ReadString()
                if($id -notmatch '^(?:[a-f0-9]{2}){1,4096}$'){throw 'SafeIndexIdentity'}
                [void]$excluded.Add($id)
                if($kind -ceq 'Moved'){
                    $archiveId=$reader.ReadString()
                    if($archiveId -notmatch '^(?:[a-f0-9]{2}){1,4096}$'){throw 'SafeArchiveIdentity'}
                    $part=$reader.ReadInt32()
                    if($part -lt 0 -or $part -gt $view.Archives.Count){throw 'SafeArchiveSlot'}
                    if($part -eq $view.Archives.Count){
                        $pathName=$reader.ReadString()
                        $view.Archives.Add($pathName)
                        $view.Proof.Add($pathName,[pscustomobject]@{Count=0;Samples=[Collections.Generic.List[object]]::new()})
                    }
                    # Rebuild bounded witness samples while decoding the existing v1 index.
                    $proof=$view.Proof[$view.Archives[$part]]
                    $proof.Count++
                    if($proof.Samples.Count -lt 3){$proof.Samples.Add([pscustomobject]@{ArchiveEntryId=$archiveId})}
                    $view.Moved.Add($id,([string]$part+'/'+$archiveId))
                }elseif($kind -ceq 'Deferred'){
                    $ticks=$reader.ReadInt64()
                    if($ticks -lt 0 -or $ticks -gt [datetime]::MaxValue.Ticks){throw 'SafeRetryTime'}
                    $view.Deferred.Add($id,$ticks)
                }else{$view[$kind].Add($id,$true)}
            }
        }
        if($reader.ReadString() -cne 'End' -or $zip.ReadByte() -ne -1){throw 'SafeIndexTrailing'}
        $view.Exclusions=$excluded.Count
        return $view
    }finally{$reader.Dispose();$memory.Dispose()}
}
function New-OPAFast6e2dCache($History,[string]$ProfileName,[string]$Path,$Report){
    $owner=$History.Owner
    $lease=$History.Lease
    $stamp=$History.Stamp
    $sink=@{}
    $parts=@(Get-Fast6cArchiveInventory $lease.Source)
    $Report.SafeHistoryRead=$true
    Write-Verbose 'FAST6e2d validating original Safe journals and receipts once'
    $evidence=& (Join-Path $PSScriptRoot 'Test-OPAFast6e1LiveHistory.ps1') -HistoryDirectory $lease.Directory -OriginalSourcePst $lease.Source -SourceStoreId $History.Context.Store -ProfileName $ProfileName -ExistingArchiveParts $parts.Count -LiveLease $lease -SourceContext $History.Context -ReplayProofs -HistoryOnly -ImportSink $sink
    $Report.ProofReplayStatus=$evidence.ProofReplayStatus
    if($evidence.ProofReplayStatus -cne 'RecordedProofMatched'){$Report | Add-Member NoteProperty SafeProofReason $evidence.Reason}
    if($evidence.ProofReplayStatus -cne 'RecordedProofMatched' -or -not $evidence.SnapshotUnchanged -or
       -not $evidence.RecordedProofReplayMatched -or $evidence.ReplayFailedCheckpoints -or
       -not $evidence.OriginalExclusionSetMatches -or -not $evidence.OriginalLedgerPolicyReplayed -or
       $evidence.UnclassifiedEntries -or $evidence.ReplayedUnknownClaims -or -not $sink.ContainsKey('Moved')){throw 'SafeReplayRejected'}
    if($evidence.HistorySnapshotDigest -cne $owner.Record.HistoryDigest){throw 'SafeDigestMismatch'}
    $bytes=ConvertTo-OPAFast6e2dBytes $sink $owner $stamp $evidence.ReplayedCheckpoints
    $sink.Clear()
    $temp=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    $created=$false
    try{
        $stream=[IO.FileStream]::new($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $created=$true
        try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        $view=Read-OPAFast6e2dCache $temp $owner $stamp
        if($view.FileHash -cne (Get-Fast2cHash $bytes) -or $view.Moved.Count -ne $evidence.SourceIndexCount -or
           $view.Exclusions -ne $evidence.ExclusionCount -or $view.Deferred.Count -ne $evidence.DeferredCount -or
           $view.Held.Count -ne $evidence.HeldCount -or $view.Threat.Count -ne $evidence.ThreatCount){throw 'SafeIndexReadback'}
        Assert-OPAFast6e2cScope $History (Get-Fast6e2Context $lease.Source $ProfileName)
        if((Get-OPAFast6e2dStamp $lease) -cne $stamp){throw 'SafeInventoryChanged'}
        # Same directory, no overwrite. Never remove a pre-existing cache.
        [IO.File]::Move($temp,$Path)
        $created=$false
        $Report.CacheWrites=1
        $Report.SafeHistoryImported=$true
        return $view
    }finally{if($created){[IO.File]::Delete($temp)}}
}
function Open-OPAFast6e2dIndex($History,[string]$ProfileName,[bool]$ImportSafeHistory,$Report){
    $path=$History.Source+'.opa-fast-v1.bin'
    $existing=Test-Path -LiteralPath $path -ErrorAction Stop
    if(-not $History.Enrolled){
        if($existing -or $ImportSafeHistory){throw 'SafeOwnerRequired'}
        $Report.SafeIndexMode='Clean'
        return
    }
    if(-not $existing -and -not $ImportSafeHistory){throw 'SafeImportRequired'}
    Add-Type -AssemblyName System.Security
    $History.Stamp=Get-OPAFast6e2dStamp $History.Lease
    if($existing){
        $Report.SafeIndexMode='Reuse'
        $view=Read-OPAFast6e2dCache $path $History.Owner $History.Stamp
    }else{
        $Report.SafeIndexMode='Import'
        $view=New-OPAFast6e2dCache $History $ProfileName $path $Report
    }
    $History.Safe=$view
    $Report.SafeIndexBytes=$view.Bytes
    $Report.SafeIndexDigest=$view.FileHash
    $Report.SafeCheckpoints=$view.Checkpoints
    $Report.SafeMoved=$view.Moved.Count
    $Report.SafeArchivePaths=$view.Archives.Count
    $Report.SafeExclusions=$view.Exclusions
    $Report.SafeHeld=$view.Held.Count
    $Report.SafeThreat=$view.Threat.Count
    $Report.SafeDeferred=$view.Deferred.Count
}
