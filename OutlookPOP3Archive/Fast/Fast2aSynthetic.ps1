#requires -Version 5.1
# FAST2a SYNTHETIC ONLY: fake identities, no COM, MAPI, PSTs or live transport.
# Journal files are create-new, flush-to-disk envelopes. A claim is never retried.
function Assert-Fast2aToken([string]$Value){
    if($Value -cnotmatch '^SIM-[A-Z0-9-]{1,64}$'){throw 'SyntheticIdentityRequired'}
}
function Get-Fast2aDigest([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function New-Fast2aPlan {
    param([AllowEmptyCollection()][object[]]$Candidates,[AllowEmptyCollection()][string[]]$ExcludedIds=@(),
          [datetime]$Cutoff,[ValidateRange(1,500)][int]$BatchSize=500,[ValidateRange(1,500)][int]$GroupSize=100)
    if($Candidates.Count -gt 250000){throw 'SyntheticCandidateLimit'}
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $corr=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $excluded=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($id in $ExcludedIds){Assert-Fast2aToken $id;[void]$excluded.Add($id)}
    $eligible=[Collections.Generic.List[object]]::new();$skipped=0;$tooNew=0
    foreach($c in $Candidates){
        foreach($key in @('EntryId','CorrelationId','SourceStore','SourceFolder','DestinationStore','DestinationFolder')){Assert-Fast2aToken ([string]$c.$key)}
        if(-not $seen.Add([string]$c.EntryId) -or -not $corr.Add([string]$c.CorrelationId)){throw 'DuplicateSyntheticIdentity'}
        if($c.SourceStore -ceq $c.DestinationStore -and $c.SourceFolder -ceq $c.DestinationFolder){throw 'SameFolder'}
        if($c.ArchiveDate -isnot [datetime]){throw 'InvalidSyntheticDate'}
        if($excluded.Contains([string]$c.EntryId)){$skipped++;continue}
        if($c.ArchiveDate -ge $Cutoff){$tooNew++;continue}
        [void]$eligible.Add($c)
    }
    $groups=[Collections.Generic.List[object]]::new();$buckets=@{};$order=[Collections.Generic.List[string]]::new()
    $selected=@($eligible | Sort-Object ArchiveDate,EntryId | Select-Object -First $BatchSize)
    foreach($c in $selected){
        $key=(@($c.SourceStore,$c.SourceFolder,$c.DestinationStore,$c.DestinationFolder) -join '|')
        if(-not $buckets.ContainsKey($key)){$buckets[$key]=[Collections.Generic.List[object]]::new();[void]$order.Add($key)}
        [void]$buckets[$key].Add([pscustomobject][ordered]@{EntryId=$c.EntryId;CorrelationId=$c.CorrelationId})
    }
    foreach($key in $order){
        $parts=$key.Split('|');$items=$buckets[$key]
        for($i=0;$i -lt $items.Count;$i+=$GroupSize){
            $count=[Math]::Min($GroupSize,$items.Count-$i)
            $g=[pscustomobject][ordered]@{GroupId=('G{0:D4}' -f ($groups.Count+1));SourceStore=$parts[0];SourceFolder=$parts[1];DestinationStore=$parts[2];DestinationFolder=$parts[3];Items=@($items.GetRange($i,$count).ToArray())}
            [void]$groups.Add($g)
        }
    }
    [pscustomobject][ordered]@{Schema='OPA.Fast2a.SyntheticPlan.1';BatchId=[guid]::NewGuid().ToString('N');CutoffTicks=$Cutoff.Ticks;BatchSize=$BatchSize;GroupSize=$GroupSize;Selected=$selected.Count;Excluded=$skipped;TooNew=$tooNew;Groups=$groups.ToArray()}
}
function Write-Fast2aRecord {
    param([string]$Path,$Record)
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $bytes=$utf8.GetBytes((ConvertTo-Json -InputObject $Record -Depth 12 -Compress))
    $envelope=[ordered]@{Schema='OPA.Fast2a.SyntheticEnvelope.1';Payload=[Convert]::ToBase64String($bytes);Sha256=(Get-Fast2aDigest $bytes)}
    $raw=$utf8.GetBytes((ConvertTo-Json -InputObject $envelope -Compress)+[char]10)
    if($raw.Length -gt 4MB){throw 'SyntheticRecordLimit'}
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$stream.Write($raw,0,$raw.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    $back=Read-Fast2aRecord $Path
    if($back.Sha256 -cne $envelope.Sha256){throw 'SyntheticReadbackMismatch'}
    return $back
}
function Read-Fast2aRecord([string]$Path){
    $info=[IO.FileInfo]::new($Path)
    if(-not $info.Exists -or $info.Length -le 0 -or $info.Length -gt 4MB -or ($info.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'InvalidSyntheticRecord'}
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $text=[IO.File]::ReadAllText($Path,$utf8)
    if(-not $text.EndsWith([string][char]10)){throw 'TornSyntheticRecord'}
    $env=ConvertFrom-Json -InputObject $text -ErrorAction Stop
    if($env.Schema -cne 'OPA.Fast2a.SyntheticEnvelope.1'){throw 'SyntheticEnvelopeSchema'}
    $bytes=[Convert]::FromBase64String([string]$env.Payload)
    if((Get-Fast2aDigest $bytes) -cne $env.Sha256){throw 'SyntheticEnvelopeHash'}
    [pscustomobject]@{Sha256=[string]$env.Sha256;Record=(ConvertFrom-Json -InputObject ($utf8.GetString($bytes)) -ErrorAction Stop)}
}
function Compare-Fast2aObservations {
    param($Group,[AllowEmptyCollection()][object[]]$Observations)
    # Observations model an independent readback. Real provider correlation
    # has NOT been established; synthetic correlation tokens are not EntryIDs.
    $map=@{};$destSeen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $wanted=@{};foreach($item in $Group.Items){$wanted[[string]$item.EntryId]=$item}
    foreach($o in $Observations){
        if(-not $wanted.ContainsKey([string]$o.EntryId) -or $map.ContainsKey([string]$o.EntryId)){throw 'ObservationIdentityMismatch'}
        $map[[string]$o.EntryId]=$o
    }
    $rows=[Collections.Generic.List[object]]::new();$moved=0;$notMoved=0;$unknown=0
    foreach($item in $Group.Items){
        $id=[string]$item.EntryId;$disposition='Unknown';$archiveId=''
        if($map.ContainsKey($id)){
            $o=$map[$id]
            if($o.SourceReadComplete -is [bool] -and $o.SourceReadComplete -and $o.DestinationReadComplete -is [bool] -and $o.DestinationReadComplete -and
               $o.SourceStore -ceq $Group.SourceStore -and $o.SourceFolder -ceq $Group.SourceFolder -and
               $o.DestinationStore -ceq $Group.DestinationStore -and $o.DestinationFolder -ceq $Group.DestinationFolder -and $o.SourcePresent -is [bool]){
                $destinationMatches=@($o.DestinationMatches | Where-Object {$null -ne $_})
                if($o.SourcePresent -and $destinationMatches.Count -eq 0){$disposition='NotMovedObserved'}
                elseif(-not $o.SourcePresent -and $destinationMatches.Count -eq 1 -and $destinationMatches[0].CorrelationId -ceq $item.CorrelationId -and
                       [string]$destinationMatches[0].ArchiveEntryId -cmatch '^SIM-[A-Z0-9-]{1,64}$'){
                    $archiveId=[string]$destinationMatches[0].ArchiveEntryId
                    if(-not $destSeen.Add($archiveId)){throw 'DuplicateDestinationIdentity'}
                    $disposition='MovedObserved'
                }
            }
        }
        switch($disposition){'MovedObserved'{$moved++};'NotMovedObserved'{$notMoved++};default{$unknown++}}
        [void]$rows.Add([pscustomobject][ordered]@{EntryId=$id;Disposition=$disposition;ArchiveEntryId=$archiveId})
    }
    [pscustomobject][ordered]@{MovedObserved=$moved;NotMovedObserved=$notMoved;Unknown=$unknown;Rows=$rows.ToArray()}
}
function Get-Fast2aJournalState {
    param([string]$Directory)
    $p=Read-Fast2aRecord (Join-Path $Directory 'plan.synthetic.json')
    $plan=$p.Record
    if($plan.Schema -cne 'OPA.Fast2a.SyntheticPlan.1' -or $plan.BatchId -cnotmatch '^[a-f0-9]{32}$' -or @($plan.Groups).Count -gt 500){throw 'SyntheticPlanSchema'}
    $claimed=0;$closed=0;$unknown=0;$moved=0;$notMoved=0;$unclaimed=0;$next='';$blocked=$false
    $expected=@{'plan.synthetic.json'=$true}
    $gids=@{};$allIds=@{};$allCorrelation=@{}
    foreach($g in @($plan.Groups)){
        if($g.GroupId -cnotmatch '^G[0-9]{4}$' -or $gids.ContainsKey([string]$g.GroupId) -or @($g.Items).Count -lt 1 -or @($g.Items).Count -gt $plan.GroupSize){throw 'InvalidSyntheticGroup'}
        $gids[[string]$g.GroupId]=$true
        foreach($key in @('SourceStore','SourceFolder','DestinationStore','DestinationFolder')){Assert-Fast2aToken ([string]$g.$key)}
        if($g.SourceStore -ceq $g.DestinationStore -and $g.SourceFolder -ceq $g.DestinationFolder){throw 'SameFolder'}
        foreach($item in @($g.Items)){
            Assert-Fast2aToken $item.EntryId;Assert-Fast2aToken $item.CorrelationId
            if($allIds.ContainsKey([string]$item.EntryId) -or $allCorrelation.ContainsKey([string]$item.CorrelationId)){throw 'DuplicateSyntheticIdentity'}
            $allIds[[string]$item.EntryId]=$true;$allCorrelation[[string]$item.CorrelationId]=$true
        }
        $intentName=$g.GroupId+'.intent.synthetic.json';$outcomeName=$g.GroupId+'.outcome.synthetic.json'
        $expected[$intentName]=$true;$expected[$outcomeName]=$true
        $ip=Join-Path $Directory $intentName;$op=Join-Path $Directory $outcomeName
        if(-not [IO.File]::Exists($ip)){
            if([IO.File]::Exists($op)){throw 'OutcomeWithoutIntent'}
            $unclaimed++;if(-not $next){$next=$g.GroupId};$blocked=$true;continue
        }
        if($blocked){throw 'OutOfOrderClaim'}
        $intent=Read-Fast2aRecord $ip
        if($intent.Record.Schema -cne 'OPA.Fast2a.SyntheticIntent.1' -or $intent.Record.PlanSha256 -cne $p.Sha256 -or $intent.Record.BatchId -cne $plan.BatchId -or $intent.Record.GroupId -cne $g.GroupId){throw 'IntentScopeMismatch'}
        $claimed++
        if(-not [IO.File]::Exists($op)){$unknown+=@($g.Items).Count;$blocked=$true;continue}
        $out=Read-Fast2aRecord $op
        if($out.Record.Schema -cne 'OPA.Fast2a.SyntheticOutcome.1' -or $out.Record.IntentSha256 -cne $intent.Sha256 -or $out.Record.BatchId -cne $plan.BatchId -or $out.Record.GroupId -cne $g.GroupId){throw 'OutcomeScopeMismatch'}
        $seen=@{};$dest=@{};$u=0;$m=0;$n=0
        $ids=@($g.Items | ForEach-Object {$_.EntryId})
        foreach($row in @($out.Record.Rows)){
            $id=[string]$row.EntryId
            if($id -cnotin $ids -or $seen.ContainsKey($id)){throw 'OutcomeIdentityMismatch'}
            $seen[$id]=$true
            switch -CaseSensitive ($row.Disposition){
                'MovedObserved' {Assert-Fast2aToken $row.ArchiveEntryId;if($dest.ContainsKey([string]$row.ArchiveEntryId)){throw 'DuplicateDestinationIdentity'};$dest[[string]$row.ArchiveEntryId]=$true;$m++}
                'NotMovedObserved' {if($row.ArchiveEntryId){throw 'InvalidOutcomeArchiveId'};$n++}
                'Unknown' {if($row.ArchiveEntryId){throw 'InvalidOutcomeArchiveId'};$u++}
                default {throw 'InvalidSyntheticDisposition'}
            }
        }
        if($seen.Count -ne $ids.Count -or $out.Record.MovedObserved -ne $m -or $out.Record.NotMovedObserved -ne $n -or $out.Record.Unknown -ne $u){throw 'OutcomeCountMismatch'}
        $moved+=$m;$notMoved+=$n;$unknown+=$u
        if($u -gt 0){$blocked=$true}else{$closed++}
    }
    if($allIds.Count -ne $plan.Selected -or $allIds.Count -gt $plan.BatchSize){throw 'SyntheticPlanCount'}
    foreach($file in @(Get-ChildItem -LiteralPath $Directory -Force)){
        if($file.PSIsContainer -or -not $expected.ContainsKey($file.Name) -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'UnknownSyntheticJournalEntry'}
    }
    $status=if($unknown -gt 0){'RecoveryRequired'}elseif($unclaimed -gt 0){'ReadyForNextSyntheticGroup'}else{'SyntheticPlanComplete'}
    [pscustomobject]@{Status=$status;ClaimedGroups=$claimed;ClosedGroups=$closed;UnclaimedGroups=$unclaimed;MovedObserved=$moved;NotMovedObserved=$notMoved;Unknown=$unknown;NextGroup=$(if($unknown -eq 0){$next}else{''});AutomaticRetryAllowed=$false;WriterPermit=$false;MoveInvocations=0;ProductionReady=$false}
}
function Start-Fast2aSyntheticGroup {
    param([string]$Directory,[string]$GroupId)
    $state=Get-Fast2aJournalState $Directory
    if($state.Status -cne 'ReadyForNextSyntheticGroup' -or $state.NextGroup -cne $GroupId){throw 'SyntheticClaimNotAllowed'}
    $p=Read-Fast2aRecord (Join-Path $Directory 'plan.synthetic.json')
    $intent=[ordered]@{Schema='OPA.Fast2a.SyntheticIntent.1';BatchId=$p.Record.BatchId;PlanSha256=$p.Sha256;GroupId=$GroupId;Utc=[datetime]::UtcNow.ToString('o')}
    Write-Fast2aRecord -Path (Join-Path $Directory ($GroupId+'.intent.synthetic.json')) -Record $intent
}
function Complete-Fast2aSyntheticGroup {
    param([string]$Directory,[string]$GroupId,[int]$ProviderHResult,[AllowEmptyCollection()][object[]]$Observations)
    $p=Read-Fast2aRecord (Join-Path $Directory 'plan.synthetic.json')
    $groups=@($p.Record.Groups | Where-Object {$_.GroupId -ceq $GroupId})
    if($groups.Count -ne 1){throw 'SyntheticGroupMissing'}
    $state=Get-Fast2aJournalState $Directory
    if($state.Status -cne 'RecoveryRequired'){throw 'SyntheticIntentRequired'}
    $intent=Read-Fast2aRecord (Join-Path $Directory ($GroupId+'.intent.synthetic.json'))
    $r=Compare-Fast2aObservations -Group $groups[0] -Observations $Observations
    # HRESULT is diagnostic; only independent observation determines disposition.
    $out=[ordered]@{Schema='OPA.Fast2a.SyntheticOutcome.1';BatchId=$p.Record.BatchId;GroupId=$GroupId;IntentSha256=$intent.Sha256;ProviderHResult=$ProviderHResult;MovedObserved=$r.MovedObserved;NotMovedObserved=$r.NotMovedObserved;Unknown=$r.Unknown;Rows=$r.Rows}
    Write-Fast2aRecord -Path (Join-Path $Directory ($GroupId+'.outcome.synthetic.json')) -Record $out
}
