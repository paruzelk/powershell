#requires -Version 5.1
[CmdletBinding()]param(
    [Parameter(Mandatory=$true)][string]$PilotRoot,
    [ValidateRange(10,300)][int]$TimeoutSeconds=120
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast5iAudit.ps1')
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
$root=$null;$snapshot=$null;$lease=$null;$backupLease=$null;$observer=$null;$ledger=$null
$journalBefore=$null;$metadataBefore=$null;$dir=$null;$originalUnchanged=$false;$ledgerUnchanged=$false;$metadataUnchanged=$false
$status='Blocked';$stage='Preflight';$reason='Fast5iPreflight';$failureType=$null;$sequence=$null;$provenance=$false;$independentMatched=$false;$eligible=$null;$receipt=$null;$observed=$null;$items=@();$metrics=[Collections.Generic.List[object]]::new()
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
    if($null -eq $ledger -or -not $ledger.Fast5Present -or $ledger.Terminal -or $null -ne $ledger.Pending -or $null -eq $ledger.LastReceipt -or $ledger.Completed -lt 2){throw 'Fast5iSettledLedgerRequired'}
    $journalBefore=Get-Fast5iLedgerDigest $dir
    $metadataBefore=Get-Fast5cJournalMetadata $dir
    $sequence=[int]$ledger.Completed;$intent=$ledger.LastIntent;$receipt=$ledger.LastReceipt;$items=@($intent.Record.Items)
    $stage='ReceiptProvenance'
    $returned=Read-Fast5Record (Get-Fast3bPath $dir $sequence 'return')
    $previous=Read-Fast5Record (Get-Fast3bPath $dir ($sequence-1) 'receipt')
    Assert-Fast5iReceipt $intent $returned $receipt $previous
    $provenance=$true
    $stage='LivePreflight'
    $source=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.pst')
    $destination=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-destination.pst')
    $Year=[int]$state.Intent.Year;$Quarter=[int]$state.Intent.Quarter;$SourceFolderName=[string]$state.Intent.SourceFolderName
    $context=Get-PilotContext $source $destination
    Assert-Fast3aContextEqual $state.Intent.Context $context -AllowNewProcess
    Assert-Fast3aContextEqual $intent.Record.Context $context -AllowNewProcess
    $observer=Open-Fast3bBinary 'OPAFast5bObserver.exe'
    $stage='IndependentReadback'
    $nonce=[guid]::NewGuid().ToString('N')
    $request=New-Fast5Request -Intent $intent.Record -Context $context -Limit $intent.Record.Limit -Nonce $nonce
    $read=Invoke-Fast5bMeasuredNative $observer.Path '--observe' $request $TimeoutSeconds $stage $metrics
    if($read.ExitCode -ne 0){throw 'Fast5iObservationUnavailable'}
    $observed=ConvertFrom-Fast5Observation $read.Output $nonce $items
    Assert-Fast3aContextEqual $context (Get-PilotContext $source $destination)
    Assert-Fast5ePostMatch $receipt.Record.Observation $observed $items
    $independentMatched=$true
    $stage='RemainingPlan'
    $empty=[pscustomobject]@{LowerFileTime=$state.Intent.LowerFileTime;UpperFileTime=$state.Intent.UpperFileTime;Items=@()}
    $nonce=[guid]::NewGuid().ToString('N')
    $request=New-Fast5bTailRequest $empty $context 500 $nonce $ledger ([guid]::NewGuid().ToString('N')) $items
    $read=Invoke-Fast5bMeasuredNative $observer.Path '--plan-tail' $request $TimeoutSeconds $stage $metrics
    if($read.ExitCode -ne 0){throw 'Fast5iPlanUnavailable'}
    $plan=ConvertFrom-Fast5bTailPlan $read.Output $nonce 500 $state.Intent.LowerFileTime $state.Intent.UpperFileTime $items
    Assert-Fast3aContextEqual $context (Get-PilotContext $source $destination)
    Assert-Fast5ePostMatch $receipt.Record.Observation $plan.Tail $items
    $eligible=$plan.Stats.Eligible
    $stage='EvidenceReadback'
    $originalUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root
    $ledgerUnchanged=(Get-Fast5iLedgerDigest $dir) -ceq $journalBefore
    $metadataUnchanged=(Get-Fast5cJournalMetadata $dir) -ceq $metadataBefore
    if(-not $originalUnchanged -or -not $ledgerUnchanged -or -not $metadataUnchanged){throw 'Fast5iEvidenceChanged'}
    $status='AuditCompleted';$reason='PersistedHostReceiptIndependentlyConfirmed';$stage='Completed'
}catch{
    $failureType=$_.Exception.GetType().Name;$reason='Fast5iFailure'
    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
    if($null -ne $snapshot){try{$originalUnchanged=Test-Fast3aSnapshotUnchanged $snapshot $root}catch{$originalUnchanged=$false}}
    if($null -ne $journalBefore){try{$ledgerUnchanged=(Get-Fast5iLedgerDigest $dir) -ceq $journalBefore}catch{$ledgerUnchanged=$false}}
    if($null -ne $metadataBefore){try{$metadataUnchanged=(Get-Fast5cJournalMetadata $dir) -ceq $metadataBefore}catch{$metadataUnchanged=$false}}
}finally{
    if($observer){$observer.Lease.Dispose()}
    if($backupLease){$backupLease.Dispose()};Close-Fast3aSnapshot $snapshot;if($lease){$lease.Dispose()}
}
$watch.Stop()
[pscustomobject][ordered]@{
    Schema='OPA.Fast5i.Audit.1';Status=$status;Reason=$reason;Stage=$stage;FailureType=$failureType
    Sequence=$sequence;Planned=$items.Count;ReceiptProvenanceValidated=$provenance;IndependentReceiptMatched=$independentMatched
    HostReceiptIndependentlyConfirmed=($status -ceq 'AuditCompleted' -and $provenance -and $independentMatched)
    IndependentlyMoved=$(if($observed){$observed.MovedObserved}else{$null});EligibleRemaining=$eligible
    GroupsCompletedTotal=$(if($ledger){$ledger.Completed}else{0});MovedObservedTotal=$(if($ledger){$ledger.Moved}else{0})
    OriginalSnapshotUnchanged=$originalUnchanged;LedgerContentUnchanged=$ledgerUnchanged;LedgerMetadataUnchanged=$metadataUnchanged
    TotalMs=[Math]::Round($watch.Elapsed.TotalMilliseconds,2);NativeProcesses=$metrics.Count;NativeTimings=$metrics.ToArray()
    MoveInvocations=0;WriterPermit=$false;JournalWrites=0;BackupHashRecomputed=$false;ProductionReady=$false
}
