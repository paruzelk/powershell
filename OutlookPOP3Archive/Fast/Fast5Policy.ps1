#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast4Policy.ps1')
function New-Fast5Request {
    param($Intent,$Context,[ValidateRange(1,500)][int]$Limit,[string]$Nonce)
    $lines=[Collections.Generic.List[string]]::new()
    foreach($part in @('OPA-FAST2C/1',$Nonce,[string]$Context.Pid,[string]$Context.Start,$Context.Store,$Context.Root,$Context.ProfileHex,$Context.SourceFolder,$Context.DestinationStore,$Context.DestinationRoot,$Context.DestinationFolder,[string]$Intent.LowerFileTime,[string]$Intent.UpperFileTime,[string]$Limit,[string]@($Intent.Items).Count)){
        [void]$lines.Add([string]$part)
    }
    foreach($item in @($Intent.Items)){foreach($part in @($item.EntryId,$item.SearchKey,[string]$item.DateFileTime)){[void]$lines.Add([string]$part)}}
    return (($lines -join [string][char]10)+[char]10)
}
function ConvertFrom-Fast5Plan([string]$Text,[string]$Nonce,[int]$Limit,[long]$Lower,[long]$Upper){
    if($Text.Length -gt 9MB){throw 'PilotPlanLimit'}
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines[0] -cnotmatch ('^OPA-FAST2C/1 '+$Nonce+' Plan ([0-9]{1,3})$')){throw 'PilotPlanResponse'}
    $count=[int]$Matches[1]
    if($count -gt $Limit -or $lines.Count -ne $count+1){throw 'PilotPlanCount'}
    $ids=@{};$keys=@{}
    for($i=1;$i -lt $lines.Count;$i++){
        $parts=$lines[$i] -split ' '
        if($parts.Count -ne 3){throw 'PilotPlanRow'}
        Assert-Fast2cHex $parts[0];Assert-Fast2cHex $parts[1]
        if($parts[2] -cnotmatch '^[0-9]{1,19}$'){throw 'PilotPlanDate'}
        $date=[long]$parts[2]
        if($date -lt $Lower -or $date -ge $Upper -or $ids.ContainsKey($parts[0]) -or $keys.ContainsKey($parts[1])){throw 'PilotPlanIdentity'}
        $ids[$parts[0]]=$true;$keys[$parts[1]]=$true
        [pscustomobject]@{EntryId=$parts[0];SearchKey=$parts[1];DateFileTime=$date}
    }
}
function ConvertFrom-Fast5Observation([string]$Text,[string]$Nonce,[object[]]$Items){
    if($Text.Length -gt 5MB){throw 'PilotObservationLimit'}
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines[0] -cnotmatch ('^OPA-FAST2C/1 '+$Nonce+' Observed (\d{1,3}) (\d{1,3}) (\d{1,3}) (\d{1,6}) (\d{1,6})$')){throw 'PilotObservationResponse'}
    $m=[int]$Matches[1];$n=[int]$Matches[2];$u=[int]$Matches[3];$s=[int]$Matches[4];$d=[int]$Matches[5]
    if($m+$n+$u -ne $Items.Count -or $lines.Count -ne $Items.Count+1 -or $s -gt 250000 -or $d -gt 250000 -or $m -gt $d){throw 'PilotObservationCount'}
    $rows=[Collections.Generic.List[object]]::new();$dest=@{};$mc=0;$nc=0;$uc=0
    for($i=0;$i -lt $Items.Count;$i++){
        $line=$lines[$i+1];$archive='';$disposition='Unknown'
        if($line -cmatch '^M ((?:[0-9A-Fa-f]{2}){1,4096})$'){
            $archive=$Matches[1];if($dest.ContainsKey($archive)){throw 'PilotDuplicateDestination'};$dest[$archive]=$true;$mc++;$disposition='MovedObserved'
        }elseif($line -ceq 'N'){$nc++;$disposition='NotMovedObserved'}elseif($line -ceq 'U'){$uc++}else{throw 'PilotObservationRow'}
        [void]$rows.Add([pscustomobject]@{EntryId=$Items[$i].EntryId;SearchKey=$Items[$i].SearchKey;Disposition=$disposition;ArchiveEntryId=$archive})
    }
    if($m -ne $mc -or $n -ne $nc -or $u -ne $uc){throw 'PilotObservationCount'}
    [pscustomobject]@{MovedObserved=$m;NotMovedObserved=$n;Unknown=$u;SourceRowsAfter=$s;DestinationRowsAfter=$d;Rows=$rows.ToArray()}
}
function New-Fast5FilteredRequest($Intent,$Context,[int]$Limit,[string]$Nonce,$Ledger,[string]$RunId){
    if($Ledger.Prior.Count -gt 250010){throw 'Fast5PriorLimit'}
    $base=New-Fast5Request -Intent $Intent -Context $Context -Limit $Limit -Nonce $Nonce
    $builder=[Text.StringBuilder]::new()
    [void]$builder.Append($base.Substring(0,$base.Length-2))
    [void]$builder.Append([string]$Ledger.Prior.Count).Append([char]10)
    foreach($p in $Ledger.Prior.Values){
        foreach($v in @($p.EntryId,$p.SearchKey,[string]$p.DateFileTime,$(if(Get-Fast4RetryAllowed $p $RunId){'1'}else{'0'}))){[void]$builder.Append([string]$v).Append([char]10)}
        if($builder.Length -gt 130MB){throw 'Fast4PriorLimit'}
    }
    return $builder.ToString()
}
function ConvertFrom-Fast5FilteredPlan([string]$Text,[string]$Nonce,[int]$Limit,[long]$Lower,[long]$Upper){
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines.Count -lt 2 -or $lines[-1] -cnotmatch '^Skips (\d{1,6}) (\d{1,6}) (\d{1,6}) (\d{1,6}) (\d{1,6}) (\d{1,6}) (\d{1,6})$'){throw 'Fast4SkipResponse'}
    $stats=[pscustomobject][ordered]@{MissingSearchKey=[int]$Matches[1];UnsupportedClass=[int]$Matches[2];MissingDate=[int]$Matches[3];DuplicateSourceKey=[int]$Matches[4];DestinationCollision=[int]$Matches[5];HistoryExcluded=[int]$Matches[6];Eligible=[int]$Matches[7]}
    Assert-Fast4SkipStats $stats
    $items=@(ConvertFrom-Fast5Plan ($lines[0..($lines.Count-2)] -join [string][char]10) $Nonce $Limit $Lower $Upper)
    if($items.Count -ne [Math]::Min($Limit,$stats.Eligible)){throw 'Fast4PlanCount'}
    [pscustomobject]@{Items=$items;Stats=$stats}
}
function Read-Fast5Record([string]$Path){
    $path=Get-Fast2cLocalPath $Path
    $stream=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if($stream.Length -lt 2 -or $stream.Length -gt 16MB){throw 'GroupEvidenceLength'}
        $mem=[IO.MemoryStream]::new();try{$stream.CopyTo($mem);$bytes=$mem.ToArray()}finally{$mem.Dispose()}
        if($bytes[$bytes.Length-1] -ne 10){throw 'GroupEvidenceTorn'}
        $obj=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($bytes))
        if($obj -isnot [pscustomobject]){throw 'GroupEvidenceType'}
        [pscustomobject]@{Record=$obj;Hash=(Get-Fast2cHash $bytes)}
    }finally{$stream.Dispose()}
}
function Write-Fast5Record([string]$Path,$Record){
    $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes((ConvertTo-Json -InputObject $Record -Depth 12 -Compress)+[char]10)
    if($bytes.Length -gt 16MB){throw 'Fast5EvidenceLimit'}
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    $read=Read-Fast5Record $Path
    if($read.Hash -cne (Get-Fast2cHash $bytes)){throw 'Fast5EvidenceReadback'}
    return $read
}
function ConvertFrom-Fast5Timing([string]$Text){
    if($Text.Length -gt 10MB){throw 'Fast5NativeResponseLimit'}
    $lines=@($Text.TrimEnd([char]13,[char]10) -split '\r?\n')
    if($lines.Count -lt 2 -or $lines[-1] -cnotmatch '^Timing ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,15}) ([0-9]{1,2})$'){throw 'Fast5TimingResponse'}
    $timing=[pscustomobject]@{ContextMs=([long]$Matches[1]/1000.0);TablesMs=([long]$Matches[2]/1000.0);WritableMs=([long]$Matches[3]/1000.0);ActionMs=([long]$Matches[4]/1000.0);TableScans=[int]$Matches[5]}
    if($timing.TableScans -ne 2){throw 'Fast5UnexpectedTableScans'}
    [pscustomobject]@{Output=($lines[0..($lines.Count-2)] -join [string][char]10);Timing=$timing}
}
function Invoke-Fast5MeasuredNative([string]$Exe,[string]$Mode,[string]$Request,[int]$TimeoutSeconds,[string]$Phase,$Metrics){
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $r=Invoke-Fast2cNative $Exe $Mode $Request $TimeoutSeconds
    $watch.Stop()
    if($r.ExitCode -ne 0){return $r}
    $parsed=ConvertFrom-Fast5Timing $r.Output
    [void]$Metrics.Add([pscustomobject][ordered]@{Phase=$Phase;ProcessMs=[Math]::Round($watch.Elapsed.TotalMilliseconds,2);ContextMs=$parsed.Timing.ContextMs;TablesMs=$parsed.Timing.TablesMs;WritableMs=$parsed.Timing.WritableMs;ActionMs=$parsed.Timing.ActionMs;TableScans=$parsed.Timing.TableScans})
    [pscustomobject]@{ExitCode=$r.ExitCode;Output=$parsed.Output}
}
function Assert-Fast5BaseIntent($Intent,$State,[int]$Sequence,[string]$PreviousHash,[hashtable]$PriorKeys){
    if($Intent.Schema -cne 'OPA.Fast3b.Intent.1' -or $Intent.Sequence -ne $Sequence -or $Intent.PreviousHash -cne $PreviousHash -or $Intent.Nonce -cnotmatch '^[a-f0-9]{32}$'){throw 'GroupIntentScope'}
    Assert-Fast3aContextEqual $State.Intent.Context $Intent.Context -AllowNewProcess
    if($Intent.LowerFileTime -ne $State.Intent.LowerFileTime -or $Intent.UpperFileTime -ne $State.Intent.UpperFileTime){throw 'GroupDateWindowChanged'}
    $limit=ConvertTo-Fast3aInteger $Intent.Limit 1 500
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
    $request=New-Fast5Request -Intent $Intent -Context $Intent.Context -Limit $limit -Nonce $Intent.Nonce
    if((Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($request))) -cne $Intent.RequestSha256){throw 'GroupRequestHash'}
    return $request
}
function Assert-Fast5Intent($Intent,$State,[int]$Sequence,[string]$PreviousHash,$Ledger){
    $isFast5=$null -ne $Intent.PSObject.Properties['Policy'] -and $Intent.Policy -ceq 'FAST5'
    $requiresFast5=$Ledger.Fast5Present -and $Sequence -ge $Ledger.Fast5Start
    if($isFast5 -ne $requiresFast5){throw 'Fast5PolicySequence'}
    if(-not $isFast5){return (Assert-Fast4Intent $Intent $State $Sequence $PreviousHash $Ledger)}
    if($Intent.PolicyHash -cne $Ledger.Fast5PolicyHash -or $Intent.RunId -cnotmatch '^[a-f0-9]{32}$'){throw 'Fast5PolicyBinding'}
    if($Sequence -eq $Ledger.Fast5Start -and $PreviousHash -cne $Ledger.Fast5Anchor){throw 'Fast5PolicyAnchor'}
    $request=Assert-Fast5BaseIntent $Intent $State $Sequence $PreviousHash @{}
    Assert-Fast4SkipStats $Intent.SkipStats
    foreach($item in @($Intent.Items)){
        $byKey=$Ledger.Prior[$item.SearchKey];$byId=$Ledger.Ids[$item.EntryId]
        if($null -eq $byKey -and $null -eq $byId){continue}
        if($null -eq $byKey -or $null -eq $byId -or $byKey.EntryId -cne $item.EntryId -or $byId.SearchKey -cne $item.SearchKey -or
           $byKey.DateFileTime -ne $item.DateFileTime -or -not (Get-Fast4RetryAllowed $byKey $Intent.RunId)){throw 'Fast4PriorClaimExcluded'}
    }
    return $request
}
function Get-Fast5Ledger([string]$Directory,$Snapshot,$State){
    $dir=Get-Fast2cLocalPath $Directory $true
    $seedPath=Join-Path $dir 'Seed.json'
    $files=@(Get-ChildItem -LiteralPath $dir -Force)
    if($files.Count -gt 4003){throw 'GroupLedgerLimit'}
    foreach($f in $files){
        if($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or ($f.Name -cnotin @('Seed.json','Fast4.policy.json','Fast5.policy.json') -and $f.Name -cnotmatch '^Group-[0-9]{6}\.(?:intent\.json|return\.json|receipt\.json|started)$')){throw 'GroupUnexpectedEvidence'}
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
    $fast5Path=Join-Path $dir 'Fast5.policy.json'
    $ledger | Add-Member NoteProperty Fast5Present (Test-Path -LiteralPath $fast5Path)
    $ledger | Add-Member NoteProperty Fast5Start 0
    $ledger | Add-Member NoteProperty Fast5Anchor ''
    $ledger | Add-Member NoteProperty Fast5PolicyHash ''
    if($ledger.Fast5Present){
        $upgrade=Read-Fast3bRecord $fast5Path;$seen++
        if(-not $policyPresent -or $upgrade.Record.Schema -cne 'OPA.Fast5.Policy.1' -or $upgrade.Record.SeedHash -cne $seed.Hash -or $upgrade.Record.Fast4PolicyHash -cne $policy.Hash -or $upgrade.Record.PreviousHash -cnotmatch '^[A-F0-9]{64}$'){throw 'Fast5PolicyScope'}
        $ledger.Fast5Start=ConvertTo-Fast3aInteger $upgrade.Record.StartSequence 1 1000
        $ledger.Fast5Anchor=$upgrade.Record.PreviousHash;$ledger.Fast5PolicyHash=$upgrade.Hash
    }
    for($i=1;$i -le 1000;$i++){
        $ip=Get-Fast3bPath $dir $i 'intent'
        $rp=Get-Fast3bPath $dir $i 'return'
        $cp=Get-Fast3bPath $dir $i 'receipt'
        $gp=Get-Fast3bPath $dir $i 'started'
        if(-not (Test-Path -LiteralPath $ip)){break}
        if($ledger.Terminal -or $null -ne $ledger.Pending){throw 'GroupAfterUnresolved'}
        $intent=Read-Fast5Record $ip;$seen++
        [void](Assert-Fast5Intent $intent.Record $State $i $ledger.PreviousHash $ledger)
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
        $receipt=Read-Fast5Record $cp;$seen++
        Assert-Fast4Receipt $receipt.Record $intent.Record $intent.Hash $returned $ledger.DestinationRows
        Add-Fast4Completed $ledger $intent $receipt
    }
    if($seen -ne $files.Count){throw 'GroupLedgerGapOrOrphan'}
    if($ledger.Fast5Present -and $ledger.Completed -lt $ledger.Fast5Start -and ($ledger.Completed+1 -ne $ledger.Fast5Start -or $ledger.PreviousHash -cne $ledger.Fast5Anchor)){throw 'Fast5PolicyAnchor'}
    return $ledger
}

function Enable-Fast5Policy([string]$Directory,$Ledger){
    if($Ledger.Fast5Present){return}
    if(-not $Ledger.PolicyPresent -or $Ledger.Terminal -or $null -ne $Ledger.Pending -or $Ledger.Completed -ge 1000){throw 'Fast5RequiresSettledFast4Ledger'}
    $previousPolicy=Read-Fast3bRecord (Join-Path $Directory 'Fast4.policy.json')
    $p=Write-Fast3bRecord (Join-Path $Directory 'Fast5.policy.json') ([ordered]@{Schema='OPA.Fast5.Policy.1';SeedHash=$Ledger.Seed.Hash;Fast4PolicyHash=$previousPolicy.Hash;StartSequence=($Ledger.Completed+1);PreviousHash=$Ledger.PreviousHash;Utc=[datetime]::UtcNow.ToString('o')})
    $Ledger.Fast5Start=$p.Record.StartSequence;$Ledger.Fast5Anchor=$p.Record.PreviousHash;$Ledger.Fast5PolicyHash=$p.Hash;$Ledger.Fast5Present=$true
}
