#requires -Version 5.1
# Do not expose paths, identities or folder names in the public report.
function New-OPAFast6e2eInventory([string]$Source,$Proof){
    $parts=@(Get-Fast6cArchiveInventory $Source)
    $paths=@{};$missing=@{};$matched=0
    $prefix=[IO.Path]::Combine([IO.Path]::GetDirectoryName($Source),([IO.Path]::GetFileNameWithoutExtension($Source)+'.Archive-'))
    $pattern='^'+[regex]::Escape($prefix)+'([0-9]{4})(?:-([0-9]{2,}))?\.pst$'
    foreach($part in $parts){
        $path=$part.Path
        $suffix=if($part.Part -eq 1){''}else{'-{0:00}' -f $part.Part}
        if($path -ine ($prefix+('{0:D4}' -f $part.Year)+$suffix+'.pst')){throw 'NonCanonicalArchivePart'}
        $info=[IO.FileInfo]::new($path)
        if(-not $info.Exists -or $info.Length -ne $part.Length){throw 'ArchiveInventoryChanged'}
        $paths.Add($path,([string]$part.Length+'/'+$info.CreationTimeUtc.Ticks))
        if($Proof.ContainsKey($path)){$matched++}
    }
    foreach($path in $Proof.Keys){
        if($path -notmatch $pattern){throw 'IndexedArchiveScope'}
        if(-not $paths.ContainsKey($path)){$missing[[int]$Matches[1]]=$true}
    }
    [pscustomobject]@{Parts=$parts;Paths=$paths;MissingYears=$missing;Matched=$matched;Missing=($Proof.Count-$matched)}
}
function Assert-OPAFast6e2eInventory($Routes){
    $now=New-OPAFast6e2eInventory $Routes.Source $Routes.Proof
    if($now.Paths.Count -ne $Routes.Inventory.Paths.Count){throw 'ArchiveInventoryChanged'}
    foreach($path in $now.Paths.Keys){
        if($now.Paths[$path] -cne $Routes.Inventory.Paths[$path]){throw 'ArchiveInventoryChanged'}
    }
}
function Initialize-OPAFast6e2eRoutes($History,$Report){
    $proof=@{}
    if($History.Enrolled){
        if($Report.SafeIndexMode -cne 'Reuse' -or $Report.SafeHistoryRead -or $Report.CacheWrites){throw 'ExistingSafeIndexRequired'}
        $proof=$History.Safe.Proof
    }
    $inventory=New-OPAFast6e2eInventory $History.Source $proof
    $History.Routes=@{
        Source=$History.Source;Proof=$proof;Parts=$inventory.Parts;Inventory=$inventory
        Bindings=[Collections.Generic.List[string]]::new();Rows=[Collections.Generic.List[object]]::new()
        Pass=0;Stable=$true;ObserverCalls=0;ObserverMs=0.0;CheckMs=0.0
    }
    $Report | Add-Member NoteProperty ExistingParts $inventory.Parts.Count
    $Report | Add-Member NoteProperty IndexedPartsFound $inventory.Matched
    $Report | Add-Member NoteProperty IndexedPartsMissing $inventory.Missing
    $Report | Add-Member NoteProperty UnindexedParts ($inventory.Parts.Count-$inventory.Matched)
    Write-Verbose ("FAST6e2e found {0} archive parts, {1} indexed" -f $inventory.Parts.Count,$inventory.Matched)
}
function Get-OPAFast6e2eBinding($Routes,$Session,$Folder,$Group,$Witnesses){
    $ctx=$Session.Context
    $path=$Group.ArchivePst
    $segments=@($Group.TargetSegments)
    if($null -eq $Folder -or [string]$Folder.Folder.EntryID -ine $Group.SourceFolderId -or
       [string]$Folder.Folder.StoreID -ine $ctx.Store -or [string]$Folder.Folder.FolderPath -cne $Folder.Path){throw 'SourceFolderChanged'}
    $expected=@(Get-Fast6cRouteSegments $Folder ([datetime]$Group.Items[0].ArchiveDate))
    if(($expected -join [char]0) -cne ($segments -join [char]0)){throw 'SourceRouteChanged'}
    if($Routes.Inventory.MissingYears.ContainsKey([int]$Group.Year)){throw 'IndexedArchiveMissing'}
    if(-not $Group.Existing){
        if(Test-Path -LiteralPath $path -ErrorAction Stop){throw 'ArchivePathOccupied'}
        return @{State='NewArchiveRequired';Key='new';Witness=$false;Missing=0}
    }
    if(-not $Routes.Proof.ContainsKey($path)){throw 'ArchiveOwnershipUnproven'}
    $binding=Get-Fast6e1DestinationBinding $Session.Namespace $ctx.Store $path $segments
    if($binding.State -ceq 'ArchiveNotAttached'){throw 'ArchiveNotAttached'}
    if($binding.State -cnotin @('FolderMissing','FolderBound')){throw 'ArchiveBindingUnknown'}
    $key=$path+'|'+$binding.StoreId+'|'+$binding.RootId
    if(-not $Witnesses.ContainsKey($key)){
        $Witnesses[$key]=Get-Fast6e1ArchiveWitness $Session.Namespace $binding.StoreId $Routes.Proof[$path]
    }
    $witness=[bool]$Witnesses[$key]
    $state=if($witness){$binding.State}else{'HistoricalWitnessUnavailable'}
    $missing=0
    if($binding.State -ceq 'FolderBound'){
        $key+='|bound|'+$binding.FolderId
    }else{
        $missing=$binding.MissingSegments
        $key+='|missing|'+$binding.ParentId+'|'+$missing
    }
    return @{State=$state;Binding=$binding;Key=($key+'|'+$witness);Witness=$witness;Missing=$missing}
}
function Invoke-OPAFast6e2eProbe($History,$Session,$Folders,$Allocation,[datetime]$Cutoff,[int]$TimeoutSeconds,$Channel){
    $routes=$History.Routes
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $binary=$null
    $routes.Pass++
    if($routes.Pass -ne $Channel.Count -or $routes.Pass -gt 2){throw 'RoutePassOrder'}
    $second=$routes.Pass -eq 2
    $folderMap=@{};$witnesses=@{};$position=0
    foreach($f in $Folders){$folderMap.Add($f.Id,$f)}
    try{
        Assert-OPAFast6e2eInventory $routes
        foreach($g in $Allocation.Groups){
            $count=$g.Items.Count
            $receipts=0
            if($routes.Proof.ContainsKey($g.ArchivePst)){$receipts=$routes.Proof[$g.ArchivePst].Count}
            try{$check=Get-OPAFast6e2eBinding $routes $Session $folderMap[$g.SourceFolderId] $g $witnesses}
            catch{
                $why=if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$_.Exception.Message}else{'BindingFailed'}
                $check=@{State=$why;Key=('failed|'+$why);Witness=$false;Missing=0}
            }
            if($second){
                if($position -ge $routes.Bindings.Count -or $check.Key -cne $routes.Bindings[$position]){$routes.Stable=$false}
                $position++
                continue
            }
            $routes.Bindings.Add($check.Key)
            $row=[pscustomobject]@{
                Year=$g.Year;Quarter=$g.Quarter;Part=$g.Part;Items=$count;Existing=$g.Existing
                IndexedArchiveReceipts=$receipts;HistoricalWitnessObserved=$check.Witness
                MissingSegments=$check.Missing;NativeObserved=$false;ReadyObserved=0
                AlreadyMovedObserved=0;UnknownObserved=0;State=$check.State;Action='Review'
            }
            if($check.State -ceq 'NewArchiveRequired' -and $check.Key -ceq 'new'){$row.Action='CreateArchive'}
            if($check.State -ceq 'FolderMissing' -and $check.Witness){$row.Action='CreateFolders'}
            if($check.State -ceq 'FolderBound' -and $check.Witness){
                $b=$check.Binding
                $ctx=$Session.Context
                $scope=[pscustomobject]@{Pid=$ctx.Pid;Start=$ctx.Start;Store=$ctx.Store;Root=$ctx.Root;ProfileHex=$ctx.ProfileHex
                    SourceFolder=$g.SourceFolderId;DestinationStore=$b.StoreId;DestinationRoot=$b.RootId;DestinationFolder=$b.FolderId}
                $nonce=[guid]::NewGuid().ToString('N')
                $request=New-Fast6e1GroupRequest $g $scope $b $Cutoff $nonce
                if($null -eq $binary){$binary=Open-Fast6d3Binary 'OPAFast6e1Observer.exe'}
                $routes.ObserverCalls++
                Write-Verbose ("FAST6e2e checking {0} {1}, part {2}, {3} items" -f $g.Year,$g.Quarter,$g.Part,$count)
                $timer=[Diagnostics.Stopwatch]::StartNew()
                try{
                    $obs=Read-Fast6e2Observation $request $nonce $binary.Path $TimeoutSeconds
                    $row.NativeObserved=$true
                    $row.ReadyObserved=$obs.NotMovedObserved
                    $row.AlreadyMovedObserved=$obs.MovedObserved
                    $row.UnknownObserved=$obs.Unknown
                    if($obs.NotMovedObserved -eq $count -and -not $obs.MovedObserved -and -not $obs.Unknown){
                        $row.State='PreclaimMatched'
                        $row.Action='ReadyReadOnly'
                    }else{$row.State='PreclaimContainsConflicts'}
                }catch{$row.State='ObservationFailed'}
                finally{$routes.ObserverMs+=$timer.Elapsed.TotalMilliseconds}
            }
            $routes.Rows.Add($row)
        }
        if($second){
            if($position -ne $routes.Bindings.Count){$routes.Stable=$false}
            # Private, detached metadata only. Never serialize into the public report.
            $routes.Groups=$Allocation.Groups
            $routes.PlanHash=$Channel.PlanHash
            $routes.SnapshotHash=$Channel.SnapshotHash
        }
    }finally{
        if($null -ne $binary){$binary.Lease.Dispose()}
        $routes.CheckMs+=$watch.Elapsed.TotalMilliseconds
    }
}
function Complete-OPAFast6e2eRoutes($History,$Report){
    $routes=$History.Routes
    Assert-OPAFast6e2eInventory $routes
    if($routes.Pass -ne 2 -or $Report.PlansCompleted -ne 2 -or -not $Report.ShutdownVerified){throw 'RoutePassAccounting'}
    $Report | Add-Member NoteProperty ObserverCalls $routes.ObserverCalls
    $Report | Add-Member NoteProperty ObserverMs ([math]::Round($routes.ObserverMs,3))
    $Report | Add-Member NoteProperty DestinationCheckMs ([math]::Round($routes.CheckMs,3))
    $Report | Add-Member NoteProperty BindingsStable $routes.Stable
    if(-not $Report.SnapshotStable -or -not $Report.PlanStable -or -not $routes.Stable){
        $Report.Status='Inconclusive'
        $Report.Reason=if(-not $routes.Stable){'DestinationChanged'}elseif(-not $Report.PlanStable){'PlanChanged'}else{'SnapshotChanged'}
        $Report.Stage='Recheck'
        return
    }
    $sample=$Report.Samples[0]
    $counts=@{ReadyReadOnly=0;CreateFolders=0;CreateArchive=0;Review=0}
    $total=0
    foreach($row in $routes.Rows){
        if(-not $counts.ContainsKey($row.Action) -or $row.Items -lt 1){throw 'RouteActionInvalid'}
        $counts[$row.Action]+=$row.Items
        $total+=$row.Items
    }
    if($total -ne $sample.Planned -or $total+$sample.CapacityDeferred -ne $sample.Selected){throw 'RouteAllocationMismatch'}
    $Report | Add-Member NoteProperty DestinationStates ($routes.Rows.ToArray())
    $Report | Add-Member NoteProperty Planned $total
    $Report | Add-Member NoteProperty CapacityDeferred $sample.CapacityDeferred
    $Report | Add-Member NoteProperty ReadyItems $counts.ReadyReadOnly
    $Report | Add-Member NoteProperty FolderCreationItems $counts.CreateFolders
    $Report | Add-Member NoteProperty NewArchiveItems $counts.CreateArchive
    $Report | Add-Member NoteProperty ReviewItems $counts.Review
    $Report.AllAllocatedRowsReady=($total -gt 0 -and $counts.ReadyReadOnly -eq $total)
    $Report.RouteStatus=if($counts.Review){'ReviewRequired'}elseif($sample.CapacityDeferred){'CapacityDeferred'}
        elseif($counts.CreateFolders -or $counts.CreateArchive){'PreparationRequired'}
        elseif($Report.AllAllocatedRowsReady){'ReadyReadOnly'}else{'NoEligibleMessages'}
    $Report.Status=if($Report.Fixture){'FixtureCompleted'}else{'DiagnosticsCompleted'}
    $Report.Reason='RoutesCheckedReadOnly'
    $Report.Stage='Completed'
}
