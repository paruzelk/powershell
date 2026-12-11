#requires -Version 5.1
[CmdletBinding()]param(
    [Parameter(Mandatory=$true)][string]$PilotRoot,
    [ValidateRange(1,5)][int]$Repetitions=3,
    [ValidateRange(1,500)][int]$GroupSize=500,
    [ValidateRange(10,300)][int]$TimeoutSeconds=120
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast5dHost.ps1')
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

$watch=[Diagnostics.Stopwatch]::StartNew()
$channel=$null;$shutdown=$null;$startupMs=$null;$initMs=$null;$hostWatch=$null;$hostTotalMs=$null
$root=$null;$snapshot=$null;$lease=$null;$backupLease=$null;$observer=$null;$ledger=$null
$samples=[Collections.Generic.List[object]]::new()
$status='Blocked';$stage='Preflight';$reason='Fast5cPreflight';$failureType=$null
$originalUnchanged=$false;$ledgerMetadataUnchanged=$false;$planDigest=$null;$tailDigest=$null
$eligible=$null;$planned=$null;$sourceRows=$null;$destinationRows=$null;$journalBefore=$null
try{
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
    $dir=Get-Fast2cLocalPath (Join-Path $root 'Fast3b') $true
    $stage='ReplayLedger'
    $ledger=Get-Fast5Ledger $dir $snapshot $state
    if($null -eq $ledger -or -not $ledger.Fast5Present -or $ledger.Terminal -or $null -ne $ledger.Pending -or $null -eq $ledger.LastReceipt){throw 'Fast5cRequiresSettledLedger'}
    $journalBefore=Get-Fast5cJournalMetadata $dir
    $tailIntent=$ledger.LastIntent.Record;$tailItems=@($tailIntent.Items);$expected=$ledger.LastReceipt.Record.Observation
    $stage='LivePreflight'
    $source=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.pst')
    $destination=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-destination.pst')
    $Year=[int]$state.Intent.Year;$Quarter=[int]$state.Intent.Quarter;$SourceFolderName=[string]$state.Intent.SourceFolderName
    $context=Get-PilotContext $source $destination
    Assert-Fast3aContextEqual $state.Intent.Context $context -AllowNewProcess
    $observer=Open-Fast3bBinary 'OPAFast5dHost.exe'
    $empty=[pscustomobject]@{LowerFileTime=$state.Intent.LowerFileTime;UpperFileTime=$state.Intent.UpperFileTime;Items=@()}
    $runId=[guid]::NewGuid().ToString('N')
    $stage='HostStartup';$hostWatch=[Diagnostics.Stopwatch]::StartNew()
    $channel=Open-Fast5dChannel $observer.Path $TimeoutSeconds
    $startupMs=$channel.StartupMs;$initMs=$channel.InitMs
    for($iteration=1;$iteration -le $Repetitions;$iteration++){
        # Alternate order to reduce systematic warm-up/cache bias.
        $phases=if($iteration%2){@('Combined','PlanOnly','ObserveOnly')}else{@('ObserveOnly','PlanOnly','Combined')}
        foreach($phase in $phases){
            $stage=$phase
            Assert-Fast3aContextEqual $context (Get-PilotContext $source $destination)
            $nonce=[guid]::NewGuid().ToString('N')
            switch -CaseSensitive ($phase){
                'Combined'{$mode='--plan-tail';$request=New-Fast5bTailRequest $empty $context $GroupSize $nonce $ledger $runId $tailItems}
                'PlanOnly'{$mode='--plan-filtered';$request=New-Fast5FilteredRequest $empty $context $GroupSize $nonce $ledger $runId}
                'ObserveOnly'{$mode='--observe';$request=New-Fast5Request -Intent $tailIntent -Context $context -Limit $tailIntent.Limit -Nonce $nonce}
                default{throw 'Fast5cPhase'}
            }
            $r=Invoke-Fast5dSample $channel $nonce $phase $request $iteration
            Assert-Fast3aContextEqual $context (Get-PilotContext $source $destination)
            $plan=$null;$observation=$null
            if($phase -ceq 'Combined'){
                $combined=ConvertFrom-Fast5bTailPlan $r.Output $nonce $GroupSize $state.Intent.LowerFileTime $state.Intent.UpperFileTime $tailItems
                $plan=$combined;$observation=$combined.Tail
            }elseif($phase -ceq 'PlanOnly'){
                $plan=ConvertFrom-Fast5FilteredPlan $r.Output $nonce $GroupSize $state.Intent.LowerFileTime $state.Intent.UpperFileTime
            }else{
                $observation=ConvertFrom-Fast5Observation $r.Output $nonce $tailItems
            }
            if($null -ne $plan){
                $digest=Get-Fast5cPlanDigest $plan
                if($null -eq $planDigest){$planDigest=$digest;$eligible=$plan.Stats.Eligible;$planned=@($plan.Items).Count}
                elseif($digest -cne $planDigest){throw 'Fast5cPlanChanged'}
            }
            if($null -ne $observation){
                Assert-Fast5bTail $observation $expected $tailItems
                $digest=Get-Fast5cTailDigest $observation
                if($null -eq $tailDigest){$tailDigest=$digest;$sourceRows=$observation.SourceRowsAfter;$destinationRows=$observation.DestinationRowsAfter}
                elseif($digest -cne $tailDigest){throw 'Fast5cTailChanged'}
            }
            [void]$samples.Add($r.Metric)
        }
    }
    $stage='HostShutdown'
    $shutdown=Stop-Fast5dChannel $channel
    $hostTotalMs=[Math]::Round($hostWatch.Elapsed.TotalMilliseconds,3)
    $stage='EvidenceReadback'
    $originalUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root
    $ledgerMetadataUnchanged=(Get-Fast5cJournalMetadata $dir) -ceq $journalBefore
    if(-not $originalUnchanged -or -not $ledgerMetadataUnchanged){throw 'Fast5cEvidenceChanged'}
    $status='DiagnosticsCompleted';$reason='ReusableInitializationReadOnlyComparison';$stage='Completed'
}catch{
    $failureType=$_.Exception.GetType().Name;$reason='Fast5cFailure'
    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
    if($null -ne $snapshot){try{$originalUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root}catch{$originalUnchanged=$false}}
    if($null -ne $journalBefore){try{$ledgerMetadataUnchanged=(Get-Fast5cJournalMetadata $dir) -ceq $journalBefore}catch{$ledgerMetadataUnchanged=$false}}
}finally{
    if($channel){Close-Fast5dChannel $channel}
    if($observer){$observer.Lease.Dispose()}
    if($backupLease){$backupLease.Dispose()};Close-Fast3aSnapshot $snapshot;if($lease){$lease.Dispose()}
}
$watch.Stop()
[pscustomobject][ordered]@{
    Schema='OPA.Fast5d.Diagnostics.1';Status=$status;Reason=$reason;Stage=$stage;FailureType=$failureType
    Repetitions=$Repetitions;SamplesCompleted=$samples.Count;GroupSize=$GroupSize;Eligible=$eligible;PlannedReadOnly=$planned
    SourceRows=$sourceRows;DestinationRows=$destinationRows
    TailItems=$(if($ledger -and $ledger.LastIntent){@($ledger.LastIntent.Record.Items).Count}else{0})
    GroupsCompletedTotal=$(if($ledger){$ledger.Completed}else{0});MovedObservedTotal=$(if($ledger){$ledger.Moved}else{0})
    StablePlanAndTail=($status -ceq 'DiagnosticsCompleted' -and $samples.Count -eq 3*$Repetitions)
    OriginalSnapshotUnchanged=$originalUnchanged;LedgerMetadataUnchanged=$ledgerMetadataUnchanged
    TotalMs=[Math]::Round($watch.Elapsed.TotalMilliseconds,2)
    NativeProcesses=$(if($channel){1}else{0});HostStartupMs=$startupMs;HostInitMs=$initMs;HostTotalMs=$hostTotalMs
    NormalShutdownVerified=($null -ne $shutdown);Shutdown=$shutdown
    FreshSessionVisibilityAfterMoveProven=$false
    Samples=$samples.ToArray();Summary=@(Get-Fast5cSummary $samples.ToArray())
    MoveInvocations=0;WriterPermit=$false;JournalWrites=0;BackupHashRecomputed=$false;ProductionReady=$false
}
