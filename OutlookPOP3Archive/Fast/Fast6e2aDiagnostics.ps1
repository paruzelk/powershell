#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6e2Live.ps1')
. (Join-Path $PSScriptRoot 'Fast6e2aClock.ps1')

function Open-OPAFast6e2aSession($Context,$ProfileName){
    $s=[pscustomobject]@{App=$null;Namespace=$null;Root=$null;Store=$null;Context=$Context;Profile=$ProfileName;Snapshot=$null}
    try{
        $s.App=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
        $s.Namespace=$s.App.GetNamespace('MAPI')
        $s.Root=$s.Namespace.GetFolderFromID($Context.Root,$Context.Store)
        $s.Store=$s.Root.Store
        return $s
    }catch{Close-Fast1ParityContext $s;throw}
}

function Get-OPAFast6e2aHistory($Lease,$Context,$ProfileName,$Meter){
    Set-OPAFast6e2aPhase $Meter ArchiveInventoryMs
    $inventory=@(Get-Fast6cArchiveInventory $Lease.Source)
    Set-OPAFast6e2aPhase $Meter OtherMs
    & (Join-Path $PSScriptRoot 'Test-OPAFast6e1LiveHistory.ps1') -HistoryDirectory $Lease.Directory -OriginalSourcePst $Lease.Source -SourceStoreId $Context.Store -ProfileName $ProfileName -ExistingArchiveParts $inventory.Count -LiveLease $Lease -SourceContext $Context -ReplayProofs -HistoryOnly -Meter $Meter
}

function Set-OPAFast6e2aHistoryReport($Report,$History,$Owner){
    if($null -eq $History){throw 'MissingHistoryResult'}
    foreach($key in @('OriginalSafeHistoryRead','HistorySnapshotDigest','CheckpointCount','SourceIndexCount','ExclusionCount','ProofReplayStatus','ReplayedCheckpoints','ReplayFailedCheckpoints','UnclassifiedEntries','SnapshotUnchanged')){
        if($null -ne $History.PSObject.Properties[$key]){$Report.$key=$History.$key}
    }
    if($Report.ProofReplayStatus -cne 'RecordedProofMatched' -or -not $Report.SnapshotUnchanged -or $Report.UnclassifiedEntries -ne 0 -or -not $History.RecordedProofReplayMatched){
        if($History.Status -cin @('Blocked','Inconclusive','NeedsSafeRecovery','NeedsReview')){throw $History.Reason}
        throw 'Fast6e2HistoryUnproven'
    }
    if($null -ne $Owner -and $Report.HistorySnapshotDigest -cne $Owner.Record.HistoryDigest){throw 'Fast6e2HistoryChanged'}
}

function Set-OPAFast6e2aRawPlan($Report,$Session,$Source,$NativeOutput,$Nonce,$Cutoff,$Meter){
    Set-OPAFast6e2aPhase $Meter NativeDecodeMs
    $d=ConvertFrom-Fast6e1NativeRows $Session $NativeOutput $Nonce $Cutoff -DeferRoutes
    $Report.NativeRows=$d.Rows
    $Report.NativeCandidates=$d.Native.Count
    $Report.ExceptionalNativeRows=$d.Exceptional
    Set-OPAFast6e2aPhase $Meter ArchiveInventoryMs
    $inventory=@(Get-Fast6cArchiveInventory $Source)
    Set-OPAFast6e2aPhase $Meter RoutePlanningMs
    $plan=New-Fast6cRoutePlan -SourcePst $Source -Folders $Session.Snapshot.Folders -Candidates $d.Native.ToArray() -ArchiveParts $inventory -Cutoff $Cutoff -BatchSize $Report.BatchSize
    $Report.RouteSummary=Get-Fast6cRouteSummary $plan
    Set-OPAFast6e2aPhase $Meter MetadataAllocationMs
    $volume=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($Source))
    $a=New-Fast6d1MetadataAllocation -SourcePst $Source -RoutePlan $plan -ArchiveParts $inventory -Metadata $d.Metadata -KeyCounts $d.KeyCounts -FreeBytes $volume.AvailableFreeSpace
    $Report.MetadataAllocation=Get-Fast6d1MetadataSummary $a
    $Report.Planned=$a.Allocation.Allocated
}

function Invoke-OPAFast6e2aAttempt {
    param($Mode,$SourcePst,$ProfileName,$ConfirmTestPst,$Cutoff,$BatchSize,$TimeoutSeconds,$Meter,$Attempt)
    $report=[pscustomobject]@{
        Schema='OPA.Fast6e2a.Diagnostics.1';Mode=$Mode;Status='Blocked';Reason='Input';Stage='Input';AttemptCount=$Attempt
        Cutoff=$Cutoff;BatchSize=$BatchSize;Planned=$null;NativeRows=$null;NativeCandidates=$null;ExceptionalNativeRows=$null
        RawSelectionStatus='NotEvaluated';SnapshotChange='NotEvaluated';HistoryFiltered=$false
        LedgerGroups=$null;Pending=$null;PersistentLegacyWriterFenceProven=$false
        OriginalSafeHistoryRead=$false;HistorySnapshotDigest='';CheckpointCount=$null;SourceIndexCount=$null;ExclusionCount=$null
        ProofReplayStatus='NotEvaluated';ReplayedCheckpoints=$null;ReplayFailedCheckpoints=$null;UnclassifiedEntries=$null;SnapshotUnchanged=$null
        RouteSummary=$null;MetadataAllocation=$null;DestinationStates=@()
        WriterPermit=$false;WriterLaunches=0;MoveInvocations=0;JournalWrites=0;CreatedFolders=0;ProductionReady=$false
    }
    $lease=$null;$session=$null;$owner=$null;$reader=$null
    try{
        Set-OPAFast6e2aPhase $Meter OtherMs
        if($Mode -notin @('FastOnly','HistoryOnly','Integrated') -or -not $ConfirmTestPst -or -not $ProfileName.Trim() -or $ProfileName -ieq 'OPA-FAST2C'){throw 'Fast6e2ExplicitTestOnly'}
        $source=Get-Fast2cLocalPath $SourcePst
        if([IO.Path]::GetExtension($source) -ine '.pst'){throw 'Fast6e1SourcePst'}
        $enrolled=$false
        if($Mode -ne 'FastOnly'){
            Set-OPAFast6e2aPhase $Meter LeaseAcquireMs
            $dir=Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions'
            $journal=Join-Path $dir 'FastHistory'
            $enrolled=Test-Path -LiteralPath $journal
            $lease=Open-Fast6e1LiveLease $source -Enrolled:$enrolled
            if($enrolled -ne (Test-Path -LiteralPath $journal)){throw 'Fast6e2OwnerChanged'}
        }
        Set-OPAFast6e2aPhase $Meter OutlookConnectMs
        $ctx=Get-Fast6e2Context $source $ProfileName
        $session=Open-OPAFast6e2aSession $ctx $ProfileName
        Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
        if($enrolled){
            Set-OPAFast6e2aPhase $Meter FastLedgerLoadMs
            $owner=Get-Fast6e2EnrolledOwner $lease $ctx
            $report.PersistentLegacyWriterFenceProven=$true
            $ledger=Read-Fast6e2Ledger $journal $owner
            $report.LedgerGroups=$ledger.Sequence
            $report.Pending=($null -ne $ledger.Pending)
            if($report.Pending){throw 'Fast6e2RecoverOnlyRequired'}
        }
        if($Mode -eq 'HistoryOnly'){
            $h=Get-OPAFast6e2aHistory $lease $ctx $ProfileName $Meter
            Set-OPAFast6e2aHistoryReport $report $h $owner
            $report.Reason='HistoryReplayOnly'
        }else{
            if($Mode -eq 'FastOnly'){
                Set-OPAFast6e2aPhase $Meter FolderInventoryMs
                $session.Snapshot=[pscustomobject]@{Folders=@(Get-Fast6d3Folders $session)}
            }else{
                Set-OPAFast6e2aPhase $Meter SafeFirstScanMs
                $session.Snapshot=Get-Fast1SafeSnapshot $session.Namespace $session.Store $session.Root $Cutoff
            }
            Set-OPAFast6e2aPhase $Meter BinaryCheckMs
            $reader=Open-Fast6d3Binary 'OPAFast6d1Reader.exe'
            $nonce=[guid]::NewGuid().ToString('N')
            $request=(@('OPA-FAST1/3',$nonce,[string]$ctx.Pid,[string]$ctx.Start,$ctx.Store,$ctx.Root,$ctx.ProfileHex) -join [char]10)+[char]10
            $request+=Get-Fast1ParityRequest $session
            Set-OPAFast6e2aPhase $Meter NativeScanMs
            $Meter.ReaderCalls++
            $native=Invoke-Fast5bNative $reader.Path '--parity' $request $TimeoutSeconds
            if($native.ExitCode -ne 0){throw 'Fast6e2ReaderFailed'}
            if($Mode -eq 'FastOnly'){
                Set-OPAFast6e2aRawPlan $report $session $source $native.Output $nonce $Cutoff $Meter
                $report.Reason='RawPlanWithoutHistory'
            }else{
                $sink=@{}
                $p=Compare-Fast1Parity -Snapshot $session -Output $native.Output -Nonce $nonce -Cutoff $Cutoff -BatchSize $BatchSize -HistoryDirectory $lease.Directory -SourcePst $source -ProfileName $ProfileName -LiveLease $lease -SourceContext $ctx -TimeoutSeconds $TimeoutSeconds -PlanRoutes -PlanSink $sink -Meter $Meter
                foreach($key in @('NativeRows','NativeCandidates','ExceptionalNativeRows')){$report.$key=$p.$key}
                $report.RawSelectionStatus=$p.Status
                $report.SnapshotChange=$p.Stability.SnapshotChange
                if($p.Status -cnotin @('RawSelectionMatched','NoRawCandidates')){throw $p.Reason}
                $h=$p.HistoryResult
                Set-OPAFast6e2aHistoryReport $report $h $owner
                if(-not $h.RouteHistoryFiltered -or -not $h.ProjectedSetsMatch -or -not $sink.ContainsKey('Allocation')){throw 'Fast6e2OrdinaryOnly'}
                $report.HistoryFiltered=$true
                $report.RouteSummary=$h.RouteSummary
                $report.MetadataAllocation=$h.MetadataAllocation
                $report.DestinationStates=$h.DestinationStates
                $report.Planned=$sink.Allocation.Allocated
                $report.Reason='IntegratedReadOnlyPlan'
            }
        }
        Set-OPAFast6e2aPhase $Meter OtherMs
        Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
        $report.Status='DiagnosticsCompleted';$report.Stage='Completed'
    }catch{
        $report.Stage=$Meter.Phase -replace 'Ms$',''
        $report.Reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$_.Exception.Message}else{'Fast6e2aFailure'}
        if($report.Reason -ceq 'SafeSnapshotChanged'){$report.Status='Inconclusive'}
    }finally{
        Set-OPAFast6e2aPhase $Meter CleanupMs
        try{if($null -ne $reader){$reader.Lease.Dispose()}}
        finally{
            try{if($null -ne $session){Close-Fast1ParityContext $session}}
            finally{if($null -ne $lease){Close-Fast6e1LiveLease $lease}}
        }
    }
    return $report
}

function Invoke-OPAFast6e2aMode {
    param($Mode,$SourcePst,$ProfileName,$ConfirmTestPst,$Cutoff,$BatchSize,$TimeoutSeconds,$MaxAttempts,$RetryDelaySeconds)
    $meter=New-OPAFast6e2aMeter
    for($i=1;$i -le $MaxAttempts;$i++){
        $r=Invoke-OPAFast6e2aAttempt $Mode $SourcePst $ProfileName $ConfirmTestPst $Cutoff $BatchSize $TimeoutSeconds $meter $i
        if($Mode -ne 'Integrated' -or $r.Status -cne 'Inconclusive' -or $i -ge $MaxAttempts){break}
        Set-OPAFast6e2aPhase $meter RetryWaitMs
        Start-Sleep -Seconds $RetryDelaySeconds
    }
    Complete-OPAFast6e2aMeter $meter $r
    return $r
}
