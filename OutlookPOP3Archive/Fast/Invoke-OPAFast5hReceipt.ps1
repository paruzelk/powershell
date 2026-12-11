#requires -Version 5.1
[CmdletBinding()]param(
    [Parameter(Mandatory=$true)][string]$PilotRoot,
    [ValidateRange(1,4)][int]$GroupSize=3,
    [ValidateRange(10,300)][int]$TimeoutSeconds=120,
    [switch]$Execute,
    [switch]$ConfirmIsolatedProfile,
    [switch]$AcceptReducedVerification,
    [switch]$AcceptHostReceipt
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast5hReceipt.ps1')
$MaxGroups=2;$hostReceiptGroups=0;$independentReceiptGroups=0
$hostPlans=0;$independentPlanMatches=0;$hostPlanMs=0.0;$hostPlanMetrics=[Collections.Generic.List[object]]::new()
$hostGroups=[Collections.Generic.List[object]]::new()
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
function Write-Fast5TimedRecord([string]$Path,$Record){
    $watch=[Diagnostics.Stopwatch]::StartNew()
    try{return (Write-Fast5Record $Path $Record)}
    finally{$timingTotals.JournalMs+=$watch.Elapsed.TotalMilliseconds}
}
function Read-Fast3bLive($Intent,[int]$Limit){
    $current=Get-PilotContext $source $destination
    Assert-Fast3aContextEqual $Intent.Context $current -AllowNewProcess
    $nonce=[guid]::NewGuid().ToString('N')
    $request=New-Fast5Request -Intent $Intent -Context $current -Limit $Limit -Nonce $nonce
    $read=Invoke-Fast5bMeasuredNative $observer.Path '--observe' $request $TimeoutSeconds $stage $nativeMetrics
    if($read.ExitCode -ne 0){throw 'GroupObservationUnavailable'}
    $obs=ConvertFrom-Fast5Observation $read.Output $nonce @($Intent.Items)
    Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
    Assert-Fast3aObservation $obs @($Intent.Items)
    return $obs
}
$hostBinary=$null;$channel=$null;$hostPre=$null;$hostPost=$null;$hostShutdown=$null;$visibilityMatched=$false;$visibilityFailure=$null;$hostWatch=$null;$hostTotalMs=$null;$independentObservation=$null
$root=$null;$snapshot=$null;$lease=$null;$backupLease=$null;$observer=$null;$writer=$null;$guard=$null;$ledger=$null
$status='Blocked';$reason='GroupPreflight';$stage='Preflight';$newGroups=0;$newMoved=0;$recovered=0;$recoveredMoved=0;$calls=0;$callsUnknown=$false;$seedWritten=$false;$snapshotUnchanged=$false;$simulated=$false;$runId=[guid]::NewGuid().ToString('N');$lastStats=$null;$retryClaims=0;$policyWritten=$false;$failureType=$null;$combinedTailValidated=$false;$combinedPlans=0
$runWatch=[Diagnostics.Stopwatch]::StartNew();$phaseWatch=[Diagnostics.Stopwatch]::StartNew()
$nativeMetrics=[Collections.Generic.List[object]]::new();$timingTotals=[pscustomobject]@{ReplayMs=0.0;JournalMs=0.0;RequestBuildMs=0.0;PreflightMs=0.0}
try{
    if($Execute -and (-not $ConfirmIsolatedProfile -or -not $AcceptReducedVerification -or -not $AcceptHostReceipt)){throw 'Fast5hExplicitHostReceiptConsent'}
    # This experiment never recovers or upgrades a pending/older ledger.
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
    $phaseWatch.Restart()
    if(Test-Path -LiteralPath $dir){$ledger=Get-Fast5Ledger $dir $snapshot $state}
    $timingTotals.ReplayMs=$phaseWatch.Elapsed.TotalMilliseconds
    if($null -eq $ledger){throw 'Fast5RequiresExistingContinuation'}
    $status=if($null -eq $ledger){'ContinuationNotInitialized'}elseif($ledger.Terminal){'ContinuationHeld'}elseif($null -ne $ledger.Pending){'PendingGroup'}else{'ContinuationReady'}
    $reason='RecordedEvidenceOnly'
    if($Execute){
        $stage='LivePreflight'
        $phaseWatch.Restart()
        $source=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.pst')
        $destination=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-destination.pst')
        $Year=[int]$state.Intent.Year;$Quarter=[int]$state.Intent.Quarter;$SourceFolderName=[string]$state.Intent.SourceFolderName
        Assert-Fast3aContextEqual $state.Intent.Context (Get-PilotContext $source $destination) -AllowNewProcess
        $observer=Open-Fast3bBinary 'OPAFast5bObserver.exe'
        $writer=Open-Fast3bBinary 'OPAFast5bWriter.exe'
        $timingTotals.PreflightMs=$phaseWatch.Elapsed.TotalMilliseconds
        if(-not $ledger.Fast5Present -or $ledger.Terminal -or $null -ne $ledger.Pending){throw 'Fast5hSettledLedgerRequired'}
        $hostBinary=Open-Fast3bBinary 'OPAFast5dHost.exe'
        if($ledger.Terminal){$status='ContinuationHeld';$reason='PreviousGroupNotFullyMoved'}
        else{
            $status='GroupLimitReached';$reason='BoundedContinuation'
            for($index=0;$index -lt $MaxGroups;$index++){
                if($ledger.Terminal){$status='ContinuationHeld';$reason='PreviousGroupNotFullyMoved';break}
                $sequence=$ledger.Completed+1
                if($sequence -gt 1000){throw 'GroupLedgerLimit'}
                $hostPre=$null;$hostPost=$null;$independentObservation=$null;$visibilityMatched=$false;$groupAccepted=$false;$receiptSource='IndependentProcess'
                $stage='Plan'
                $current=Get-PilotContext $source $destination
                Assert-Fast3aContextEqual $state.Intent.Context $current -AllowNewProcess
                $nonce=[guid]::NewGuid().ToString('N')
                $empty=[pscustomobject]@{LowerFileTime=$state.Intent.LowerFileTime;UpperFileTime=$state.Intent.UpperFileTime;Items=@()}
                $phaseWatch.Restart()
                # Reobserve the previous durable tail and plan on every group.
                $needTail=$true
                if($needTail){
                    if($null -ne $ledger.LastReceipt){
                        $tailIntent=$ledger.LastIntent.Record;$expected=$ledger.LastReceipt.Record.Observation
                    }else{
                        $tailIntent=$state.Intent;$expected=$ledger.Seed.Record.Observation
                    }
                    $tailItems=@($tailIntent.Items)
                    $request=New-Fast5bTailRequest $empty $current $GroupSize $nonce $ledger $runId $tailItems
                    $mode='--plan-tail';$planPhase='PlanAndReobserveTail'
                }else{
                    $request=New-Fast5FilteredRequest $empty $current $GroupSize $nonce $ledger $runId
                    $mode='--plan-filtered';$planPhase='Plan'
                }
                $timingTotals.RequestBuildMs+=$phaseWatch.Elapsed.TotalMilliseconds
                if($null -eq $channel){
                    $hostWatch=[Diagnostics.Stopwatch]::StartNew()
                    $channel=Open-Fast5dChannel $hostBinary.Path $TimeoutSeconds
                }
                $plan=Invoke-Fast5dSample $channel $nonce Combined $request ($index+1)
                $hostPlans++;$hostPlanMs+=$plan.Metric.ProcessMs
                $hostPlanMetrics.Add($plan.Metric)
                # Context is rechecked even for an empty plan.
                Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
                if($needTail){
                    $selection=ConvertFrom-Fast5bTailPlan $plan.Output $nonce $GroupSize $state.Intent.LowerFileTime $state.Intent.UpperFileTime $tailItems
                    Assert-Fast5bTail $selection.Tail $expected $tailItems
                    if($null -eq $ledger.LastReceipt){
                        $compare=Compare-Fast3aRecovery $state $selection.Tail
                        if(-not $compare.HistoricalOutcomeMatched){throw 'GroupSeedLiveMismatch'}
                    }
                    $combinedTailValidated=$true;$combinedPlans++
                }else{
                    $selection=ConvertFrom-Fast5FilteredPlan $plan.Output $nonce $GroupSize $state.Intent.LowerFileTime $state.Intent.UpperFileTime
                }
                # One independent calibration on the identical request, before the first intent.
                if($index -eq 0){
                    $check=Invoke-Fast5bMeasuredNative $observer.Path '--plan-tail' $request $TimeoutSeconds 'IndependentPlanCalibration' $nativeMetrics
                    if($check.ExitCode -ne 0){throw 'Fast5gIndependentPlanBlocked'}
                    $reference=ConvertFrom-Fast5bTailPlan $check.Output $nonce $GroupSize $state.Intent.LowerFileTime $state.Intent.UpperFileTime $tailItems
                    Assert-Fast5gPlanMatch $selection $reference $tailItems
                    Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
                    $independentPlanMatches++
                }
                $items=@($selection.Items);$lastStats=$selection.Stats
                if($items.Count -eq 0){
                    # A terminal empty plan still retains its aggregate skip reasons
                    # in the returned result; nonempty plans persist them in Intent.
                    $status='NoEligibleContinuationMessages';$reason='EmptyFilteredPlan';break
                }
                $claim=[pscustomobject][ordered]@{Schema='OPA.Fast3b.Intent.1';Sequence=$sequence;PreviousHash=$ledger.PreviousHash;Nonce=$nonce;Context=$current;
                    LowerFileTime=$state.Intent.LowerFileTime;UpperFileTime=$state.Intent.UpperFileTime;Limit=$GroupSize;Items=$items;Policy='FAST5';PolicyHash=$ledger.Fast5PolicyHash;RunId=$runId;SkipStats=$lastStats;RequestSha256='';Utc=[datetime]::UtcNow.ToString('o')}
                $planned=New-Fast5Request -Intent $claim -Context $current -Limit $GroupSize -Nonce $nonce
                $claim.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($planned))
                [void](Assert-Fast5Intent $claim $state $sequence $ledger.PreviousHash $ledger)
                foreach($item in $items){if($ledger.Prior.ContainsKey($item.SearchKey)){$retryClaims++}}
                $stage='HostBeforeMove'
                $hostPre=Read-Fast5eHostObservation $channel $claim $current $GroupSize
                Assert-Fast5ePreMove $hostPre.Observation $items
                if($hostPre.Observation.DestinationRowsAfter -ne $ledger.DestinationRows){throw 'Fast5hPreMoveDestinationChanged'}
                Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
                $stage='DurableIntent'
                $intent=Write-Fast5TimedRecord (Get-Fast3bPath $dir $sequence 'intent') $claim
                $ledger.Pending=$intent
                $gp=Get-Fast3bPath $dir $sequence 'started'
                $arg=Get-Fast3bGuardArgument $gp
                $stage='NativeMove'
                $callsUnknown=$true
                $ret=Invoke-Fast5bMeasuredNative $writer.Path ("--move "+$arg) $planned $TimeoutSeconds 'Move' $nativeMetrics
                if($ret.ExitCode -ne 0 -or $ret.Output.Trim() -cnotmatch ('^OPA-FAST2C/1 '+$nonce+' Returned ([0-9]{1,10}) 1$')){throw 'GroupNativeOutcomeUnknown'}
                $hr=[uint32]$Matches[1];$calls++;$callsUnknown=$false
                $stage='DurableReturn'
                $returned=Write-Fast5TimedRecord (Get-Fast3bPath $dir $sequence 'return') ([ordered]@{Schema='OPA.Fast3b.Return.1';Sequence=$sequence;Nonce=$nonce;IntentHash=$intent.Hash;ProviderHResult=$hr;MoveInvocations=1;Utc=[datetime]::UtcNow.ToString('o')})
                $ledger.Returned=$returned
                $stage='ReceiptReadback'
                $guard=Open-Fast3bRecoveryGuard $gp
                try{
                    # First group independently calibrated. Only the final group may
                    # use the host, after full observed transition and clean shutdown.
                    try{
                        Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
                        $hostPost=Read-Fast5eHostObservation $channel $intent.Record $current $GroupSize
                        Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
                    }catch{$visibilityFailure='HostPostObservationFailed'}
                    if($index -eq 1 -and -not $visibilityFailure){
                        try{
                            Assert-Fast5hTransition $hostPre.Observation $hostPost.Observation $items $returned $ledger.DestinationRows
                            $hostShutdown=Stop-Fast5dChannel $channel
                            $hostTotalMs=[Math]::Round($hostWatch.Elapsed.TotalMilliseconds,3)
                            Assert-Fast5hShutdown $hostShutdown
                            Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
                            $observation=$hostPost.Observation
                            $receiptSource='ReusableHost'
                        }catch{$visibilityFailure='HostReceiptGateFailed'}
                    }
                    if($receiptSource -ceq 'IndependentProcess'){
                        $observation=Read-Fast3bLive $intent.Record $GroupSize
                        $independentObservation=$observation
                        if($null -ne $hostPost -and -not $visibilityFailure){
                            try{Assert-Fast5ePostMatch $hostPost.Observation $observation $items;$visibilityMatched=$true}
                            catch{$visibilityFailure='HostIndependentMismatch'}
                        }
                    }
                    $record=New-Fast3bReceipt $intent $returned $observation 'Normal'
                    $record['ObservationSource']=$receiptSource
                    if($receiptSource -ceq 'ReusableHost'){
                        $record['HostPreObservation']=$hostPre.Observation
                        $record['HostShutdown']=$hostShutdown
                        $record['HostReceiptConsent']=$true
                        $record['HostReceiptStage']='FAST5h'
                    }
                    Assert-Fast4Receipt ([pscustomobject]$record) $intent.Record $intent.Hash $returned $ledger.DestinationRows
                    $receipt=Write-Fast5TimedRecord (Get-Fast3bPath $dir $sequence 'receipt') $record
                    Assert-Fast4Receipt $receipt.Record $intent.Record $intent.Hash $returned $ledger.DestinationRows
                    if($receipt.Record.ObservationSource -cne $receiptSource){throw 'Fast5hReceiptSourceReadback'}
                    if($receiptSource -ceq 'ReusableHost'){
                        Assert-Fast5hTransition $receipt.Record.HostPreObservation $receipt.Record.Observation $items $returned $ledger.DestinationRows
                        Assert-Fast5hShutdown $receipt.Record.HostShutdown
                        if($receipt.Record.HostReceiptConsent -isnot [bool] -or -not $receipt.Record.HostReceiptConsent -or $receipt.Record.HostReceiptStage -cne 'FAST5h'){throw 'Fast5hReceiptProvenance'}
                    }
                    Add-Fast4Completed $ledger $intent $receipt
                    $newGroups++;$newMoved+=$observation.MovedObserved
                    if($receiptSource -ceq 'ReusableHost'){$hostReceiptGroups++;$groupAccepted=$true}
                    else{$independentReceiptGroups++;$groupAccepted=$visibilityMatched -and -not $visibilityFailure}
                }finally{$guard.Dispose();$guard=$null}
                $hostGroups.Add([pscustomobject][ordered]@{Sequence=$sequence;Planned=$items.Count;HostBeforeNotMoved=$hostPre.Observation.NotMovedObserved;HostAfterMoved=$(if($hostPost){$hostPost.Observation.MovedObserved}else{$null});IndependentAfterMoved=$(if($independentObservation){$independentObservation.MovedObserved}else{$null});Matched=$visibilityMatched;ReceiptSource=$receiptSource;Accepted=$groupAccepted;Failure=$visibilityFailure;HostBeforeMs=$hostPre.Metric.ProcessMs;HostAfterMs=$(if($hostPost){$hostPost.Metric.ProcessMs}else{$null})})
                if($visibilityFailure -or -not $groupAccepted){$status='VisibilityCheckStopped';$reason='HostDiagnosticNotAccepted';break}
                if($ledger.Terminal){$status='ContinuationHeld';$reason='GroupNotFullyMoved';break}
            }
        }
    }
    if($null -ne $channel){
        if(-not $channel.Poisoned -and -not $channel.Closed){try{$hostShutdown=Stop-Fast5dChannel $channel}catch{$visibilityFailure='HostShutdownFailed'}}
        if($null -eq $hostShutdown -and -not $visibilityFailure){$visibilityFailure='HostShutdownUnverified'}
        if($null -ne $hostShutdown){$hostTotalMs=[Math]::Round($hostWatch.Elapsed.TotalMilliseconds,3)}
    }
    $snapshotUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root
    if(-not $snapshotUnchanged){throw 'GroupOriginalEvidenceChanged'}
    $stage='Completed'
}catch{
    $status=if($null -ne $ledger -and $null -ne $ledger.Pending){'RecoveryRequired'}else{'Blocked'}
    $failureType=$_.Exception.GetType().Name
    $reason='GroupFailure';if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
    if($null -ne $snapshot){try{$snapshotUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root}catch{$snapshotUnchanged=$false}}
}finally{
    if($channel){Close-Fast5dChannel $channel};if($hostBinary){$hostBinary.Lease.Dispose()}
    if($guard){$guard.Dispose()};if($writer){$writer.Lease.Dispose()};if($observer){$observer.Lease.Dispose()}
    if($backupLease){$backupLease.Dispose()};Close-Fast3aSnapshot $snapshot;if($lease){$lease.Dispose()}
}
$counts=Get-Fast4Counts $ledger
$runWatch.Stop()
$timing=[pscustomobject][ordered]@{TotalMs=[Math]::Round($runWatch.Elapsed.TotalMilliseconds,2);ReplayMs=[Math]::Round($timingTotals.ReplayMs,2);PreflightMs=[Math]::Round($timingTotals.PreflightMs,2);JournalMs=[Math]::Round($timingTotals.JournalMs,2);RequestBuildMs=[Math]::Round($timingTotals.RequestBuildMs,2);NativeProcesses=$nativeMetrics.Count;NativeTableScans=0;NativeProcessMs=0.0;NativeContextMs=0.0;NativeTablesMs=0.0;NativeWritableMs=0.0;NativeMoveMs=0.0;NativeSelectionAndObservationMs=0.0}
foreach($m in $nativeMetrics){$timing.NativeTableScans+=$m.TableScans;$timing.NativeProcessMs+=$m.ProcessMs;$timing.NativeContextMs+=$m.ContextMs;$timing.NativeTablesMs+=$m.TablesMs;$timing.NativeWritableMs+=$m.WritableMs;if($m.Phase -ceq 'Move'){$timing.NativeMoveMs+=$m.ActionMs}else{$timing.NativeSelectionAndObservationMs+=$m.ActionMs}}
foreach($name in @('NativeParseMs','NativeGuardMs','NativeRunMs','WritableCleanupMs','OuterCleanupMs','ResponseFlushMs','LaunchMs','WriteMs','WaitExitMs','DrainMs','TransportMs')){
    $sum=0.0;foreach($m in $nativeMetrics){$sum+=$m.$name}
    $timing | Add-Member NoteProperty $name ([Math]::Round($sum,3))
}
$accepted=($stage -ceq 'Completed' -and -not $visibilityFailure -and $snapshotUnchanged -and $null -ne $hostShutdown -and $newGroups -eq 2 -and $hostReceiptGroups -eq 1 -and $independentReceiptGroups -eq 1 -and $hostGroups.Count -eq 2 -and @($hostGroups.ToArray() | Where-Object { -not $_.Accepted }).Count -eq 0 -and $hostPlans -eq 2 -and $independentPlanMatches -eq 1 -and $hostShutdown.Requests -eq 6)
[pscustomobject][ordered]@{Schema='OPA.Fast5h.Receipt.1';HostReceiptAccepted=$accepted;HostAuthorizedReceipt=($hostReceiptGroups -gt 0);HostReceiptGroups=$hostReceiptGroups;IndependentReceiptGroups=$independentReceiptGroups;HostPlans=$hostPlans;IndependentPlanMatches=$independentPlanMatches;HostPlanMs=[Math]::Round($hostPlanMs,3);HostPlanMetrics=$hostPlanMetrics.ToArray();HostGroups=$hostGroups.ToArray();HostMatchedGroups=@($hostGroups.ToArray() | Where-Object Matched).Count;HostRequests=$(if($channel){$channel.Count}else{0});HostProcesses=$(if($channel){1}else{0});HostTotalMs=$hostTotalMs;HostShutdown=$hostShutdown;VisibilityFailure=$visibilityFailure;CombinedTailValidated=$combinedTailValidated;CombinedPlans=$combinedPlans;GroupSize=$GroupSize;Performance=$timing;NativeTimings=$nativeMetrics.ToArray();PolicyWritten=$policyWritten;FailureType=$failureType;Deferred=$counts.Deferred;Held=$counts.Held;RetryExhausted=$counts.RetryExhausted;RetryClaimsThisRun=$retryClaims;LastPlanSkipStats=$lastStats;Status=$status;Reason=$reason;Stage=$stage;OriginalSnapshotUnchanged=$snapshotUnchanged;SeedWritten=$seedWritten;
    GroupsCompletedThisRun=$newGroups;MovedObservedThisRun=$newMoved;GroupsRecoveredThisRun=$recovered;RecoveredMovedObserved=$recoveredMoved;
    GroupsCompletedTotal=$(if($ledger){$ledger.Completed}else{0});MovedObservedTotal=$(if($ledger){$ledger.Moved}else{0});
    PendingGroup=$(if($ledger -and $ledger.Pending){$ledger.Pending.Record.Sequence}else{$null});MoveInvocations=$(if($callsUnknown){$null}else{$calls});KnownMoveInvocations=$calls;
    SimulatedInterruption=$simulated;BackupHashRecomputed=$false;BlindRetryAllowed=$false;DeterminateRetryLimit=1;SafeVerified=$false;PersistentLegacyWriterFenceProven=$false;ProductionReady=$false}
