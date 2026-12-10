#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast3bLedger.ps1')
# Prior identity is immutable. Only a returned, exactly observed NotMoved
# claim can get one retry, in a later controller invocation.
function Get-Fast4RetryAllowed($Prior,[string]$RunId){
    return ($Prior.Disposition -ceq 'NotMovedObserved' -and $Prior.ReturnKnown -and $Prior.Attempts -eq 1 -and $Prior.RunId -cne $RunId)
}
function Add-Fast4Prior($Ledger,$Item,[string]$Disposition,[bool]$ReturnKnown,[string]$RunId){
    $existing=$Ledger.Prior[$Item.SearchKey];$attempts=1
    if($null -ne $existing){$attempts=$existing.Attempts+1}
    $p=[pscustomobject]@{EntryId=$Item.EntryId;SearchKey=$Item.SearchKey;DateFileTime=[long]$Item.DateFileTime;Disposition=$Disposition;ReturnKnown=$ReturnKnown;Attempts=$attempts;RunId=$RunId}
    $Ledger.Prior[$Item.SearchKey]=$p;$Ledger.Ids[$Item.EntryId]=$p
}
function Assert-Fast4Intent($Intent,$State,[int]$Sequence,[string]$PreviousHash,$Ledger){
    # Validate the entire original claim first, then its historical policy.
    $request=Assert-Fast3bGroupIntent $Intent $State $Sequence $PreviousHash @{}
    $isNew=$null -ne $Intent.PSObject.Properties['Policy']
    if($isNew){
        if($Intent.Policy -cne 'FAST4' -or $Intent.RunId -cnotmatch '^[a-f0-9]{32}$' -or -not $Ledger.PolicyPresent){throw 'Fast4IntentPolicy'}
        Assert-Fast4SkipStats $Intent.SkipStats
    }elseif($Ledger.NewPolicySeen){throw 'Fast4LegacyAfterUpgrade'}
    foreach($item in @($Intent.Items)){
        $byKey=$Ledger.Prior[$item.SearchKey];$byId=$Ledger.Ids[$item.EntryId]
        if($null -eq $byKey -and $null -eq $byId){continue}
        if(-not $isNew -or $null -eq $byKey -or $null -eq $byId -or
           $byKey.EntryId -cne $item.EntryId -or $byId.SearchKey -cne $item.SearchKey -or
           $byKey.DateFileTime -ne $item.DateFileTime -or -not (Get-Fast4RetryAllowed $byKey $Intent.RunId)){throw 'Fast4PriorClaimExcluded'}
    }
    return $request
}
function Assert-Fast4SkipStats($Stats){
    foreach($name in @('MissingSearchKey','UnsupportedClass','MissingDate','DuplicateSourceKey','DestinationCollision','HistoryExcluded','Eligible')){
        [void](ConvertTo-Fast3aInteger $Stats.$name 0 250000)
    }
}
function New-Fast4FilteredRequest($Intent,$Context,[int]$Limit,[string]$Nonce,$Ledger,[string]$RunId){
    $base=New-Fast3aRequest -Intent $Intent -Context $Context -Limit $Limit -Nonce $Nonce
    $builder=[Text.StringBuilder]::new()
    [void]$builder.Append($base.Substring(0,$base.Length-2))
    [void]$builder.Append([string]$Ledger.Prior.Count).Append([char]10)
    foreach($p in $Ledger.Prior.Values){
        foreach($v in @($p.EntryId,$p.SearchKey,[string]$p.DateFileTime,$(if(Get-Fast4RetryAllowed $p $RunId){'1'}else{'0'}))){[void]$builder.Append([string]$v).Append([char]10)}
        if($builder.Length -gt 130MB){throw 'Fast4PriorLimit'}
    }
    return $builder.ToString()
}
function ConvertFrom-Fast4Plan([string]$Text,[string]$Nonce,[int]$Limit,[long]$Lower,[long]$Upper){
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines.Count -lt 2 -or $lines[-1] -cnotmatch '^Skips (\d{1,6}) (\d{1,6}) (\d{1,6}) (\d{1,6}) (\d{1,6}) (\d{1,6}) (\d{1,6})$'){throw 'Fast4SkipResponse'}
    $stats=[pscustomobject][ordered]@{MissingSearchKey=[int]$Matches[1];UnsupportedClass=[int]$Matches[2];MissingDate=[int]$Matches[3];DuplicateSourceKey=[int]$Matches[4];DestinationCollision=[int]$Matches[5];HistoryExcluded=[int]$Matches[6];Eligible=[int]$Matches[7]}
    Assert-Fast4SkipStats $stats
    $items=@(ConvertFrom-Fast2cPlan ($lines[0..($lines.Count-2)] -join [string][char]10) $Nonce $Limit $Lower $Upper)
    if($items.Count -ne [Math]::Min($Limit,$stats.Eligible)){throw 'Fast4PlanCount'}
    [pscustomobject]@{Items=$items;Stats=$stats}
}
function Assert-Fast4Receipt($Receipt,$Intent,[string]$IntentHash,$Returned,[int]$PreviousDestinationRows){
    # Reuse all existing evidence correlations, but permit a bounded number
    # of unclassified destination rows attributable to unknown claimed items.
    $obs=$Receipt.Observation
    $delta=[long]$obs.DestinationRowsAfter-$PreviousDestinationRows
    $allowUnknown=($null -ne $Intent.PSObject.Properties['Policy'] -and $null -ne $Returned)
    if($delta -lt $obs.MovedObserved -or $delta -gt ($obs.MovedObserved+$(if($allowUnknown){$obs.Unknown}else{0}))){throw 'GroupDestinationCountChanged'}
    Assert-Fast3bReceipt $Receipt $Intent $IntentHash $Returned ([int]($obs.DestinationRowsAfter-$obs.MovedObserved))
}
function Add-Fast4Completed($Ledger,$Intent,$Receipt){
    $runId='Legacy';if($null -ne $Intent.Record.PSObject.Properties['Policy']){$runId=$Intent.Record.RunId;$Ledger.NewPolicySeen=$true}
    $returned=($null -ne $Receipt.Record.HistoricalMoveInvocations)
    for($i=0;$i -lt @($Intent.Record.Items).Count;$i++){
        Add-Fast4Prior $Ledger $Intent.Record.Items[$i] $Receipt.Record.Observation.Rows[$i].Disposition $returned $runId
    }
    Add-Fast3bCompleted $Ledger $Intent $Receipt
    # Missing durable provider return + incomplete readback remains a real
    # execution-uncertainty blocker. Returned partial/unknown claims are held
    # by identity, not a global stop. Retry only exact NotMoved next run.
    $Ledger.Terminal=(-not $returned -and ($Receipt.Record.Observation.Unknown -gt 0 -or $Receipt.Record.Observation.NotMovedObserved -gt 0))
}
function Get-Fast4Counts($Ledger){
    $deferred=0;$held=0;$exhausted=0
    if($null -ne $Ledger){foreach($p in $Ledger.Prior.Values){
        if($p.Disposition -ceq 'Unknown' -or ($p.Disposition -ceq 'NotMovedObserved' -and -not $p.ReturnKnown)){$held++}
        elseif($p.Disposition -ceq 'NotMovedObserved'){if($p.Attempts -lt 2){$deferred++}else{$exhausted++}}
    }}
    [pscustomobject]@{Deferred=$deferred;Held=$held;RetryExhausted=$exhausted}
}
function Get-Fast4Ledger([string]$Directory,$Snapshot,$State){
    $dir=Get-Fast2cLocalPath $Directory $true
    $seedPath=Join-Path $dir 'Seed.json'
    $files=@(Get-ChildItem -LiteralPath $dir -Force)
    if($files.Count -gt 4002){throw 'GroupLedgerLimit'}
    foreach($f in $files){
        if($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or ($f.Name -cnotin @('Seed.json','Fast4.policy.json') -and $f.Name -cnotmatch '^Group-[0-9]{6}\.(?:intent\.json|return\.json|receipt\.json|started)$')){throw 'GroupUnexpectedEvidence'}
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
    $ledger | Add-Member NoteProperty Prior @{}
    $ledger | Add-Member NoteProperty Ids @{}
    $ledger | Add-Member NoteProperty NewPolicySeen $false
    $policyPath=Join-Path $dir 'Fast4.policy.json'
    $policyPresent=Test-Path -LiteralPath $policyPath
    $ledger | Add-Member NoteProperty PolicyPresent $policyPresent
    foreach($item in @($State.Intent.Items)){Add-Fast4Prior $ledger $item 'MovedObserved' $true 'Original'}
    $seen=1
    if($policyPresent){
        $policy=Read-Fast3bRecord $policyPath;$seen++
        if($policy.Record.Schema -cne 'OPA.Fast4.Policy.1' -or $policy.Record.SeedHash -cne $seed.Hash){throw 'Fast4PolicyScope'}
    }
    for($i=1;$i -le 1000;$i++){
        $ip=Get-Fast3bPath $dir $i 'intent'
        $rp=Get-Fast3bPath $dir $i 'return'
        $cp=Get-Fast3bPath $dir $i 'receipt'
        $gp=Get-Fast3bPath $dir $i 'started'
        if(-not (Test-Path -LiteralPath $ip)){break}
        if($ledger.Terminal -or $null -ne $ledger.Pending){throw 'GroupAfterUnresolved'}
        $intent=Read-Fast3bRecord $ip;$seen++
        [void](Assert-Fast4Intent $intent.Record $State $i $ledger.PreviousHash $ledger)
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
        Assert-Fast4Receipt $receipt.Record $intent.Record $intent.Hash $returned $ledger.DestinationRows
        Add-Fast4Completed $ledger $intent $receipt
    }
    if($seen -ne $files.Count){throw 'GroupLedgerGapOrOrphan'}
    return $ledger
}

function Enable-Fast4Policy([string]$Directory,$Ledger){
    if($Ledger.PolicyPresent){return}
    [void](Write-Fast3bRecord (Join-Path $Directory 'Fast4.policy.json') ([ordered]@{Schema='OPA.Fast4.Policy.1';SeedHash=$Ledger.Seed.Hash;Utc=[datetime]::UtcNow.ToString('o')}))
    $Ledger.PolicyPresent=$true
}
