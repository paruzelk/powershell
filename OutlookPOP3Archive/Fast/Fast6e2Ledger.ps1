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
# The replay and incremental paths use the same on-disk evidence checks.
# Compact mode keeps the key for each ID and retry details only for NotMoved.
function New-Fast6e2LedgerState($Owner,[bool]$Compact){
    [pscustomobject]@{
        OwnerHash=$Owner.Hash;PreviousHash=$Owner.Hash;Sequence=0;Pending=$null
        Ids=@{};Keys=@{};Last=@{};ArchiveIds=@{};Moved=0;NotMoved=0
        Compact=$Compact;Invalid=$false
    }
}
function Add-Fast6e2LedgerGroup($Ledger,$Owner,[string]$Directory){
    if($Ledger.Invalid -or $Ledger.OwnerHash -cne $Owner.Hash){throw 'Fast6e2IndexScope'}
    if($null -ne $Ledger.Pending){throw 'Fast6d3ClaimAfterPending'}
    $sequence=$Ledger.Sequence+1
    $paths=Get-Fast6d3GroupPaths $Directory $sequence
    try{
        $claim=Read-Fast5Record $paths.Intent
        Assert-Fast6e2Claim $claim.Record $Owner $Ledger.PreviousHash $sequence
        Assert-Fast6eRetryEvidence $claim.Record $Ledger.Ids $Ledger.Keys $Ledger.Last
        $ret=$null
        if(Test-Path -LiteralPath $paths.Return){
            $ret=Read-Fast5Record $paths.Return
            if($ret.Record.Schema -cne 'OPA.Fast6d3.Return.1' -or $ret.Record.IntentHash -cne $claim.Hash -or $ret.Record.MoveInvocations -ne 1 -or -not (Test-Path -LiteralPath $paths.Guard)){throw 'Fast6d3ReturnScope'}
            [void](ConvertTo-Fast3aInteger $ret.Record.ProviderHResult 0 4294967295)
        }
        if(-not (Test-Path -LiteralPath $paths.Receipt)){
            $Ledger.Pending=[pscustomobject]@{Claim=$claim;Paths=$paths;Return=$ret}
            if(-not $Ledger.Compact){
                # Preserve the pilot recovery view, including its unconfirmed claim.
                foreach($item in $claim.Record.Items){
                    $Ledger.Ids[$item.EntryId]=$true
                    $Ledger.Keys[$item.SearchKey]=$true
                }
                $Ledger.Sequence=$sequence
            }
            return
        }
        if($null -eq $ret -and -not (Test-Path -LiteralPath $paths.Guard)){throw 'Fast6e2RecoveryGuardMissing'}
        $receipt=Read-Fast5Record $paths.Receipt
        $expectedReturn=if($null -eq $ret){''}else{$ret.Hash}
        if($receipt.Record.Schema -cne 'OPA.Fast6d3.Receipt.1' -or $receipt.Record.IntentHash -cne $claim.Hash -or $receipt.Record.ReturnHash -cne $expectedReturn -or $receipt.Record.ObservationSource -cne 'IndependentProcess' -or -not (Test-Path -LiteralPath $paths.Guard)){throw 'Fast6d3ReceiptScope'}
        Assert-Fast3aObservation $receipt.Record.Observation @($claim.Record.Items)
        if($receipt.Record.Observation.Unknown -ne 0){throw 'Fast6d3UnresolvedReceipt'}
        # Finish validation of the entire group before publishing any rows.
        $archiveKeys=[Collections.Generic.List[string]]::new()
        foreach($row in $receipt.Record.Observation.Rows){
            if($row.Disposition -ceq 'MovedObserved'){
                $k=$claim.Record.Context.DestinationStore+'|'+$row.ArchiveEntryId
                if($Ledger.ArchiveIds.ContainsKey($k)){throw 'Fast6d3DuplicateArchiveIdentity'}
                $archiveKeys.Add($k)
            }
        }
        $delta=@{}
        Add-Fast6eReceiptState $delta $claim $receipt
        foreach($id in $delta.Keys){
            $entry=$delta[$id]
            $Ledger.Keys[$entry.SearchKey]=$true
            if($Ledger.Compact){
                $Ledger.Ids[$id]=$entry.SearchKey
                if($entry.Disposition -ceq 'MovedObserved'){
                    $Ledger.Last.Remove($id)
                    continue
                }
            }else{$Ledger.Ids[$id]=$true}
            $Ledger.Last[$id]=$entry
        }
        foreach($k in $archiveKeys){$Ledger.ArchiveIds[$k]=$true}
        $Ledger.Moved+=$receipt.Record.Observation.MovedObserved
        $Ledger.NotMoved+=$receipt.Record.Observation.NotMovedObserved
        $Ledger.PreviousHash=$receipt.Hash
        $Ledger.Sequence=$sequence
    }catch{
        $Ledger.Invalid=$true
        throw
    }
}
function Read-Fast6e2Ledger([string]$Directory,$Owner,[switch]$Compact){
    $dir=Get-Fast2cLocalPath $Directory $true
    $ledger=New-Fast6e2LedgerState $Owner ([bool]$Compact)
    $known=@{'owner.json'=$true}
    $files=@(Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop)
    foreach($file in $files){
        if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Fast6e2JournalEntry'}
    }
    $intents=@($files | Where-Object Name -cmatch '^G[0-9]{4}\.intent\.json$' | Sort-Object Name)
    foreach($file in $intents){
        $paths=Get-Fast6d3GroupPaths $dir ($ledger.Sequence+1)
        if($file.FullName -ine $paths.Intent){throw 'Fast6d3Sequence'}
        foreach($path in @($paths.Intent,$paths.Return,$paths.Receipt,$paths.Guard)){$known[[IO.Path]::GetFileName($path)]=$true}
        Add-Fast6e2LedgerGroup $ledger $Owner $dir
    }
    foreach($file in $files){
        if(-not $known.ContainsKey($file.Name)){throw 'Fast6e2UnexpectedEvidence'}
    }
    return $ledger
}
