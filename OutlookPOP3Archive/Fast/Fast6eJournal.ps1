#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6d3Journal.ps1')

function ConvertTo-Fast6eStamp($Value){
    # Some JSON readers materialize UTC timestamps. Casting these to a
    # localized string first would lose fractional seconds and the offset.
    if($Value -is [datetimeoffset]){return $Value.ToUniversalTime()}
    if($Value -is [datetime]){return [datetimeoffset]::new($Value).ToUniversalTime()}
    $stamp=[datetimeoffset]::MinValue
    if(-not [datetimeoffset]::TryParse($Value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$stamp)){throw 'Fast6eRetryTime'}
    return $stamp.ToUniversalTime()
}
function Assert-Fast6eRetryEvidence($Claim,[hashtable]$Ids,[hashtable]$Keys,[hashtable]$Last){
    $refs=@{};$property=$Claim.PSObject.Properties['RetryOf'];$stamp=$null
    if($null -ne $property){
        $stamp=ConvertTo-Fast6eStamp $Claim.ClaimUtc
        foreach($row in @($property.Value)){
            if($null -eq $row -or -not $row.EntryId -or $refs.ContainsKey($row.EntryId)){throw 'Fast6eRetryEvidence'}
            $refs[$row.EntryId]=[string]$row.PriorIntentHash
        }
    }
    foreach($item in $Claim.Items){
        $id=[string]$item.EntryId;$key=[string]$item.SearchKey
        if($Ids.ContainsKey($id) -or $Keys.ContainsKey($key)){
            if(-not $Ids.ContainsKey($id) -or -not $Keys.ContainsKey($key) -or -not $Last.ContainsKey($id) -or -not $refs.ContainsKey($id)){throw 'Fast6eDuplicateClaim'}
            $prior=$Last[$id]
            if($prior.SearchKey -cne $key -or $prior.Disposition -cne 'NotMovedObserved' -or $refs[$id] -cne $prior.IntentHash -or $stamp -lt $prior.Time.AddMinutes(30)){throw 'Fast6eRetryNotDueOrUnproven'}
            $refs.Remove($id)
        }elseif($refs.ContainsKey($id)){throw 'Fast6eOrphanRetryEvidence'}
    }
    if($refs.Count -ne 0){throw 'Fast6eOrphanRetryEvidence'}
}
function Add-Fast6eReceiptState($Last,$Claim,$Receipt){
    $stamp=ConvertTo-Fast6eStamp $Receipt.Record.Utc
    if($null -ne $Claim.Record.PSObject.Properties['ClaimUtc'] -and $stamp -lt (ConvertTo-Fast6eStamp $Claim.Record.ClaimUtc)){throw 'Fast6eReceiptTime'}
    foreach($row in $Receipt.Record.Observation.Rows){
        $Last[$row.EntryId]=[pscustomobject]@{SearchKey=[string]$row.SearchKey;Disposition=[string]$row.Disposition;IntentHash=$Claim.Hash;Time=$stamp}
    }
}
function Add-Fast6eRetryEvidence($Claim,$Ledger,[datetimeoffset]$RunStartedUtc){
    $retry=[Collections.Generic.List[object]]::new()
    foreach($item in $Claim.Items){
        if($Ledger.Ids.ContainsKey($item.EntryId) -or $Ledger.Keys.ContainsKey($item.SearchKey)){
            if(-not $Ledger.Last.ContainsKey($item.EntryId)){throw 'Fast6eDuplicateClaim'}
            $last=$Ledger.Last[$item.EntryId]
            if($RunStartedUtc -lt $last.Time.AddMinutes(30)){throw 'Fast6eRetryNotDueOrUnproven'}
            $retry.Add([pscustomobject]@{EntryId=$item.EntryId;PriorIntentHash=$last.IntentHash})
        }
    }
    $Claim | Add-Member NoteProperty ClaimUtc ([datetimeoffset]::UtcNow.ToString('o'))
    $Claim | Add-Member NoteProperty RetryOf ($retry.ToArray())
    Assert-Fast6eRetryEvidence $Claim $Ledger.Ids $Ledger.Keys $Ledger.Last
}

function Read-Fast6eLedger([string]$Directory,$Owner){
    $dir=Get-Fast2cLocalPath $Directory $true
    $previous=$Owner.Hash;$sequence=0;$moved=0;$notMoved=0;$pending=$null
    $ids=@{};$keys=@{};$last=@{};$archives=@{};$known=@{'owner.json'=$true}
    $files=@(Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop)
    $intents=@($files | Where-Object Name -cmatch '^G[0-9]{4}\.intent\.json$' | Sort-Object Name)
    foreach($file in $intents){
        if($null -ne $pending){throw 'Fast6d3ClaimAfterPending'}
        $sequence++;$paths=Get-Fast6d3GroupPaths $dir $sequence
        if($file.FullName -ine $paths.Intent){throw 'Fast6d3Sequence'}
        foreach($path in @($paths.Intent,$paths.Return,$paths.Receipt,$paths.Guard)){$known[[IO.Path]::GetFileName($path)]=$true}
        $claim=Read-Fast5Record $paths.Intent
        Assert-Fast6d3Claim $claim.Record $Owner $previous $sequence
        Assert-Fast6eRetryEvidence $claim.Record $ids $keys $last
        foreach($item in $claim.Record.Items){
            $ids[$item.EntryId]=$true;$keys[$item.SearchKey]=$true
        }
        $ret=$null
        if(Test-Path -LiteralPath $paths.Return){
            $ret=Read-Fast5Record $paths.Return
            if($ret.Record.Schema -cne 'OPA.Fast6d3.Return.1' -or $ret.Record.IntentHash -cne $claim.Hash -or $ret.Record.MoveInvocations -ne 1 -or -not (Test-Path -LiteralPath $paths.Guard)){throw 'Fast6d3ReturnScope'}
            [void](ConvertTo-Fast3aInteger $ret.Record.ProviderHResult 0 4294967295)
        }
        if(-not (Test-Path -LiteralPath $paths.Receipt)){
            $pending=[pscustomobject]@{Claim=$claim;Paths=$paths;Return=$ret};continue
        }
        $receipt=Read-Fast5Record $paths.Receipt
        $expectedReturn=if($null -eq $ret){''}else{$ret.Hash}
        if($receipt.Record.Schema -cne 'OPA.Fast6d3.Receipt.1' -or $receipt.Record.IntentHash -cne $claim.Hash -or $receipt.Record.ReturnHash -cne $expectedReturn -or $receipt.Record.ObservationSource -cne 'IndependentProcess' -or -not (Test-Path -LiteralPath $paths.Guard)){throw 'Fast6d3ReceiptScope'}
        Assert-Fast3aObservation $receipt.Record.Observation @($claim.Record.Items)
        if($receipt.Record.Observation.Unknown -ne 0){throw 'Fast6d3UnresolvedReceipt'}
        foreach($row in $receipt.Record.Observation.Rows){if($row.Disposition -ceq 'MovedObserved'){
            $k=$claim.Record.Context.DestinationStore+'|'+$row.ArchiveEntryId
            if($archives.ContainsKey($k)){throw 'Fast6d3DuplicateArchiveIdentity'};$archives[$k]=$true
        }}
        Add-Fast6eReceiptState $last $claim $receipt
        $moved+=$receipt.Record.Observation.MovedObserved;$notMoved+=$receipt.Record.Observation.NotMovedObserved
        $previous=$receipt.Hash
    }
    $parts=@{};$bindings=@{}
    foreach($file in $files){
        if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Fast6d3JournalEntry'}
        if($file.Name -cmatch '^P-([0-9]{4})-([0-9]{4})\.json$'){
            $year=[int]$Matches[1];$part=[int]$Matches[2]
            $r=Read-Fast5Record $file.FullName
            if($r.Record.Schema -cne 'OPA.Fast6d3.Part.1' -or $r.Record.OwnerHash -cne $Owner.Hash -or $r.Record.Year -ne $year -or $r.Record.Part -ne $part -or $r.Record.ArchiveName -cne (Get-Fast6d3PartName $year $part)){throw 'Fast6d3PartEvidence'}
            $parts[$r.Record.ArchiveName]=$r
        }elseif($file.Name -cmatch '^B-([0-9]{4})-([0-9]{4})\.json$'){
            $year=[int]$Matches[1];$part=[int]$Matches[2]
            $r=Read-Fast5Record $file.FullName
            if($r.Record.Schema -cne 'OPA.Fast6d3.PartBinding.1' -or $r.Record.OwnerHash -cne $Owner.Hash -or $r.Record.ArchiveName -cne (Get-Fast6d3PartName $year $part)){throw 'Fast6d3PartBindingScope'}
            Assert-Fast2cHex $r.Record.StoreId;Assert-Fast2cHex $r.Record.RootId
            if($r.Record.StoreId -ieq $Owner.Record.Store){throw 'Fast6d3SameStore'}
            $bindings[$r.Record.ArchiveName]=$r
        }elseif(-not $known.ContainsKey($file.Name)){throw 'Fast6d3JournalEntry'}
    }
    foreach($name in $bindings.Keys){
        if(-not $parts.ContainsKey($name) -or $bindings[$name].Record.PartHash -cne $parts[$name].Hash){throw 'Fast6d3PartBindingHash'}
    }
    foreach($file in $intents){
        $r=Read-Fast5Record $file.FullName
        $name=$r.Record.ArchiveName
        if(-not $bindings.ContainsKey($name)){throw 'Fast6d3ClaimPartMissing'}
        $binding=$bindings[$name].Record
        if($binding.StoreId -cne $r.Record.Context.DestinationStore -or $binding.RootId -cne $r.Record.Context.DestinationRoot){throw 'Fast6d3ClaimPartIdentity'}
    }
    [pscustomobject]@{Sequence=$sequence;PreviousHash=$previous;Pending=$pending;Ids=$ids;Keys=$keys;Last=$last;ArchiveIds=$archives;Parts=$parts;Bindings=$bindings;Moved=$moved;NotMoved=$notMoved}
}
