#requires -Version 5.1
function Open-Fast6e2RecoverySession($Context,[string]$ActiveProfile){
    $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
    $ns=$app.GetNamespace('MAPI')
    $root=$ns.GetFolderFromID($Context.Root,$Context.Store)
    [pscustomobject]@{App=$app;Namespace=$ns;Root=$root;Store=$root.Store;Context=$Context;Profile=$ActiveProfile}
}
function Invoke-OPAFast6e2Attempt {
    $report=[pscustomobject]@{
        Schema='OPA.Fast6e2.Pop3Pilot.1';Status='Blocked';Reason='Input';Stage='Input'
        RawSelectionStatus='NotEvaluated';SnapshotChange='NotEvaluated';HistorySnapshotDigest=''
        DestinationStates=@();BatchSize=$BatchSize;Planned=0;MetadataSkipped=0;CapacityDeferred=0
        Skipped=0;SkippedGroups=@();CreatedFolders=0;GroupsCompleted=0;MovedObserved=0
        NotMovedObserved=0;Recovered=0;LedgerGroups=0;Pending=$false
        PersistentLegacyWriterFenceProven=$false;WriterLaunches=0;MoveInvocations=0
        CallOutcomeUncertain=$false;ProductionReady=$false
    }
    $lease=$null;$session=$null;$owner=$null;$ledger=$null
    $observer=$null;$writer=$null;$reader=$null
    try{
        if(-not $ConfirmTestPst -or -not $ProfileName.Trim() -or $ProfileName -ieq 'OPA-FAST2C'){throw 'Fast6e2ExplicitTestOnly'}
        if($Execute -and $RecoverOnly){throw 'Fast6e2ChooseOneMode'}
        if($Execute -and (-not $ConfirmBackup -or -not $AcceptReducedVerification -or -not $ConfirmDirectoryFence -or $ExpectedHistoryDigest -notmatch '^[A-Fa-f0-9]{64}$')){throw 'Fast6e2ExplicitAdmissionRequired'}
        $source=Get-Fast2cLocalPath $SourcePst
        $dir=Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions'
        $journal=Join-Path $dir 'FastHistory'
        $report.Stage='Leases'
        $enrolled=Test-Path -LiteralPath $journal
        $lease=Open-Fast6e1LiveLease $source -Enrolled:$enrolled
        if($enrolled -ne (Test-Path -LiteralPath $journal)){throw 'Fast6e2OwnerChanged'}
        $report.Stage='Context'
        $ctx=Get-Fast6e2Context $source $ProfileName
        if($enrolled){
            $owner=Get-Fast6e2EnrolledOwner $lease $ctx
            $report.PersistentLegacyWriterFenceProven=$true
            $report.Stage='Ledger'
            $ledger=Read-Fast6e2Ledger $journal $owner
            $report.LedgerGroups=$ledger.Sequence
            $report.Pending=($null -ne $ledger.Pending)
        }
        # Recovery is a separate invocation and cannot reach the writer.
        if($report.Pending -and -not $RecoverOnly){throw 'Fast6e2RecoverOnlyRequired'}
        if($RecoverOnly){
            if(-not $report.Pending){$report.Status='RecoveryCompleted';$report.Reason='NoPendingClaim';return $report}
            $report.Stage='Recovery'
            $session=Open-Fast6e2RecoverySession $ctx $ProfileName
            Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
            $folderMap=@{}
            foreach($folder in @(Get-Fast6d3Folders $session)){$folderMap[$folder.Id]=$folder}
            $observer=Open-Fast6d3Binary 'OPAFast6e1Observer.exe'
            $obs=Confirm-Fast6e2Pending $session $lease $owner $ledger $folderMap $observer.Path $TimeoutSeconds
            $report.MovedObserved=$obs.MovedObserved;$report.NotMovedObserved=$obs.NotMovedObserved
            $report.Pending=$false;$report.Recovered=1;$report.Status='RecoveryCompleted';$report.Reason='IndependentReceipt'
            return $report
        }
        $report.Stage='Selection'
        $session=Get-Fast1ParityContext $ctx $cutoff $source
        $session | Add-Member NoteProperty Context $ctx
        $session | Add-Member NoteProperty Profile $ProfileName
        Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
        $reader=Open-Fast6d3Binary 'OPAFast6d1Reader.exe'
        $plan=Get-Fast6e2Selection $session $lease $reader.Path $cutoff $BatchSize $TimeoutSeconds $report
        $digest=$report.HistorySnapshotDigest
        if($enrolled -and $digest -cne $owner.Record.HistoryDigest){throw 'Fast6e2HistoryChanged'}
        if(-not $Execute){
            $report.Status='PlanReady';$report.Reason='ReadOnlyNoAdmission'
            return $report
        }
        if($digest -ine $ExpectedHistoryDigest){throw 'Fast6e2HistoryChanged'}
        if($report.Planned -eq 0){$report.Status='NoAllocation';$report.Reason='NoEligibleAllocation';return $report}
        $report.Stage='Admission'
        if(($null -eq $owner -or $ledger.Moved -eq 0) -and $BatchSize -gt 10){throw 'Fast6e2FirstBatchLimit10'}
        $observer=Open-Fast6d3Binary 'OPAFast6e1Observer.exe'
        $writer=Open-Fast6d3Binary 'OPAFast6e2Writer.exe'
        $folderMap=@{}
        foreach($f in $session.Snapshot.Folders){$folderMap[$f.Id]=$f}
        $safeArchiveIds=@{}
        foreach($row in $plan.Index.Values){
            if($row.SourcePst -ieq $source -and $row.ArchiveEntryId){$safeArchiveIds[$row.ArchiveEntryId]=$true}
        }
        foreach($group in $plan.Allocation.Groups){
            $report.Stage='Preclaim'
            $path=$group.ArchivePst
            $folder=$folderMap[$group.SourceFolderId]
            Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
            if($null -ne $owner){Assert-Fast6e2Fence $lease $owner $ctx}
            try{
                if(-not $group.Existing -or -not $plan.Proof.ContainsKey($path)){throw 'Fast6e2IndexedPartRequired'}
                $binding=Get-Fast6e1DestinationBinding $session.Namespace $ctx.Store $path @($group.TargetSegments)
                if($binding.State -cnotin @('FolderBound','FolderMissing')){throw 'Fast6e2AttachedPartRequired'}
                if(-not (Get-Fast6e1ArchiveWitness $session.Namespace $binding.StoreId $plan.Proof[$path])){throw 'Fast6e2MissingWitness'}
                if([string]$folder.Folder.FolderPath -cne $folder.Path -or [string]$folder.Folder.EntryID -ine $group.SourceFolderId -or [string]$folder.Folder.StoreID -ine $ctx.Store){throw 'Fast6e2SourceChanged'}
                $expected=@(Get-Fast6cRouteSegments $folder $group.Items[0].ArchiveDate)
                if(($expected -join [char]0) -cne (@($group.TargetSegments) -join [char]0)){throw 'Fast6e2RouteChanged'}
            }catch{
                $report.Skipped+=$group.Items.Count
                $report.SkippedGroups+=@('DestinationOrRouteUnavailable')
                continue
            }
            if($null -eq $owner){
                $report.Stage='Enroll'
                $owner=Enable-Fast6e2Fence $lease $ctx $digest
                $report.PersistentLegacyWriterFenceProven=$true
                $ledger=Read-Fast6e2Ledger $journal $owner
            }
            Assert-Fast6e2Fence $lease $owner $ctx
            $report.Stage='Preclaim'
            $items=@(foreach($item in $group.Items){
                if($ledger.Ids.ContainsKey($item.EntryID) -or $ledger.Keys.ContainsKey($item.SearchKey)){
                    $last=$ledger.Last[$item.EntryID]
                    if($null -eq $last -or $last.SearchKey -cne $item.SearchKey -or $last.Disposition -cne 'NotMovedObserved' -or [datetimeoffset]::UtcNow -lt $last.Time.AddMinutes(30)){continue}
                }
                $item
            })
            $report.Skipped+=($group.Items.Count-$items.Count)
            if(-not $items.Count){continue}
            $g=$group.PSObject.Copy()
            $g.Items=$items
            try{
                if($binding.State -ceq 'FolderMissing'){
                    $binding=New-Fast6e2Folders $session.Namespace $ctx.Store $path @($g.TargetSegments) $binding $report
                }
                $route=Get-Fast6e2RouteContext $session $folder $binding $g
                $nonce=[guid]::NewGuid().ToString('N')
                $req=New-Fast6e1GroupRequest $g $route $binding $cutoff $nonce
                $pre=Read-Fast6e2Observation $req $nonce $observer.Path $TimeoutSeconds
                $good=@(for($i=0;$i -lt $pre.Rows.Count;$i++){if($pre.Rows[$i].Disposition -ceq 'NotMovedObserved'){$items[$i]}})
                if($good.Count -eq 0){throw 'Fast6e2ConflictingRows'}
                $g.Items=$good
                $record=New-Fast6e2Claim $g $route $binding $cutoff $owner $ledger
                $report.Skipped+=($items.Count-$good.Count)
            }catch{
                $report.Skipped+=$items.Count
                $why=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$_.Exception.Message}else{'GroupPreparationFailed'}
                $report.SkippedGroups+=@($why)
                continue
            }
            Assert-Fast6e2Fence $lease $owner $ctx
            Assert-Fast6e1SourceContext $session.Namespace $source $ProfileName $ctx
            $current=Get-Fast6e1DestinationBinding $session.Namespace $ctx.Store $path @($g.TargetSegments)
            $currentCtx=Get-Fast6e2RouteContext $session $folder $current $g
            foreach($key in @('DestinationStore','DestinationRoot','DestinationFolder')){
                if($currentCtx.$key -cne $route.$key){throw 'Fast6e2BindingChanged'}
            }
            if(-not $ledger.PSObject.Properties['CheckedStores']){$ledger | Add-Member NoteProperty CheckedStores @{}}
            if(-not $ledger.CheckedStores.ContainsKey($route.DestinationStore)){
                foreach($id in $safeArchiveIds.Keys){$ledger.ArchiveIds[$route.DestinationStore+'|'+$id]=$true}
                $ledger.CheckedStores[$route.DestinationStore]=$true
            }
            $report.Stage='Intent'
            $paths=Get-Fast6d3GroupPaths $journal $record.Sequence
            $report.Pending=$true
            $claim=Write-Fast5Record $paths.Intent $record
            Assert-Fast6e2Claim $claim.Record $owner $ledger.PreviousHash $record.Sequence
            $ledger.Sequence=$record.Sequence;$report.LedgerGroups=$ledger.Sequence
            foreach($item in $claim.Record.Items){$ledger.Ids[$item.EntryId]=$true;$ledger.Keys[$item.SearchKey]=$true}
            $ledger.Pending=[pscustomobject]@{Paths=$paths;Claim=$claim;Return=$null}
            $wire=Get-Fast6e2Wire (Convert-Fast6e2ClaimRequest $claim.Record $route)
            $arg=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($paths.Guard)).Replace('-','')
            $report.Stage='NativeMove'
            $report.WriterLaunches++;$report.CallOutcomeUncertain=$true
            $native=Invoke-Fast5bNative $writer.Path ('--move '+$arg) $wire $TimeoutSeconds
            if($native.ExitCode -ne 0){throw 'Fast6e2WriterFailed'}
            $reply=ConvertFrom-Fast5bLifecycle $native.Output
            if($reply.Output -cnotmatch ('^OPA-FAST2C/1 '+$record.Nonce+' Returned ([0-9]{1,10}) 1$')){throw 'Fast6e2Return'}
            $hr=[long]$Matches[1]
            if($hr -gt 4294967295){throw 'Fast6e2HResult'}
            $report.MoveInvocations++;$report.CallOutcomeUncertain=$false
            $ledger.Pending.Return=Write-Fast5Record $paths.Return ([ordered]@{Schema='OPA.Fast6d3.Return.1';IntentHash=$claim.Hash;ProviderHResult=$hr;MoveInvocations=1})
            $report.Stage='IndependentReceipt'
            $obs=Confirm-Fast6e2Pending $session $lease $owner $ledger $folderMap $observer.Path $TimeoutSeconds
            $report.Pending=$false;$report.GroupsCompleted++
            $report.MovedObserved+=$obs.MovedObserved;$report.NotMovedObserved+=$obs.NotMovedObserved
        }
        if($null -ne $owner){
            $confirmed=Read-Fast6e2Ledger $journal $owner
            if($null -ne $confirmed.Pending -or $confirmed.PreviousHash -cne $ledger.PreviousHash){throw 'Fast6e2LedgerReadback'}
        }
        $report.Stage='Completed'
        $report.Status=if($report.Skipped -or $report.NotMovedObserved -or $report.MetadataSkipped -or $report.CapacityDeferred){'CompletedWithSkips'}else{'BatchCompleted'}
        $report.Reason='SingleBatchLimit'
    }catch{
        $report.Reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$_.Exception.Message}else{'Fast6e2Failure'}
        if($report.Pending){$report.Status='RecoveryRequired'}
        elseif($report.Stage -ceq 'Selection' -and $report.Reason -ceq 'SafeSnapshotChanged'){$report.Status='Inconclusive'}
    }finally{
        foreach($binary in @($reader,$observer,$writer)){if($null -ne $binary){$binary.Lease.Dispose()}}
        if($null -ne $session){try{Close-Fast1ParityContext $session}catch{}}
        Close-Fast6e1LiveLease $lease
    }
    return $report
}
