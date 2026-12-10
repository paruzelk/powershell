#requires -Version 5.1
[CmdletBinding()]param(
    [Parameter(Mandatory=$true)][string]$PilotRoot,
    [ValidateRange(1,10)][int]$GroupSize=10,
    [ValidateRange(1,5)][int]$MaxGroups=2,
    [ValidateRange(10,300)][int]$TimeoutSeconds=120,
    [switch]$Execute,
    [switch]$ConfirmIsolatedProfile,
    [switch]$AcceptReducedVerification,
    [switch]$InterruptAfterMove
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast3bLedger.ps1')
function Release-Com($obj){if($null -ne $obj -and [Runtime.InteropServices.Marshal]::IsComObject($obj)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($obj)}}
function Get-PilotChild($Parent,[string]$Name){
    $children=$Parent.Folders;$selected=$null;$count=0
    try{
        for($i=1;$i -le $children.Count;$i++){
            $child=$children.Item($i)
            if([string]$child.Name -ceq $Name){$count++;if($count -eq 1){$selected=$child}else{Release-Com $child}}else{Release-Com $child}
        }
        if($count -ne 1){Release-Com $selected;throw 'PilotExactFolderRequired'}
        return $selected
    }finally{Release-Com $children}
}
function Get-PilotContext([string]$Source,[string]$Destination){
    if([Threading.Thread]::CurrentThread.GetApartmentState().ToString() -ne 'STA' -or -not [Environment]::UserInteractive){throw 'PilotInteractiveSTA'}
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $processes=@(Get-Process OUTLOOK -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session)
    if($processes.Count -ne 1 -or $session -eq 0){throw 'PilotExistingOutlook'}
    $p=$processes[0];$app=$null;$ns=$null;$stores=$null;$sourceStore=$null;$destStore=$null;$sr=$null;$dr=$null;$sf=$null;$dy=$null;$dq=$null;$df=$null
    try{
        $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application');$ns=$app.Session
        if([string]$ns.CurrentProfileName -cne 'OPA-FAST2C'){throw 'PilotSeparateProfileRequired'}
        $stores=$ns.Stores;$sc=0;$dc=0
        for($i=1;$i -le $stores.Count;$i++){
            $st=$stores.Item($i);$path=[string]$st.FilePath
            if($path -ieq $Source){$sc++;if($sc -eq 1){$sourceStore=$st}else{Release-Com $st}}
            elseif($path -ieq $Destination){$dc++;if($dc -eq 1){$destStore=$st}else{Release-Com $st}}
            else{Release-Com $st}
        }
        if($sc -ne 1 -or $dc -ne 1 -or [string]$sourceStore.StoreID -ieq [string]$destStore.StoreID){throw 'PilotDistinctAttachedStores'}
        $accounts=$ns.Accounts
        try{
            # Neither experimental PST may be a delivery store. In particular,
            # legacy Safe cannot select the standalone source as its POP3 store.
            for($i=1;$i -le $accounts.Count;$i++){
                $acc=$null;$delivery=$null
                try{$acc=$accounts.Item($i);$delivery=$acc.DeliveryStore
                    if($null -ne $delivery -and [string]$delivery.StoreID -in @([string]$sourceStore.StoreID,[string]$destStore.StoreID)){throw 'PilotDeliveryStoreForbidden'}
                }finally{Release-Com $delivery;Release-Com $acc}
            }
        }finally{Release-Com $accounts}
        $sr=$sourceStore.GetRootFolder();$dr=$destStore.GetRootFolder()
        $sf=Get-PilotChild $sr $SourceFolderName
        $dy=Get-PilotChild $dr ('{0:D4}' -f $Year)
        $dq=Get-PilotChild $dy ('Q'+$Quarter)
        $df=Get-PilotChild $dq $SourceFolderName
        if([int]$sf.DefaultItemType -ne 0 -or [int]$df.DefaultItemType -ne 0 -or [string]$sf.StoreID -ine [string]$sourceStore.StoreID -or [string]$df.StoreID -ine [string]$destStore.StoreID){throw 'PilotFolderIdentity'}
        $profileHex=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
        $r=[pscustomobject][ordered]@{Pid=$p.Id;Start=$p.StartTime.ToUniversalTime().ToFileTimeUtc();Store=[string]$sourceStore.StoreID;Root=[string]$sr.EntryID;ProfileHex=$profileHex;SourceFolder=[string]$sf.EntryID;DestinationStore=[string]$destStore.StoreID;DestinationRoot=[string]$dr.EntryID;DestinationFolder=[string]$df.EntryID}
        foreach($key in @('Store','Root','ProfileHex','SourceFolder','DestinationStore','DestinationRoot','DestinationFolder')){Assert-Fast2cHex $r.$key}
        return $r
    }finally{foreach($obj in @($df,$dq,$dy,$sf,$dr,$sr,$destStore,$sourceStore,$stores,$ns,$app)){Release-Com $obj}}
}

function Open-Fast3bBinary([string]$Name){
    $path=Get-Fast2cLocalPath (Join-Path $PSScriptRoot $Name)
    $pattern='^[a-fA-F0-9]{64}  '+[regex]::Escape($Name)+'$'
    $lines=@(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SHA256SUMS.txt') | Where-Object {$_ -match $pattern})
    if($lines.Count -ne 1){throw 'GroupBinaryManifest'}
    $h=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=([BitConverter]::ToString($sha.ComputeHash($h))).Replace('-','')}finally{$sha.Dispose()}
        if($actual -ine ($lines[0] -split ' ')[0]){throw 'GroupBinaryHash'}
        [pscustomobject]@{Path=$path;Lease=$h}
    }catch{$h.Dispose();throw}
}
function Read-Fast3bLive($Intent,[int]$Limit){
    $current=Get-PilotContext $source $destination
    Assert-Fast3aContextEqual $Intent.Context $current -AllowNewProcess
    $nonce=[guid]::NewGuid().ToString('N')
    $request=New-Fast3aRequest -Intent $Intent -Context $current -Limit $Limit -Nonce $nonce
    $read=Invoke-Fast2cNative $observer.Path '--observe' $request $TimeoutSeconds
    if($read.ExitCode -ne 0){throw 'GroupObservationUnavailable'}
    $obs=ConvertFrom-Fast2cObservation $read.Output $nonce @($Intent.Items)
    Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
    Assert-Fast3aObservation $obs @($Intent.Items)
    return $obs
}
$root=$null;$snapshot=$null;$lease=$null;$backupLease=$null;$observer=$null;$writer=$null;$guard=$null;$ledger=$null
$status='Blocked';$reason='GroupPreflight';$stage='Preflight';$newGroups=0;$newMoved=0;$recovered=0;$recoveredMoved=0;$calls=0;$callsUnknown=$false;$seedWritten=$false;$snapshotUnchanged=$false;$simulated=$false
try{
    if($Execute -and (-not $ConfirmIsolatedProfile -or -not $AcceptReducedVerification)){throw 'GroupExplicitConsent'}
    if($InterruptAfterMove -and -not $Execute){throw 'GroupInterruptNeedsExecute'}
    $root=Get-Fast2cLocalPath $PilotRoot $true
    if([IO.Path]::GetFileName($root) -cnotmatch '^OPA-FAST2C-[a-f0-9]{32}$'){throw 'PilotRootName'}
    if(Test-Path -LiteralPath (Join-Path $root 'OutlookPOP3Archive-Transactions')){throw 'GroupSafeHistory'}
    $leasePath=Get-Fast2cLocalPath (Join-Path $root 'Fast2c.pilot.lease')
    $lease=[IO.FileStream]::new($leasePath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
    $snapshot=Read-Fast3aSnapshot $root
    $state=Get-Fast3aJournalState -Records $snapshot.Records -Root $root
    if($state.JournalStatus -cne 'RecordedComplete'){throw 'GroupRequiresCompletedOriginalPilot'}
    $backup=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.backup.pst')
    $backupLease=[IO.FileStream]::new($backup,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    if($backupLease.Length -ne $state.Backup.Length){throw 'GroupBackupLength'}
    $dir=Join-Path $root 'Fast3b'
    $stage='ReplayLedger'
    if(Test-Path -LiteralPath $dir){$ledger=Get-Fast3bLedger $dir $snapshot $state}
    $status=if($null -eq $ledger){'ContinuationNotInitialized'}elseif($ledger.Terminal){'ContinuationHeld'}elseif($null -ne $ledger.Pending){'PendingGroup'}else{'ContinuationReady'}
    $reason='RecordedEvidenceOnly'
    if($Execute){
        $stage='LivePreflight'
        $source=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.pst')
        $destination=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-destination.pst')
        $Year=[int]$state.Intent.Year;$Quarter=[int]$state.Intent.Quarter;$SourceFolderName=[string]$state.Intent.SourceFolderName
        Assert-Fast3aContextEqual $state.Intent.Context (Get-PilotContext $source $destination) -AllowNewProcess
        $observer=Open-Fast3bBinary 'OPAFast3aObserver.exe'
        $writer=Open-Fast3bBinary 'OPAFast3bWriter.exe'
        if($null -eq $ledger){
            $stage='Seed'
            $initial=Read-Fast3bLive $state.Intent $state.OriginalLimit
            $comparison=Compare-Fast3aRecovery $state $initial
            if(-not $comparison.HistoricalOutcomeMatched -or $comparison.Unknown -ne 0 -or $comparison.NotMovedObserved -ne 0 -or $initial.DestinationRowsAfter -ne $state.RecordedObservation.DestinationRowsAfter){throw 'GroupSeedLiveMismatch'}
            if(-not (Test-Path -LiteralPath $dir)){[void][IO.Directory]::CreateDirectory($dir)}
            $dir=Get-Fast2cLocalPath $dir $true
            if(@(Get-ChildItem -LiteralPath $dir -Force).Count){throw 'GroupSeedDirectoryNotEmpty'}
            $hashes=[ordered]@{};foreach($name in @('backup','owner','intent','return','outcome')){$hashes[$name]=$snapshot.Hashes[$name]}
            [void](Write-Fast3bRecord (Join-Path $dir 'Seed.json') ([ordered]@{Schema='OPA.Fast3b.Seed.1';OriginalNonce=$state.Intent.Nonce;OriginalHashes=$hashes;Observation=$initial;Utc=[datetime]::UtcNow.ToString('o')}))
            $seedWritten=$true;$ledger=Get-Fast3bLedger $dir $snapshot $state
        }
        if($ledger.Terminal){$status='ContinuationHeld';$reason='PreviousGroupNotFullyMoved'}
        else{
            if($null -ne $ledger.Pending){
                $stage='RecoverPending'
                $pending=$ledger.Pending;$returned=$ledger.Returned;$sequence=[int]$pending.Record.Sequence
                $guard=Open-Fast3bRecoveryGuard (Get-Fast3bPath $dir $sequence 'started')
                try{
                    $observation=Read-Fast3bLive $pending.Record $pending.Record.Limit
                    if($observation.DestinationRowsAfter -ne $ledger.DestinationRows+$observation.MovedObserved){throw 'GroupDestinationCountChanged'}
                    $record=New-Fast3bReceipt $pending $returned $observation 'Recovery'
                    # Validate serialized record before authorizing any next group.
                    $receipt=Write-Fast3bRecord (Get-Fast3bPath $dir $sequence 'receipt') $record
                    Assert-Fast3bReceipt $receipt.Record $pending.Record $pending.Hash $returned $ledger.DestinationRows
                    Add-Fast3bCompleted $ledger $pending $receipt
                    $recovered++;$recoveredMoved+=$observation.MovedObserved
                }finally{$guard.Dispose();$guard=$null}
            }elseif($null -ne $ledger.LastReceipt){
                $stage='ReobserveTail'
                $last=Read-Fast3bLive $ledger.LastIntent.Record $ledger.LastIntent.Record.Limit
                Assert-Fast3aObservation $last @($ledger.LastIntent.Record.Items)
                $prior=$ledger.LastReceipt.Record.Observation
                if($last.DestinationRowsAfter -ne $prior.DestinationRowsAfter){throw 'GroupTailDestinationChanged'}
                for($i=0;$i -lt $prior.Rows.Count;$i++){
                    if($last.Rows[$i].Disposition -cne $prior.Rows[$i].Disposition -or $last.Rows[$i].ArchiveEntryId -cne $prior.Rows[$i].ArchiveEntryId){throw 'GroupTailChanged'}
                }
            }elseif(-not $seedWritten){
                $stage='ReobserveSeed'
                $check=Read-Fast3bLive $state.Intent $state.OriginalLimit
                $compare=Compare-Fast3aRecovery $state $check
                if(-not $compare.HistoricalOutcomeMatched -or $check.DestinationRowsAfter -ne $ledger.DestinationRows){throw 'GroupSeedLiveMismatch'}
            }
            $status='GroupLimitReached';$reason='BoundedContinuation'
            for($index=0;$index -lt $MaxGroups;$index++){
                if($ledger.Terminal){$status='ContinuationHeld';$reason='PreviousGroupNotFullyMoved';break}
                $sequence=$ledger.Completed+1
                if($sequence -gt 1000){throw 'GroupLedgerLimit'}
                $stage='Plan'
                $current=Get-PilotContext $source $destination
                Assert-Fast3aContextEqual $state.Intent.Context $current -AllowNewProcess
                $nonce=[guid]::NewGuid().ToString('N')
                $empty=[pscustomobject]@{LowerFileTime=$state.Intent.LowerFileTime;UpperFileTime=$state.Intent.UpperFileTime;Items=@()}
                $withCount=New-Fast3aRequest -Intent $empty -Context $current -Limit $GroupSize -Nonce $nonce
                # The original protocol plan request ends at Limit, without item count.
                $request=$withCount.Substring(0,$withCount.Length-2)
                $plan=Invoke-Fast2cNative $writer.Path '--plan' $request $TimeoutSeconds
                if($plan.ExitCode -ne 0){throw 'GroupNativePlanBlocked'}
                $items=@(ConvertFrom-Fast2cPlan $plan.Output $nonce $GroupSize $state.Intent.LowerFileTime $state.Intent.UpperFileTime)
                if($items.Count -eq 0){$status='NoEligibleContinuationMessages';$reason='EmptyPlan';break}
                Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
                $claim=[pscustomobject][ordered]@{Schema='OPA.Fast3b.Intent.1';Sequence=$sequence;PreviousHash=$ledger.PreviousHash;Nonce=$nonce;Context=$current;
                    LowerFileTime=$state.Intent.LowerFileTime;UpperFileTime=$state.Intent.UpperFileTime;Limit=$GroupSize;Items=$items;RequestSha256='';Utc=[datetime]::UtcNow.ToString('o')}
                $planned=New-Fast3aRequest -Intent $claim -Context $current -Limit $GroupSize -Nonce $nonce
                $claim.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($planned))
                [void](Assert-Fast3bGroupIntent $claim $state $sequence $ledger.PreviousHash $ledger.Keys)
                $stage='DurableIntent'
                $intent=Write-Fast3bRecord (Get-Fast3bPath $dir $sequence 'intent') $claim
                $ledger.Pending=$intent
                $gp=Get-Fast3bPath $dir $sequence 'started'
                $arg=Get-Fast3bGuardArgument $gp
                $stage='NativeMove'
                $callsUnknown=$true
                $ret=Invoke-Fast2cNative $writer.Path ("--move "+$arg) $planned $TimeoutSeconds
                if($ret.ExitCode -ne 0 -or $ret.Output.Trim() -cnotmatch ('^OPA-FAST2C/1 '+$nonce+' Returned ([0-9]{1,10}) 1$')){throw 'GroupNativeOutcomeUnknown'}
                $hr=[uint32]$Matches[1];$calls++;$callsUnknown=$false
                if($InterruptAfterMove){$status='SimulatedControllerInterruption';$reason='AfterNativeReturnBeforeDurableReturn';$simulated=$true;break}
                $stage='DurableReturn'
                $returned=Write-Fast3bRecord (Get-Fast3bPath $dir $sequence 'return') ([ordered]@{Schema='OPA.Fast3b.Return.1';Sequence=$sequence;Nonce=$nonce;IntentHash=$intent.Hash;ProviderHResult=$hr;MoveInvocations=1;Utc=[datetime]::UtcNow.ToString('o')})
                $ledger.Returned=$returned
                $stage='IndependentReadback'
                $guard=Open-Fast3bRecoveryGuard $gp
                try{
                    $observation=Read-Fast3bLive $intent.Record $GroupSize
                    if($observation.DestinationRowsAfter -ne $ledger.DestinationRows+$observation.MovedObserved){throw 'GroupDestinationCountChanged'}
                    $receipt=Write-Fast3bRecord (Get-Fast3bPath $dir $sequence 'receipt') (New-Fast3bReceipt $intent $returned $observation 'Normal')
                    Assert-Fast3bReceipt $receipt.Record $intent.Record $intent.Hash $returned $ledger.DestinationRows
                    Add-Fast3bCompleted $ledger $intent $receipt
                    $newGroups++;$newMoved+=$observation.MovedObserved
                }finally{$guard.Dispose();$guard=$null}
                if($ledger.Terminal){$status='ContinuationHeld';$reason='GroupNotFullyMoved';break}
            }
        }
    }
    $snapshotUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root
    if(-not $snapshotUnchanged){throw 'GroupOriginalEvidenceChanged'}
    $stage='Completed'
}catch{
    $status=if($null -ne $ledger -and $null -ne $ledger.Pending){'RecoveryRequired'}else{'Blocked'}
    $reason='GroupFailure';if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
    if($null -ne $snapshot){try{$snapshotUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root}catch{$snapshotUnchanged=$false}}
}finally{
    if($guard){$guard.Dispose()};if($writer){$writer.Lease.Dispose()};if($observer){$observer.Lease.Dispose()}
    if($backupLease){$backupLease.Dispose()};Close-Fast3aSnapshot $snapshot;if($lease){$lease.Dispose()}
}
[pscustomobject][ordered]@{Schema='OPA.Fast3b.Continuation.1';Status=$status;Reason=$reason;Stage=$stage;OriginalSnapshotUnchanged=$snapshotUnchanged;SeedWritten=$seedWritten;
    GroupsCompletedThisRun=$newGroups;MovedObservedThisRun=$newMoved;GroupsRecoveredThisRun=$recovered;RecoveredMovedObserved=$recoveredMoved;
    GroupsCompletedTotal=$(if($ledger){$ledger.Completed}else{0});MovedObservedTotal=$(if($ledger){$ledger.Moved}else{0});
    PendingGroup=$(if($ledger -and $ledger.Pending){$ledger.Pending.Record.Sequence}else{$null});MoveInvocations=$(if($callsUnknown){$null}else{$calls});KnownMoveInvocations=$calls;
    SimulatedInterruption=$simulated;BackupHashRecomputed=$false;AutomaticRetryAllowed=$false;SafeVerified=$false;PersistentLegacyWriterFenceProven=$false;ProductionReady=$false}
