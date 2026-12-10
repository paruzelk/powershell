#requires -Version 5.1
[CmdletBinding()]param(
    [Parameter(Mandatory=$true)][string]$PilotRoot,
    [switch]$Observe,
    [switch]$VerifyBackup,
    [ValidateRange(10,300)][int]$TimeoutSeconds=120
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast3aRecovery.ps1')
# Original FAST2c read-only OOM context functions, copied without behavioral changes.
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

$root=$null;$snapshot=$null;$lease=$null;$binaryLease=$null;$backupLease=$null;$state=$null;$live=$null;$comparison=$null
$status='Blocked';$reason='RecoveryPreflight';$recoveryStage='ResolveRoot';$failureType=$null;$snapshotUnchanged=$false;$backupVerified=$false;$processChanged=$false;$backupLengthMatched=$false;$nativeExit=$null;$nativeStage=$null;$nativeHResult=$null
try{
    $root=Get-Fast2cLocalPath $PilotRoot $true
    if([IO.Path]::GetFileName($root) -cnotmatch '^OPA-FAST2C-[a-f0-9]{32}$'){throw 'PilotRootName'}
    if(Test-Path -LiteralPath (Join-Path $root 'OutlookPOP3Archive-Transactions')){throw 'RecoverySafeHistoryPresent'}
    # Read only, never create or truncate an original lease. A claimed FAST2c
    # root must already contain the lease. Hold it through final snapshot check.
    $recoveryStage='AcquireLease'
    $leasePath=Join-Path $root 'Fast2c.pilot.lease'
    if(Test-Path -LiteralPath $leasePath){
        $leasePath=Get-Fast2cLocalPath $leasePath
        $lease=[IO.FileStream]::new($leasePath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
    }
    $recoveryStage='ReadSnapshot'
    $snapshot=Read-Fast3aSnapshot $root
    $recoveryStage='ReplayJournal'
    $state=Get-Fast3aJournalState -Records $snapshot.Records -Root $root
    if($state.OwnerPresent -and $null -eq $lease){throw 'RecoveryLeaseMissing'}
    $recoveryStage='CheckBackup'
    $backupPath=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.backup.pst')
    $backupLease=[IO.FileStream]::new($backupPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $backupLengthMatched=$backupLease.Length -eq $state.Backup.Length
    if(-not $backupLengthMatched){throw 'RecoveryBackupLength'}
    if($VerifyBackup){
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=([BitConverter]::ToString($sha.ComputeHash($backupLease))).Replace('-','')}finally{$sha.Dispose()}
        if($actual -ine $state.Backup.OriginalSha256){throw 'RecoveryBackupHash'}
        $backupVerified=$true
    }
    $recoveryStage='JournalReplayed'
    $status=$state.JournalStatus;$reason='RecordedEvidenceOnly'
    if($Observe -and $state.IntentPresent){
        $recoveryStage='ResolveLiveContext'
        $source=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.pst')
        $destination=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-destination.pst')
        $Year=[int]$state.Intent.Year;$Quarter=[int]$state.Intent.Quarter;$SourceFolderName=[string]$state.Intent.SourceFolderName
        $current=Get-PilotContext $source $destination
        Assert-Fast3aContextEqual $state.Intent.Context $current -AllowNewProcess
        $processChanged=([string]$current.Pid -cne [string]$state.Intent.Context.Pid -or [string]$current.Start -cne [string]$state.Intent.Context.Start)
        $recoveryStage='VerifyObserver'
        $binary=Get-Fast2cLocalPath (Join-Path $PSScriptRoot 'OPAFast3aObserver.exe')
        $hashLines=@(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SHA256SUMS.txt') | Where-Object {$_ -match '^[a-fA-F0-9]{64}  OPAFast3aObserver\.exe$'})
        if($hashLines.Count -ne 1){throw 'RecoveryObserverManifest'}
        $binaryLease=[IO.FileStream]::new($binary,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=([BitConverter]::ToString($sha.ComputeHash($binaryLease))).Replace('-','')}finally{$sha.Dispose()}
        if($actual -ine ($hashLines[0] -split ' ')[0]){throw 'RecoveryObserverHash'}
        # New nonce and current PID/start for this read-only request. The
        # original request hash was independently replayed above, unchanged.
        $nonce=[guid]::NewGuid().ToString('N')
        $request=New-Fast3aRequest -Intent $state.Intent -Context $current -Limit $state.OriginalLimit -Nonce $nonce
        $recoveryStage='NativeObservation'
        $read=Invoke-Fast2cNative $binary '--observe' $request $TimeoutSeconds
        $nativeExit=$read.ExitCode
        if($read.ExitCode -ne 0){
            if($read.Output.Trim() -cmatch ('^OPA-FAST2C/1 '+$nonce+' Blocked ([A-Za-z][A-Za-z0-9]{0,31}) ([0-9]{1,10})$')){
                $nativeStage=$Matches[1];$nativeHResult=('0x{0:X8}' -f [uint32]$Matches[2])
            }
            throw 'RecoveryObservationUnavailable'
        }
        $recoveryStage='ValidateObservation'
        $live=ConvertFrom-Fast2cObservation $read.Output $nonce @($state.Intent.Items)
        Assert-Fast3aContextEqual $current (Get-PilotContext $source $destination)
        $comparison=Compare-Fast3aRecovery $state $live
        $status=$comparison.Status;$reason='IndependentReadOnlyObservation'
    }elseif($Observe){$reason='NoRecordedIntentToObserve'}
    $recoveryStage='CheckSnapshot'
    $snapshotUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root
    if(-not $snapshotUnchanged){throw 'RecoveryEvidenceChanged'}
    $recoveryStage='Completed'
}catch{
    $failureType=$_.Exception.GetType().Name
    $status='Blocked';$reason='RecoveryFailure'
    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
    $comparison=$null;$live=$null
    if($null -ne $snapshot){try{$snapshotUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root}catch{$snapshotUnchanged=$false}}
}finally{
    if($binaryLease){$binaryLease.Dispose()};if($backupLease){$backupLease.Dispose()}
    Close-Fast3aSnapshot $snapshot
    if($lease){$lease.Dispose()}
}
$result=[ordered]@{Schema='OPA.Fast3a.Recovery.1';Status=$status;Reason=$reason;RecoveryStage=$recoveryStage;FailureType=$failureType;SnapshotUnchanged=$snapshotUnchanged;BackupLengthMatched=$backupLengthMatched;BackupHashVerifiedThisRun=$backupVerified;
    JournalStatus=$(if($null -ne $state){$state.JournalStatus}else{'NotEvaluated'});
    OwnerPresent=$(if($null -ne $state){$state.OwnerPresent}else{$null});IntentPresent=$(if($null -ne $state){$state.IntentPresent}else{$null});ReturnPresent=$(if($null -ne $state){$state.ReturnPresent}else{$null});OutcomePresent=$(if($null -ne $state){$state.OutcomePresent}else{$null});
    Planned=$(if($null -ne $state){$state.Planned}else{0});OriginalLimit=$(if($null -ne $state){$state.OriginalLimit}else{$null});RequestHashMatched=($null -ne $state -and $state.RequestHashMatched);
    HistoricalMoveInvocations=$(if($null -ne $state){$state.HistoricalMoveInvocations}else{$null});HistoricalProviderHResult=$(if($null -ne $state -and $null -ne $state.HistoricalProviderHResult){'0x{0:X8}' -f $state.HistoricalProviderHResult}else{$null});
    OutlookProcessChanged=$processChanged;NativeExitCode=$nativeExit;NativeStage=$nativeStage;NativeHResult=$nativeHResult;LiveObservationPerformed=($null -ne $comparison);
    HistoricalOutcomeMatched=($null -ne $comparison -and $comparison.HistoricalOutcomeMatched);RecordedOutcomeMismatches=$(if($null -ne $comparison){$comparison.RecordedOutcomeMismatches}else{$null});
    MovedObserved=$(if($null -ne $comparison){$comparison.MovedObserved}else{$null});NotMovedObserved=$(if($null -ne $comparison){$comparison.NotMovedObserved}else{$null});Unknown=$(if($null -ne $comparison){$comparison.Unknown}else{$null});
    RecoveryReceiptWritten=$false;AutomaticRetryAllowed=$false;NextGroupAuthorized=$false;WriterPermit=$false;MoveInvocations=0;SafeVerified=$false;PersistentLegacyWriterFenceProven=$false;ProductionReady=$false}
[pscustomobject]$result
