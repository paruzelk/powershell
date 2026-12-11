#requires -Version 5.1
# Read-only route planning. No PST allocation, mount, journal or writer.
function Get-Fast6cArchiveInventory([string]$SourcePst){
    $full=[IO.Path]::GetFullPath($SourcePst)
    $dir=[IO.Path]::GetDirectoryName($full)
    $base=[regex]::Escape([IO.Path]::GetFileNameWithoutExtension($full))
    $parts=[Collections.Generic.List[object]]::new();$seen=@{}
    foreach($file in @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction Stop)){
        if($file.Name -notmatch ('^'+$base+'\.Archive-(\d{4})(?:-(\d{2,}))?\.pst$')){continue}
        $year=[int]$Matches[1];$part=if($Matches.ContainsKey(2)){[int]$Matches[2]}else{1}
        if($part -lt 1 -or $year -lt 1 -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Fast6cArchivePartInvalid'}
        $key="$year/$part"
        if($seen.ContainsKey($key)){throw 'Fast6cArchivePartAmbiguous'}
        $seen[$key]=$true
        $parts.Add([pscustomobject]@{Year=$year;Part=$part;Path=$file.FullName;Length=[long]$file.Length})
    }
    $parts.ToArray()
}
function Get-Fast6cRouteSegments($Meta,[datetime]$Date){
    # Use exactly the frozen Safe root/exclusion/escaped ancestry convention.
    $path=Get-OPAArchiveTargetPath -ReceivedTime $Date -SourceFolderName $Meta.Name -SourceFolderPath $Meta.Path -Grouping YearQuarter
    $pieces=@($Meta.Path -split '\\' | Where-Object {$_})
    if($pieces.Count -gt 1 -and (($pieces | Select-Object -Skip 1) -join '\') -match '%[0-9a-fA-F]{2}'){
        return @(Get-OPAArchiveGroupParts -Date $Date -Grouping YearQuarter)+@(Get-OPAARCH8c6FolderNames -SourceFolderPath $Meta.Path -SourceFolderObject $Meta.Folder)
    }
    @($path -split '\\' | Where-Object {$_})
}
function New-Fast6cRoutePlan {
    param([string]$SourcePst,[object[]]$Folders,[AllowEmptyCollection()][object[]]$Candidates,
          [AllowEmptyCollection()][object[]]$ArchiveParts=@(),[datetime]$Cutoff,[ValidateRange(1,500)][int]$BatchSize=500,
          [AllowEmptyCollection()][string[]]$ExcludedIds=@())
    $folderMap=@{};$ids=@{};$excluded=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($id in $ExcludedIds){[void]$excluded.Add($id)}
    foreach($m in $Folders){if(-not $m.Id -or $folderMap.ContainsKey($m.Id)){throw 'Fast6cFolderIdentity'};$folderMap[$m.Id]=$m}
    $highest=@{};$partKeys=@{}
    foreach($a in $ArchiveParts){
        $k=([string]$a.Year+'/'+[string]$a.Part)
        if($partKeys.ContainsKey($k)){throw 'Fast6cArchivePartAmbiguous'};$partKeys[$k]=$true
        if(-not $highest.ContainsKey([int]$a.Year) -or $a.Part -gt $highest[[int]$a.Year].Part){$highest[[int]$a.Year]=$a}
    }
    $valid=[Collections.Generic.List[object]]::new();$excludedCount=0;$ageCount=0
    foreach($c in $Candidates){
        if(-not $c.EntryID -or $ids.ContainsKey($c.EntryID) -or -not $folderMap.ContainsKey($c.FolderId)){throw 'Fast6cCandidateIdentity'}
        $ids[$c.EntryID]=$true
        if([datetime]$c.ArchiveDate -ge $Cutoff){$ageCount++;continue}
        if($excluded.Contains([string]$c.EntryID)){$excludedCount++;continue}
        $valid.Add($c)
    }
    $selected=@($valid.ToArray() | Sort-Object ArchiveDate,EntryID | Select-Object -First $BatchSize)
    $groups=[ordered]@{};$routes=@{}
    foreach($c in $selected){
        $date=[datetime]$c.ArchiveDate;$year=$date.Year;$m=$folderMap[$c.FolderId]
        $segments=@(Get-Fast6cRouteSegments $m $date)
        if($segments.Count -lt 3){throw 'Fast6cRouteInvalid'}
        # Length-prefixed segments preserve literal separator/percent characters.
        $routeKey=(@($segments | ForEach-Object {([string]$_.Length)+':'+$_}) -join '|')
        $dest=if($highest.ContainsKey($year)){$highest[$year]}else{$null}
        $path=if($null -ne $dest){$dest.Path}else{Join-Path ([IO.Path]::GetDirectoryName($SourcePst)) (([IO.Path]::GetFileNameWithoutExtension($SourcePst))+('.Archive-{0:D4}.pst' -f $year))}
        $key=$m.Id+'|'+$year+'|'+$routeKey
        $target=$path+'|'+$routeKey
        if($routes.ContainsKey($target) -and $routes[$target] -ine $m.Id){throw 'Fast6cRouteCollision'}
        $routes[$target]=$m.Id
        if(-not $groups.Contains($key)){
            $groups[$key]=[pscustomobject]@{Year=$year;Quarter=$segments[1];SourceFolderId=$m.Id;TargetSegments=$segments;ArchivePst=$path;Part=$(if($dest){$dest.Part}else{1});Disposition=$(if($dest){'ReuseExistingCandidate'}else{'NewArchiveRequired'});Items=[Collections.Generic.List[object]]::new()}
        }
        $groups[$key].Items.Add($c)
    }
    [pscustomobject]@{Eligible=$valid.Count;Selected=$selected.Count;Excluded=$excludedCount;AgeExcluded=$ageCount;Groups=@($groups.Values);ExistingParts=$ArchiveParts.Count;ReuseGroups=@($groups.Values | Where-Object Disposition -eq 'ReuseExistingCandidate').Count;NewArchiveGroups=@($groups.Values | Where-Object Disposition -eq 'NewArchiveRequired').Count;WriterPermit=$false}
}
function Get-Fast6cRouteSummary($Plan){
    [pscustomobject]@{Eligible=$Plan.Eligible;Selected=$Plan.Selected;Excluded=$Plan.Excluded;AgeExcluded=$Plan.AgeExcluded;RouteGroups=$Plan.Groups.Count;ExistingParts=$Plan.ExistingParts;ReuseGroups=$Plan.ReuseGroups;NewArchiveGroups=$Plan.NewArchiveGroups;GroupCounts=@($Plan.Groups | ForEach-Object {[pscustomobject]@{Year=$_.Year;Quarter=$_.Quarter;Part=$_.Part;Disposition=$_.Disposition;Items=$_.Items.Count}});WriterPermit=$false}
}
