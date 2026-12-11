#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6d2Transport.ps1')
. (Join-Path $PSScriptRoot 'Fast5bPerformance.ps1')
function Get-Fast6d3GroupPaths([string]$Directory,[int]$Sequence){
    if($Sequence -lt 1 -or $Sequence -gt 9999){throw 'Fast6d3SequenceLimit'}
    $prefix=Join-Path $Directory ('G{0:D4}' -f $Sequence)
    [pscustomobject]@{Intent=$prefix+'.intent.json';Return=$prefix+'.return.json';Receipt=$prefix+'.receipt.json';Guard=$prefix+'.started'}
}
function Get-Fast6d3PartName([int]$Year,[int]$Part){
    if($Year -lt 1602 -or $Year -gt 4499 -or $Part -lt 1 -or $Part -gt 9999){throw 'Fast6d3PartScope'}
    if($Part -eq 1){return ('Fast2c-source.Archive-{0:D4}.pst' -f $Year)}
    return ('Fast2c-source.Archive-{0:D4}-{1:00}.pst' -f $Year,$Part)
}
function New-Fast6d3Claim {
    param($Group,$Context,$Binding,[datetime]$Cutoff,[string]$OwnerHash,[string]$PreviousHash,[int]$Sequence)
    $nonce=[guid]::NewGuid().ToString('N')
    $r=New-Fast6d2GroupRequest $Group $Context $Binding $Cutoff $nonce
    [pscustomobject][ordered]@{Schema='OPA.Fast6d3.Intent.1';OwnerHash=$OwnerHash;PreviousHash=$PreviousHash;Sequence=$Sequence;Nonce=$nonce;Context=$Context;Year=[int]$Group.Year;Quarter=[string]$Group.Quarter;Part=[int]$Group.Part;ArchiveName=(Get-Fast6d3PartName $Group.Year $Group.Part);TargetSegments=@($Group.TargetSegments);CutoffFileTime=$Cutoff.ToFileTimeUtc();DateMode=$r.DateMode;Items=@($r.Intent.Items);RequestSha256=$r.RequestSha256}
}
function Convert-Fast6d3ClaimRequest($Claim,$Context){
    $items=@(foreach($item in $Claim.Items){
        [pscustomobject]@{EntryID=[string]$item.EntryId;SearchKey=[string]$item.SearchKey;DateFileTime=[long]$item.DateFileTime;ArchiveDate=[datetime]::FromFileTimeUtc([long]$item.DateFileTime).ToLocalTime();FolderId=$Context.SourceFolder;DateMode=[string]$Claim.DateMode}
    })
    $g=[pscustomobject]@{Year=$Claim.Year;Quarter=$Claim.Quarter;SourceFolderId=$Context.SourceFolder;Items=$items}
    $b=[pscustomobject]@{State='FolderBound';StoreId=$Context.DestinationStore;RootId=$Context.DestinationRoot;FolderId=$Context.DestinationFolder;WriterPermit=$false}
    New-Fast6d2GroupRequest $g $Context $b ([datetime]::FromFileTimeUtc([long]$Claim.CutoffFileTime).ToLocalTime()) $Claim.Nonce
}
function Assert-Fast6d3Claim($Claim,$Owner,[string]$PreviousHash,[int]$Sequence){
    if($Claim.Schema -cne 'OPA.Fast6d3.Intent.1' -or $Claim.OwnerHash -cne $Owner.Hash -or $Claim.PreviousHash -cne $PreviousHash -or $Claim.Sequence -ne $Sequence -or $Claim.ArchiveName -cne (Get-Fast6d3PartName $Claim.Year $Claim.Part)){throw 'Fast6d3IntentScope'}
    foreach($name in @('Store','Root','ProfileHex')){if($Claim.Context.$name -cne $Owner.Record.$name){throw 'Fast6d3OwnerIdentity'}}
    if(@($Claim.TargetSegments).Count -lt 3 -or $Claim.TargetSegments[0] -cne ('{0:D4}' -f $Claim.Year) -or $Claim.TargetSegments[1] -cne $Claim.Quarter){throw 'Fast6d3RouteScope'}
    foreach($s in $Claim.TargetSegments){if($s -isnot [string] -or -not $s){throw 'Fast6d3RouteScope'}}
    $r=Convert-Fast6d3ClaimRequest $Claim $Claim.Context
    if($r.RequestSha256 -cne $Claim.RequestSha256){throw 'Fast6d3RequestHash'}
}
function Read-Fast6d3Ledger([string]$Directory,$Owner){
    $dir=Get-Fast2cLocalPath $Directory $true
    $previous=$Owner.Hash;$sequence=0;$moved=0;$notMoved=0;$pending=$null
    $ids=@{};$keys=@{};$archives=@{};$known=@{'owner.json'=$true}
    $files=@(Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop)
    $intents=@($files | Where-Object Name -cmatch '^G[0-9]{4}\.intent\.json$' | Sort-Object Name)
    foreach($file in $intents){
        if($null -ne $pending){throw 'Fast6d3ClaimAfterPending'}
        $sequence++;$paths=Get-Fast6d3GroupPaths $dir $sequence
        if($file.FullName -ine $paths.Intent){throw 'Fast6d3Sequence'}
        foreach($path in @($paths.Intent,$paths.Return,$paths.Receipt,$paths.Guard)){$known[[IO.Path]::GetFileName($path)]=$true}
        $claim=Read-Fast5Record $paths.Intent
        Assert-Fast6d3Claim $claim.Record $Owner $previous $sequence
        foreach($item in $claim.Record.Items){
            if($ids.ContainsKey($item.EntryId) -or $keys.ContainsKey($item.SearchKey)){throw 'Fast6d3DuplicateClaim'}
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
        }elseif($file.Name -cmatch '^B-([0-9]{4})-([0-9]{4})\.json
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
    [pscustomobject]@{Sequence=$sequence;PreviousHash=$previous;Pending=$pending;Ids=$ids;Keys=$keys;ArchiveIds=$archives;Parts=$parts;Bindings=$bindings;Moved=$moved;NotMoved=$notMoved}
}
function Open-Fast6d3RecoveryGuard([string]$Path){
    if(Test-Path -LiteralPath $Path){[void](Get-Fast2cLocalPath $Path)}
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try{
        if($stream.Length -eq 0){
            $bytes=[Text.Encoding]::ASCII.GetBytes("OPA-FAST6D3-RECOVERY"+[char]10)
            $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)
        }
        return $stream
    }catch{$stream.Dispose();throw}
}
function Write-Fast6d3Receipt($Paths,$Claim,$Return,$Observation){
    Assert-Fast3aObservation $Observation @($Claim.Record.Items)
    if($Observation.Unknown -ne 0){throw 'Fast6d3RecoveryUnknown'}
    $returnHash=if($null -eq $Return){''}else{$Return.Hash}
    Write-Fast5Record $Paths.Receipt ([ordered]@{Schema='OPA.Fast6d3.Receipt.1';IntentHash=$Claim.Hash;ReturnHash=$returnHash;ObservationSource='IndependentProcess';Observation=$Observation;Utc=[datetime]::UtcNow.ToString('o')})
}
){
            $year=[int]$Matches[1];$part=[int]$Matches[2]
            $r=Read-Fast5Record $file.FullName
            if($r.Record.Schema -cne 'OPA.Fast6d3.PartBinding.1' -or $r.Record.OwnerHash -cne $Owner.Hash -or $r.Record.ArchiveName -cne (Get-Fast6d3PartName $year $part)){throw 'Fast6d3PartBindingScope'}
            Assert-Fast2cHex $r.Record.StoreId;Assert-Fast2cHex $r.Record.RootId
            if($r.Record.StoreId -ieq $Owner.Record.Store){throw 'Fast6d3SameStore'}
            $bindings[$r.Record.ArchiveName]=$r
        }elseif(-not $known.ContainsKey($file.Name)){throw 'Fast6d3JournalEntry'}
    }
    foreach($file in $intents){
        $r=Read-Fast5Record $file.FullName
        if(-not $parts.ContainsKey($r.Record.ArchiveName)){throw 'Fast6d3ClaimPartMissing'}
    }
    [pscustomobject]@{Sequence=$sequence;PreviousHash=$previous;Pending=$pending;Ids=$ids;Keys=$keys;ArchiveIds=$archives;Parts=$parts;Moved=$moved;NotMoved=$notMoved}
}
function Open-Fast6d3RecoveryGuard([string]$Path){
    if(Test-Path -LiteralPath $Path){[void](Get-Fast2cLocalPath $Path)}
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try{
        if($stream.Length -eq 0){
            $bytes=[Text.Encoding]::ASCII.GetBytes("OPA-FAST6D3-RECOVERY"+[char]10)
            $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)
        }
        return $stream
    }catch{$stream.Dispose();throw}
}
function Write-Fast6d3Receipt($Paths,$Claim,$Return,$Observation){
    Assert-Fast3aObservation $Observation @($Claim.Record.Items)
    if($Observation.Unknown -ne 0){throw 'Fast6d3RecoveryUnknown'}
    $returnHash=if($null -eq $Return){''}else{$Return.Hash}
    Write-Fast5Record $Paths.Receipt ([ordered]@{Schema='OPA.Fast6d3.Receipt.1';IntentHash=$Claim.Hash;ReturnHash=$returnHash;ObservationSource='IndependentProcess';Observation=$Observation;Utc=[datetime]::UtcNow.ToString('o')})
}

function Assert-Fast6d3PartBinding($Saved,$Binding){
    if($Saved.Record.StoreId -cne $Binding.StoreId -or $Saved.Record.RootId -cne $Binding.RootId){throw 'Fast6d3ArchiveIdentityChanged'}
}
function Register-Fast6d3PartBinding([string]$Directory,$Owner,$Ledger,$Group,$Binding){
    $name=Get-Fast6d3PartName $Group.Year $Group.Part
    if(-not $Ledger.Parts.ContainsKey($name)){throw 'Fast6d3PartEvidence'}
    if($Ledger.Bindings.ContainsKey($name)){
        Assert-Fast6d3PartBinding $Ledger.Bindings[$name] $Binding
        return
    }
    Assert-Fast2cHex $Binding.StoreId;Assert-Fast2cHex $Binding.RootId
    if($Binding.StoreId -ieq $Owner.Record.Store){throw 'Fast6d3SameStore'}
    $path=Join-Path $Directory ('B-{0:D4}-{1:D4}.json' -f $Group.Year,$Group.Part)
    $saved=Write-Fast5Record $path ([ordered]@{Schema='OPA.Fast6d3.PartBinding.1';OwnerHash=$Owner.Hash;PartHash=$Ledger.Parts[$name].Hash;ArchiveName=$name;StoreId=$Binding.StoreId;RootId=$Binding.RootId})
    $Ledger.Bindings[$name]=$saved
}
