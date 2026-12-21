#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6e2Ledger.ps1')
. (Join-Path $PSScriptRoot 'Fast6e1Parity.ps1')
. (Join-Path $PSScriptRoot 'Fast6cRouting.ps1')
function Release-OPAFast6e2Com($Object){
    if($null -ne $Object -and [Runtime.InteropServices.Marshal]::IsComObject($Object)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($Object)}
}
function Get-Fast6e2Context([string]$Source,[string]$ProfileName){
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    if($session -eq 0 -or -not [Environment]::UserInteractive -or [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA'){throw 'InteractiveSTARequired'}
    $procs=@(Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue | Where-Object {$_.SessionId -eq $session})
    if($procs.Count -ne 1){throw 'UniqueExistingOutlookRequired'}
    $p=$procs[0];$pidValue=$p.Id;$start=$p.StartTime.ToUniversalTime().ToFileTimeUtc()
    $app=$null;$ns=$null;$accounts=$null;$root=$null;$acc=$null;$store=$null
    $found=0;$sid='';$rid=''
    try{
        $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
        $ns=$app.GetNamespace('MAPI')
        $observedProfile=[string]$ns.CurrentProfileName
        if($observedProfile -ine $ProfileName){throw 'ProfileMismatch'}
        if($observedProfile.Length -lt 1 -or $observedProfile.Length -gt 64 -or $observedProfile -match '[\x00-\x1F\x7F]'){throw 'ProfileEncoding'}
        # Strict UTF-16LE, no BOM or replacement of invalid surrogate code units.
        $profileBytes=[Text.UnicodeEncoding]::new($false,$false,$true).GetBytes($observedProfile)
        $profileHex=[BitConverter]::ToString($profileBytes).Replace('-','')
        $accounts=$ns.Accounts
        for($i=1;$i -le $accounts.Count;$i++){
            try{
                $acc=$accounts.Item($i)
                if([int]$acc.AccountType -ne 2){continue}
                $store=$acc.DeliveryStore
                if($null -eq $store -or [string]$store.FilePath -ine $source){continue}
                $found++;$sid=[string]$store.StoreID
                $root=$store.GetRootFolder();$rid=[string]$root.EntryID
            }finally{Release-OPAFast6e2Com $root;$root=$null;Release-OPAFast6e2Com $store;$store=$null;Release-OPAFast6e2Com $acc;$acc=$null}
        }
        if($found -ne 1 -or $sid -notmatch '^(?:[0-9A-Fa-f]{2}){1,4096}$' -or $rid -notmatch '^(?:[0-9A-Fa-f]{2}){1,4096}$'){throw 'UniquePop3StoreRootRequired'}
        $same=@(Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue | Where-Object {$_.SessionId -eq $session})
        if($same.Count -ne 1 -or $same[0].Id -ne $pidValue -or $same[0].StartTime.ToUniversalTime().ToFileTimeUtc() -ne $start -or [string]$ns.CurrentProfileName -cne $observedProfile){throw 'ContextChanged'}
        [pscustomobject]@{Pid=$pidValue;Start=$start;Store=$sid;Root=$rid;ProfileHex=$profileHex}
    }finally{Release-OPAFast6e2Com $accounts;Release-OPAFast6e2Com $ns;Release-OPAFast6e2Com $app}
}

function New-Fast6e2Folders($Namespace,[string]$SourceStoreId,[string]$Path,[string[]]$Segments,$Expected,$Report){
    [void](Get-Fast2cLocalPath $Path)
    $dest=Get-Fast6d3Store $Namespace $Path -AllowMissing
    if($null -eq $dest){throw 'Fast6e2NotAttached'}
    $root=$null;$held=[Collections.Generic.List[object]]::new()
    try{
        $sid=[string]$dest.StoreID
        if($sid -ieq $SourceStoreId){throw 'Fast6e1SameStore'}
        $root=$dest.GetRootFolder();$current=$root
        Assert-Fast2cHex ([string]$root.EntryID)
        if([string]$root.StoreID -ine $sid){throw 'Fast6e1DestinationRoot'}
        if($Expected.State -cne 'FolderMissing' -or $sid -ine $Expected.StoreId -or [string]$root.EntryID -ine $Expected.RootId){throw 'Fast6e2WrongPart'}
        $depth=0
        foreach($segment in $Segments){
            if(-not $segment){throw 'Fast6e1EmptySegment'}
            $children=$current.Folders;$held.Add($children)
            $next=$null;$count=0
            for($i=1;$i -le $children.Count;$i++){
                $child=$children.Item($i)
                if([string]$child.Name -ieq $segment){$held.Add($child);$next=$child;$count++}else{Release-Fast6c1Com $child}
            }
            # The first absent segment must still be under the approved parent.
            if($Expected.PSObject.Properties['ParentId']){
                $boundary=$Segments.Count-$Expected.MissingSegments
                if(($depth -lt $boundary -and $count -ne 1) -or
                   ($depth -eq $boundary -and [string]$current.EntryID -ine $Expected.ParentId) -or
                   ($depth -ge $boundary -and $count -ne 0)){throw 'FolderParentChanged'}
            }
            $depth++
            if($count -eq 0){
                $added=$children.Add($segment,6)
                $held.Add($added)
                $addedId=[string]$added.EntryID
                $Report.CreatedFolders++
                for($i=1;$i -le $children.Count;$i++){
                    $child=$children.Item($i)
                    if([string]$child.Name -ieq $segment){$held.Add($child);$next=$child;$count++}else{Release-Fast6c1Com $child}
                }
                if($count -ne 1 -or [string]$next.EntryID -ine $addedId){throw 'Fast6e2CreateUnconfirmed'}
            }
            if($count -ne 1 -or [string]$next.StoreID -ine $sid -or [int]$next.DefaultItemType -ne 0){throw 'Fast6e1DestinationFolder'}
            Assert-Fast2cHex ([string]$next.EntryID)
            $parent=$null
            try{$parent=$next.Parent;if([string]$parent.EntryID -ine [string]$current.EntryID -or [string]$parent.StoreID -ine $sid){throw 'Fast6e1DestinationParent'}}finally{Release-Fast6c1Com $parent}
            $current=$next
        }
        [pscustomobject]@{State='FolderBound';StoreId=$sid;RootId=[string]$root.EntryID;FolderId=[string]$current.EntryID;WriterPermit=$false}
    }finally{
        for($i=$held.Count-1;$i -ge 0;$i--){Release-Fast6c1Com $held[$i]}
        Release-Fast6c1Com $root;Release-Fast6c1Com $dest
    }
}

function Get-Fast6e2RouteContext($Session,$Folder,$Binding,$Group){
    $c=$Session.Context
    if($null -eq $Folder -or [string]$Folder.Folder.EntryID -ine $Folder.Id -or [string]$Folder.Folder.StoreID -ine $c.Store -or [string]$Folder.Folder.FolderPath -cne $Folder.Path){throw 'Fast6e2SourceChanged'}
    $stamp=[datetime]::FromFileTimeUtc([long]$Group.Items[0].DateFileTime).ToLocalTime()
    $expected=@(Get-Fast6cRouteSegments $Folder $stamp)
    if(($expected -join [char]0) -cne (@($Group.TargetSegments) -join [char]0)){throw 'Fast6e2RouteChanged'}
    if($Binding.State -cne 'FolderBound'){throw 'Fast6e2FolderUnbound'}
    $context=[pscustomobject]@{Pid=$c.Pid;Start=$c.Start;Store=$c.Store;Root=$c.Root;ProfileHex=$c.ProfileHex;SourceFolder=$Folder.Id;DestinationStore=$Binding.StoreId;DestinationRoot=$Binding.RootId;DestinationFolder=$Binding.FolderId}
    Assert-Fast6e1Context $context
    return $context
}
function Read-Fast6e2Observation($Request,[string]$Nonce,[string]$Observer,[int]$TimeoutSeconds){
    $raw=Invoke-Fast5bNative $Observer '--observe' $Request.Request $TimeoutSeconds
    if($raw.ExitCode -ne 0){throw 'Fast6e2ObserveFailed'}
    $body=ConvertFrom-Fast5bLifecycle $raw.Output
    $obs=ConvertFrom-Fast5Observation $body.Output $Nonce @($Request.Intent.Items)
    Assert-Fast3aObservation $obs @($Request.Intent.Items)
    return $obs
}
function Confirm-Fast6e2Pending($Session,$Lease,$Owner,$Ledger,$FolderMap,[string]$Observer,[int]$TimeoutSeconds,[hashtable]$SafeIds){
    $pending=$Ledger.Pending
    $claim=$pending.Claim.Record
    Assert-Fast6e2Fence $Lease $Owner $Session.Context
    $guard=Open-Fast6d3RecoveryGuard $pending.Paths.Guard
    try{
        $folder=$FolderMap[$claim.Context.SourceFolder]
        $binding=Get-Fast6e1DestinationBinding $Session.Namespace $Session.Context.Store $claim.ArchivePst @($claim.TargetSegments)
        $ctx=Get-Fast6e2RouteContext $Session $folder $binding $claim
        foreach($field in @('Store','Root','ProfileHex','SourceFolder','DestinationStore','DestinationRoot','DestinationFolder')){
            if($ctx.$field -cne $claim.Context.$field){throw 'Fast6e2RecoveryChanged'}
        }
        if($(if($folder.Sent){'S'}else{'R'}) -cne $claim.DateMode){throw 'Fast6e2RecoveryDateMode'}
        $req=Convert-Fast6e2ClaimRequest $claim $ctx
        $obs=Read-Fast6e2Observation $req $claim.Nonce $Observer $TimeoutSeconds
        Assert-Fast6e1SourceContext $Session.Namespace $Lease.Source $Session.Profile $Session.Context
        Assert-Fast6e2Fence $Lease $Owner $Session.Context
        if($obs.Unknown){throw 'Fast6e2UnknownOutcome'}
        foreach($row in $obs.Rows){
            if($row.Disposition -ceq 'MovedObserved' -and
               ($Ledger.ArchiveIds.ContainsKey($ctx.DestinationStore+'|'+$row.ArchiveEntryId) -or
                ($null -ne $SafeIds -and $SafeIds.ContainsKey($row.ArchiveEntryId)))){throw 'Fast6e2DuplicateDestination'}
        }
        $receipt=Write-Fast6d3Receipt $pending.Paths $pending.Claim $pending.Return $obs
        if($Ledger.PSObject.Properties['Compact'] -and $Ledger.Compact){
            # Replay just the committed group, using exactly the cold-start checks.
            $Ledger.Pending=$null
            Add-Fast6e2LedgerGroup $Ledger $Owner $Lease.Fast6e2Directory
            if($Ledger.PreviousHash -cne $receipt.Hash -or $null -ne $Ledger.Pending){throw 'ReceiptReadbackFailed'}
            return $obs
        }
        Add-Fast6eReceiptState $Ledger.Last $pending.Claim $receipt
        foreach($row in $obs.Rows){
            if($row.Disposition -ceq 'MovedObserved'){$Ledger.ArchiveIds[$ctx.DestinationStore+'|'+$row.ArchiveEntryId]=$true}
        }
        $Ledger.PreviousHash=$receipt.Hash
        $Ledger.Pending=$null
        return $obs
    }finally{$guard.Dispose()}
}
function Get-Fast6e2Selection($Session,$Lease,$Reader,[datetime]$Cutoff,[int]$BatchSize,[int]$TimeoutSeconds,$Report){
    $ctx=$Session.Context
    $nonce=[guid]::NewGuid().ToString('N')
    $request=(@('OPA-FAST1/3',$nonce,[string]$ctx.Pid,[string]$ctx.Start,$ctx.Store,$ctx.Root,$ctx.ProfileHex) -join [char]10)+[char]10
    $request+=Get-Fast1ParityRequest $Session
    $native=Invoke-Fast5bNative $Reader '--parity' $request $TimeoutSeconds
    if($native.ExitCode -ne 0){throw 'Fast6e2ReaderFailed'}
    $sink=@{}
    $p=Compare-Fast1Parity -Snapshot $Session -Output $native.Output -Nonce $nonce -Cutoff $Cutoff -BatchSize $BatchSize -HistoryDirectory $Lease.Directory -SourcePst $Lease.Source -ProfileName $Session.Profile -LiveLease $Lease -SourceContext $ctx -TimeoutSeconds $TimeoutSeconds -PlanRoutes -PlanSink $sink
    $Report.RawSelectionStatus=$p.Status
    $Report.SnapshotChange=$p.Stability.SnapshotChange
    $h=$p.HistoryResult
    if($p.Status -cnotin @('RawSelectionMatched','NoRawCandidates')){throw $p.Reason}
    if($null -eq $h -or -not $h.RouteHistoryFiltered -or -not $h.SnapshotUnchanged -or -not $h.RecordedProofReplayMatched -or $h.UnclassifiedEntries -or -not $h.ProjectedSetsMatch){throw 'Fast6e2HistoryUnproven'}
    if(-not $sink.ContainsKey('Allocation')){throw 'Fast6e2OrdinaryOnly'}
    $Report.HistorySnapshotDigest=$h.HistorySnapshotDigest
    $Report.DestinationStates=$h.DestinationStates
    $Report.Planned=$sink.Allocation.Allocated
    $Report.MetadataSkipped=$h.MetadataAllocation.MetadataSkipped
    $Report.CapacityDeferred=$h.MetadataAllocation.CapacityDeferred
    Assert-Fast6e1SourceContext $Session.Namespace $Lease.Source $Session.Profile $ctx
    return $sink
}
