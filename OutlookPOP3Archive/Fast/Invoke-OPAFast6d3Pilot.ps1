#requires -Version 5.1
[CmdletBinding()]param(
    [Parameter(Mandatory=$true)][string]$PilotRoot,
    [ValidateRange(1,120)][int]$OlderThanMonths=12,
    [ValidateRange(1,500)][int]$BatchSize=500,
    [ValidateRange(1,10)][int]$MaxBatches=2,
    [ValidateRange(10,300)][int]$TimeoutSeconds=120,
    [switch]$Execute,[switch]$ConfirmIsolatedProfile,[switch]$AcceptReducedVerification,
    [switch]$RecoverOnly,[ValidateSet('None','AfterIntent','AfterReturn')][string]$Interrupt='None'
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6d3Live.ps1')
$lease=$null;$backupLease=$null;$session=$null;$reader=$null;$writer=$null;$observer=$null
$status='Blocked';$reason='Preflight';$stage='Preflight';$failure=$null
$planned=0;$batches=0;$groups=0;$moved=0;$notMoved=0;$unknown=0;$skipped=0;$recoveries=0;$launches=0;$confirmedCalls=0;$callUncertain=$false;$createdFolders=0;$newArchives=0;$ledger=$null;$summary=$null;$backupVerified=$false;$sourceRows=0;$exceptional=0;$skipReasons=@{}
$watch=[Diagnostics.Stopwatch]::StartNew()
try{
    if(($Execute -or $RecoverOnly -or $Interrupt -ne 'None') -and (-not $Execute -or -not $ConfirmIsolatedProfile -or -not $AcceptReducedVerification)){throw 'Fast6d3ExplicitConsent'}
    $root=Get-Fast2cLocalPath $PilotRoot $true
    if([IO.Path]::GetFileName($root) -cnotmatch '^OPA-FAST6D3-[a-f0-9]{32}$'){throw 'Fast6d3FreshPilotRootRequired'}
    foreach($name in @('Fast2c.owner.json','Fast2c.intent.json','Fast3b','OutlookPOP3Archive-Transactions')){if(Test-Path -LiteralPath (Join-Path $root $name)){throw 'Fast6d3ForeignHistory'}}
    $lease=[IO.FileStream]::new((Get-Fast2cLocalPath (Join-Path $root 'Fast6d3.lease')),[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $source=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.pst')
    $backup=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.backup.pst')
    $manifest=Read-Fast5Record (Join-Path $root 'Fast2c.backup.json')
    if($manifest.Record.Schema -cne 'OPA.Fast2c.Backup.1' -or $manifest.Record.SourceName -cne 'Fast2c-source.pst' -or $manifest.Record.BackupName -cne 'Fast2c-source.backup.pst' -or $manifest.Record.OriginalSha256 -notmatch '^[a-fA-F0-9]{64}$'){throw 'Fast6d3BackupManifest'}
    $backupLease=[IO.FileStream]::new($backup,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    if($backupLease.Length -ne [long]$manifest.Record.Length){throw 'Fast6d3BackupLength'}
    if($Execute){
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$hash=([BitConverter]::ToString($sha.ComputeHash($backupLease))).Replace('-','')}finally{$sha.Dispose()}
        if($hash -ine $manifest.Record.OriginalSha256){throw 'Fast6d3BackupHash'}
        $backupVerified=$true
    }
    $session=Open-Fast6d3Session $source $backup
    $dir=Join-Path $root 'Fast6d3';$owner=$null
    if(Test-Path -LiteralPath $dir){
        $dir=Get-Fast2cLocalPath $dir $true;$owner=Read-Fast5Record (Join-Path $dir 'owner.json')
        if($owner.Record.Schema -cne 'OPA.Fast6d3.Owner.1' -or $owner.Record.Scope -cne [IO.Path]::GetFileName($root) -or $owner.Record.BackupManifestHash -cne $manifest.Hash){throw 'Fast6d3OwnerScope'}
        foreach($n in @('Store','Root','ProfileHex')){if($owner.Record.$n -cne $session.Context.$n){throw 'Fast6d3OwnerIdentity'}}
        $ledger=Read-Fast6d3Ledger $dir $owner
    }
    $inventory=@(Get-Fast6d3Inventory $source $ledger)
    $folders=@(Get-Fast6d3Folders $session);$folderMap=@{};foreach($f in $folders){$folderMap[$f.Id]=$f}
    if($null -ne $ledger -and $null -ne $ledger.Pending){
        if(-not $Execute){$status='PendingRecovery';$reason='ExecuteRecoveryRequired';return}
        $stage='Recovery';$observer=Open-Fast6d3Binary 'OPAFast6d2Observer.exe';$pending=$ledger.Pending;$claim=$pending.Claim
        if(-not $folderMap.ContainsKey($claim.Record.Context.SourceFolder)){throw 'Fast6d3RecoveryFolderUnavailable'}
        $path=Get-Fast2cLocalPath (Join-Path $root $claim.Record.ArchiveName)
        $r=Confirm-Fast6d3Group $session $folderMap[$claim.Record.Context.SourceFolder] $claim $pending.Paths $pending.Return $path $observer.Path $TimeoutSeconds $ledger.ArchiveIds
        if(-not $r.Settled){$unknown=$r.Observation.Unknown;$status='RecoveryRequired';$reason='UnknownPostClaim';return}
        $recoveries++;$moved+=$r.Observation.MovedObserved;$notMoved+=$r.Observation.NotMovedObserved
        $ledger=Read-Fast6d3Ledger $dir $owner
    }
    if($RecoverOnly){$status='RecoveryCompleted';$reason='NoPendingClaim';return}
    $stage='NativeSelection'
    $reader=Open-Fast6d3Binary 'OPAFast6d1Reader.exe'
    $cutoff=(Get-Date).AddMonths(-$OlderThanMonths)
    $scan=Read-Fast6d3Metadata $session $folders $reader.Path $cutoff $TimeoutSeconds
    $sourceRows=$scan.Rows;$exceptional=$scan.Exceptional
    $excluded=@{}
    if($null -ne $ledger){foreach($id in $ledger.Ids.Keys){$excluded[$id]=$true};foreach($c in $scan.Candidates){$key=$scan.Metadata[$c.EntryID].SearchKey;if($key -and $ledger.Keys.ContainsKey($key)){$excluded[$c.EntryID]=$true}}}
    if($Execute -and $null -eq $owner){
        [void][IO.Directory]::CreateDirectory($dir)
        $owner=Write-Fast5Record (Join-Path $dir 'owner.json') ([ordered]@{Schema='OPA.Fast6d3.Owner.1';Scope=[IO.Path]::GetFileName($root);BackupManifestHash=$manifest.Hash;Store=$session.Context.Store;Root=$session.Context.Root;ProfileHex=$session.Context.ProfileHex})
        $ledger=Read-Fast6d3Ledger $dir $owner
    }
    if($Execute){
        $writer=Open-Fast6d3Binary 'OPAFast6d2Writer.exe'
        if($null -eq $observer){$observer=Open-Fast6d3Binary 'OPAFast6d2Observer.exe'}
    }
    $status='BatchLimitReached';$reason='BoundedPilot'
    for($batch=0;$batch -lt $MaxBatches;$batch++){
        $stage='Allocation'
        $inventory=@(Get-Fast6d3Inventory $source $ledger)
        $route=New-Fast6cRoutePlan -SourcePst $source -Folders $folders -Candidates $scan.Candidates -ArchiveParts $inventory -Cutoff $cutoff -BatchSize $BatchSize -ExcludedIds @($excluded.Keys)
        if($route.Selected -eq 0){$status='NoEligibleMessages';$reason='SelectionExhausted';break}
        $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($source))
        $a=New-Fast6d1MetadataAllocation -SourcePst $source -RoutePlan $route -ArchiveParts $inventory -Metadata $scan.Metadata -KeyCounts $scan.KeyCounts -FreeBytes $drive.AvailableFreeSpace
        $summary=Get-Fast6d1MetadataSummary $a;$planned+=$route.Selected
        if(-not $Execute){$status='PlanReady';$reason='ReadOnlyFirstBatch';break}
        foreach($g in $route.Groups){foreach($item in $g.Items){$excluded[$item.EntryID]=$true}}
        $skipped+=$a.MetadataSkipped+$a.Allocation.Deferred.Count
        foreach($n in @('MissingSearchKey','DuplicateSourceKey','UnknownSize','ExceptionalClassOrDate','SourceIdentityChanged')){
            if($a.$n -gt 0){if(-not $skipReasons.ContainsKey($n)){$skipReasons[$n]=0};$skipReasons[$n]+=$a.$n}
        }
        foreach($deferred in $a.Allocation.Deferred){$n=[string]$deferred.Reason;if(-not $skipReasons.ContainsKey($n)){$skipReasons[$n]=0};$skipReasons[$n]++}
        foreach($g in $a.Allocation.Groups){
            Assert-Fast6d3Session $session
            $stage='DestinationPreparation';$path=Join-Path $root (Get-Fast6d3PartName $g.Year $g.Part)
            if($path -ine $g.ArchivePst){throw 'Fast6d3ArchiveScope'}
            $name=[IO.Path]::GetFileName($path)
            if(-not $ledger.Parts.ContainsKey($name)){
                if(Test-Path -LiteralPath $path){throw 'Fast6d3UnownedArchive'}
                $partFile=Join-Path $dir ('P-{0:D4}-{1:D4}.json' -f $g.Year,$g.Part)
                $partRecord=Write-Fast5Record $partFile ([ordered]@{Schema='OPA.Fast6d3.Part.1';OwnerHash=$owner.Hash;Year=$g.Year;Part=$g.Part;ArchiveName=$name})
                $ledger.Parts[$name]=$partRecord
            }
            # Pre-claim errors affect only this route. No Move has been attempted.
            try{
                $existed=Test-Path -LiteralPath $path
                if($drive.AvailableFreeSpace -lt (1GB+[decimal]$g.EstimatedGrowthBytes+$(if($existed){0}else{16MB}))){throw 'Fast6d3InsufficientSpace'}
                $binding=Resolve-Fast6d3Destination $session $path @($g.TargetSegments) -Create
                if(-not $existed){$newArchives++};$createdFolders+=$binding.CreatedFolders
            }catch{
                Assert-Fast6d3Session $session
                $n='DestinationPreparationFailed'
                if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,100}
                $candidate=New-Fast6d3Claim $g $ctx $binding $cutoff $owner.Hash $ledger.PreviousHash ($ledger.Sequence+1)
                $pre=Read-Fast6d3Observation $candidate $ctx $observer.Path $TimeoutSeconds
                $good=@(for($i=0;$i -lt $pre.Rows.Count;$i++){if($pre.Rows[$i].Disposition -ceq 'NotMovedObserved'){$g.Items[$i]}})
                $rejected=$g.Items.Count-$good.Count
                $skipped+=$rejected
                if($rejected -gt 0){if(-not $skipReasons.ContainsKey('PreClaimNotUnique')){$skipReasons['PreClaimNotUnique']=0};$skipReasons['PreClaimNotUnique']+=$rejected}
                if($good.Count -eq 0){continue}
                $g.Items=$good
                $claimRecord=New-Fast6d3Claim $g $ctx $binding $cutoff $owner.Hash $ledger.PreviousHash ($ledger.Sequence+1)
            }catch{
                Assert-Fast6d3Session $session
                $n='PreClaimObservationFailed'
                if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,100}
            $stage='DurableIntent'
            $paths=Get-Fast6d3GroupPaths $dir ($ledger.Sequence+1)
            $claim=Write-Fast5Record $paths.Intent $claimRecord
            if($Interrupt -ceq 'AfterIntent'){$status='InterruptedAfterIntent';$reason='ControlledCheckpoint';return}
            $stage='NativeMove'
            $request=Convert-Fast6d3ClaimRequest $claim.Record $ctx
            $arg=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($paths.Guard)).Replace('-','')
            $launches++;$callUncertain=$true
            $retNative=Invoke-Fast5bNative $writer.Path ('--move '+$arg) $request.Request $TimeoutSeconds
            if($retNative.ExitCode -ne 0){throw 'Fast6d3WriterReturnedBlocked'}
            $body=ConvertFrom-Fast5bLifecycle $retNative.Output
            if($body.Output -cnotmatch ('^OPA-FAST2C/1 '+$claim.Record.Nonce+' Returned ([0-9]{1,10}) 1$')){throw 'Fast6d3ReturnResponse'}
            $hr=[long]$Matches[1];if($hr -gt 4294967295){throw 'Fast6d3ReturnResponse'}
            $confirmedCalls++;$callUncertain=$false
            $ret=Write-Fast5Record $paths.Return ([ordered]@{Schema='OPA.Fast6d3.Return.1';IntentHash=$claim.Hash;ProviderHResult=$hr;MoveInvocations=1})
            if($Interrupt -ceq 'AfterReturn'){$status='InterruptedAfterReturn';$reason='ControlledCheckpoint';return}
            $stage='IndependentReceipt'
            $r=Confirm-Fast6d3Group $session $folderMap[$g.SourceFolderId] $claim $paths $ret $path $observer.Path $TimeoutSeconds $ledger.ArchiveIds
            if(-not $r.Settled){$unknown=$r.Observation.Unknown;$status='RecoveryRequired';$reason='UnknownPostClaim';return}
            $groups++;$moved+=$r.Observation.MovedObserved;$notMoved+=$r.Observation.NotMovedObserved
            $ledger.Sequence++;$ledger.PreviousHash=$r.Receipt.Hash
            foreach($item in $claim.Record.Items){$ledger.Ids[$item.EntryId]=$true;$ledger.Keys[$item.SearchKey]=$true}
            foreach($row in $r.Observation.Rows){if($row.Disposition -ceq 'MovedObserved'){$ledger.ArchiveIds[$ctx.DestinationStore+'|'+$row.ArchiveEntryId]=$true}}
        }
        $batches++
    }
}catch{
    $failure=$_.Exception.GetType().Name
    $reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,100}$'){$_.Exception.Message}else{'OperationFailed'}
    $status=if($stage -cin @('DurableIntent','NativeMove','IndependentReceipt','Recovery')){'RecoveryRequired'}else{'Blocked'}
}finally{
    foreach($binary in @($reader,$writer,$observer)){if($null -ne $binary){$binary.Lease.Dispose()}}
    Close-Fast6d3Session $session
    if($null -ne $backupLease){$backupLease.Dispose()};if($null -ne $lease){$lease.Dispose()}
    $watch.Stop()
    [pscustomobject]@{Schema='OPA.Fast6d3.Pilot.1';Status=$status;Reason=$reason;Stage=$stage;FailureType=$failure;BackupVerifiedThisRun=$backupVerified;SourceRows=$sourceRows;ExceptionalRows=$exceptional;Planned=$planned;BatchesCompleted=$batches;GroupsCompleted=$groups;RecoveredGroups=$recoveries;MovedObserved=$moved;NotMovedObserved=$notMoved;UnknownObserved=$unknown;SkippedBeforeClaim=$skipped;SkipReasons=@($skipReasons.GetEnumerator() | Sort-Object Name | ForEach-Object {[pscustomobject]@{Reason=$_.Name;Count=$_.Value}});CreatedFolders=$createdFolders;NewArchives=$newArchives;WriterLaunches=$launches;MoveInvocations=$(if($callUncertain){$null}else{$confirmedCalls});LastAllocation=$summary;TotalMs=[math]::Round($watch.Elapsed.TotalMilliseconds,2);SafeVerified=$false;PersistentLegacyWriterFenceProven=$false;ProductionReady=$false}
}
){$n=$_.Exception.Message}
                if(-not $skipReasons.ContainsKey($n)){$skipReasons[$n]=0};$skipReasons[$n]+=$g.Items.Count
                $skipped+=$g.Items.Count;continue
            }
            # A failed durable binding or changed store must stop, not become a skip.
            Register-Fast6d3PartBinding $dir $owner $ledger $g $binding
            try{
                $ctx=New-Fast6d3Context $session $folderMap[$g.SourceFolderId] $binding
                $candidate=New-Fast6d3Claim $g $ctx $binding $cutoff $owner.Hash $ledger.PreviousHash ($ledger.Sequence+1)
                $pre=Read-Fast6d3Observation $candidate $ctx $observer.Path $TimeoutSeconds
                $good=@(for($i=0;$i -lt $pre.Rows.Count;$i++){if($pre.Rows[$i].Disposition -ceq 'NotMovedObserved'){$g.Items[$i]}})
                $skipped+=$g.Items.Count-$good.Count
                if($good.Count -eq 0){continue}
                $g.Items=$good
                $claimRecord=New-Fast6d3Claim $g $ctx $binding $cutoff $owner.Hash $ledger.PreviousHash ($ledger.Sequence+1)
            }catch{$skipped+=$g.Items.Count;continue}
            $stage='DurableIntent'
            $paths=Get-Fast6d3GroupPaths $dir ($ledger.Sequence+1)
            $claim=Write-Fast5Record $paths.Intent $claimRecord
            if($Interrupt -ceq 'AfterIntent'){$status='InterruptedAfterIntent';$reason='ControlledCheckpoint';return}
            $stage='NativeMove'
            $request=Convert-Fast6d3ClaimRequest $claim.Record $ctx
            $arg=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($paths.Guard)).Replace('-','')
            $launches++;$callUncertain=$true
            $retNative=Invoke-Fast5bNative $writer.Path ('--move '+$arg) $request.Request $TimeoutSeconds
            if($retNative.ExitCode -ne 0){throw 'Fast6d3WriterReturnedBlocked'}
            $body=ConvertFrom-Fast5bLifecycle $retNative.Output
            if($body.Output -cnotmatch ('^OPA-FAST2C/1 '+$claim.Record.Nonce+' Returned ([0-9]{1,10}) 1$')){throw 'Fast6d3ReturnResponse'}
            $hr=[long]$Matches[1];if($hr -gt 4294967295){throw 'Fast6d3ReturnResponse'}
            $confirmedCalls++;$callUncertain=$false
            $ret=Write-Fast5Record $paths.Return ([ordered]@{Schema='OPA.Fast6d3.Return.1';IntentHash=$claim.Hash;ProviderHResult=$hr;MoveInvocations=1})
            if($Interrupt -ceq 'AfterReturn'){$status='InterruptedAfterReturn';$reason='ControlledCheckpoint';return}
            $stage='IndependentReceipt'
            $r=Confirm-Fast6d3Group $session $folderMap[$g.SourceFolderId] $claim $paths $ret $path $observer.Path $TimeoutSeconds $ledger.ArchiveIds
            if(-not $r.Settled){$unknown=$r.Observation.Unknown;$status='RecoveryRequired';$reason='UnknownPostClaim';return}
            $groups++;$moved+=$r.Observation.MovedObserved;$notMoved+=$r.Observation.NotMovedObserved
            $ledger.Sequence++;$ledger.PreviousHash=$r.Receipt.Hash
            foreach($item in $claim.Record.Items){$ledger.Ids[$item.EntryId]=$true;$ledger.Keys[$item.SearchKey]=$true}
            foreach($row in $r.Observation.Rows){if($row.Disposition -ceq 'MovedObserved'){$ledger.ArchiveIds[$ctx.DestinationStore+'|'+$row.ArchiveEntryId]=$true}}
        }
        $batches++
    }
}catch{
    $failure=$_.Exception.GetType().Name
    $reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,100}$'){$_.Exception.Message}else{'OperationFailed'}
    $status=if($stage -cin @('DurableIntent','NativeMove','IndependentReceipt','Recovery')){'RecoveryRequired'}else{'Blocked'}
}finally{
    foreach($binary in @($reader,$writer,$observer)){if($null -ne $binary){$binary.Lease.Dispose()}}
    Close-Fast6d3Session $session
    if($null -ne $backupLease){$backupLease.Dispose()};if($null -ne $lease){$lease.Dispose()}
    $watch.Stop()
    [pscustomobject]@{Schema='OPA.Fast6d3.Pilot.1';Status=$status;Reason=$reason;Stage=$stage;FailureType=$failure;BackupVerifiedThisRun=$backupVerified;SourceRows=$sourceRows;ExceptionalRows=$exceptional;Planned=$planned;BatchesCompleted=$batches;GroupsCompleted=$groups;RecoveredGroups=$recoveries;MovedObserved=$moved;NotMovedObserved=$notMoved;UnknownObserved=$unknown;SkippedBeforeClaim=$skipped;CreatedFolders=$createdFolders;NewArchives=$newArchives;WriterLaunches=$launches;MoveInvocations=$(if($callUncertain){$null}else{$confirmedCalls});LastAllocation=$summary;TotalMs=[math]::Round($watch.Elapsed.TotalMilliseconds,2);SafeVerified=$false;PersistentLegacyWriterFenceProven=$false;ProductionReady=$false}
}
){$n=$_.Exception.Message}
                if(-not $skipReasons.ContainsKey($n)){$skipReasons[$n]=0};$skipReasons[$n]+=$g.Items.Count
                $skipped+=$g.Items.Count;continue
            }
            $stage='DurableIntent'
            $paths=Get-Fast6d3GroupPaths $dir ($ledger.Sequence+1)
            $claim=Write-Fast5Record $paths.Intent $claimRecord
            if($Interrupt -ceq 'AfterIntent'){$status='InterruptedAfterIntent';$reason='ControlledCheckpoint';return}
            $stage='NativeMove'
            $request=Convert-Fast6d3ClaimRequest $claim.Record $ctx
            $arg=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($paths.Guard)).Replace('-','')
            $launches++;$callUncertain=$true
            $retNative=Invoke-Fast5bNative $writer.Path ('--move '+$arg) $request.Request $TimeoutSeconds
            if($retNative.ExitCode -ne 0){throw 'Fast6d3WriterReturnedBlocked'}
            $body=ConvertFrom-Fast5bLifecycle $retNative.Output
            if($body.Output -cnotmatch ('^OPA-FAST2C/1 '+$claim.Record.Nonce+' Returned ([0-9]{1,10}) 1$')){throw 'Fast6d3ReturnResponse'}
            $hr=[long]$Matches[1];if($hr -gt 4294967295){throw 'Fast6d3ReturnResponse'}
            $confirmedCalls++;$callUncertain=$false
            $ret=Write-Fast5Record $paths.Return ([ordered]@{Schema='OPA.Fast6d3.Return.1';IntentHash=$claim.Hash;ProviderHResult=$hr;MoveInvocations=1})
            if($Interrupt -ceq 'AfterReturn'){$status='InterruptedAfterReturn';$reason='ControlledCheckpoint';return}
            $stage='IndependentReceipt'
            $r=Confirm-Fast6d3Group $session $folderMap[$g.SourceFolderId] $claim $paths $ret $path $observer.Path $TimeoutSeconds $ledger.ArchiveIds
            if(-not $r.Settled){$unknown=$r.Observation.Unknown;$status='RecoveryRequired';$reason='UnknownPostClaim';return}
            $groups++;$moved+=$r.Observation.MovedObserved;$notMoved+=$r.Observation.NotMovedObserved
            $ledger.Sequence++;$ledger.PreviousHash=$r.Receipt.Hash
            foreach($item in $claim.Record.Items){$ledger.Ids[$item.EntryId]=$true;$ledger.Keys[$item.SearchKey]=$true}
            foreach($row in $r.Observation.Rows){if($row.Disposition -ceq 'MovedObserved'){$ledger.ArchiveIds[$ctx.DestinationStore+'|'+$row.ArchiveEntryId]=$true}}
        }
        $batches++
    }
}catch{
    $failure=$_.Exception.GetType().Name
    $reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,100}$'){$_.Exception.Message}else{'OperationFailed'}
    $status=if($stage -cin @('DurableIntent','NativeMove','IndependentReceipt','Recovery')){'RecoveryRequired'}else{'Blocked'}
}finally{
    foreach($binary in @($reader,$writer,$observer)){if($null -ne $binary){$binary.Lease.Dispose()}}
    Close-Fast6d3Session $session
    if($null -ne $backupLease){$backupLease.Dispose()};if($null -ne $lease){$lease.Dispose()}
    $watch.Stop()
    [pscustomobject]@{Schema='OPA.Fast6d3.Pilot.1';Status=$status;Reason=$reason;Stage=$stage;FailureType=$failure;BackupVerifiedThisRun=$backupVerified;SourceRows=$sourceRows;ExceptionalRows=$exceptional;Planned=$planned;BatchesCompleted=$batches;GroupsCompleted=$groups;RecoveredGroups=$recoveries;MovedObserved=$moved;NotMovedObserved=$notMoved;UnknownObserved=$unknown;SkippedBeforeClaim=$skipped;CreatedFolders=$createdFolders;NewArchives=$newArchives;WriterLaunches=$launches;MoveInvocations=$(if($callUncertain){$null}else{$confirmedCalls});LastAllocation=$summary;TotalMs=[math]::Round($watch.Elapsed.TotalMilliseconds,2);SafeVerified=$false;PersistentLegacyWriterFenceProven=$false;ProductionReady=$false}
}
){$n=$_.Exception.Message}
                if(-not $skipReasons.ContainsKey($n)){$skipReasons[$n]=0};$skipReasons[$n]+=$g.Items.Count
                $skipped+=$g.Items.Count;continue
            }
            # A failed durable binding or changed store must stop, not become a skip.
            Register-Fast6d3PartBinding $dir $owner $ledger $g $binding
            try{
                $ctx=New-Fast6d3Context $session $folderMap[$g.SourceFolderId] $binding
                $candidate=New-Fast6d3Claim $g $ctx $binding $cutoff $owner.Hash $ledger.PreviousHash ($ledger.Sequence+1)
                $pre=Read-Fast6d3Observation $candidate $ctx $observer.Path $TimeoutSeconds
                $good=@(for($i=0;$i -lt $pre.Rows.Count;$i++){if($pre.Rows[$i].Disposition -ceq 'NotMovedObserved'){$g.Items[$i]}})
                $skipped+=$g.Items.Count-$good.Count
                if($good.Count -eq 0){continue}
                $g.Items=$good
                $claimRecord=New-Fast6d3Claim $g $ctx $binding $cutoff $owner.Hash $ledger.PreviousHash ($ledger.Sequence+1)
            }catch{$skipped+=$g.Items.Count;continue}
            $stage='DurableIntent'
            $paths=Get-Fast6d3GroupPaths $dir ($ledger.Sequence+1)
            $claim=Write-Fast5Record $paths.Intent $claimRecord
            if($Interrupt -ceq 'AfterIntent'){$status='InterruptedAfterIntent';$reason='ControlledCheckpoint';return}
            $stage='NativeMove'
            $request=Convert-Fast6d3ClaimRequest $claim.Record $ctx
            $arg=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($paths.Guard)).Replace('-','')
            $launches++;$callUncertain=$true
            $retNative=Invoke-Fast5bNative $writer.Path ('--move '+$arg) $request.Request $TimeoutSeconds
            if($retNative.ExitCode -ne 0){throw 'Fast6d3WriterReturnedBlocked'}
            $body=ConvertFrom-Fast5bLifecycle $retNative.Output
            if($body.Output -cnotmatch ('^OPA-FAST2C/1 '+$claim.Record.Nonce+' Returned ([0-9]{1,10}) 1$')){throw 'Fast6d3ReturnResponse'}
            $hr=[long]$Matches[1];if($hr -gt 4294967295){throw 'Fast6d3ReturnResponse'}
            $confirmedCalls++;$callUncertain=$false
            $ret=Write-Fast5Record $paths.Return ([ordered]@{Schema='OPA.Fast6d3.Return.1';IntentHash=$claim.Hash;ProviderHResult=$hr;MoveInvocations=1})
            if($Interrupt -ceq 'AfterReturn'){$status='InterruptedAfterReturn';$reason='ControlledCheckpoint';return}
            $stage='IndependentReceipt'
            $r=Confirm-Fast6d3Group $session $folderMap[$g.SourceFolderId] $claim $paths $ret $path $observer.Path $TimeoutSeconds $ledger.ArchiveIds
            if(-not $r.Settled){$unknown=$r.Observation.Unknown;$status='RecoveryRequired';$reason='UnknownPostClaim';return}
            $groups++;$moved+=$r.Observation.MovedObserved;$notMoved+=$r.Observation.NotMovedObserved
            $ledger.Sequence++;$ledger.PreviousHash=$r.Receipt.Hash
            foreach($item in $claim.Record.Items){$ledger.Ids[$item.EntryId]=$true;$ledger.Keys[$item.SearchKey]=$true}
            foreach($row in $r.Observation.Rows){if($row.Disposition -ceq 'MovedObserved'){$ledger.ArchiveIds[$ctx.DestinationStore+'|'+$row.ArchiveEntryId]=$true}}
        }
        $batches++
    }
}catch{
    $failure=$_.Exception.GetType().Name
    $reason=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,100}$'){$_.Exception.Message}else{'OperationFailed'}
    $status=if($stage -cin @('DurableIntent','NativeMove','IndependentReceipt','Recovery')){'RecoveryRequired'}else{'Blocked'}
}finally{
    foreach($binary in @($reader,$writer,$observer)){if($null -ne $binary){$binary.Lease.Dispose()}}
    Close-Fast6d3Session $session
    if($null -ne $backupLease){$backupLease.Dispose()};if($null -ne $lease){$lease.Dispose()}
    $watch.Stop()
    [pscustomobject]@{Schema='OPA.Fast6d3.Pilot.1';Status=$status;Reason=$reason;Stage=$stage;FailureType=$failure;BackupVerifiedThisRun=$backupVerified;SourceRows=$sourceRows;ExceptionalRows=$exceptional;Planned=$planned;BatchesCompleted=$batches;GroupsCompleted=$groups;RecoveredGroups=$recoveries;MovedObserved=$moved;NotMovedObserved=$notMoved;UnknownObserved=$unknown;SkippedBeforeClaim=$skipped;CreatedFolders=$createdFolders;NewArchives=$newArchives;WriterLaunches=$launches;MoveInvocations=$(if($callUncertain){$null}else{$confirmedCalls});LastAllocation=$summary;TotalMs=[math]::Round($watch.Elapsed.TotalMilliseconds,2);SafeVerified=$false;PersistentLegacyWriterFenceProven=$false;ProductionReady=$false}
}
