#requires -Version 5.1
# Content is replayed once with all three leases held. This extra metadata
# check detects directory drift without reading each JSON again on every pass.
function Get-OPAFast6e2cManifest([string]$Directory){
    $dir=Get-Fast2cLocalPath $Directory $true
    $files=@{}
    foreach($f in @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop)){
        if($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Fast6e2JournalEntry'}
        $files.Add($f.Name,($f.Name+'|'+$f.Length+'|'+$f.LastWriteTimeUtc.Ticks))
    }
    return $files
}
function Assert-OPAFast6e2cScope($History,$Context){
    foreach($field in @('Pid','Start','Store','Root','ProfileHex')){
        if($History.Context.$field -cne $Context.$field){throw 'IndexContextChanged'}
    }
    if($History.Enrolled){
        Assert-Fast6e2Fence $History.Lease $History.Owner $Context
        if($History.Index.OwnerHash -cne $History.Owner.Hash){throw 'IndexOwnerChanged'}
    }else{
        Assert-OPAFast6e2bClean $History.Source
    }
}
function Invoke-OPAFast6e2cIndex {
    [CmdletBinding()]
    param([string]$SourcePst,[string]$ProfileName,[bool]$TestConfirmed,[datetime]$Cutoff,
          [ValidateRange(1,500)][int]$BatchSize,[ValidateRange(5,300)][int]$TimeoutSeconds,[switch]$Fixture,[switch]$UseSafeIndex,[switch]$ImportSafeHistory,[switch]$CheckRoutes,[hashtable]$RouteCapture)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $lease=$null
    $r=[pscustomobject]@{
        Schema='OPA.Fast6e2c.Index.1';Status='Blocked';Stage='Input';Reason='Input';Fixture=[bool]$Fixture
        Layout='Unknown';IndexLoads=0;IndexLoadMs=0.0;LedgerGroups=0;IndexedIds=0
        IndexedKeys=0;IndexedArchiveIds=0;MovedObserved=0;NotMovedObserved=0;RetryRecords=0
        Pending=$false;PersistentLegacyWriterFenceProven=$false;HistoryRead=$false;HistoryFiltered=$false
        SafeScans=0;SafeHistoryRead=$false;SafeHistoryImported=$false;HypotheticalNewArchives=$true
        Cutoff=$Cutoff;BatchSize=$BatchSize;ReaderProcesses=0;NativeBits=0;NativeScans=0;PlansCompleted=0
        SnapshotStable=$null;PlanStable=$null;ShutdownVerified=$false;FirstPlanMs=$null;RepeatMedianMs=$null
        PlansTotalMs=0.0;ShutdownMs=$null;MapiUninitializeMs=$null;TotalMs=0.0;Samples=@();Groups=@()
        WriterPermit=$false;WriterLaunches=0;MoveInvocations=0;JournalWrites=0;CreatedFolders=0;ProductionReady=$false
    }
    if($UseSafeIndex){
        $r.Schema='OPA.Fast6e2d.Import.1'
        foreach($name in @('SafeIndexBytes','SafeCheckpoints','SafeMoved','SafeArchivePaths','SafeExclusions','SafeDeferred','SafeHeld','SafeThreat','CacheWrites','SafeIndexMs')){
            $r | Add-Member NoteProperty $name 0
        }
        $r | Add-Member NoteProperty SafeIndexMode 'None'
        $r | Add-Member NoteProperty SafeIndexDigest ''
        $r | Add-Member NoteProperty ProofReplayStatus 'NotRun'
    }
    if($CheckRoutes){
        $r.Schema='OPA.Fast6e2e.Routes.1'
        $r.HypotheticalNewArchives=$false
        $r | Add-Member NoteProperty AllAllocatedRowsReady $false
        $r | Add-Member NoteProperty RouteStatus 'NotEvaluated'
    }
    try{
        if($CheckRoutes -and (-not $UseSafeIndex -or $ImportSafeHistory)){throw 'ReadOnlyRoutesRequired'}
        if(-not $TestConfirmed -or -not $ProfileName.Trim() -or $ProfileName -ieq 'OPA-FAST2C'){throw 'ExplicitTestOnly'}
        $source=Get-Fast2cLocalPath $SourcePst
        if([IO.Path]::GetExtension($source) -ine '.pst'){throw 'LocalPstRequired'}
        $dir=Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions'
        $journal=Join-Path $dir 'FastHistory'
        $r.Stage='Layout'
        $enrolled=Test-Path -LiteralPath $journal
        if($enrolled){
            $r.Layout='FastHistory'
            if($null -ne $RouteCapture){
                # The pilot owns all three handles across planning and settlement.
                if(-not $CheckRoutes -or $RouteCapture.Lease.Source -ine $source){throw 'RouteLeaseScope'}
                $lease=$RouteCapture.Lease
            }else{$lease=Open-Fast6e1LiveLease $source -Enrolled}
        }else{
            Assert-OPAFast6e2bClean $source
            $r.Layout='Clean'
        }
        $r.Stage='Context'
        $ctx=Get-Fast6e2Context $source $ProfileName
        $r.Stage='Index'
        $load=[Diagnostics.Stopwatch]::StartNew()
        $owner=$null
        if($enrolled){
            $owner=Get-Fast6e2EnrolledOwner $lease $ctx
            $r.PersistentLegacyWriterFenceProven=$true
            $manifest=Get-OPAFast6e2cManifest $journal
            $r.HistoryRead=$true
            $index=Read-Fast6e2Ledger $journal $owner -Compact
            $r.IndexLoads++
        }else{
            $index=New-Fast6e2LedgerState ([pscustomobject]@{Hash=''}) $true
        }
        $r.IndexLoadMs=[math]::Round($load.Elapsed.TotalMilliseconds,3)
        $r.LedgerGroups=$index.Sequence
        $r.IndexedIds=$index.Ids.Count
        $r.IndexedKeys=$index.Keys.Count
        $r.IndexedArchiveIds=$index.ArchiveIds.Count
        $r.MovedObserved=$index.Moved
        $r.NotMovedObserved=$index.NotMoved
        $r.RetryRecords=$index.Last.Count
        if($null -ne $index.Pending){
            $r.Pending=$true
            $r.Status='RecoveryRequired'
            $r.Reason='Fast6e2RecoverOnlyRequired'
            return $r
        }
        if($index.Ids.Count -ne $index.Keys.Count -or $index.Moved -ne $index.ArchiveIds.Count -or $index.Moved+$index.Last.Count -ne $index.Ids.Count){throw 'IndexAccounting'}
        $history=@{Source=$source;Enrolled=$enrolled;Context=$ctx;Owner=$owner;Lease=$lease;Index=$index;AsOf=[datetimeoffset]::UtcNow}
        Write-Verbose ("FAST6e2c {0}, groups {1}, indexed {2} in {3} ms" -f $r.Layout,$r.LedgerGroups,$r.IndexedIds,$r.IndexLoadMs)
        if($UseSafeIndex){
            $r.Stage='SafeIndex'
            $load.Restart()
            try{Open-OPAFast6e2dIndex $history $ProfileName ([bool]$ImportSafeHistory) $r}
            finally{$r.SafeIndexMs=[math]::Round($load.Elapsed.TotalMilliseconds,3)}
            $history.AsOf=[datetimeoffset]::UtcNow
            Write-Verbose ("FAST6e2d {0}, exclusions {1} in {2} ms" -f $r.SafeIndexMode,$r.SafeExclusions,$r.SafeIndexMs)
        }
        if($CheckRoutes){
            $r.Stage='ArchiveInventory'
            Initialize-OPAFast6e2eRoutes $history $r
        }
        $r.Stage='Planning'
        $plans=Invoke-OPAFast6e2b2Plans $source $ProfileName $true $Cutoff $BatchSize $TimeoutSeconds -Fixture:$Fixture -History $history
        foreach($field in @('NativeBits','ReaderProcesses','NativeScans','PlansCompleted','HistoryFiltered','SnapshotStable','PlanStable','ShutdownVerified','FirstPlanMs','RepeatMedianMs','PlansTotalMs','ShutdownMs','MapiUninitializeMs','Samples','Groups')){
            $r.$field=$plans.$field
        }
        if($plans.Status -eq 'Blocked'){$r.Stage=$plans.Stage;$r.Reason=$plans.Reason;return $r}
        $r.Stage='Recheck'
        Assert-OPAFast6e2cScope $history (Get-Fast6e2Context $source $ProfileName)
        if($enrolled){
            if($UseSafeIndex -and (Get-OPAFast6e2dStamp $lease) -cne $history.Stamp){throw 'SafeInventoryChanged'}
            $after=Get-OPAFast6e2cManifest $journal
            if($after.Count -ne $manifest.Count){throw 'IndexHistoryChanged'}
            foreach($name in $manifest.Keys){
                if($manifest[$name] -cne $after[$name]){throw 'IndexHistoryChanged'}
            }
        }
        if($CheckRoutes){
            if(-not $r.HistoryFiltered){throw 'IndexNotApplied'}
            Complete-OPAFast6e2eRoutes $history $r
            if($null -ne $RouteCapture -and $enrolled -and $r.Status -in @('DiagnosticsCompleted','FixtureCompleted')){
                $RouteCapture.History=$history
                $RouteCapture.Manifest=$manifest
            }
            return $r
        }
        if(-not $r.HistoryFiltered -or $r.PlansCompleted -ne 5 -or -not $r.ShutdownVerified){throw 'IndexPlanAccounting'}
        $r.Stage='Completed'
        $r.Status=$plans.Status
        $r.Reason=if($plans.Reason -cne 'FiveMatchingPlans'){$plans.Reason}
                  elseif($UseSafeIndex -and $enrolled){'FiveMatchingImportedPlans'}
                  else{'FiveMatchingIndexedPlans'}
    }catch{
        $r.Reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$_.Exception.Message}else{'IndexFailure'}
    }finally{
        if($null -eq $RouteCapture){Close-Fast6e1LiveLease $lease}
        $r.TotalMs=[math]::Round($watch.Elapsed.TotalMilliseconds,3)
    }
    return $r
}
