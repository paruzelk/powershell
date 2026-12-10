#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast3aRecovery.ps1')
function Read-Fast3bRecord([string]$Path){
    $path=Get-Fast2cLocalPath $Path
    $stream=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if($stream.Length -lt 2 -or $stream.Length -gt 4MB){throw 'GroupEvidenceLength'}
        $mem=[IO.MemoryStream]::new();try{$stream.CopyTo($mem);$bytes=$mem.ToArray()}finally{$mem.Dispose()}
        if($bytes[$bytes.Length-1] -ne 10){throw 'GroupEvidenceTorn'}
        $obj=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($bytes))
        if($obj -isnot [pscustomobject]){throw 'GroupEvidenceType'}
        [pscustomobject]@{Record=$obj;Hash=(Get-Fast2cHash $bytes)}
    }finally{$stream.Dispose()}
}
function Write-Fast3bRecord([string]$Path,$Record){
    Write-Fast2cEvidence $Path $Record
    Read-Fast3bRecord $Path
}
function Get-Fast3bPath([string]$Directory,[int]$Sequence,[string]$Kind){
    if($Sequence -lt 1 -or $Sequence -gt 1000 -or $Kind -cnotin @('intent','return','receipt','started')){throw 'GroupSequence'}
    $name='Group-{0:D6}.{1}' -f $Sequence,$Kind
    if($Kind -cne 'started'){$name+='.json'}
    Join-Path $Directory $name
}
function Assert-Fast3bOriginalHashes($Snapshot,$Seed){
    foreach($name in @('backup','owner','intent','return','outcome')){
        if(-not $Snapshot.Hashes.ContainsKey($name) -or $Snapshot.Hashes[$name] -cne $Seed.OriginalHashes.$name){throw 'GroupOriginalEvidenceChanged'}
    }
}
function Assert-Fast3bGroupIntent($Intent,$State,[int]$Sequence,[string]$PreviousHash,[hashtable]$PriorKeys){
    if($Intent.Schema -cne 'OPA.Fast3b.Intent.1' -or $Intent.Sequence -ne $Sequence -or $Intent.PreviousHash -cne $PreviousHash -or $Intent.Nonce -cnotmatch '^[a-f0-9]{32}$'){throw 'GroupIntentScope'}
    Assert-Fast3aContextEqual $State.Intent.Context $Intent.Context -AllowNewProcess
    if($Intent.LowerFileTime -ne $State.Intent.LowerFileTime -or $Intent.UpperFileTime -ne $State.Intent.UpperFileTime){throw 'GroupDateWindowChanged'}
    $limit=ConvertTo-Fast3aInteger $Intent.Limit 1 10
    $items=@($Intent.Items)
    if($items.Count -lt 1 -or $items.Count -gt $limit){throw 'GroupPlanCount'}
    $ids=@{};$keys=@{}
    foreach($item in $items){
        if($item.EntryId -isnot [string] -or $item.SearchKey -isnot [string]){throw 'GroupIdentityType'}
        Assert-Fast2cHex $item.EntryId;Assert-Fast2cHex $item.SearchKey
        [void](ConvertTo-Fast3aInteger $item.DateFileTime $Intent.LowerFileTime ($Intent.UpperFileTime-1))
        if($ids.ContainsKey($item.EntryId) -or $keys.ContainsKey($item.SearchKey) -or $PriorKeys.ContainsKey($item.SearchKey)){throw 'GroupPriorOrDuplicateKey'}
        $ids[$item.EntryId]=$true;$keys[$item.SearchKey]=$true
    }
    $request=New-Fast3aRequest -Intent $Intent -Context $Intent.Context -Limit $limit -Nonce $Intent.Nonce
    if((Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($request))) -cne $Intent.RequestSha256){throw 'GroupRequestHash'}
    return $request
}
function Assert-Fast3bReturn($Return,$Intent,[string]$IntentHash){
    if($Return.Schema -cne 'OPA.Fast3b.Return.1' -or $Return.Sequence -ne $Intent.Sequence -or $Return.Nonce -cne $Intent.Nonce -or $Return.IntentHash -cne $IntentHash){throw 'GroupReturnScope'}
    [void](ConvertTo-Fast3aInteger $Return.MoveInvocations 1 1)
    [void](ConvertTo-Fast3aInteger $Return.ProviderHResult 0 4294967295)
}
function Assert-Fast3bReceipt($Receipt,$Intent,[string]$IntentHash,$Returned,[int]$PreviousDestinationRows){
    if($Receipt.Schema -cne 'OPA.Fast3b.Receipt.1' -or $Receipt.Sequence -ne $Intent.Sequence -or $Receipt.Nonce -cne $Intent.Nonce -or $Receipt.IntentHash -cne $IntentHash){throw 'GroupReceiptScope'}
    if($Receipt.Kind -cnotin @('Normal','Recovery')){throw 'GroupReceiptKind'}
    if($null -eq $Returned){
        if($Receipt.Kind -cne 'Recovery' -or $null -ne $Receipt.ReturnHash -or $null -ne $Receipt.ProviderHResult -or $null -ne $Receipt.HistoricalMoveInvocations){throw 'GroupInventedReturn'}
    }else{
        if($Receipt.ReturnHash -cne $Returned.Hash -or $Receipt.ProviderHResult -ne $Returned.Record.ProviderHResult -or $Receipt.HistoricalMoveInvocations -ne 1){throw 'GroupReturnMismatch'}
    }
    Assert-Fast3aObservation $Receipt.Observation @($Intent.Items)
    if($Receipt.Observation.DestinationRowsAfter -ne $PreviousDestinationRows+$Receipt.Observation.MovedObserved){throw 'GroupDestinationCountChanged'}
}
function Get-Fast3bLedger([string]$Directory,$Snapshot,$State){
    $dir=Get-Fast2cLocalPath $Directory $true
    $seedPath=Join-Path $dir 'Seed.json'
    $files=@(Get-ChildItem -LiteralPath $dir -Force)
    if($files.Count -gt 4001){throw 'GroupLedgerLimit'}
    foreach($f in $files){
        if($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or ($f.Name -cne 'Seed.json' -and $f.Name -cnotmatch '^Group-[0-9]{6}\.(?:intent\.json|return\.json|receipt\.json|started)$')){throw 'GroupUnexpectedEvidence'}
    }
    if(-not (Test-Path -LiteralPath $seedPath)){if($files.Count){throw 'GroupMissingSeed'};return $null}
    $seed=Read-Fast3bRecord $seedPath
    if($seed.Record.Schema -cne 'OPA.Fast3b.Seed.1' -or $seed.Record.OriginalNonce -cne $State.Intent.Nonce){throw 'GroupSeedScope'}
    Assert-Fast3bOriginalHashes $Snapshot $seed.Record
    Assert-Fast3aObservation $seed.Record.Observation @($State.Intent.Items)
    $comparison=Compare-Fast3aRecovery $State $seed.Record.Observation
    if(-not $comparison.HistoricalOutcomeMatched -or $comparison.Unknown -ne 0 -or $comparison.NotMovedObserved -ne 0){throw 'GroupSeedMismatch'}
    $keys=@{};foreach($item in @($State.Intent.Items)){$keys[$item.SearchKey]=$true}
    $ledger=[pscustomobject]@{Seed=$seed;PreviousHash=$seed.Hash;Keys=$keys;Completed=0;Moved=0;DestinationRows=[int]$seed.Record.Observation.DestinationRowsAfter;Pending=$null;Returned=$null;Terminal=$false;LastIntent=$null;LastReceipt=$null}
    $seen=1
    for($i=1;$i -le 1000;$i++){
        $ip=Get-Fast3bPath $dir $i 'intent'
        $rp=Get-Fast3bPath $dir $i 'return'
        $cp=Get-Fast3bPath $dir $i 'receipt'
        $gp=Get-Fast3bPath $dir $i 'started'
        if(-not (Test-Path -LiteralPath $ip)){break}
        if($ledger.Terminal -or $null -ne $ledger.Pending){throw 'GroupAfterUnresolved'}
        $intent=Read-Fast3bRecord $ip;$seen++
        [void](Assert-Fast3bGroupIntent $intent.Record $State $i $ledger.PreviousHash $keys)
        $returned=$null
        $guardPresent=Test-Path -LiteralPath $gp
        if($guardPresent){[void](Get-Fast2cLocalPath $gp);$seen++}
        if(Test-Path -LiteralPath $rp){
            if(-not $guardPresent){throw 'GroupReturnWithoutGuard'}
            $returned=Read-Fast3bRecord $rp;$seen++
            Assert-Fast3bReturn $returned.Record $intent.Record $intent.Hash
        }
        if(-not (Test-Path -LiteralPath $cp)){$ledger.Pending=$intent;$ledger.Returned=$returned;break}
        if(-not $guardPresent){throw 'GroupReceiptWithoutGuard'}
        $receipt=Read-Fast3bRecord $cp;$seen++
        Assert-Fast3bReceipt $receipt.Record $intent.Record $intent.Hash $returned $ledger.DestinationRows
        Add-Fast3bCompleted $ledger $intent $receipt
    }
    if($seen -ne $files.Count){throw 'GroupLedgerGapOrOrphan'}
    return $ledger
}
function Add-Fast3bCompleted($Ledger,$Intent,$Receipt){
    foreach($item in @($Intent.Record.Items)){$Ledger.Keys[$item.SearchKey]=$true}
    $Ledger.PreviousHash=$Receipt.Hash
    $Ledger.Completed++;$Ledger.Moved+=[int]$Receipt.Record.Observation.MovedObserved
    $Ledger.DestinationRows=[int]$Receipt.Record.Observation.DestinationRowsAfter
    $Ledger.Pending=$null;$Ledger.Returned=$null
    $Ledger.LastIntent=$Intent;$Ledger.LastReceipt=$Receipt
    $Ledger.Terminal=($Receipt.Record.Observation.Unknown -gt 0 -or $Receipt.Record.Observation.NotMovedObserved -gt 0)
}
function Open-Fast3bRecoveryGuard([string]$Path){
    if(Test-Path -LiteralPath $Path){[void](Get-Fast2cLocalPath $Path)}
    # If native has not begun, create the same one-shot marker and hold it.
    # If it is active, exclusive open fails. Never delete this file.
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try{
        if($stream.Length -eq 0){
            $bytes=[Text.Encoding]::ASCII.GetBytes("OPA-FAST3B-RECOVERY"+[char]10)
            $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)
        }
        return $stream
    }catch{$stream.Dispose();throw}
}
function Get-Fast3bGuardArgument([string]$Path){
    $hex=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($Path)).Replace('-','')
    if($hex.Length -gt 8192){throw 'GroupGuardPathLimit'}
    return $hex
}
function New-Fast3bReceipt($Intent,$Returned,$Observation,[string]$Kind){
    [ordered]@{Schema='OPA.Fast3b.Receipt.1';Sequence=$Intent.Record.Sequence;Nonce=$Intent.Record.Nonce;IntentHash=$Intent.Hash;Kind=$Kind;
        ReturnHash=$(if($null -ne $Returned){$Returned.Hash}else{$null});ProviderHResult=$(if($null -ne $Returned){$Returned.Record.ProviderHResult}else{$null});
        HistoricalMoveInvocations=$(if($null -ne $Returned){1}else{$null});Observation=$Observation;Utc=[datetime]::UtcNow.ToString('o')}
}
