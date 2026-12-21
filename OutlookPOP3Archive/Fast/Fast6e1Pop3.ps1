#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6d3Live.ps1')
. (Join-Path $PSScriptRoot 'Fast6e1Transport.ps1')
# Read-only integration: acquire the original three Safe leases, but neither
# create missing lease files nor change the original transaction directory.
function Get-Fast6e1LeaseNames { @('ARCH7d.supervisor.lease','ARCH7d.worker.lease','ARCH4.lease') }
function Open-Fast6e1LiveLease([string]$SourcePst,[switch]$Enrolled){
    $source=Get-Fast2cLocalPath $SourcePst
    if([IO.Path]::GetExtension($source) -ine '.pst'){throw 'Fast6e1SourcePst'}
    $dir=Get-Fast2cLocalPath (Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions') $true
    $streams=[Collections.Generic.List[object]]::new()
    try{
        foreach($name in @(Get-Fast6e1LeaseNames)){
            $path=Join-Path $dir $name
            if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw 'Fast6e1LeaseMissing'}
            $path=Get-Fast2cLocalPath $path
            $access=if($Enrolled -and $name -ceq 'ARCH4.lease'){[IO.FileAccess]::Read}else{[IO.FileAccess]::ReadWrite}
            $streams.Add([IO.FileStream]::new($path,[IO.FileMode]::Open,$access,[IO.FileShare]::None))
        }
        [pscustomobject]@{Source=$source;Directory=$dir;Streams=$streams.ToArray();Closed=$false}
    }catch{foreach($stream in $streams){$stream.Dispose()};throw}
}
function Close-Fast6e1LiveLease($Lease){
    if($null -eq $Lease -or $Lease.Closed){return}
    for($i=$Lease.Streams.Count-1;$i -ge 0;$i--){$Lease.Streams[$i].Dispose()}
    $Lease.Closed=$true
}
function Assert-Fast6e1LiveLease($Lease,[string]$SourcePst,[string]$Directory){
    if($null -eq $Lease -or $Lease.Closed -or $Lease.Streams.Count -ne 3 -or $Lease.Source -ine $SourcePst -or $Lease.Directory -ine $Directory -or $Directory -ine (Join-Path ([IO.Path]::GetDirectoryName($SourcePst)) 'OutlookPOP3Archive-Transactions')){throw 'Fast6e1SharedLeaseRequired'}
    $names=@(Get-Fast6e1LeaseNames)
    for($i=0;$i -lt $names.Count;$i++){
        $s=$Lease.Streams[$i]
        $ownedRead=($i -eq 2 -and $null -ne $Lease.PSObject.Properties['Fast6e2Directory'] -and $Lease.Fast6e2Directory -ceq (Join-Path $Directory 'FastHistory') -and ([IO.File]::GetAttributes($s.Name) -band [IO.FileAttributes]::ReadOnly))
        if($s -isnot [IO.FileStream] -or -not $s.CanRead -or (-not $s.CanWrite -and -not $ownedRead) -or $s.Name -ine (Join-Path $Directory $names[$i])){throw 'Fast6e1SharedLeaseRequired'}
    }
}
function Get-Fast6e1HistorySnapshot($Lease,[string]$SourcePst,[string]$Directory){
    Assert-Fast6e1LiveLease $Lease $SourcePst $Directory
    $result=@{};$leaseNames=@(Get-Fast6e1LeaseNames)
    foreach($f in @(Get-ChildItem -LiteralPath $Directory -Force -ErrorAction Stop)){
        if($f.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'RedirectedHistoryEntry'}
        # The enrolled Fast ledger is independently replayed before selection.
        if($f.PSIsContainer -and $f.Name -ceq 'FastHistory' -and $null -ne $Lease.PSObject.Properties['Fast6e2Directory'] -and $Lease.Fast6e2Directory -ieq $f.FullName){continue}
        if($f.Name -in $leaseNames){
            if($f.PSIsContainer){throw 'Fast6e1LeaseScope'}
            $result[$f.Name]='HeldLease';continue
        }
        if($f.PSIsContainer){$result[$f.Name]='Directory';continue}
        if($f.Length -gt 256MB){throw 'HistoryFileLimit'}
        $stream=[IO.FileStream]::new($f.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$result[$f.Name]=[Convert]::ToBase64String($sha.ComputeHash($stream))}
        finally{$sha.Dispose();$stream.Dispose()}
    }
    foreach($name in $leaseNames){if(-not $result.ContainsKey($name)){throw 'Fast6e1LeaseMissing'}}
    return $result
}
function Test-Fast6e1SnapshotEqual([hashtable]$Before,[hashtable]$After){
    if($Before.Count -ne $After.Count){return $false}
    foreach($name in $Before.Keys){if(-not $After.ContainsKey($name) -or $Before[$name] -cne $After[$name]){return $false}}
    return $true
}
function Get-Fast6e1SnapshotHash([hashtable]$Snapshot){
    $sb=[Text.StringBuilder]::new()
    foreach($name in @($Snapshot.Keys | Sort-Object)){
        [void]$sb.Append($name.Length).Append(':').Append($name).Append(':').Append($Snapshot[$name]).Append([char]10)
    }
    Get-Fast2cHash ([Text.Encoding]::UTF8.GetBytes($sb.ToString()))
}
function Get-Fast6e1SourceIdentity($Namespace,[string]$SourcePst,[string]$ProfileName){
    if([string]$Namespace.CurrentProfileName -cne $ProfileName -or $ProfileName -ieq 'OPA-FAST2C'){throw 'Fast6e1Profile'}
    $accounts=$Namespace.Accounts;$pop=0;$storeId='';$rootId='';$delivery=@{}
    try{
        for($i=1;$i -le $accounts.Count;$i++){
            $acc=$null;$store=$null;$root=$null
            try{
                $acc=$accounts.Item($i);$store=$acc.DeliveryStore
                if($null -eq $store){continue}
                $id=[string]$store.StoreID
                if(-not $id){continue}
                if(-not $delivery.ContainsKey($id)){$delivery[$id]=0};$delivery[$id]++
                if([int]$acc.AccountType -ne 2 -or [string]$store.FilePath -ine $SourcePst){continue}
                $pop++;$storeId=$id;$root=$store.GetRootFolder();$rootId=[string]$root.EntryID
                if([string]$root.StoreID -ine $storeId){throw 'Fast6e1SourceRoot'}
            }finally{Release-Fast6c1Com $root;Release-Fast6c1Com $store;Release-Fast6c1Com $acc}
        }
    }finally{Release-Fast6c1Com $accounts}
    if($pop -ne 1 -or -not $delivery.ContainsKey($storeId) -or $delivery[$storeId] -ne 1){throw 'Fast6e1UniquePop3Delivery'}
    Assert-Fast2cHex $storeId;Assert-Fast2cHex $rootId
    $stores=$Namespace.Stores;$found=0
    try{
        for($i=1;$i -le $stores.Count;$i++){
            $s=$stores.Item($i)
            try{if([string]$s.FilePath -ieq $SourcePst){$found++;if([string]$s.StoreID -ine $storeId){throw 'Fast6e1SourceStore'}}}finally{Release-Fast6c1Com $s}
        }
    }finally{Release-Fast6c1Com $stores}
    if($found -ne 1){throw 'Fast6e1SourceStore'}
    [pscustomobject]@{Store=$storeId;Root=$rootId}
}
function Assert-Fast6e1SourceContext($Namespace,[string]$SourcePst,[string]$ProfileName,$Context){
    $p=Get-Process -Id $Context.Pid -ErrorAction Stop
    if($p.ProcessName -ine 'OUTLOOK' -or $p.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId -or $p.StartTime.ToUniversalTime().ToFileTimeUtc() -ne $Context.Start){throw 'Fast6e1OutlookChanged'}
    $actual=Get-Fast6e1SourceIdentity $Namespace $SourcePst $ProfileName
    if($actual.Store -cne $Context.Store -or $actual.Root -cne $Context.Root){throw 'Fast6e1SourceChanged'}
}
function Get-Fast6e1ArchiveProofMap([hashtable]$Index,[string]$SourcePst){
    $map=@{}
    foreach($row in $Index.Values){
        if($row.SourcePst -ine $SourcePst -or -not $row.ArchivePst -or -not $row.ArchiveEntryId){continue}
        $path=[IO.Path]::GetFullPath([string]$row.ArchivePst)
        if(-not $map.ContainsKey($path)){$map[$path]=[pscustomobject]@{Count=0;Samples=[Collections.Generic.List[object]]::new()}}
        $part=$map[$path];$part.Count++
        # A small current archive witness; no bodies, recipients or attachments.
        if($part.Samples.Count -lt 3){$part.Samples.Add([pscustomobject]@{ArchiveEntryId=[string]$row.ArchiveEntryId})}
    }
    return $map
}
function Get-Fast6e1ArchiveWitness($Namespace,[string]$StoreId,$Proof){
    foreach($sample in $Proof.Samples){
        $item=$null;$parent=$null
        try{
            $item=$Namespace.GetItemFromID($sample.ArchiveEntryId,$StoreId)
            if($null -eq $item){continue}
            $parent=$item.Parent
            if([string]$item.EntryID -ieq $sample.ArchiveEntryId -and [string]$parent.StoreID -ieq $StoreId){return $true}
        }catch{}finally{Release-Fast6c1Com $parent;Release-Fast6c1Com $item}
    }
    return $false
}
function Get-Fast6e1DestinationBinding($Namespace,[string]$SourceStoreId,[string]$Path,[string[]]$Segments){
    [void](Get-Fast2cLocalPath $Path)
    $dest=Get-Fast6d3Store $Namespace $Path -AllowMissing
    if($null -eq $dest){return [pscustomobject]@{State='ArchiveNotAttached'}}
    $root=$null;$held=[Collections.Generic.List[object]]::new()
    try{
        $sid=[string]$dest.StoreID
        if($sid -ieq $SourceStoreId){throw 'Fast6e1SameStore'}
        $root=$dest.GetRootFolder();$current=$root
        Assert-Fast2cHex ([string]$root.EntryID)
        if([string]$root.StoreID -ine $sid){throw 'Fast6e1DestinationRoot'}
        $depth=0
        foreach($segment in $Segments){
            if(-not $segment){throw 'Fast6e1EmptySegment'}
            $children=$current.Folders;$held.Add($children)
            $next=$null;$count=0
            for($i=1;$i -le $children.Count;$i++){
                $child=$children.Item($i)
                if([string]$child.Name -ieq $segment){$held.Add($child);$next=$child;$count++}else{Release-Fast6c1Com $child}
            }
            if($count -eq 0){return [pscustomobject]@{State='FolderMissing';StoreId=$sid;RootId=[string]$root.EntryID;ParentId=[string]$current.EntryID;MissingSegments=($Segments.Count-$depth)}}
            if($count -ne 1 -or [string]$next.StoreID -ine $sid -or [int]$next.DefaultItemType -ne 0){throw 'Fast6e1DestinationFolder'}
            Assert-Fast2cHex ([string]$next.EntryID)
            $parent=$null
            try{$parent=$next.Parent;if([string]$parent.EntryID -ine [string]$current.EntryID -or [string]$parent.StoreID -ine $sid){throw 'Fast6e1DestinationParent'}}finally{Release-Fast6c1Com $parent}
            $current=$next;$depth++
        }
        [pscustomobject]@{State='FolderBound';StoreId=$sid;RootId=[string]$root.EntryID;FolderId=[string]$current.EntryID;WriterPermit=$false}
    }finally{
        for($i=$held.Count-1;$i -ge 0;$i--){Release-Fast6c1Com $held[$i]}
        Release-Fast6c1Com $root;Release-Fast6c1Com $dest
    }
}
function Get-Fast6e1PreclaimSummary($Namespace,[string]$SourcePst,[string]$ProfileName,$SourceContext,[object[]]$Folders,$Allocation,[hashtable]$ProofMap,[datetime]$Cutoff,[int]$TimeoutSeconds,[hashtable]$Meter){
    Assert-Fast6e1SourceContext $Namespace $SourcePst $ProfileName $SourceContext
    $binary=$null;$rows=[Collections.Generic.List[object]]::new();$folderMap=@{};$witnessCache=@{}
    foreach($f in $Folders){$folderMap[$f.Id]=$f}
    try{
        foreach($g in $Allocation.Groups){
            $state='NewArchiveRequired';$witness=$false;$indexed=0;$ready=0;$collision=0;$unknown=0;$observed=$false
            if($g.Existing){
                try{
                    if(-not $ProofMap.ContainsKey($g.ArchivePst)){$state='ArchiveOwnershipUnproven'}
                    else{
                        $proof=$ProofMap[$g.ArchivePst];$indexed=$proof.Count
                        $binding=Get-Fast6e1DestinationBinding $Namespace $SourceContext.Store $g.ArchivePst @($g.TargetSegments)
                        $state=$binding.State
                        if($state -cin @('FolderBound','FolderMissing')){
                            $key=$g.ArchivePst+'|'+$binding.StoreId+'|'+$binding.RootId
                            if(-not $witnessCache.ContainsKey($key)){$witnessCache[$key]=Get-Fast6e1ArchiveWitness $Namespace $binding.StoreId $proof}
                            $witness=$witnessCache[$key]
                        }
                        if($state -ceq 'FolderBound'){
                            $folder=$folderMap[$g.SourceFolderId]
                            if([string]$folder.Folder.EntryID -ine $folder.Id -or [string]$folder.Folder.StoreID -ine $SourceContext.Store -or [string]$folder.Folder.FolderPath -cne $folder.Path){throw 'Fast6e1SourceFolderChanged'}
                            $expected=@(Get-Fast6cRouteSegments $folder ([datetime]$g.Items[0].ArchiveDate))
                            if(($expected -join [char]0) -cne (@($g.TargetSegments) -join [char]0)){throw 'Fast6e1RouteChanged'}
                            $ctx=[pscustomobject]@{Pid=$SourceContext.Pid;Start=$SourceContext.Start;Store=$SourceContext.Store;Root=$SourceContext.Root;ProfileHex=$SourceContext.ProfileHex;SourceFolder=$folder.Id;DestinationStore=$binding.StoreId;DestinationRoot=$binding.RootId;DestinationFolder=$binding.FolderId}
                            $nonce=[guid]::NewGuid().ToString('N')
                            $request=New-Fast6e1GroupRequest $g $ctx $binding $Cutoff $nonce
                            if($null -eq $binary){$binary=Open-Fast6d3Binary 'OPAFast6e1Observer.exe'}
                            if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter NativePreclaimMs;$Meter.ObserverCalls++}
                            try{$reply=Invoke-Fast5bNative $binary.Path '--observe' $request.Request $TimeoutSeconds}
                            finally{if($null -ne $Meter){Set-OPAFast6e2aPhase $Meter DestinationValidationMs}}
                            if($reply.ExitCode -ne 0){throw 'Fast6e1NativeObservationBlocked'}
                            $body=ConvertFrom-Fast5bLifecycle $reply.Output
                            $obs=ConvertFrom-Fast5Observation $body.Output $nonce @($request.Intent.Items)
                            Assert-Fast3aObservation $obs @($request.Intent.Items)
                            $ready=$obs.NotMovedObserved;$collision=$obs.MovedObserved;$unknown=$obs.Unknown;$observed=$true
                            $state=if(-not $witness){'HistoricalWitnessUnavailable'}elseif($ready -eq $g.Items.Count){'PreclaimMatched'}else{'PreclaimContainsConflicts'}
                        }
                    }
                }catch{
                    $state='ObservationFailed'
                    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$state=$_.Exception.Message}
                }
            }
            $rows.Add([pscustomobject]@{Year=$g.Year;Quarter=$g.Quarter;Part=$g.Part;Items=$g.Items.Count;Existing=$g.Existing;IndexedArchiveReceipts=$indexed;HistoricalWitnessObserved=$witness;NativeObserved=$observed;ReadyObserved=$ready;AlreadyMovedObserved=$collision;UnknownObserved=$unknown;State=$state})
        }
        Assert-Fast6e1SourceContext $Namespace $SourcePst $ProfileName $SourceContext
        return $rows.ToArray()
    }finally{if($null -ne $binary){$binary.Lease.Dispose()}}
}
