#requires -Version 5.1
# Read-only FAST2c evidence replay, not authentication against malicious changes.
. (Join-Path $PSScriptRoot 'Fast2cCommon.ps1')
function Read-Fast3aSnapshot {
    param([string]$Root)
    $records=@{};$hashes=@{};$handles=[Collections.Generic.List[IDisposable]]::new()
    try{
        foreach($name in @('backup','owner','intent','return','outcome')){
            $path=Join-Path $Root ('Fast2c.'+$name+'.json')
            if(-not (Test-Path -LiteralPath $path)){continue}
            $path=Get-Fast2cLocalPath $path
            $stream=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
            [void]$handles.Add($stream)
            if($stream.Length -le 0 -or $stream.Length -gt 4MB){throw 'RecoveryEvidenceLength'}
            $memory=[IO.MemoryStream]::new()
            try{$stream.CopyTo($memory);$bytes=$memory.ToArray()}finally{$memory.Dispose()}
            if($bytes.Length -eq 0 -or $bytes[$bytes.Length-1] -ne 10){throw 'RecoveryTornEvidence'}
            $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
            $record=ConvertFrom-Json -InputObject $text -ErrorAction Stop
            if($null -eq $record -or $record -isnot [pscustomobject]){throw 'RecoveryRecordType'}
            $records[$name]=$record;$hashes[$name]=Get-Fast2cHash $bytes
        }
        [pscustomobject]@{Records=$records;Hashes=$hashes;Handles=$handles}
    }catch{foreach($h in $handles){$h.Dispose()};throw}
}
function Close-Fast3aSnapshot($Snapshot){if($null -ne $Snapshot){foreach($handle in $Snapshot.Handles){$handle.Dispose()}}}
function Test-Fast3aSnapshotUnchanged($Snapshot,[string]$Root){
    foreach($name in @('backup','owner','intent','return','outcome')){
        $path=Join-Path $Root ('Fast2c.'+$name+'.json')
        if((Test-Path -LiteralPath $path) -ne $Snapshot.Hashes.ContainsKey($name)){return $false}
        if($Snapshot.Hashes.ContainsKey($name)){
            [void](Get-Fast2cLocalPath $path)
            if((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne $Snapshot.Hashes[$name]){return $false}
        }
    }
    return $true
}
function ConvertTo-Fast3aInteger($Value,[long]$Min,[long]$Max){
    if($Value -isnot [int] -and $Value -isnot [long] -and $Value -isnot [uint32] -and $Value -isnot [uint64]){throw 'RecoveryIntegerType'}
    if($Value -lt $Min -or $Value -gt $Max){throw 'RecoveryIntegerBounds'}
    return [long]$Value
}
function Assert-Fast3aContext($Context){
    if($null -eq $Context){throw 'RecoveryContextMissing'}
    [void](ConvertTo-Fast3aInteger $Context.Pid 1 4294967295)
    [void](ConvertTo-Fast3aInteger $Context.Start 1 2650467743999999999)
    foreach($key in @('Store','Root','ProfileHex','SourceFolder','DestinationStore','DestinationRoot','DestinationFolder')){
        if($Context.$key -isnot [string]){throw 'RecoveryContextType'}
        Assert-Fast2cHex $Context.$key
    }
    $profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
    if($Context.ProfileHex -cne $profile -or $Context.Store -ieq $Context.DestinationStore){throw 'RecoveryContextScope'}
}
function Assert-Fast3aContextEqual($Expected,$Actual,[switch]$AllowNewProcess){
    Assert-Fast3aContext $Expected;Assert-Fast3aContext $Actual
    foreach($key in @('Pid','Start','Store','Root','ProfileHex','SourceFolder','DestinationStore','DestinationRoot','DestinationFolder')){
        if($AllowNewProcess -and $key -in @('Pid','Start')){continue}
        if([string]$Expected.$key -cne [string]$Actual.$key){throw 'RecoveryContextChanged'}
    }
}
function New-Fast3aRequest {
    param($Intent,$Context,[ValidateRange(1,10)][int]$Limit,[string]$Nonce)
    $lines=[Collections.Generic.List[string]]::new()
    foreach($part in @('OPA-FAST2C/1',$Nonce,[string]$Context.Pid,[string]$Context.Start,$Context.Store,$Context.Root,$Context.ProfileHex,$Context.SourceFolder,$Context.DestinationStore,$Context.DestinationRoot,$Context.DestinationFolder,[string]$Intent.LowerFileTime,[string]$Intent.UpperFileTime,[string]$Limit,[string]@($Intent.Items).Count)){
        [void]$lines.Add([string]$part)
    }
    foreach($item in @($Intent.Items)){foreach($part in @($item.EntryId,$item.SearchKey,[string]$item.DateFileTime)){[void]$lines.Add([string]$part)}}
    return (($lines -join [string][char]10)+[char]10)
}
function Assert-Fast3aObservation {
    param($Observation,[object[]]$Items)
    if($null -eq $Observation){throw 'RecoveryObservationMissing'}
    $m=ConvertTo-Fast3aInteger $Observation.MovedObserved 0 $Items.Count
    $n=ConvertTo-Fast3aInteger $Observation.NotMovedObserved 0 $Items.Count
    $u=ConvertTo-Fast3aInteger $Observation.Unknown 0 $Items.Count
    $s=ConvertTo-Fast3aInteger $Observation.SourceRowsAfter 0 250000
    $d=ConvertTo-Fast3aInteger $Observation.DestinationRowsAfter 0 250000
    $rows=@($Observation.Rows)
    if($m+$n+$u -ne $Items.Count -or $rows.Count -ne $Items.Count -or $m -gt $d -or $n -gt $s){throw 'RecoveryObservationCount'}
    $dest=@{};$mc=0;$nc=0;$uc=0
    for($i=0;$i -lt $Items.Count;$i++){
        $row=$rows[$i];$item=$Items[$i]
        if($row.EntryId -cne $item.EntryId -or $row.SearchKey -cne $item.SearchKey -or $row.ArchiveEntryId -isnot [string]){throw 'RecoveryObservationIdentity'}
        switch -CaseSensitive ($row.Disposition){
            'MovedObserved'{Assert-Fast2cHex $row.ArchiveEntryId;if($dest.ContainsKey($row.ArchiveEntryId)){throw 'RecoveryDuplicateDestination'};$dest[$row.ArchiveEntryId]=$true;$mc++}
            'NotMovedObserved'{if($row.ArchiveEntryId){throw 'RecoveryUnexpectedArchiveId'};$nc++}
            'Unknown'{if($row.ArchiveEntryId){throw 'RecoveryUnexpectedArchiveId'};$uc++}
            default{throw 'RecoveryDisposition'}
        }
    }
    if($mc -ne $m -or $nc -ne $n -or $uc -ne $u){throw 'RecoveryObservationCount'}
}
function Assert-Fast3aRecordedPath {
    param($Value,[string]$Root,[string]$ExpectedName)
    if($Value -isnot [string] -or $Value -notmatch '^[A-Za-z]:\\' -or [IO.Path]::GetFileName($Value) -ine $ExpectedName){throw 'RecoveryOwnerPath'}
    $recordedParent=Get-Fast2cLocalPath ([IO.Path]::GetDirectoryName($Value)) $true
    $expectedParent=Get-Fast2cLocalPath $Root $true
    if($recordedParent -ine $expectedParent){throw 'RecoveryOwnerPath'}
}
function Get-Fast3aJournalState {
    param([hashtable]$Records,[string]$Root)
    if(-not $Records.ContainsKey('backup')){throw 'RecoveryBackupManifestMissing'}
    $backup=$Records['backup']
    if($backup.Schema -cne 'OPA.Fast2c.Backup.1' -or $backup.SourceName -cne 'Fast2c-source.pst' -or $backup.BackupName -cne 'Fast2c-source.backup.pst' -or $backup.OriginalSha256 -cnotmatch '^[0-9A-Fa-f]{64}$'){throw 'RecoveryBackupManifest'}
    [void](ConvertTo-Fast3aInteger $backup.Length 1 ([long]::MaxValue))
    $hasOwner=$Records.ContainsKey('owner');$hasIntent=$Records.ContainsKey('intent');$hasReturn=$Records.ContainsKey('return');$hasOutcome=$Records.ContainsKey('outcome')
    $state=[pscustomobject]@{JournalStatus='NoClaim';OwnerPresent=$hasOwner;IntentPresent=$hasIntent;ReturnPresent=$hasReturn;OutcomePresent=$hasOutcome;RequestHashMatched=$false;OriginalLimit=$null;HistoricalMoveInvocations=$null;HistoricalProviderHResult=$null;RecordedObservation=$null;Intent=$null;Owner=$null;Backup=$backup;Planned=0}
    if(-not $hasOwner){
        if($hasIntent -or $hasReturn -or $hasOutcome){throw 'RecoveryMissingOwner'}
        return $state
    }
    $owner=$Records['owner'];$state.Owner=$owner
    if($owner.Schema -cne 'OPA.Fast2c.Owner.1'){throw 'RecoveryOwnerSchema'}
    if($owner.Nonce -isnot [string] -or $owner.Nonce -cnotmatch '^[a-f0-9]{32}$'){throw 'RecoveryOwnerNonce'}
    if($owner.Profile -cne 'OPA-FAST2C'){throw 'RecoveryOwnerProfile'}
    Assert-Fast3aRecordedPath $owner.SourcePst $Root 'Fast2c-source.pst'
    Assert-Fast3aRecordedPath $owner.DestinationPst $Root 'Fast2c-destination.pst'
    if($owner.BackupSha256 -ine $backup.OriginalSha256){throw 'RecoveryOwnerBackupHash'}
    if($owner.ReducedVerificationAccepted -isnot [bool] -or -not $owner.ReducedVerificationAccepted){throw 'RecoveryOwnerConsent'}
    Assert-Fast3aContext $owner.Context
    if(-not $hasIntent){
        if($hasReturn -or $hasOutcome){throw 'RecoveryMissingIntent'}
        $state.JournalStatus='OwnerOnly';return $state
    }
    $intent=$Records['intent'];$state.Intent=$intent
    if($intent.Schema -cne 'OPA.Fast2c.Intent.1' -or $intent.Nonce -cne $owner.Nonce -or $intent.SourceFolderName -cnotin @('Inbox','Входящие') -or $intent.RequestSha256 -cnotmatch '^[0-9A-Fa-f]{64}$'){throw 'RecoveryIntentScope'}
    Assert-Fast3aContextEqual $owner.Context $intent.Context
    [void](ConvertTo-Fast3aInteger $intent.Year 2000 2099);[void](ConvertTo-Fast3aInteger $intent.Quarter 1 4)
    $lo=ConvertTo-Fast3aInteger $intent.LowerFileTime 1 915148800000000000
    $hi=ConvertTo-Fast3aInteger $intent.UpperFileTime 1 915148800000000000
    if($hi -le $lo -or $hi-$lo -gt [TimeSpan]::FromDays(93).Ticks){throw 'RecoveryDateWindow'}
    $items=@($intent.Items);$state.Planned=$items.Count
    if($items.Count -lt 1 -or $items.Count -gt 10){throw 'RecoveryPlanCount'}
    $ids=@{};$keys=@{}
    foreach($item in $items){
        if($item.EntryId -isnot [string] -or $item.SearchKey -isnot [string]){throw 'RecoveryPlanType'}
        Assert-Fast2cHex $item.EntryId;Assert-Fast2cHex $item.SearchKey
        [void](ConvertTo-Fast3aInteger $item.DateFileTime $lo ($hi-1))
        if($ids.ContainsKey($item.EntryId) -or $keys.ContainsKey($item.SearchKey)){throw 'RecoveryPlanDuplicate'}
        $ids[$item.EntryId]=$true;$keys[$item.SearchKey]=$true
    }
    # FAST2c omitted Limit as a separate journal field. Recover the exact
    # original request by testing the at-most-ten legal values against SHA256.
    $found=0
    for($limit=$items.Count;$limit -le 10;$limit++){
        $request=New-Fast3aRequest -Intent $intent -Context $intent.Context -Limit $limit -Nonce $intent.Nonce
        if((Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($request))) -ieq $intent.RequestSha256){$found++;$state.OriginalLimit=$limit}
    }
    if($found -ne 1){throw 'RecoveryRequestHashMismatch'}
    $state.RequestHashMatched=$true
    if($hasReturn){
        $ret=$Records['return']
        if($ret.Schema -cne 'OPA.Fast2c.Return.1' -or $ret.Nonce -cne $intent.Nonce){throw 'RecoveryReturnScope'}
        $state.HistoricalMoveInvocations=ConvertTo-Fast3aInteger $ret.MoveInvocations 1 1
        $state.HistoricalProviderHResult=ConvertTo-Fast3aInteger $ret.ProviderHResult 0 4294967295
    }
    if($hasOutcome){
        $out=$Records['outcome']
        if(-not $hasReturn){throw 'RecoveryOutcomeWithoutReturn'}
        if($out.Schema -cne 'OPA.Fast2c.Outcome.1' -or $out.Nonce -cne $intent.Nonce -or (ConvertTo-Fast3aInteger $out.ProviderHResult 0 4294967295) -ne $state.HistoricalProviderHResult){throw 'RecoveryOutcomeScope'}
        Assert-Fast3aObservation $out.Observation $items
        $state.RecordedObservation=$out.Observation
        $state.JournalStatus=if($out.Observation.Unknown -gt 0){'RecordedUnknown'}elseif($out.Observation.NotMovedObserved -gt 0){'RecordedPartial'}else{'RecordedComplete'}
    }elseif($hasReturn){$state.JournalStatus='ReturnWithoutOutcome'}else{$state.JournalStatus='IntentWithoutReturn'}
    return $state
}
function Compare-Fast3aRecovery {
    param($State,$LiveObservation)
    Assert-Fast3aObservation $LiveObservation @($State.Intent.Items)
    $changed=0
    if($State.OutcomePresent){
        for($i=0;$i -lt $State.Planned;$i++){
            $a=$State.RecordedObservation.Rows[$i];$b=$LiveObservation.Rows[$i]
            if($a.Disposition -cne $b.Disposition -or $a.ArchiveEntryId -cne $b.ArchiveEntryId){$changed++}
        }
    }
    # Never overwrite or reinterpret sealed historical outcomes. A discrepancy
    # could be a later user action. All new observations are diagnostic only.
    $status=if($changed -gt 0){'RecordedOutcomeChanged'}elseif($LiveObservation.Unknown -gt 0){'RecoveryRequired'}elseif($State.OutcomePresent){'RecordedOutcomeReobserved'}else{'RecoveryObservedNoOutcome'}
    [pscustomobject]@{Status=$status;RecordedOutcomeMismatches=$changed;MovedObserved=$LiveObservation.MovedObserved;NotMovedObserved=$LiveObservation.NotMovedObserved;Unknown=$LiveObservation.Unknown;HistoricalOutcomeMatched=($State.OutcomePresent -and $changed -eq 0)}
}
