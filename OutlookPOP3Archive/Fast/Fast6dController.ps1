#requires -Version 5.1
# FAST6d: disposable synthetic multi-batch controller. Never opens a PST or
# invokes Outlook/MAPI. Existing durable Fast2a journal is the group authority.
. (Join-Path $PSScriptRoot 'Fast6bOwnership.ps1')
. (Join-Path $PSScriptRoot 'Fast6c2Preparation.ps1')
. (Join-Path $PSScriptRoot 'Fast2aSynthetic.ps1')

function New-Fast6dBoundPlan {
    param($Allocation,[hashtable]$Bindings,[string]$SourceStore,[datetime]$Cutoff,[ValidateRange(1,500)][int]$GroupSize=500)
    Assert-Fast2aToken $SourceStore
    $rows=[Collections.Generic.List[object]]::new()
    foreach($g in $Allocation.Groups){
        $key=$g.ArchivePst+'|'+$g.SourceFolderId+'|'+(@($g.TargetSegments | ForEach-Object {([string]$_.Length)+':'+$_}) -join '|')
        if(-not $Bindings.ContainsKey($key)){throw 'Fast6dMissingBinding'}
        $b=$Bindings[$key]
        if($b.State -cne 'FolderBound' -or $b.WriterPermit -ne $false -or $b.StoreId -ceq $SourceStore){throw 'Fast6dBindingScope'}
        foreach($item in $g.Items){
            if($item.FolderId -cne $g.SourceFolderId){throw 'Fast6dItemRoute'}
            $rows.Add([pscustomobject]@{EntryId=$item.EntryID;CorrelationId=$item.CorrelationId;SourceStore=$SourceStore;SourceFolder=$g.SourceFolderId;DestinationStore=$b.StoreId;DestinationFolder=$b.FolderId;ArchiveDate=[datetime]$item.ArchiveDate})
        }
    }
    if($rows.Count -ne $Allocation.Allocated){throw 'Fast6dAllocatedCount'}
    $plan=New-Fast2aPlan -Candidates $rows.ToArray() -Cutoff $Cutoff -BatchSize 500 -GroupSize $GroupSize
    if($plan.Selected -ne $rows.Count){throw 'Fast6dBoundCount'}
    return $plan
}
function Get-Fast6dFixturePaths($Lease,[int]$Number){
    Assert-Fast6bLease $Lease
    if($Number -lt 1 -or $Number -gt 100){throw 'Fast6dBatchLimit'}
    $name='batch-{0:D3}' -f $Number
    [pscustomobject]@{Journal=(Join-Path $Lease.Directory ($name+'.journal'));Provider=(Join-Path $Lease.Directory ($name+'.provider'))}
}
function Initialize-Fast6dFixtureRun {
    param($Lease,[object[]]$Plans,[AllowEmptyCollection()][string[]]$NotMovedIds=@(),[AllowEmptyCollection()][string[]]$UnknownIds=@())
    Assert-Fast6bLease $Lease
    if($Plans.Count -lt 1 -or $Plans.Count -gt 100 -or (Get-Fast6bFixtureState $Lease).State -cne 'Unowned'){throw 'Fast6dInitializationScope'}
    $seen=@{};$correlations=@{}
    foreach($plan in $Plans){
        if($plan.Schema -cne 'OPA.Fast2a.SyntheticPlan.1' -or $plan.Selected -lt 1 -or $plan.Selected -gt 500){throw 'Fast6dPlanScope'}
        foreach($g in $plan.Groups){foreach($item in $g.Items){
            Assert-Fast2aToken $item.EntryId;Assert-Fast2aToken $item.CorrelationId
            if($seen.ContainsKey($item.EntryId) -or $correlations.ContainsKey($item.CorrelationId)){throw 'Fast6dCrossBatchDuplicate'}
            $seen[$item.EntryId]=$true;$correlations[$item.CorrelationId]=$true
        }}
    }
    foreach($id in @($NotMovedIds)+@($UnknownIds)){if(-not $seen.ContainsKey($id)){throw 'Fast6dFaultIdentity'}}
    foreach($id in $NotMovedIds){if($id -in $UnknownIds){throw 'Fast6dConflictingFixtureFault'}}
    $owner=New-Fast6bFixtureOwner $Lease
    $intent=New-Fast6bFixtureIntent $Lease
    $batches=[Collections.Generic.List[object]]::new()
    for($i=0;$i -lt $Plans.Count;$i++){
        $paths=Get-Fast6dFixturePaths $Lease ($i+1)
        if((Test-Path -LiteralPath $paths.Journal) -or (Test-Path -LiteralPath $paths.Provider)){throw 'Fast6dExistingFixture'}
        [void][IO.Directory]::CreateDirectory($paths.Journal);[void][IO.Directory]::CreateDirectory($paths.Provider)
        $saved=Write-Fast2aRecord (Join-Path $paths.Journal 'plan.synthetic.json') $Plans[$i]
        $null=Get-Fast2aJournalState $paths.Journal
        $batches.Add([pscustomobject]@{Number=$i+1;PlanHash=$saved.Sha256;Selected=$Plans[$i].Selected})
    }
    Write-Fast2aRecord (Join-Path $Lease.Directory 'Fast6d.run.synthetic.json') ([ordered]@{Schema='OPA.Fast6d.Run.1';OwnerHash=$owner.Hash;RunIntentHash=$intent.Hash;Batches=$batches.ToArray();NotMovedIds=@($NotMovedIds);UnknownIds=@($UnknownIds)})
}
function Get-Fast6dFixtureRun($Lease){
    $owner=Get-Fast6bFixtureState $Lease
    if($owner.State -cnotin @('FastPending','FastSettled')){throw 'Fast6dOwnerRequired'}
    $run=Read-Fast2aRecord (Join-Path $Lease.Directory 'Fast6d.run.synthetic.json')
    if($run.Record.Schema -cne 'OPA.Fast6d.Run.1' -or $run.Record.OwnerHash -cne $owner.Owner.Hash -or $run.Record.RunIntentHash -cne $owner.Intent.Hash -or @($run.Record.Batches).Count -lt 1 -or @($run.Record.Batches).Count -gt 100){throw 'Fast6dRunScope'}
    $seen=@{};$correlations=@{};$index=0;$unsettled=$false
    $records=[Collections.Generic.List[object]]::new()
    foreach($batch in $run.Record.Batches){
        $index++
        if($batch.Number -ne $index){throw 'Fast6dBatchSequence'}
        $paths=Get-Fast6dFixturePaths $Lease $index
        $null=Get-Fast2cLocalPath $paths.Journal $true;$null=Get-Fast2cLocalPath $paths.Provider $true
        $plan=Read-Fast2aRecord (Join-Path $paths.Journal 'plan.synthetic.json')
        if($plan.Sha256 -cne $batch.PlanHash -or $plan.Record.Selected -ne $batch.Selected){throw 'Fast6dPlanBinding'}
        $state=Get-Fast2aJournalState $paths.Journal
        if($unsettled -and $state.ClaimedGroups -ne 0){throw 'Fast6dCrossBatchOrder'}
        if($state.Status -cne 'SyntheticPlanComplete'){$unsettled=$true}
        $allowed=@{}
        foreach($group in $plan.Record.Groups){
            foreach($item in $group.Items){
                if($seen.ContainsKey($item.EntryId) -or $correlations.ContainsKey($item.CorrelationId)){throw 'Fast6dCrossBatchDuplicate'}
                $seen[$item.EntryId]=$true;$correlations[$item.CorrelationId]=$true
            }
            $name=$group.GroupId+'.provider.synthetic.json';$allowed[$name]=$true
            $pp=Join-Path $paths.Provider $name
            if(Test-Path -LiteralPath $pp){
                $claim=Read-Fast2aRecord (Join-Path $paths.Journal ($group.GroupId+'.intent.synthetic.json'))
                $effect=Read-Fast2aRecord $pp
                if($effect.Record.Schema -cne 'OPA.Fast6d.ProviderEffect.1' -or $effect.Record.IntentHash -cne $claim.Sha256 -or $effect.Record.GroupId -cne $group.GroupId){throw 'Fast6dProviderBinding'}
                $null=Compare-Fast2aObservations $group @($effect.Record.Observations)
            }
        }
        foreach($file in @(Get-ChildItem -LiteralPath $paths.Provider -Force)){if($file.PSIsContainer -or -not $allowed.ContainsKey($file.Name) -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Fast6dUnknownProviderRecord'}}
        $records.Add([pscustomobject]@{Number=$index;Paths=$paths;Plan=$plan;State=$state})
    }
    if($owner.State -ceq 'FastSettled' -and $unsettled){throw 'Fast6dPrematureSettlement'}
    [pscustomobject]@{Owner=$owner;Run=$run;Batches=$records.ToArray()}
}
function Get-Fast6dFixtureObservations($Group,$Run,[switch]$NoEffect){
    foreach($item in $Group.Items){
        $id=[string]$item.EntryId
        $unknown=(-not $NoEffect -and $id -in @($Run.Record.UnknownIds))
        $present=($NoEffect -or $id -in @($Run.Record.NotMovedIds))
        $matches=@()
        if(-not $unknown -and -not $present){$matches=@([pscustomobject]@{CorrelationId=$item.CorrelationId;ArchiveEntryId=$item.CorrelationId})}
        [pscustomobject]@{EntryId=$id;SourceReadComplete=(-not $unknown);DestinationReadComplete=(-not $unknown);SourceStore=$Group.SourceStore;SourceFolder=$Group.SourceFolder;DestinationStore=$Group.DestinationStore;DestinationFolder=$Group.DestinationFolder;SourcePresent=[bool]$present;DestinationMatches=$matches}
    }
}
function Invoke-Fast6dFixtureRun {
    [CmdletBinding()]param($Lease,[ValidateRange(0,100)][int]$MaxBatches=0,[ValidateSet('None','AfterIntent','AfterProvider')][string]$Interrupt='None')
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $initial=Get-Fast6dFixtureRun $Lease
    $calls=0;$recovered=0;$completed=0;$status='AllBatchesCompleted';$stop=$false
    foreach($batch in $initial.Batches){
        $state=Get-Fast2aJournalState $batch.Paths.Journal
        if($state.Status -ceq 'SyntheticPlanComplete'){continue}
        if($MaxBatches -gt 0 -and $completed -ge $MaxBatches){$status='BatchLimitReached';break}
        # Existing pending is always reconciled before any new group.
        foreach($group in $batch.Plan.Record.Groups){
            $ip=Join-Path $batch.Paths.Journal ($group.GroupId+'.intent.synthetic.json')
            $op=Join-Path $batch.Paths.Journal ($group.GroupId+'.outcome.synthetic.json')
            $pp=Join-Path $batch.Paths.Provider ($group.GroupId+'.provider.synthetic.json')
            if(Test-Path -LiteralPath $op){
                if((Read-Fast2aRecord $op).Record.Unknown -gt 0){$status='RecoveryBlockedUnknown';$stop=$true;break}
                continue
            }
            $pending=Test-Path -LiteralPath $ip
            if($pending){
                $claim=Read-Fast2aRecord $ip
                # Fixture provider state is separate from the operation journal.
                # Absence models a complete observation of unchanged source.
                if(Test-Path -LiteralPath $pp){
                    $effect=Read-Fast2aRecord $pp
                    if($effect.Record.IntentHash -cne $claim.Sha256 -or $effect.Record.GroupId -cne $group.GroupId){throw 'Fast6dProviderBinding'}
                    $obs=@($effect.Record.Observations)
                }else{$obs=@(Get-Fast6dFixtureObservations $group $initial.Run -NoEffect)}
                $recovered++
            }else{
                $claim=Start-Fast2aSyntheticGroup $batch.Paths.Journal $group.GroupId
                if($Interrupt -ceq 'AfterIntent'){$status='SimulatedInterruption';$stop=$true;break}
                $obs=@(Get-Fast6dFixtureObservations $group $initial.Run)
                $null=Write-Fast2aRecord $pp ([ordered]@{Schema='OPA.Fast6d.ProviderEffect.1';IntentHash=$claim.Sha256;GroupId=$group.GroupId;Observations=$obs})
                $calls++
                if($Interrupt -ceq 'AfterProvider'){$status='SimulatedInterruption';$stop=$true;break}
                # Read from the durable provider record, not the caller's output.
                $obs=@((Read-Fast2aRecord $pp).Record.Observations)
            }
            $out=Complete-Fast2aSyntheticGroup -Directory $batch.Paths.Journal -GroupId $group.GroupId -ProviderHResult 0 -Observations $obs
            if($out.Record.Unknown -gt 0){$status='RecoveryBlockedUnknown';$stop=$true;break}
        }
        if($stop){break}
        if((Get-Fast2aJournalState $batch.Paths.Journal).Status -cne 'SyntheticPlanComplete'){throw 'Fast6dIncompleteBatch'}
        $completed++
    }
    $final=Get-Fast6dFixtureRun $Lease
    $done=0;$moved=0;$notMoved=0;$unknown=0;$selected=0
    foreach($b in $final.Batches){
        if($b.State.Status -ceq 'SyntheticPlanComplete'){$done++}
        $moved+=$b.State.MovedObserved;$notMoved+=$b.State.NotMovedObserved;$unknown+=$b.State.Unknown;$selected+=$b.Plan.Record.Selected
    }
    if($done -eq $final.Batches.Count){
        if($final.Owner.State -ceq 'FastPending'){$null=Complete-Fast6bSyntheticRecovery $Lease $final.Owner.Intent.Hash}
        $status='AllBatchesCompleted'
    }
    $watch.Stop()
    [pscustomobject]@{Schema='OPA.Fast6d.ControllerFixture.1';Status=$status;BatchesCompletedThisRun=$completed;BatchesCompletedTotal=$done;BatchesTotal=$final.Batches.Count;SelectedTotal=$selected;MovedObserved=$moved;NotMovedObserved=$notMoved;Unknown=$unknown;RecoveredGroups=$recovered;SimulatedMoveCalls=$calls;TotalMs=[math]::Round($watch.Elapsed.TotalMilliseconds,2);FixtureOwnerState=(Get-Fast6bFixtureState $Lease).State;MoveInvocations=0;WriterPermit=$false;ProductionReady=$false}
}
