#requires -Version 5.1
# ARCH7e: explicit test-only all-POP3 dispatcher. Never call the legacy Auto writer.
function Get-OPAARCH7eSourceRows {
    [CmdletBinding()]
    param([object]$Namespace,[string]$ProfileName)
    if([string]::IsNullOrWhiteSpace($ProfileName) -or [string]$Namespace.CurrentProfileName -ine $ProfileName){throw 'ARCH7e current profile identity unavailable.'}
    $accounts=@($Namespace.Accounts)
    $rows=New-Object 'System.Collections.Generic.List[object]'
    $paths=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $ids=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach($account in $accounts){
        if([int]$account.AccountType -ne 2){continue}
        # Direct delivery store only. Never infer POP3 ownership from display name.
        $store=$account.DeliveryStore
        if($null -eq $store -or -not $store.StoreID -or -not $store.FilePath){throw 'ARCH7e POP3 delivery store identity unavailable.'}
        $path=[IO.Path]::GetFullPath([string]$store.FilePath)
        $id=[string]$store.StoreID
        if($path.StartsWith('\\') -or [IO.Path]::GetExtension($path) -ine '.pst' -or -not [IO.File]::Exists($path) -or
           ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
           [IO.Path]::GetFileName($path) -match '\.Archive(?:[-.]|$)'){
            throw 'ARCH7e unsafe POP3 delivery PST; no automatic selection.'
        }
        if(-not $paths.Add($path) -or -not $ids.Add($id)){throw 'ARCH7e ambiguous POP3 shared delivery store; no automatic selection.'}
        $mounted=@($Namespace.Stores | Where-Object {[string]$_.StoreID -ieq $id -and [string]$_.FilePath -ieq $path})
        if($mounted.Count -ne 1){throw 'ARCH7e POP3 delivery store is not uniquely mounted.'}
        foreach($other in $accounts){
            if([int]$other.AccountType -eq 2){continue}
            $otherStore=$other.DeliveryStore
            if($null -ne $otherStore -and ([string]$otherStore.StoreID -ieq $id -or [string]$otherStore.FilePath -ieq $path)){throw 'ARCH7e non-POP3 account shares delivery store.'}
        }
        $rows.Add([pscustomobject]@{SourcePst=$path;StoreId=$id;Profile=$ProfileName;Protocol='POP3';Directory=(Join-Path ([IO.Path]::GetDirectoryName($path)) 'OutlookPOP3Archive-Transactions')})
    }
    return @($rows.ToArray() | Sort-Object SourcePst)
}
function Get-OPAARCH7ePendingOwner {
    [CmdletBinding()]
    param([string]$Directory,[object[]]$Sources)
    if(-not [IO.Directory]::Exists($Directory)){return $null}
    if(([IO.File]::GetAttributes($Directory) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH7e redirected transaction directory.'}
    $path=Join-Path $Directory 'ARCH4.pending'
    if(-not [IO.File]::Exists($path)){return $null}
    if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH7e redirected pending.'}
    $p=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($path,[Text.UTF8Encoding]::new($false,$true))) -ErrorAction Stop
    $owners=@($Sources | Where-Object {$_.SourcePst -ieq [string]$p.SourcePst -and $_.StoreId -ieq [string]$p.SourceStoreId -and $_.Profile -ieq [string]$p.Profile})
    if($owners.Count -ne 1){throw 'ARCH7e pending owner is not a uniquely discovered POP3 source.'}
    $checked=Get-OPAARCH7dPending -Directory $Directory -SourcePst $owners[0].SourcePst -ProfileName $owners[0].Profile
    if($null -eq $checked -or $checked.TransactionId -cne $p.TransactionId -or $checked.SourceStoreId -ine $owners[0].StoreId){throw 'ARCH7e pending changed during owner check.'}
    return $owners[0]
}
# ARCH8c5: only a proven Outlook absence/readiness outage or a new process
# generation authorizes waiting/re-entry. No generic retry of failed workers.
function Wait-OPAARCH8c5Outlook {
    [CmdletBinding()]
    param([scriptblock]$Probe,[scriptblock]$Delay,[string]$PreviousIdentity='', [scriptblock]$OnWait)
    $waited=$false
    while($true){
        $d=& $Probe
        if($null -eq $d -or @($d).Count -ne 1 -or $d.ExitCode -notin @(0,30,40,41) -or ([bool]$d.MayInvokeAuto -ne ($d.ExitCode -eq 0))){throw 'ARCH8c5 invalid readiness decision.'}
        if($d.ExitCode -eq 0){
            if([int]$d.ProcessId -le 0 -or [long]$d.ProcessStartUtcTicks -le 0){throw 'ARCH8c5 Outlook generation unavailable.'}
            $identity=[string]$d.ProcessId+':'+[string]$d.ProcessStartUtcTicks
            return [pscustomobject]@{Identity=$identity;Changed=($waited -or ($PreviousIdentity -and $identity -cne $PreviousIdentity));Waited=$waited}
        }
        if($d.ExitCode -ne 40){throw ('ARCH8c5 unsafe session or group; exit code '+$d.ExitCode)}
        if(-not $waited -and $OnWait){& $OnWait $d}
        $waited=$true
        & $Delay
    }
}

# ARCH8e6: a race between successful readiness and attach-only COM is
# safe to retry before discovery/worker launch. Recheck scope on each attempt.
function Invoke-OPAARCH8e6ReadyAttach {
    [CmdletBinding()]
    param([scriptblock]$Ready,[scriptblock]$Attach,[scriptblock]$Delay,[scriptblock]$OnRetry)
    for($attempt=1;$attempt -le 3;$attempt++){
        $readyDecision=& $Ready
        if($null -eq $readyDecision -or @($readyDecision).Count -ne 1 -or -not $readyDecision.Identity){throw 'ARCH8e6 invalid attach readiness.'}
        try{
            $attachedSession=& $Attach
            if($null -eq $attachedSession -or @($attachedSession).Count -ne 1){throw 'ARCH8e6 invalid attach-only result.'}
            return [pscustomobject]@{Session=$attachedSession;Readiness=$readyDecision;Retried=($attempt -gt 1)}
        }catch{
            $known=($_.Exception.Message -cin @('ARCH7b running Outlook is not registered in ROT; no activation attempted.','ARCH7b existing Outlook profile unavailable; no Logon attempted.','Outlook MAPI namespace is unavailable.'))
            if(-not $known -and $_.Exception -is [Runtime.InteropServices.COMException]){
                # RPC_E_DISCONNECTED, RPC_S_SERVER_UNAVAILABLE, RPC_E_CALL_REJECTED,
                # RPC_E_SERVERCALL_RETRYLATER. No generic access denied retry.
                $known=$_.Exception.HResult -in @(-2147417848,-2147023174,-2147418111,-2147417846)
            }
            if(-not $known -or $attempt -eq 3){throw}
            if($OnRetry){& $OnRetry ([pscustomobject]@{Status='OutlookUnavailable';ReadinessReason='AttachReadinessRace';HResult=$_.Exception.HResult})}
            & $Delay
        }
    }
}
function Get-OPAARCH8e6WaitDiagnostic {
    [CmdletBinding()]
    param([object]$Decision)
    $reason=if($Decision.PSObject.Properties.Name -contains 'ReadinessReason'){[string]$Decision.ReadinessReason}elseif($Decision.PSObject.Properties.Name -contains 'Status'){[string]$Decision.Status}else{'OutlookUnavailable'}
    $code=if($Decision.PSObject.Properties.Name -contains 'HResult'){[int]$Decision.HResult}else{0}
    [pscustomobject]@{Status='OutlookUnavailable';Verified=0;Deferred=0;Unprocessed=0;LastTransactionId='';LogDirectory='';LastArchiveExitCode=$null;ReadinessReason=$reason;HResult=$code}
}

# ARCH8c8 central policy for continuous Auto. A closed empty batch is not
# exhaustion. Known transient failures pause; unknown worker outcomes block.
function Get-OPAARCH8c8RunDecision {
    [CmdletBinding()]
    param([object]$Result,[bool]$PendingExists)
    $status=[string]$Result.Status
    if($status -cin @('WorkerStillRunning','WorkerExitCodeUnavailable','RecoveryExitWithoutEvidence')){return 'Block'}
    if($status -cin @('NoEligibleFolders','NoEligibleMessages')){
        if($PendingExists -or [int]$Result.Verified -ne 0 -or [int]$Result.Deferred -ne 0 -or [int]$Result.Unprocessed -ne 0){throw 'ARCH8c8 invalid exhaustion proof.'}
        return 'Exhausted'
    }
    $transient=($Result.PSObject.Properties.Name -contains 'LastTransientFailure' -and $Result.LastTransientFailure -cin @('OutlookUnavailable','SelectionIncomplete'))
    if($status -ceq 'TransientWorkerFailure'){
        if(-not $transient -or [int]$Result.Batches -ne 0 -or [int]$Result.Verified -ne 0 -or [int]$Result.Deferred -ne 0 -or [int]$Result.Unprocessed -ne 0){throw 'ARCH8c8 invalid transient response.'}
        return 'Wait'
    }
    if($status -cnotin @('BatchLimitReached','RecoveredPendingBatch')){return 'Block'}
    if($PendingExists -or [int]$Result.Batches -ne 1){throw 'ARCH8c8 incomplete batch proof.'}
    if(([int]$Result.Verified+[int]$Result.Deferred) -gt 0){return 'Continue'}
    if($status -ceq 'RecoveredPendingBatch' -and $null -ne $Result.LastRecovery -and $Result.LastRecovery.PendingCleared -eq $true -and [int]$Result.LastRecovery.MoveInvocations -eq 0 -and
       ($transient -or ($Result.LastRecovery.PSObject.Properties.Name -contains 'NaturalOutlookRestart' -and $Result.LastRecovery.NaturalOutlookRestart -eq $true))){
        return 'Wait'
    }
    return 'UnknownNoProgress'
}
function Invoke-OPAARCH7eSourceSequence {
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Sources,[scriptblock]$PendingOwner,[scriptblock]$RunSource,
          [ValidateRange(0,100)][int]$MaxBatchesPerSource,[ValidateRange(0,300)][int]$BatchDelaySeconds=0,[scriptblock]$Record,[switch]$ConfirmDevLongArchive,[scriptblock]$OutlookReady,[scriptblock]$RetryWait)
    if($MaxBatchesPerSource -eq 0 -and -not $ConfirmDevLongArchive){throw 'ARCH8a unlimited requires explicit long test scope.'}
    $devLiveCap=if($ConfirmDevLongArchive){500}else{10}
    $results=New-Object 'System.Collections.Generic.List[object]'
    $halt=$false
    # Group by original directory-wide lease/pending. No migration, no overwrite.
    foreach($group in @($Sources | Group-Object Directory | Sort-Object Name)){
        $members=@($group.Group | Sort-Object SourcePst)
        $owner=$null
        try{$owner=& $PendingOwner $group.Name $members}
        catch{
            foreach($member in $members){$results.Add([pscustomobject]@{SourcePst=$member.SourcePst;Status='DirectoryBlocked';Verified=0;Deferred=0;Batches=0;Detail=$_.Exception.Message})}
            continue
        }
        $ordered=@()
        if($null -ne $owner){$ordered+=@($owner)}
        $ordered+=@($members | Where-Object {$null -eq $owner -or $_.SourcePst -ine $owner.SourcePst})
        $directoryBlocked=$false
        foreach($member in $ordered){
            if($halt -or $directoryBlocked){
                $results.Add([pscustomobject]@{SourcePst=$member.SourcePst;Status='NotRunBlocked';Verified=0;Deferred=0;Batches=0})
                continue
            }
            $verified=0;$deferred=0;$batches=0;$attempts=0;$status='BatchLimitReached';$last=$null;$detail='';$consecutiveEmptyRecoveries=0;$lastOutlookIdentity='';$transientStreak=0
            while($MaxBatchesPerSource -eq 0 -or $attempts -lt $MaxBatchesPerSource){
                try{
                    $current=& $PendingOwner $group.Name $members
                    if($null -ne $current -and $current.SourcePst -ine $member.SourcePst){$status='DirectoryBlocked';$directoryBlocked=$true;break}
                    # Single verified batch per call. Preserve existing controller and
                    # worker identities. Never re-enter Archive after uncertain result.
                    if($OutlookReady){
                        $ready=& $OutlookReady $member $lastOutlookIdentity
                        if($null -eq $ready -or @($ready).Count -ne 1 -or -not $ready.Identity){throw 'ARCH8c5 missing readiness identity.'}
                        $lastOutlookIdentity=[string]$ready.Identity
                    }
                    $last=& $RunSource $member
                    $attempts++
                    if($null -eq $last -or @($last).Count -ne 1 -or $last.Schema -cne '2.6.5-ARCH7d.Supervisor.1' -or
                       $last.ProductionReady -ne $false -or $last.AutomaticMoveRetryAllowed -ne $false -or $last.OutlookRestartRequired -ne $false -or
                       [int]$last.Batches -lt 0 -or [int]$last.Batches -gt 1 -or [int]$last.Verified -lt 0 -or [int]$last.Deferred -lt 0 -or
                       [int]$last.Unprocessed -lt 0 -or ([int]$last.Verified+[int]$last.Deferred+[int]$last.Unprocessed) -gt $devLiveCap){
                        throw 'ARCH7e invalid source supervisor result.'
                    }
                    $verified+=[int]$last.Verified;$deferred+=[int]$last.Deferred;$batches+=[int]$last.Batches
                    $status=[string]$last.Status
                    if($Record){& $Record 'Batch' $member $last}
                    if($status -cin @('WorkerStillRunning','WorkerExitCodeUnavailable','RecoveryExitWithoutEvidence')){$halt=$true;break}
                    if($ConfirmDevLongArchive -and $MaxBatchesPerSource -eq 0 -and $RetryWait){
                        $decision=Get-OPAARCH8c8RunDecision -Result $last -PendingExists ($null -ne (& $PendingOwner $group.Name $members))
                        if($decision -ceq 'Wait'){
                            $transientStreak++
                            $seconds=[int][math]::Min(300,30*[math]::Pow(2,[math]::Min(4,$transientStreak-1)))
                            if($Record){& $Record 'TransientWait' $member $last}
                            & $RetryWait $seconds
                            $lastOutlookIdentity=''
                            continue
                        }
                        if($decision -ceq 'Continue'){$transientStreak=0}
                    }
                    if($status -ceq 'TransientWorkerFailure'){break}
                    if($status -cin @('NoEligibleFolders','NoEligibleMessages')){
                        if($ConfirmDevLongArchive -and ([int]$last.Verified -ne 0 -or [int]$last.Deferred -ne 0 -or [int]$last.Unprocessed -ne 0)){throw 'ARCH8a inconsistent exhaustion response.'}
                        if($null -ne (& $PendingOwner $group.Name $members)){throw 'ARCH7e exhaustion with pending.'}
                        $status='Exhausted';break
                    }
                    if($status -cnotin @('BatchLimitReached','RecoveredPendingBatch')){
                        if($status -cnotin @('RecoveryAttemptsExhausted','ArchiveFailedWithoutPending')){throw 'ARCH7e unknown supervisor status.'}
                        # A known exited worker may have failed because the user
                        # closed Outlook. Re-enter only after observed loss/change,
                        # with zero reported progress and the original pending fence.
                        if($OutlookReady -and $ConfirmDevLongArchive -and $MaxBatchesPerSource -eq 0 -and
                           [int]$last.Batches -eq 0 -and [int]$last.Verified -eq 0 -and [int]$last.Deferred -eq 0 -and [int]$last.Unprocessed -eq 0){
                            $ready=& $OutlookReady $member $lastOutlookIdentity
                            if($null -eq $ready -or @($ready).Count -ne 1 -or -not $ready.Identity){throw 'ARCH8c5 missing reconnect identity.'}
                            if($ready.Changed){
                                $lastOutlookIdentity=[string]$ready.Identity
                                continue
                            }
                        }
                        # Known completed worker failure: leave this source blocked.
                        if($null -ne (& $PendingOwner $group.Name $members)){$directoryBlocked=$true}
                        break
                    }
                    if($null -ne (& $PendingOwner $group.Name $members)){throw 'ARCH7e verified batch still has pending.'}
                    if([int]$last.Batches -ne 1){throw 'ARCH7e missing completed batch.'}
                    if(-not $ConfirmDevLongArchive -and $null -ne $last.LastBatchResult -and (Test-OPAARCH6ExportFailureBurst -Result $last.LastBatchResult)){$status='StoppedOnExportFailureBurst';break}
                    if(([int]$last.Verified+[int]$last.Deferred) -eq 0){
                        # ARCH8c4: an independently closed, empty interrupted
                        # batch may be transient. Select a NEW batch only after
                        # pending is gone; never replay a claimed Move.
                        $consecutiveEmptyRecoveries++
                        if(-not $ConfirmDevLongArchive -or $status -cne 'RecoveredPendingBatch' -or
                           [int]$last.Unprocessed -le 0 -or $consecutiveEmptyRecoveries -ge 3 -or
                           ($MaxBatchesPerSource -gt 0 -and $attempts -ge $MaxBatchesPerSource)){
                            $status='StoppedNoProgress';break
                        }
                    }else{$consecutiveEmptyRecoveries=0}
                    # After successful interrupted recovery, select a fresh batch
                    # from current source, not the historical unprocessed EntryIDs.
                    $status='BatchLimitReached'
                    if(($MaxBatchesPerSource -eq 0 -or $attempts -lt $MaxBatchesPerSource) -and $BatchDelaySeconds -gt 0){Start-Sleep -Seconds $BatchDelaySeconds}
                }catch{
                    $status='SupervisorException';$detail=$_.Exception.Message
                    # Cannot prove an exception occurred before child start/exit.
                    $halt=$true;break
                }
            }
            $results.Add([pscustomobject]@{SourcePst=$member.SourcePst;Status=$status;Verified=$verified;Deferred=$deferred;Batches=$batches;Attempts=$attempts;LastResult=$last;Detail=$detail})
        }
        if($halt){break}
    }
    if($halt){
        foreach($member in $Sources){
            if(@($results | Where-Object {$_.SourcePst -ieq $member.SourcePst}).Count -eq 0){$results.Add([pscustomobject]@{SourcePst=$member.SourcePst;Status='NotRunBlocked';Verified=0;Deferred=0;Batches=0})}
        }
    }
    $all=@($results.ToArray())
    $status=if($Sources.Count -eq 0){'NoPop3Sources'}elseif(@($all | Where-Object {$_.Status -cne 'Exhausted'}).Count -eq 0){'AllSourcesExhausted'}else{'PartialOrBlocked'}
    [pscustomobject]@{Schema='2.6.5-ARCH7e.Auto.1';Status=$status;SourcesDiscovered=$Sources.Count;SourcesExhausted=@($all | Where-Object {$_.Status -ceq 'Exhausted'}).Count;Verified=[long](($all | Measure-Object Verified -Sum).Sum);Deferred=[long](($all | Measure-Object Deferred -Sum).Sum);Sources=$all;OutlookRestartRequired=$false;AutomaticMoveRetryAllowed=$false;ProductionReady=$false}
}
function Assert-OPAARCH8aPinnedSource {
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Sources,[string]$PinnedPath)
    if(-not $PinnedPath -or $PinnedPath -notmatch '^[A-Za-z]:\\' -or [IO.Path]::GetExtension($PinnedPath) -ine '.pst' -or
       $Sources.Count -ne 1 -or $Sources[0].SourcePst -ine [IO.Path]::GetFullPath($PinnedPath)){
        throw 'ARCH8a exactly one discovered POP3 matching the pinned test PST is required.'
    }
}
function Invoke-OPAARCH7eAuto {
    [CmdletBinding()]
    param([string]$ProjectRoot,[string]$ProfileName,[int]$BatchSize,[int]$MaxBatchesPerSource,
          [int]$OlderThanMonths,[string]$ArchiveGrouping,[switch]$IncludeRootMail,[int]$MaxResumeAttempts,
          [ValidateRange(0,300)][int]$BatchDelaySeconds=0,[ValidateRange(5,300)][int]$RetryDelaySeconds=5,[scriptblock]$Record,[switch]$ConfirmDevLongArchive,[string]$LongArchiveSourcePst,[string]$RdsArchiveGroupSid)
    . (Join-Path $ProjectRoot 'Core/Runtime/ComManager.ps1')
    . (Join-Path $ProjectRoot 'Core/Archive/ARCH7dSupervisor.ps1')
    . (Join-Path $ProjectRoot 'Core/Archive/ARCH6Orchestration.ps1')
    if($RdsArchiveGroupSid){
        . (Join-Path $ProjectRoot 'Core/Runtime/ARCH7gRds.ps1')
        if(-not $ConfirmDevLongArchive -or $LongArchiveSourcePst){throw 'ARCH8b group dispatcher denied.'}
        if($MaxBatchesPerSource -ne 0 -and -not (Get-OPAARCH8bRuntimeDecision -GroupSid $RdsArchiveGroupSid).MayInvokeAuto){throw 'ARCH8b group dispatcher denied.'}
    }
    $safeUser=(("{0}_{1}" -f [string]$env:USERDOMAIN,[string]$env:USERNAME) -replace '[^A-Za-z0-9_.-]','_')
    $mutex=[Threading.Mutex]::new($false,("Global\OutlookPOP3Archive-ARCH7e-"+$safeUser))
    $held=$false;$session=$null
    try{
        try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
        if(-not $held){throw 'ARCH7e another Auto dispatcher is active.'}
        if($RdsArchiveGroupSid -and $MaxBatchesPerSource -eq 0){
            $initialNotice={param($decision) if($Record){& $Record 'OutlookWait' ([pscustomobject]@{SourcePst=''}) (Get-OPAARCH8e6WaitDiagnostic -Decision $decision)}}
            $initialAttach=Invoke-OPAARCH8e6ReadyAttach -Ready {
                Wait-OPAARCH8c5Outlook -Probe {Get-OPAARCH8bReadyDecision -GroupSid $RdsArchiveGroupSid} -Delay {Start-Sleep -Seconds 30} -OnWait $initialNotice
            } -Attach {New-OPAComSession -ProfileName $ProfileName -AttachOnly} -Delay {Start-Sleep -Seconds 30} -OnRetry $initialNotice
            $session=$initialAttach.Session
        }else{$session=New-OPAComSession -ProfileName $ProfileName -AttachOnly}
        # Release discovery COM objects before launching any worker.
        try{$sourceRows=@(Get-OPAARCH7eSourceRows -Namespace $session.Namespace -ProfileName $session.ProfileName)}
        finally{Close-OPAComSession -Session $session;$session=$null}
        if($ConfirmDevLongArchive -and -not $RdsArchiveGroupSid){
            Assert-OPAARCH8aPinnedSource -Sources $sourceRows -PinnedPath $LongArchiveSourcePst
        }
        $arch7eControllerPath=Join-Path $ProjectRoot 'Invoke-OPALiveArchiveBatches.ps1'
        $arch7eCommon=@{ConfirmTestArchive=$true;ConfirmLiveOutlookVerification=$true;BatchSize=$BatchSize;MaxBatches=1;OlderThanMonths=$OlderThanMonths;ArchiveGrouping=$ArchiveGrouping;IncludeRootMail=[bool]$IncludeRootMail;MaxResumeAttempts=$MaxResumeAttempts}
        if($ConfirmDevLongArchive){$arch7eCommon.ConfirmDevLongArchive=$true;$arch7eCommon.WorkerTimeoutSeconds=3600}
        $arch7eRetryDelay=$RetryDelaySeconds
        $arch7eRead={param($directory,$members) Get-OPAARCH7ePendingOwner -Directory $directory -Sources $members}
        $arch8c5Ready=$null
        if($RdsArchiveGroupSid -and $MaxBatchesPerSource -eq 0){
            $arch8c5Ready={
                param($row,$previous)
                $reconnectNotice={param($decision) if($Record){& $Record 'OutlookWait' $row (Get-OPAARCH8e6WaitDiagnostic -Decision $decision)}}
                $reconnectProbe={Wait-OPAARCH8c5Outlook -PreviousIdentity $previous -Probe {Get-OPAARCH8bReadyDecision -GroupSid $RdsArchiveGroupSid} -Delay {Start-Sleep -Seconds 30} -OnWait $reconnectNotice}
                $ready=& $reconnectProbe
                if(-not $previous -or $ready.Changed){
                    $reopenedResult=Invoke-OPAARCH8e6ReadyAttach -Ready $reconnectProbe -Attach {New-OPAComSession -ProfileName $row.Profile -AttachOnly} -Delay {Start-Sleep -Seconds 30} -OnRetry $reconnectNotice
                    $reopened=$reopenedResult.Session
                    # Retain observation of an outage even if the next probe
                    # sees the same generation already ready.
                    $ready=[pscustomobject]@{Identity=$reopenedResult.Readiness.Identity;Changed=($ready.Changed -or $reopenedResult.Readiness.Changed -or $reopenedResult.Retried);Waited=($ready.Waited -or $reopenedResult.Readiness.Waited -or $reopenedResult.Retried)}
                    try{
                        $found=@(Get-OPAARCH7eSourceRows -Namespace $reopened.Namespace -ProfileName $reopened.ProfileName | Where-Object {$_.SourcePst -ieq $row.SourcePst -and $_.StoreId -ieq $row.StoreId -and $_.Profile -ieq $row.Profile})
                        if($found.Count -ne 1){throw 'ARCH8c5 original POP3 delivery store changed; preserve pending.'}
                    }finally{Close-OPAComSession -Session $reopened}
                }
                return $ready
            }
        }
        $arch7eRun={
            param($row)
            if($RdsArchiveGroupSid -and -not $arch8c5Ready -and -not (Get-OPAARCH8bRuntimeDecision -GroupSid $RdsArchiveGroupSid).MayInvokeAuto){throw 'ARCH8b session no longer ready; preserve pending.'}
            $params=$arch7eCommon.Clone();$params.SourcePst=$row.SourcePst;$params.ProfileName=$row.Profile
            if($arch7eRetryDelay -ne 5){$params.RetryDelaySeconds=$arch7eRetryDelay}
            & $arch7eControllerPath @params
        }
        $arch8c8RetryWait=$null
        if($ConfirmDevLongArchive -and $MaxBatchesPerSource -eq 0){$arch8c8RetryWait={param($seconds) Start-Sleep -Seconds $seconds}}
        $autoResult=Invoke-OPAARCH7eSourceSequence -Sources $sourceRows -PendingOwner $arch7eRead -RunSource $arch7eRun -MaxBatchesPerSource $MaxBatchesPerSource -BatchDelaySeconds $BatchDelaySeconds -Record $Record -ConfirmDevLongArchive:$ConfirmDevLongArchive -OutlookReady $arch8c5Ready -RetryWait $arch8c8RetryWait
        if($RdsArchiveGroupSid -and $MaxBatchesPerSource -eq 0 -and $autoResult.Status -ceq 'AllSourcesExhausted'){
            $heldReviews=@(foreach($row in $sourceRows){
                if(-not [IO.Directory]::Exists($row.Directory) -or @(Get-ChildItem -LiteralPath $row.Directory -Filter 'ARCH8a3-held-*.json' -File).Count -eq 0){continue}
                try{
                    if(-not (Get-OPAARCH8bReadyDecision -GroupSid $RdsArchiveGroupSid).MayInvokeAuto){throw 'Outlook not available for optional Held review.'}
                    $review=& (Join-Path $ProjectRoot 'Core/Diagnostics/Test-OPAHeldArchive.ps1') -SourcePst $row.SourcePst -ProfileName $row.Profile
                    $review | Add-Member -NotePropertyName SourcePst -NotePropertyValue $row.SourcePst
                    $review
                }catch{[pscustomobject]@{SourcePst=$row.SourcePst;Status='HeldReviewDeferred';Detail=$_.Exception.Message}}
            })
            $autoResult | Add-Member -NotePropertyName HeldReviews -NotePropertyValue $heldReviews
        }
        return $autoResult
    }finally{
        if($null -ne $session){Close-OPAComSession -Session $session}
        if($held){[void]$mutex.ReleaseMutex()}
        $mutex.Dispose()
    }
}

# ARCH7f: private diagnostic summaries; original evidence is never rotated.
function Get-OPAARCH7fExitCode {
    [CmdletBinding()]
    param([object]$Result)
    if($null -eq $Result -or $Result.Schema -cne '2.6.5-ARCH7e.Auto.1' -or $Result.ProductionReady -ne $false){return 30}
    if($Result.Status -cin @('AllSourcesExhausted','NoPop3Sources')){return 0}
    if($Result.Status -ceq 'PartialOrBlocked'){
        $rows=@($Result.Sources)
        if($rows.Count -gt 0 -and @($rows | Where-Object {$_.Status -cnotin @('Exhausted','BatchLimitReached')}).Count -eq 0){return 10}
        return 20
    }
    return 30
}
function New-OPAARCH7fLogRoot {
    [CmdletBinding()]
    param([string]$BaseDirectory)
    if([string]::IsNullOrWhiteSpace($BaseDirectory) -or -not [IO.Directory]::Exists($BaseDirectory)){throw 'ARCH7f local diagnostic base unavailable.'}
    $base=[IO.Path]::GetFullPath($BaseDirectory)
    if($base.StartsWith('\\') -or ([IO.File]::GetAttributes($base) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH7f redirected diagnostic base.'}
    $path=Join-Path $base 'OutlookPOP3Archive-ARCH7f'
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User
    if(-not [IO.Directory]::Exists($path)){
        $security=[Security.AccessControl.DirectorySecurity]::new()
        $security.SetOwner($sid)
        $security.SetAccessRuleProtection($true,$false)
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($sid,[Security.AccessControl.FileSystemRights]::FullControl,([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit),[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
        $security.AddAccessRule($rule)
        [void][IO.Directory]::CreateDirectory($path,$security)
    }
    if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH7f redirected diagnostic directory.'}
    $acl=[IO.Directory]::GetAccessControl($path)
    if(-not $acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $sid.Value){throw 'ARCH7f diagnostic directory not private.'}
    foreach($access in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
        if($access.AccessControlType -eq 'Allow' -and $access.IdentityReference.Value -ne $sid.Value){throw 'ARCH7f unexpected diagnostic directory access.'}
    }
    return $path
}
function Write-OPAARCH7fDiagnostic {
    [CmdletBinding()]
    param([IO.FileStream]$Stream,[string]$Phase,[object]$Data)
    $row=[ordered]@{TimeUtc=[DateTime]::UtcNow.ToString('o');Phase=$Phase;Data=$Data}
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $row -Compress -Depth 8)+[char]10)
    $Stream.Write($bytes,0,$bytes.Length)
    $Stream.Flush($true)
}
function Remove-OPAARCH7fExpiredDiagnostics {
    [CmdletBinding()]
    param([string]$Directory,[ValidateRange(1,3650)][int]$RetentionDays,[DateTime]$NowUtc=[DateTime]::UtcNow)
    foreach($file in [IO.Directory]::EnumerateFiles($Directory,'ARCH7f-*.complete.jsonl',[IO.SearchOption]::TopDirectoryOnly)){
        if([IO.Path]::GetFileName($file) -cnotmatch '^ARCH7f-[0-9a-f]{32}\.complete\.jsonl$' -or
           ([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}
        if([IO.File]::GetLastWriteTimeUtc($file) -lt $NowUtc.AddDays(-$RetentionDays)){[IO.File]::Delete($file)}
    }
}
function Invoke-OPAARCH7fQuietAuto {
    [CmdletBinding()]
    param([hashtable]$AutoParameters,[ValidateRange(1,3650)][int]$RetentionDays=30)
    $arch7fRoot=New-OPAARCH7fLogRoot -BaseDirectory ([Environment]::GetFolderPath('LocalApplicationData'))
    $arch7fId='ARCH7f-'+[guid]::NewGuid().ToString('N')
    $arch7fPath=Join-Path $arch7fRoot ($arch7fId+'.jsonl')
    $arch7fStream=[IO.FileStream]::new($arch7fPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
    $arch7fExit=30
    try{
        Write-OPAARCH7fDiagnostic -Stream $arch7fStream -Phase Start -Data @{Pid=$PID;BatchSize=$AutoParameters.BatchSize;MaxBatchesPerSource=$AutoParameters.MaxBatchesPerSource;OlderThanMonths=$AutoParameters.OlderThanMonths;ArchiveGrouping=$AutoParameters.ArchiveGrouping;BatchDelaySeconds=$AutoParameters.BatchDelaySeconds;RetryDelaySeconds=$AutoParameters.RetryDelaySeconds}
        try{
            . (Join-Path $PSScriptRoot '../Runtime/ARCH8e7Maintenance.ps1')
            Remove-OPAARCH8e7AuxiliaryDiagnostics -Directory $arch7fRoot -Kind Quiet -SuccessDays $RetentionDays -ErrorDays 90
        }
        catch{Write-OPAARCH7fDiagnostic -Stream $arch7fStream -Phase RetentionWarning -Data @{Message=$_.Exception.Message}}
        $arch7fRecord={
            param($phase,$row,$data)
            $recordData=@{SourcePst=$row.SourcePst;Status=$data.Status;Verified=$data.Verified;Deferred=$data.Deferred;Unprocessed=$data.Unprocessed;TransactionId=$data.LastTransactionId;WorkerLogDirectory=$data.LogDirectory;ArchiveExitCode=$data.LastArchiveExitCode}
            if($data.PSObject.Properties.Name -contains 'ReadinessReason'){$recordData.ReadinessReason=$data.ReadinessReason;$recordData.HResult=$data.HResult}
            Write-OPAARCH7fDiagnostic -Stream $arch7fStream -Phase $phase -Data $recordData
        }
        $arch7fParams=$AutoParameters.Clone()
        $arch7fParams.Record=$arch7fRecord
        $arch7fResult=Invoke-OPAARCH7eAuto @arch7fParams 3>$null 4>$null 5>$null 6>$null
        $arch7fExit=Get-OPAARCH7fExitCode -Result $arch7fResult
        foreach($arch7fSource in @($arch7fResult.Sources)){
            Write-OPAARCH7fDiagnostic -Stream $arch7fStream -Phase Source -Data @{SourcePst=$arch7fSource.SourcePst;Status=$arch7fSource.Status;Verified=$arch7fSource.Verified;Deferred=$arch7fSource.Deferred;Batches=$arch7fSource.Batches;Detail=$arch7fSource.Detail}
        }
        if($arch7fResult.PSObject.Properties.Name -contains 'HeldReviews'){
            foreach($review in @($arch7fResult.HeldReviews)){Write-OPAARCH7fDiagnostic -Stream $arch7fStream -Phase HeldReview -Data $review}
        }
        Write-OPAARCH7fDiagnostic -Stream $arch7fStream -Phase Completed -Data @{Status=$arch7fResult.Status;Verified=$arch7fResult.Verified;Deferred=$arch7fResult.Deferred;ExitCode=$arch7fExit}
    }catch{
        try{Write-OPAARCH7fDiagnostic -Stream $arch7fStream -Phase Failed -Data @{Message=$_.Exception.Message;Type=$_.Exception.GetType().FullName;HResult=$_.Exception.HResult}}catch{}
        throw
    }finally{$arch7fStream.Dispose()}
    if($arch7fExit -in @(0,10)){
        $arch7fFinal=Join-Path $arch7fRoot ($arch7fId+'.complete.jsonl')
        [IO.File]::Move($arch7fPath,$arch7fFinal)
        $arch7fPath=$arch7fFinal
    }
    $arch7fResult | Add-Member -NotePropertyMembers @{DiagnosticLog=$arch7fPath;ExitCode=$arch7fExit}
    return $arch7fResult
}
