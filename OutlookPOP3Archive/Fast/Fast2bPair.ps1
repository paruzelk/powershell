# FAST2b: explicitly read-only two-store identity and key inventory.
function Get-Fast2bPairContext {
    param($Context,[string]$SourcePst,[string]$DestinationPst,[string[]]$DestinationFolderSegments)
    $app=$null;$ns=$null;$sourceRoot=$null;$sourceStore=$null;$sourceFolder=$null;$destStore=$null;$destRoot=$null;$stores=$null
    $stack=[Collections.Generic.List[object]]::new();$found=[Collections.Generic.List[object]]::new()
    try{
        $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application');$ns=$app.Session
        $sourceRoot=$ns.GetFolderFromID($Context.Root,$Context.Store);$sourceStore=$sourceRoot.Store
        if([string]$sourceStore.FilePath -ine $SourcePst -or [string]$sourceStore.StoreID -ine $Context.Store){throw 'PairSourceStore'}
        $sourceFolder=$sourceStore.GetDefaultFolder(6)
        if($null -eq $sourceFolder -or [string]$sourceFolder.StoreID -ine $Context.Store -or [int]$sourceFolder.DefaultItemType -ne 0){throw 'PairSourceFolder'}
        $base=[regex]::Escape([IO.Path]::GetFileNameWithoutExtension($SourcePst))
        $pattern='^'+$base+'\.Archive-\d{4}(?:-\d{2,})?\.pst$'
        $folder=[IO.Path]::GetDirectoryName($SourcePst)
        if($DestinationPst){$DestinationPst=Assert-LocalFile $DestinationPst '.pst'}
        $choices=[Collections.Generic.List[object]]::new()
        $stores=$ns.Stores
        for($i=1;$i -le $stores.Count;$i++){
            $s=$null
            try{
                $s=$stores.Item($i);$path=[string]$s.FilePath
                if(-not $path -or [string]$s.StoreID -ieq $Context.Store){continue}
                if($DestinationPst){if($path -ine $DestinationPst){continue}}
                elseif([IO.Path]::GetDirectoryName($path) -ine $folder -or [IO.Path]::GetFileName($path) -inotmatch $pattern){continue}
                $path=Assert-LocalFile $path '.pst'
                [void]$choices.Add([pscustomobject]@{Path=$path;Id=[string]$s.StoreID})
            }finally{Release-Com $s}
        }
        if($choices.Count -eq 0){throw 'NoAttachedArchive'}
        if($DestinationPst -and $choices.Count -ne 1){throw 'PairDestinationStore'}
        $choice=@($choices | Sort-Object Path)[0]
        if(@($choices | Where-Object {$_.Path -ieq $choice.Path}).Count -ne 1 -or $choice.Path -ieq $SourcePst){throw 'PairDestinationStore'}
        # No account delivery store may be selected as destination.
        $accounts=$ns.Accounts
        try{for($i=1;$i -le $accounts.Count;$i++){
            $acc=$null;$delivery=$null
            try{$acc=$accounts.Item($i);$delivery=$acc.DeliveryStore;if($null -ne $delivery -and [string]$delivery.StoreID -ieq $choice.Id){throw 'PairDestinationDeliveryStore'}}
            finally{Release-Com $delivery;Release-Com $acc}
        }}finally{Release-Com $accounts}
        $destStore=$ns.GetStoreFromID($choice.Id)
        if([string]$destStore.FilePath -ine $choice.Path -or [string]$destStore.StoreID -ine $choice.Id){throw 'PairDestinationStore'}
        $destRoot=$destStore.GetRootFolder()
        $selected=$null
        if($DestinationFolderSegments.Count -gt 0){
            $node=$destRoot
            foreach($segment in $DestinationFolderSegments){
                if(-not $segment){throw 'PairDestinationSegment'}
                $children=$node.Folders;$matching=[Collections.Generic.List[object]]::new()
                try{for($i=1;$i -le $children.Count;$i++){$child=$children.Item($i);if([string]$child.Name -ceq $segment){[void]$matching.Add($child)}else{Release-Com $child}}}
                finally{Release-Com $children}
                if($matching.Count -ne 1){foreach($child in $matching){Release-Com $child};throw 'PairDestinationSegment'}
                if($node -ne $destRoot){Release-Com $node}
                $node=$matching[0]
            }
            $selected=$node;[void]$found.Add($selected)
        }else{
            # Diagnostic default only: first non-empty existing mail folder with
            # the same leaf name as source Inbox. Not a route or move plan.
            [void]$stack.Add($destRoot);$visited=0
            while($stack.Count -gt 0){
                $n=$stack[$stack.Count-1];$stack.RemoveAt($stack.Count-1)
                try{
                    if(++$visited -gt 4096){throw 'PairFolderLimit'}
                    if([string]$n.StoreID -ine $choice.Id){throw 'PairDestinationFolder'}
                    if([string]$n.Name -ceq [string]$sourceFolder.Name -and [int]$n.DefaultItemType -eq 0){
                        $items=$n.Items
                        try{if($items.Count -gt 0){[void]$found.Add($n);$n=$null;continue}}finally{Release-Com $items}
                    }
                    $children=$n.Folders
                    try{for($i=1;$i -le $children.Count;$i++){[void]$stack.Add($children.Item($i));if($stack.Count+$visited -gt 4096){throw 'PairFolderLimit'}}}
                    finally{Release-Com $children}
                }finally{if($null -ne $n -and $n -ne $destRoot){Release-Com $n}}
            }
            if($found.Count -eq 0){throw 'NoMatchingArchiveFolder'}
            $selected=@($found | Sort-Object FolderPath)[0]
        }
        if($null -eq $selected -or [string]$selected.StoreID -ine $choice.Id -or [int]$selected.DefaultItemType -ne 0){throw 'PairDestinationFolder'}
        $result=[pscustomobject]@{SourceFolder=[string]$sourceFolder.EntryID;DestinationStore=$choice.Id;DestinationRoot=[string]$destRoot.EntryID;DestinationFolder=[string]$selected.EntryID}
        foreach($key in @('SourceFolder','DestinationStore','DestinationRoot','DestinationFolder')){if($result.$key -notmatch '^(?:[0-9A-Fa-f]{2}){1,4096}$'){throw 'PairIdentityEncoding'}}
        return $result
    }finally{
        foreach($obj in $stack){if($obj -ne $destRoot){Release-Com $obj}}
        foreach($obj in $found){if($obj -ne $destRoot){Release-Com $obj}}
        Release-Com $stores;Release-Com $destRoot;Release-Com $destStore;Release-Com $sourceFolder;Release-Com $sourceStore;Release-Com $sourceRoot;Release-Com $ns;Release-Com $app
    }
}
function ConvertFrom-Fast2bPairReport {
    param([string]$Output,[string]$Nonce)
    if($Output.Length -gt 256 -or $Nonce -cnotmatch '^[0-9a-f]{32}$'){throw 'InvalidPairResponse'}
    $parts=$Output.TrimEnd([char]13,[char]10) -split ' '
    if($parts.Count -ne 16 -or $parts[0] -cne 'OPA-FAST1/3' -or $parts[1] -cne $Nonce -or $parts[2] -cne 'PairKeys' -or $parts[3] -cnotin @('32','64')){throw 'InvalidPairResponse'}
    $names=@('SourceRows','DestinationRows','SourceSearchKeyMissing','DestinationSearchKeyMissing','SourceSearchKeyDuplicates','DestinationSearchKeyDuplicates','SourceRecordKeyMissing','DestinationRecordKeyMissing','SourceRecordKeyDuplicates','DestinationRecordKeyDuplicates','SharedDistinctSearchKeys','SharedDistinctRecordKeys')
    $r=[ordered]@{Bits=[int]$parts[3]}
    for($i=0;$i -lt $names.Count;$i++){if($parts[$i+4] -cnotmatch '^[0-9]{1,6}$' -or [int]$parts[$i+4] -gt 250000){throw 'InvalidPairCount'};$r[$names[$i]]=[int]$parts[$i+4]}
    foreach($side in @('Source','Destination')){
        foreach($key in @('SearchKey','RecordKey')){
            if($r[$side+$key+'Missing']+$r[$side+$key+'Duplicates'] -gt $r[$side+'Rows']){throw 'InvalidPairCount'}
        }
    }
    foreach($key in @('Search','Record')){
        $maximum=[Math]::Min($r.SourceRows-$r['Source'+$key+'KeyMissing']-$r['Source'+$key+'KeyDuplicates'],$r.DestinationRows-$r['Destination'+$key+'KeyMissing']-$r['Destination'+$key+'KeyDuplicates'])
        if($r['SharedDistinct'+$key+'Keys'] -gt $maximum){throw 'InvalidPairCount'}
    }
    [pscustomobject]$r
}
