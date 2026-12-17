#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6e2Fence.ps1')
function Convert-Fast6e2ClaimRequest($Claim,$Context){
    $items=@(foreach($item in $Claim.Items){
        [pscustomobject]@{EntryID=[string]$item.EntryId;SearchKey=[string]$item.SearchKey;DateFileTime=[long]$item.DateFileTime;ArchiveDate=[datetime]::FromFileTimeUtc([long]$item.DateFileTime).ToLocalTime();FolderId=$Context.SourceFolder;DateMode=[string]$Claim.DateMode}
    })
    $g=[pscustomobject]@{Year=$Claim.Year;Quarter=$Claim.Quarter;SourceFolderId=$Context.SourceFolder;Items=$items}
    $b=[pscustomobject]@{State='FolderBound';StoreId=$Context.DestinationStore;RootId=$Context.DestinationRoot;FolderId=$Context.DestinationFolder;WriterPermit=$false}
    New-Fast6e1GroupRequest $g $Context $b ([datetime]::FromFileTimeUtc([long]$Claim.CutoffFileTime).ToLocalTime()) $Claim.Nonce
}

function Get-Fast6e2Wire($Request){
    if(-not $Request.Request.StartsWith("OPA-FAST6E1/1"+[char]10)){throw 'Fast6e2RequestProtocol'}
    return $Request.Request.Replace('OPA-FAST6E1/1','OPA-FAST6E2/1')
}
function New-Fast6e2Claim($Group,$Context,$Binding,[datetime]$Cutoff,$Owner,$Ledger){
    $nonce=[guid]::NewGuid().ToString('N')
    $req=New-Fast6e1GroupRequest $Group $Context $Binding $Cutoff $nonce
    $claim=[pscustomobject][ordered]@{
        Schema='OPA.Fast6e2.Intent.1';OwnerHash=$Owner.Hash;PreviousHash=$Ledger.PreviousHash
        Sequence=($Ledger.Sequence+1);Nonce=$nonce;Context=$Context;Year=[int]$Group.Year
        Quarter=[string]$Group.Quarter;Part=[int]$Group.Part;ArchivePst=$Group.ArchivePst
        TargetSegments=@($Group.TargetSegments);CutoffFileTime=$Cutoff.ToFileTimeUtc()
        DateMode=$req.DateMode;Items=@($req.Intent.Items);RequestSha256=$req.RequestSha256
        WriterSha256=(Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes((Get-Fast6e2Wire $req))))
    }
    Add-Fast6eRetryEvidence $claim $Ledger ([datetimeoffset]::UtcNow)
    Assert-Fast6e2Claim $claim $Owner $Ledger.PreviousHash ($Ledger.Sequence+1)
    return $claim
}
function Assert-Fast6e2Claim($Claim,$Owner,[string]$PreviousHash,[int]$Sequence){
    if($Claim.Schema -cne 'OPA.Fast6e2.Intent.1' -or $Claim.OwnerHash -cne $Owner.Hash -or $Claim.PreviousHash -cne $PreviousHash -or $Claim.Sequence -ne $Sequence){throw 'Fast6e2Chain'}
    foreach($key in @('Store','Root','ProfileHex')){
        if($Claim.Context.$key -cne $Owner.Record.$key){throw 'Fast6e2ClaimIdentity'}
    }
    $source=$Owner.Record.Source
    $part=[int]$Claim.Part
    if($part -lt 1){throw 'Fast6e2ArchivePart'}
    $suffix=if($part -eq 1){''}else{'-{0:00}' -f $part}
    $name=[IO.Path]::GetFileNameWithoutExtension($source)+('.Archive-{0:D4}{1}.pst' -f [int]$Claim.Year,$suffix)
    if($Claim.ArchivePst -ine (Join-Path ([IO.Path]::GetDirectoryName($source)) $name)){throw 'Fast6e2ArchivePath'}
    if(@($Claim.TargetSegments).Count -lt 3 -or $Claim.TargetSegments[0] -cne ('{0:D4}' -f [int]$Claim.Year) -or $Claim.TargetSegments[1] -cne $Claim.Quarter){throw 'Fast6e2RouteScope'}
    foreach($segment in $Claim.TargetSegments){if($segment -isnot [string] -or -not $segment){throw 'Fast6e2RouteScope'}}
    $r=Convert-Fast6e2ClaimRequest $Claim $Claim.Context
    $hash=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes((Get-Fast6e2Wire $r)))
    if($r.RequestSha256 -cne $Claim.RequestSha256 -or $hash -cne $Claim.WriterSha256){throw 'Fast6e2RequestHash'}
}
function Read-Fast6e2Ledger([string]$Directory,$Owner){
    $dir=Get-Fast2cLocalPath $Directory $true
    $previous=$Owner.Hash;$sequence=0;$moved=0;$notMoved=0;$pending=$null
    $ids=@{};$keys=@{};$last=@{};$archives=@{};$known=@{'owner.json'=$true}
    $files=@(Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop)
    foreach($file in $files){
        if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Fast6e2JournalEntry'}
    }
    $intents=@($files | Where-Object Name -cmatch '^G[0-9]{4}\.intent\.json$' | Sort-Object Name)
    foreach($file in $intents){
        if($null -ne $pending){throw 'Fast6d3ClaimAfterPending'}
        $sequence++;$paths=Get-Fast6d3GroupPaths $dir $sequence
        if($file.FullName -ine $paths.Intent){throw 'Fast6d3Sequence'}
        foreach($path in @($paths.Intent,$paths.Return,$paths.Receipt,$paths.Guard)){$known[[IO.Path]::GetFileName($path)]=$true}
        $claim=Read-Fast5Record $paths.Intent
        Assert-Fast6e2Claim $claim.Record $Owner $previous $sequence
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
        if($null -eq $ret -and -not (Test-Path -LiteralPath $paths.Guard)){throw 'Fast6e2RecoveryGuardMissing'}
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

    foreach($file in $files){
        if(-not $known.ContainsKey($file.Name)){throw 'Fast6e2UnexpectedEvidence'}
    }
    [pscustomobject]@{Sequence=$sequence;PreviousHash=$previous;Pending=$pending;Ids=$ids;Keys=$keys;Last=$last;ArchiveIds=$archives;Moved=$moved;NotMoved=$notMoved}
}
