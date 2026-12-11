#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6c1HistoryRouting.ps1')

# Pure allocation from a history-filtered logical plan. Estimates must be
# supplied by a future live selected-row reader; never guess zero for unknown.
# Disk space is reserved across all routes on this source volume.
function New-Fast6c2AllocationPlan {
    [CmdletBinding()]param(
        [Parameter(Mandatory=$true)][string]$SourcePst,
        [Parameter(Mandatory=$true)]$RoutePlan,
        [AllowEmptyCollection()][object[]]$ArchiveParts=@(),
        [Parameter(Mandatory=$true)][hashtable]$GrowthByEntryId,
        [Parameter(Mandatory=$true)][ValidateRange(0,9223372036854775807)][long]$FreeBytes,
        [bool]$DisableArchivePstSizeLimit=$true,
        [ValidateRange(1,9223372036854775807)][long]$MaxArchiveBytes=10GB,
        [ValidateRange(0,9223372036854775807)][long]$SafetyMarginBytes=512MB,
        [ValidateRange(0,9223372036854775807)][long]$MinimumFreeBytes=1GB,
        [ValidateRange(1,9223372036854775807)][long]$NewArchiveReserveBytes=16MB
    )
    $source=[IO.Path]::GetFullPath($SourcePst)
    $dir=[IO.Path]::GetDirectoryName($source);$base=[IO.Path]::GetFileNameWithoutExtension($source)
    $safeBytes=[decimal][long]::MaxValue
    if(-not $DisableArchivePstSizeLimit){
        $safeBytes=[decimal]$MaxArchiveBytes-[decimal]$SafetyMarginBytes
        if($safeBytes -le 0){throw 'Fast6c2InvalidCapacity'}
    }
    $remaining=[Math]::Max([decimal]0,([decimal]$FreeBytes-[decimal]$MinimumFreeBytes))
    $years=@{};$parts=@{};$paths=@{};$seen=@{};$groups=[ordered]@{};$deferred=[Collections.Generic.List[object]]::new()
    $allocated=0;$inputCount=0;$newParts=0
    foreach($a in $ArchiveParts){
        $year=[int]$a.Year;$part=[int]$a.Part;$path=[IO.Path]::GetFullPath([string]$a.Path)
        $pattern='^'+[regex]::Escape($base)+'\.Archive-(\d{4})(?:-(\d{2,}))?\.pst$'
        if($year -lt 1 -or $year -gt 9999 -or $part -lt 1 -or [long]$a.Length -lt 0 -or [IO.Path]::GetDirectoryName($path) -ine $dir -or [IO.Path]::GetFileName($path) -notmatch $pattern){throw 'Fast6c2PartScope'}
        $parsedPart=if($Matches.ContainsKey(2)){[int]$Matches[2]}else{1}
        if([int]$Matches[1] -ne $year -or $parsedPart -ne $part){throw 'Fast6c2PartScope'}
        $key="$year/$part"
        if($parts.ContainsKey($key) -or $paths.ContainsKey($path)){throw 'Fast6c2DuplicatePart'}
        $state=[pscustomobject]@{Year=$year;Part=$part;Path=$path;Bytes=[decimal][long]$a.Length;Existing=$true}
        $parts[$key]=$state;$paths[$path]=$true
        if(-not $years.ContainsKey($year) -or $part -gt $years[$year].Part){$years[$year]=$state}
    }
    foreach($group in $RoutePlan.Groups){
        $year=[int]$group.Year
        if($year -lt 1 -or $year -gt 9999 -or @($group.TargetSegments).Count -lt 3 -or [string]$group.TargetSegments[0] -cne ('{0:D4}' -f $year) -or [string]$group.TargetSegments[1] -cnotmatch '^Q[1-4]$' -or [string]$group.Quarter -cne [string]$group.TargetSegments[1] -or -not $group.SourceFolderId){throw 'Fast6c2RouteScope'}
        foreach($segment in $group.TargetSegments){if([string]::IsNullOrEmpty([string]$segment)){throw 'Fast6c2RouteScope'}}
        $routeKey=(@($group.TargetSegments | ForEach-Object {([string]$_.Length)+':'+$_}) -join '|')
        foreach($item in $group.Items){
            $id=[string]$item.EntryID;$inputCount++
            if($inputCount -gt 500 -or -not $id -or $seen.ContainsKey($id) -or [string]$item.FolderId -ine [string]$group.SourceFolderId -or ([datetime]$item.ArchiveDate).Year -ne $year -or ('Q'+[int][Math]::Ceiling(([datetime]$item.ArchiveDate).Month/3.0)) -cne [string]$group.Quarter){throw 'Fast6c2ItemScope'}
            $seen[$id]=$true
            $reason=$null;$growth=[decimal]0
            if(-not $GrowthByEntryId.ContainsKey($id)){$reason='SizeUnknown'}
            else{
                $estimate=$GrowthByEntryId[$id]
                if($null -eq $estimate -or $estimate -isnot [ValueType] -or $estimate -is [bool]){$reason='SizeUnknown'}
                else{try{$growth=[decimal]$estimate;if($growth -le 0 -or $growth -gt [long]::MaxValue -or [decimal]::Truncate($growth) -ne $growth){$reason='SizeUnknown'}}catch{$reason='SizeUnknown'}}
            }
            $current=if($years.ContainsKey($year)){$years[$year]}else{$null}
            $needNew=($null -eq $current)
            if(-not $reason -and $null -ne $current -and ($current.Bytes+$growth) -gt $safeBytes){$needNew=$true}
            $overhead=if($needNew){[decimal]$NewArchiveReserveBytes}else{[decimal]0}
            if(-not $reason -and $needNew -and ($overhead+$growth) -gt $safeBytes){$reason='ItemExceedsPartCapacity'}
            if(-not $reason -and ($growth+$overhead) -gt $remaining){$reason='InsufficientFreeSpace'}
            if($reason){
                $deferred.Add([pscustomobject]@{EntryID=$id;Reason=$reason;Year=$year;Quarter=$group.Quarter})
                continue
            }
            if($needNew){
                $part=if($null -eq $current){1}else{if($current.Part -eq [int]::MaxValue){throw 'Fast6c2PartLimit'};[int]$current.Part+1}
                $name=if($part -eq 1){$base+('.Archive-{0:D4}.pst' -f $year)}else{$base+('.Archive-{0:D4}-{1:00}.pst' -f $year,$part)}
                $path=Join-Path $dir $name
                if($paths.ContainsKey($path) -or $parts.ContainsKey("$year/$part")){throw 'Fast6c2PartCollision'}
                $current=[pscustomobject]@{Year=$year;Part=$part;Path=$path;Bytes=$overhead;Existing=$false}
                $paths[$path]=$true;$parts["$year/$part"]=$current;$years[$year]=$current;$newParts++
            }
            $current.Bytes+=$growth;$remaining-=($growth+$overhead)
            $key=$current.Path+'|'+$group.SourceFolderId+'|'+$routeKey
            if(-not $groups.Contains($key)){
                $groups[$key]=[pscustomobject]@{Year=$year;Quarter=$group.Quarter;Part=$current.Part;ArchivePst=$current.Path;Existing=$current.Existing;SourceFolderId=$group.SourceFolderId;TargetSegments=@($group.TargetSegments);EstimatedGrowthBytes=[decimal]0;Items=[Collections.Generic.List[object]]::new()}
            }
            $groups[$key].Items.Add($item);$groups[$key].EstimatedGrowthBytes+=$growth;$allocated++
        }
    }
    if($inputCount -ne $RoutePlan.Selected -or $allocated+$deferred.Count -ne $inputCount){throw 'Fast6c2AllocationAccounting'}
    [pscustomobject]@{Selected=$inputCount;Allocated=$allocated;Deferred=$deferred.ToArray();Groups=@($groups.Values);NewArchiveParts=$newParts;ReservedBytes=([Math]::Max([decimal]0,([decimal]$FreeBytes-[decimal]$MinimumFreeBytes))-$remaining);RemainingBudgetBytes=$remaining;LimitDisabled=$DisableArchivePstSizeLimit;WriterPermit=$false}
}

# Exact folder binding for reuse. Creation is enabled ONLY for explicitly
# marked non-COM synthetic objects. A production adapter and durable common
# fence are still required; this function cannot create a live Outlook folder.
function Resolve-Fast6c2FolderBinding {
    param($Root,[string[]]$Segments,[string]$StoreId,[switch]$SyntheticCreate)
    if($null -eq $Root -or -not $StoreId -or $Segments.Count -lt 1){throw 'Fast6c2FolderScope'}
    if($SyntheticCreate -and ([Runtime.InteropServices.Marshal]::IsComObject($Root) -or $StoreId -cnotmatch '^SIM-[A-Z0-9-]+$' -or $null -eq $Root.PSObject.Properties['FixtureMarker'] -or $Root.FixtureMarker -cne 'OPA-FAST6C2')){throw 'Fast6c2SyntheticOnly'}
    $current=$Root;$rootId=[string]$Root.EntryID;$created=0
    try{
        if([string]$Root.StoreID -ine $StoreId -or -not $rootId){throw 'Fast6c2FolderScope'}
        foreach($segment in $Segments){
            if([string]::IsNullOrEmpty($segment)){throw 'Fast6c2FolderScope'}
            $children=$null;$next=$null;$createdId=$null;$parent=$null
            try{
                if($SyntheticCreate -and ([Runtime.InteropServices.Marshal]::IsComObject($current) -or $null -eq $current.PSObject.Properties['FixtureMarker'] -or $current.FixtureMarker -cne 'OPA-FAST6C2')){throw 'Fast6c2SyntheticOnly'}
                $children=$current.Folders
                for($attempt=0;$attempt -lt 2;$attempt++){
                    $count=0
                    for($i=1;$i -le $children.Count;$i++){
                        $child=$children.Item($i)
                        if([string]$child.Name -ieq $segment){
                            $count++;if($count -eq 1){$next=$child}else{Release-Fast6c1Com $child}
                        }else{Release-Fast6c1Com $child}
                    }
                    if($count -gt 1){throw 'Fast6c2FolderAmbiguous'}
                    if($count -eq 1){break}
                    if(-not $SyntheticCreate){return [pscustomobject]@{State='FolderMissing';CreatedFolders=0;WriterPermit=$false}}
                    if($attempt -ne 0){throw 'Fast6c2CreateUnconfirmed'}
                    if([Runtime.InteropServices.Marshal]::IsComObject($children)){throw 'Fast6c2SyntheticOnly'}
                    # Never retry an ambiguous create. Reopen once and verify.
                    $added=$children.Add($segment)
                    if($null -eq $added -or [Runtime.InteropServices.Marshal]::IsComObject($added)){throw 'Fast6c2CreateUnconfirmed'}
                    $createdId=[string]$added.EntryID
                    if(-not $createdId){throw 'Fast6c2CreateUnconfirmed'}
                    $created++
                }
                if($null -eq $next -or [string]$next.StoreID -ine $StoreId -or -not [string]$next.EntryID -or ($createdId -and [string]$next.EntryID -ine $createdId)){throw 'Fast6c2FolderIdentity'}
                if($SyntheticCreate -and ([Runtime.InteropServices.Marshal]::IsComObject($next) -or $null -eq $next.PSObject.Properties['FixtureMarker'] -or $next.FixtureMarker -cne 'OPA-FAST6C2')){throw 'Fast6c2SyntheticOnly'}
                $parent=$next.Parent
                if($null -eq $parent -or [string]$parent.EntryID -ine [string]$current.EntryID -or [string]$parent.StoreID -ine $StoreId){throw 'Fast6c2FolderParent'}
                if($current -ne $Root){Release-Fast6c1Com $current}
                $current=$next;$next=$null
            }finally{
                # Parent may be the same shared RCW as current/root; don't
                # release it independently when it aliases an owned object.
                if($null -ne $parent -and $parent -ne $current -and $parent -ne $Root){Release-Fast6c1Com $parent}
                Release-Fast6c1Com $next;Release-Fast6c1Com $children
            }
        }
        if([int]$current.DefaultItemType -ne 0){throw 'Fast6c2NotMailFolder'}
        [pscustomobject]@{State='FolderBound';StoreId=$StoreId;RootId=$rootId;FolderId=[string]$current.EntryID;CreatedFolders=$created;WriterPermit=$false}
    }finally{if($current -ne $Root){Release-Fast6c1Com $current}}
}
