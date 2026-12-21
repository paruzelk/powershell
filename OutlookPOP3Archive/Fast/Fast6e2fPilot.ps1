#requires -Version 5.1
# The token commits to the reviewed plan, never to serialized COM objects or
# caller-provided item lists. The only input reused on Execute is the cutoff.
function Get-OPAFast6e2fDigest($History,$Report,[int]$Months){
    $routes=$History.Routes
    $ctx=$History.Context
    $data=[ordered]@{
        Schema='OPA.Fast6e2f.Plan.1';Owner=$History.Owner.Hash;Tail=$History.Index.PreviousHash
        Safe=$History.Safe.FileHash;Stamp=$History.Stamp;Pid=$ctx.Pid;Start=$ctx.Start
        Months=$Months;Cutoff=$Report.CutoffFileTime;Limit=$Report.BatchSize
        Snapshot=$routes.SnapshotHash;Plan=$routes.PlanHash
        Inventory=(Get-Fast6e1SnapshotHash $routes.Inventory.Paths)
        Bindings=$routes.Bindings.ToArray()
    }
    $json=ConvertTo-Json -InputObject $data -Depth 4 -Compress
    Get-Fast2cHash ([Text.Encoding]::UTF8.GetBytes($json))
}

function Assert-OPAFast6e2fScope($History,$Session){
    Assert-OPAFast6e2cScope $History (Get-Fast6e2Context $History.Source $Session.Profile)
    Assert-Fast6e1SourceContext $Session.Namespace $History.Source $Session.Profile $History.Context
    if((Get-OPAFast6e2dStamp $History.Lease) -cne $History.Stamp){throw 'SafeInventoryChanged'}
}

function Get-OPAFast6e2fSafeIds($History,[string]$Path){
    if(-not $History.Safe.Proof.ContainsKey($Path)){throw 'ArchiveOwnershipUnproven'}
    if(-not $History.ContainsKey('ArchiveIdsByPath')){
        $ids=@{}
        foreach($archive in $History.Safe.Archives){$ids.Add($archive,@{})}
        foreach($pair in $History.Safe.Moved.Values){
            $part,$id=$pair -split '/',2
            $ids[$History.Safe.Archives[[int]$part]][$id]=$true
        }
        $History.ArchiveIdsByPath=$ids
    }
    return $History.ArchiveIdsByPath[$Path]
}

function Get-OPAFast6e2fFolders($Session){
    $map=@{}
    foreach($folder in @(Get-OPAFast6e2bFolders $Session)){$map.Add($folder.Id,$folder)}
    return $map
}

function Confirm-OPAFast6e2fGroup($History,$Session,$Map,$Observer,$Report,[int]$TimeoutSeconds){
    $ledger=$History.Index
    $claim=$ledger.Pending.Claim.Record
    $Report.Stage='IndependentReceipt'
    Assert-OPAFast6e2fScope $History $Session
    $safeIds=Get-OPAFast6e2fSafeIds $History $claim.ArchivePst
    if(-not (Get-Fast6e1ArchiveWitness $Session.Namespace $claim.Context.DestinationStore $History.Safe.Proof[$claim.ArchivePst])){
        throw 'HistoricalWitnessUnavailable'
    }
    $obs=Confirm-Fast6e2Pending $Session $History.Lease $History.Owner $ledger $Map $Observer.Path $TimeoutSeconds $safeIds
    $Report.JournalWrites++
    $Report.Pending=$false
    $Report.LedgerGroups=$ledger.Sequence
    $Report.GroupsCompleted++
    $Report.MovedObserved+=$obs.MovedObserved
    $Report.NotMovedObserved+=$obs.NotMovedObserved
}

function Invoke-OPAFast6e2fRecovery($Lease,$ProfileName,$Report,[int]$TimeoutSeconds){
    $Report.Stage='Recovery'
    $ctx=Get-Fast6e2Context $Lease.Source $ProfileName
    $owner=Get-Fast6e2EnrolledOwner $Lease $ctx
    $ledger=Read-Fast6e2Ledger $Lease.Fast6e2Directory $owner -Compact
    $Report.LedgerGroups=$ledger.Sequence
    $Report.Pending=$null -ne $ledger.Pending
    if($Report.Pending){
        $history=@{Source=$Lease.Source;Lease=$Lease;Owner=$owner;Context=$ctx;Enrolled=$true;Index=$ledger}
        Open-OPAFast6e2dIndex $history $ProfileName $false $Report
        $session=$null;$observer=$null
        try{
            $session=Open-OPAFast6e2aSession $ctx $ProfileName
            $map=Get-OPAFast6e2fFolders $session
            $observer=Open-Fast6d3Binary 'OPAFast6e1Observer.exe'
            Confirm-OPAFast6e2fGroup $history $session $map $observer $Report $TimeoutSeconds
            $Report.Reason='IndependentReceipt'
        }finally{
            if($null -ne $observer){$observer.Lease.Dispose()}
            if($null -ne $session){Close-Fast1ParityContext $session}
        }
    }else{$Report.Reason='NoPendingClaim'}
    $Report.Status='RecoveryCompleted'
    $Report.Stage='Completed'
}

function New-OPAFast6e2fTargets($History,$Session,$Map,$Observer,$Report,[int]$TimeoutSeconds){
    $routes=$History.Routes
    $work=[Collections.Generic.List[object]]::new()
    $Report.Stage='Bind'
    Assert-OPAFast6e2eInventory $routes
    foreach($g in $routes.Groups){
        $folder=$Map[$g.SourceFolderId]
        $check=Get-OPAFast6e2eBinding $routes $Session $folder $g @{}
        if(-not $check.Witness -or $check.Key -cne $routes.Bindings[$work.Count]){throw 'DestinationChanged'}
        $mode=if($folder.Sent){'S'}else{'R'}
        if($mode -cne $g.Items[0].DateMode){throw 'SourceDateModeChanged'}
        $work.Add(@{Group=$g;Key=$check.Key;Binding=$check.Binding;Folder=$folder})
    }
    # Finish preparation and native observations for ALL groups before any intent.
    $Report.Stage='Prepare'
    foreach($target in $work){
        $g=$target.Group
        $binding=$target.Binding
        if($binding.State -ceq 'FolderMissing'){
            Assert-OPAFast6e2fScope $History $Session
            $created=New-Fast6e2Folders $Session.Namespace $History.Context.Store $g.ArchivePst @($g.TargetSegments) $binding $Report
            $check=Get-OPAFast6e2eBinding $routes $Session $target.Folder $g @{}
            if(-not $check.Witness -or $check.State -cne 'FolderBound' -or $check.Binding.StoreId -ine $created.StoreId -or
               $check.Binding.RootId -ine $created.RootId -or $check.Binding.FolderId -ine $created.FolderId){throw 'FolderCreationChanged'}
            $target.Key=$check.Key
            $target.Binding=$check.Binding
        }
    }
    $Report.Stage='Preclaim'
    foreach($target in $work){
        $g=$target.Group
        $check=Get-OPAFast6e2eBinding $routes $Session $target.Folder $g @{}
        if(-not $check.Witness -or $check.Key -cne $target.Key){throw 'DestinationChanged'}
        $route=Get-Fast6e2RouteContext $Session $target.Folder $check.Binding $g
        $nonce=[guid]::NewGuid().ToString('N')
        $req=New-Fast6e1GroupRequest $g $route $check.Binding $Report.Cutoff $nonce
        $obs=Read-Fast6e2Observation $req $nonce $Observer.Path $TimeoutSeconds
        if($obs.Unknown -or $obs.MovedObserved -or $obs.NotMovedObserved -ne $g.Items.Count){throw 'PreclaimConflict'}
        $Report.Prechecked+=$g.Items.Count
    }
    if($Report.Prechecked -ne $Report.Planned){throw 'PreclaimAccounting'}
    return $work.ToArray()
}

function Invoke-OPAFast6e2fBatch($Capture,$Report,$ProfileName,[int]$TimeoutSeconds){
    $history=$Capture.History
    $ledger=$history.Index
    $journal=$history.Lease.Fast6e2Directory
    $session=$null;$observer=$null;$writer=$null
    try{
        $Report.Stage='Admission'
        $observer=Open-Fast6d3Binary 'OPAFast6e1Observer.exe'
        $writer=Open-Fast6d3Binary 'OPAFast6e2Writer.exe'
        $session=Open-OPAFast6e2aSession $history.Context $ProfileName
        Assert-OPAFast6e2fScope $history $session
        $map=Get-OPAFast6e2fFolders $session
        $work=@(New-OPAFast6e2fTargets $history $session $map $observer $Report $TimeoutSeconds)
        $expected=$Capture.Manifest
        foreach($target in $work){
            $Report.Stage='Recheck'
            Assert-OPAFast6e2fScope $history $session
            $now=Get-OPAFast6e2cManifest $journal
            if((Get-Fast6e1SnapshotHash $now) -cne (Get-Fast6e1SnapshotHash $expected)){throw 'IndexHistoryChanged'}
            $g=$target.Group
            $check=Get-OPAFast6e2eBinding $history.Routes $session $target.Folder $g @{}
            if(-not $check.Witness -or $check.Key -cne $target.Key){throw 'DestinationChanged'}
            $route=Get-Fast6e2RouteContext $session $target.Folder $check.Binding $g
            $record=New-Fast6e2Claim $g $route $check.Binding $Report.Cutoff $history.Owner $ledger
            $paths=Get-Fast6d3GroupPaths $journal $record.Sequence
            $Report.Stage='Intent'
            $Report.Pending=$true
            $claim=Write-Fast5Record $paths.Intent $record
            $Report.JournalWrites++
            Assert-Fast6e2Claim $claim.Record $history.Owner $ledger.PreviousHash ($ledger.Sequence+1)
            $ledger.Pending=[pscustomobject]@{Paths=$paths;Claim=$claim;Return=$null}
            $wire=Get-Fast6e2Wire (Convert-Fast6e2ClaimRequest $claim.Record $route)
            $arg=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($paths.Guard)).Replace('-','')
            $Report.Stage='NativeMove'
            $Report.WriterLaunches++
            $Report.CallOutcomeUncertain=$true
            $native=Invoke-Fast5bNative $writer.Path ('--move '+$arg) $wire $TimeoutSeconds
            if($native.ExitCode -ne 0){throw 'Fast6e2WriterFailed'}
            $reply=ConvertFrom-Fast5bLifecycle $native.Output
            if($reply.Output -cnotmatch ('^OPA-FAST2C/1 '+$record.Nonce+' Returned ([0-9]{1,10}) 1$')){throw 'Fast6e2Return'}
            $hr=[long]$Matches[1]
            if($hr -gt 4294967295){throw 'Fast6e2HResult'}
            $Report.MoveInvocations++
            $Report.CallOutcomeUncertain=$false
            $ledger.Pending.Return=Write-Fast5Record $paths.Return ([ordered]@{Schema='OPA.Fast6d3.Return.1';IntentHash=$claim.Hash;ProviderHResult=$hr;MoveInvocations=1})
            $Report.JournalWrites++
            Confirm-OPAFast6e2fGroup $history $session $map $observer $Report $TimeoutSeconds
            $expected=Get-OPAFast6e2cManifest $journal
        }
        $Report.Stage='Readback'
        $cold=Read-Fast6e2Ledger $journal $history.Owner -Compact
        if($null -ne $cold.Pending -or $cold.Sequence -ne $ledger.Sequence -or $cold.PreviousHash -cne $ledger.PreviousHash -or
           $Report.MovedObserved+$Report.NotMovedObserved -ne $Report.Planned){throw 'BatchReadbackFailed'}
        $Report.Status=if($Report.NotMovedObserved){'CompletedWithSkips'}else{'BatchCompleted'}
        $Report.Stage='Completed'
        $Report.Reason='SingleBatchLimit'
    }finally{
        foreach($bin in @($observer,$writer)){if($null -ne $bin){$bin.Lease.Dispose()}}
        if($null -ne $session){Close-Fast1ParityContext $session}
    }
}

function Invoke-OPAFast6e2fPilot {
    [CmdletBinding()]
    param([string]$SourcePst,[string]$ProfileName,[switch]$ConfirmTestPst,
          [ValidateRange(1,120)][int]$OlderThanMonths=12,[ValidateRange(1,500)][int]$BatchSize=500,
          [ValidateRange(5,300)][int]$TimeoutSeconds=180,
          [switch]$Execute,$ApprovedPlan,[switch]$ConfirmBackup,[switch]$ConfirmDirectoryFence,
          [switch]$AcceptReducedVerification,[switch]$RecoverOnly)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $lease=$null
    $r=[pscustomobject]@{
        Schema='OPA.Fast6e2f.Pilot.1';Status='Blocked';Stage='Input';Reason='Input'
        BatchSize=$BatchSize;Cutoff=$null;CutoffFileTime=0;PlanDigest='';PlanMatched=$false
        Planned=0;ReadyItems=0;FolderCreationItems=0;ReviewItems=0;NewArchiveItems=0
        RouteStatus='NotEvaluated';DestinationStates=@();Prechecked=0;CreatedFolders=0
        SafeIndexMode='None';SafeIndexBytes=0;SafeIndexDigest='';SafeCheckpoints=0;SafeMoved=0
        SafeArchivePaths=0;SafeExclusions=0;SafeHeld=0;SafeThreat=0;SafeDeferred=0
        SafeHistoryRead=$false;CacheWrites=0;LedgerGroups=0;GroupsCompleted=0;Pending=$false
        WriterLaunches=0;MoveInvocations=0;CallOutcomeUncertain=$false;JournalWrites=0
        MovedObserved=0;NotMovedObserved=0;PlanningMs=0.0;TotalMs=0.0;ProductionReady=$false
    }
    try{
        if(-not $ConfirmTestPst -or -not $ProfileName.Trim() -or $ProfileName -ieq 'OPA-FAST2C'){throw 'ExplicitTestOnly'}
        if($RecoverOnly -and ($Execute -or $null -ne $ApprovedPlan)){throw 'ChooseOneMode'}
        if($Execute -and (-not $ConfirmBackup -or -not $ConfirmDirectoryFence -or -not $AcceptReducedVerification -or
            $null -eq $ApprovedPlan)){throw 'ExplicitAdmissionRequired'}
        if(-not $Execute -and $null -ne $ApprovedPlan){throw 'ExecuteRequired'}
        $cutoff=(Get-Date).AddMonths(-$OlderThanMonths)
        if($Execute){
            if($ApprovedPlan.Schema -cne $r.Schema -or $ApprovedPlan.Status -cne 'PlanReady' -or
               $ApprovedPlan.PlanDigest -cnotmatch '^[A-F0-9]{64}$' -or $ApprovedPlan.BatchSize -ne $BatchSize){throw 'InvalidApprovedPlan'}
            $fixed=[datetime]::FromFileTimeUtc([long]$ApprovedPlan.CutoffFileTime).ToLocalTime()
            if($fixed -gt $cutoff){throw 'CutoffTooRecent'}
            $cutoff=$fixed
        }
        $source=Get-Fast2cLocalPath $SourcePst
        $r.Stage='Leases'
        $lease=Open-Fast6e1LiveLease $source -Enrolled
        if($RecoverOnly){
            Invoke-OPAFast6e2fRecovery $lease $ProfileName $r $TimeoutSeconds
            return $r
        }
        $r.Cutoff=$cutoff
        $r.CutoffFileTime=$cutoff.ToFileTimeUtc()
        $r.Stage='Planning'
        $capture=@{Lease=$lease}
        $plan=Invoke-OPAFast6e2cIndex $source $ProfileName $true $cutoff $BatchSize $TimeoutSeconds -UseSafeIndex -CheckRoutes -RouteCapture $capture
        $r.PlanningMs=$plan.TotalMs
        foreach($name in @('LedgerGroups','Pending','SafeIndexMode','SafeIndexBytes','SafeIndexDigest','SafeCheckpoints',
            'SafeMoved','SafeArchivePaths','SafeExclusions','SafeHeld','SafeThreat','SafeDeferred','SafeHistoryRead','CacheWrites',
            'RouteStatus','ReadyItems','FolderCreationItems','NewArchiveItems','Planned','ReviewItems','DestinationStates')){
            if($plan.PSObject.Properties[$name]){$r.$name=$plan.$name}
        }
        if($plan.Status -cne 'DiagnosticsCompleted'){
            $r.Status=$plan.Status;$r.Reason=$plan.Reason;$r.Stage=$plan.Stage
            return $r
        }
        $r.Stage='Admission'
        if(-not $capture.ContainsKey('History') -or -not $plan.PersistentLegacyWriterFenceProven -or
           $plan.SafeIndexMode -cne 'Reuse' -or $plan.SafeHistoryRead -or $plan.CacheWrites){throw 'ExistingSafeIndexRequired'}
        if($r.RouteStatus -ceq 'NoEligibleMessages'){
            $r.Status='NoEligibleMessages';$r.Reason='SelectionExhausted';$r.Stage='Completed'
            return $r
        }
        if($r.RouteStatus -cnotin @('ReadyReadOnly','PreparationRequired') -or $r.ReviewItems -or
           $r.NewArchiveItems -or $plan.CapacityDeferred -or $r.Planned -lt 1 -or $r.Planned -gt $BatchSize -or
           $r.Planned -ne $r.ReadyItems+$r.FolderCreationItems){throw 'RoutesNotAdmissible'}
        if(-not $plan.MovedObserved -and $BatchSize -gt 10){throw 'Fast6e2FirstBatchLimit10'}
        if($plan.LedgerGroups+$r.DestinationStates.Count -gt 9999){throw 'Fast6d3SequenceLimit'}
        $r.PlanDigest=Get-OPAFast6e2fDigest $capture.History $r $OlderThanMonths
        if(-not $Execute){
            $r.Status='PlanReady';$r.Stage='Completed';$r.Reason='ReadOnlySingleBatch'
            return $r
        }
        if($r.PlanDigest -cne $ApprovedPlan.PlanDigest){throw 'ApprovedPlanChanged'}
        $r.PlanMatched=$true
        Invoke-OPAFast6e2fBatch $capture $r $ProfileName $TimeoutSeconds
    }catch{
        $r.Reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$_.Exception.Message}else{'PilotFailure'}
        $r.Status=if($r.Pending){'RecoveryRequired'}elseif($r.GroupsCompleted){'BatchStopped'}else{'Blocked'}
    }finally{
        Close-Fast6e1LiveLease $lease
        $r.TotalMs=[math]::Round($watch.Elapsed.TotalMilliseconds,3)
    }
    return $r
}
