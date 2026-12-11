#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6cRouting.ps1')
function New-Fast6c1OrdinaryRoutePlan {
    param([string]$SourcePst,[object[]]$Folders,[AllowEmptyCollection()][object[]]$Candidates,
          [AllowEmptyCollection()][object[]]$ArchiveParts,[datetime]$Cutoff,[int]$BatchSize,
          [AllowEmptyCollection()][string[]]$ExcludedIds,$Projection)
    if(-not $Projection.ProjectedSetsMatch -or $Projection.NativeProjectedPhase -cnotin @('Ordinary','None')){throw 'Fast6c1OrdinaryProjectionRequired'}
    $plan=New-Fast6cRoutePlan -SourcePst $SourcePst -Folders $Folders -Candidates $Candidates -ArchiveParts $ArchiveParts -Cutoff $Cutoff -BatchSize $BatchSize -ExcludedIds $ExcludedIds
    if($plan.Eligible -ne $Projection.NativeProjectedCandidates -or $plan.Selected -ne $Projection.NativeProjectedBatch){throw 'Fast6c1ProjectionCountMismatch'}
    return $plan
}
function Release-Fast6c1Com($Object){
    if($null -ne $Object -and [Runtime.InteropServices.Marshal]::IsComObject($Object)){try{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($Object)}catch{}}
}
function Get-Fast6c1FolderState($Root,[string[]]$Segments,[string]$StoreId){
    $current=$Root
    try{
        if([string]$Root.StoreID -ine $StoreId -or -not [string]$Root.EntryID){return 'IdentityMismatch'}
        foreach($segment in $Segments){
            $children=$null;$next=$null;$count=0
            try{
                $children=$current.Folders
                for($i=1;$i -le $children.Count;$i++){
                    $child=$children.Item($i)
                    if([string]$child.Name -ieq $segment){$count++;if($count -eq 1){$next=$child}else{Release-Fast6c1Com $child}}
                    else{Release-Fast6c1Com $child}
                }
                if($count -eq 0){return 'FolderMissing'}
                if($count -ne 1 -or [string]$next.StoreID -ine $StoreId -or -not [string]$next.EntryID){return 'IdentityMismatch'}
                if($current -ne $Root){Release-Fast6c1Com $current}
                $current=$next;$next=$null
            }finally{Release-Fast6c1Com $next;Release-Fast6c1Com $children}
        }
        if([int]$current.DefaultItemType -ne 0){return 'NotMailFolder'}
        return 'AttachedFolderObserved'
    }finally{if($current -ne $Root){Release-Fast6c1Com $current}}
}
function Get-Fast6c1DestinationStates($Namespace,[string]$SourceStoreId,$Plan){
    $stores=$null;$accounts=$null;$deliveryIds=@{};$inventory=@{};$owned=[Collections.Generic.List[object]]::new()
    try{
        $accounts=$Namespace.Accounts
        for($i=1;$i -le $accounts.Count;$i++){
            $acc=$null;$delivery=$null
            try{$acc=$accounts.Item($i);$delivery=$acc.DeliveryStore;if($null -ne $delivery){$deliveryIds[[string]$delivery.StoreID]=$true}}
            finally{Release-Fast6c1Com $delivery;Release-Fast6c1Com $acc}
        }
        $stores=$Namespace.Stores
        for($i=1;$i -le $stores.Count;$i++){
            $store=$stores.Item($i);$owned.Add($store)
            $path=[string]$store.FilePath
            if(-not $path){continue}
            if(-not $inventory.ContainsKey($path)){$inventory[$path]=[Collections.Generic.List[object]]::new()}
            $inventory[$path].Add($store)
        }
        foreach($group in $Plan.Groups){
            $state='ArchiveMissing';$root=$null
            if($group.Disposition -ceq 'ReuseExistingCandidate'){
                if(-not (Test-Path -LiteralPath $group.ArchivePst -PathType Leaf)){$state='ArchiveMissing'}
                elseif(-not $inventory.ContainsKey($group.ArchivePst)){$state='ArchiveNotAttached'}
                elseif($inventory[$group.ArchivePst].Count -ne 1){$state='IdentityMismatch'}
                else{
                    $store=$inventory[$group.ArchivePst][0];$sid=[string]$store.StoreID
                    if(-not $sid -or $sid -ieq $SourceStoreId -or $deliveryIds.ContainsKey($sid)){$state='IdentityMismatch'}
                    else{
                        try{$root=$store.GetRootFolder();$state=Get-Fast6c1FolderState $root $group.TargetSegments $sid}
                        finally{Release-Fast6c1Com $root}
                    }
                }
            }
            [pscustomobject]@{Year=$group.Year;Quarter=$group.Quarter;Part=$group.Part;Items=$group.Items.Count;State=$state}
        }
    }finally{foreach($store in $owned){Release-Fast6c1Com $store};Release-Fast6c1Com $stores;Release-Fast6c1Com $accounts}
}
