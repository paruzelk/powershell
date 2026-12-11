#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6c2Preparation.ps1')
function ConvertFrom-Fast6d1MetadataRow([string]$Line){
    $idPattern='((?:[A-F0-9]{2}){1,4096})'
    $keyPattern='(-|(?:[A-F0-9]{2}){1,4096})'
    $ticks=$null;$ordinary=$false
    if($Line -cmatch ('^R '+$idPattern+' ([0-9]{1,19}) '+$keyPattern+' ([0-9]{1,10})$')){
        $id=$Matches[1];$ticks=[long]$Matches[2];$key=$Matches[3];$size=[long]$Matches[4];$ordinary=$true
        if($ticks -le 0 -or $ticks -ge 915148800000000000){throw 'Fast6d1Date'}
    }elseif($Line -cmatch ('^E '+$idPattern+' '+$keyPattern+' ([0-9]{1,10})$')){
        $id=$Matches[1];$key=$Matches[2];$size=[long]$Matches[3]
    }else{throw 'Fast6d1MetadataRow'}
    if($size -gt [int]::MaxValue){throw 'Fast6d1MetadataSize'}
    [pscustomobject]@{EntryID=$id;SearchKey=$(if($key -ceq '-'){$null}else{$key});SizeBytes=$size;DateFileTime=$ticks;Ordinary=$ordinary}
}
function New-Fast6d1MetadataAllocation {
    param([string]$SourcePst,$RoutePlan,[object[]]$ArchiveParts,[hashtable]$Metadata,[hashtable]$KeyCounts,[long]$FreeBytes,
        [bool]$DisableArchivePstSizeLimit=$true,[long]$MaxArchiveBytes=10GB,[long]$SafetyMarginBytes=512MB,[long]$MinimumFreeBytes=1GB)
    $growth=@{};$missingKey=0;$duplicateKey=0;$unknownSize=0;$exceptional=0;$sourceChanged=0;$eligible=[Collections.Generic.List[object]]::new()
    foreach($g in $RoutePlan.Groups){
        $items=[Collections.Generic.List[object]]::new()
        foreach($item in $g.Items){
            $id=[string]$item.EntryID
            if(-not $Metadata.ContainsKey($id)){$sourceChanged++;continue}
            $m=$Metadata[$id]
            if($m.FolderId -ine $g.SourceFolderId -or $m.EntryID -ine $id){$sourceChanged++;continue}
            if(-not $m.Ordinary){$exceptional++;continue}
            if(-not $m.SearchKey){$missingKey++;continue}
            if(-not $KeyCounts.ContainsKey($m.SearchKey) -or $KeyCounts[$m.SearchKey] -ne 1){$duplicateKey++;continue}
            if($m.SizeBytes -le 0){$unknownSize++;continue}
            if([long]$m.DateFileTime -ne ([datetime]$item.ArchiveDate).ToFileTimeUtc()){$sourceChanged++;continue}
            # Provisional 1.5x logical growth estimate, not a provider guarantee.
            $growth[$id]=[long][Math]::Ceiling([decimal]$m.SizeBytes*1.5)
            $items.Add([pscustomobject]@{EntryID=$id;FolderId=$m.FolderId;ArchiveDate=[datetime]$item.ArchiveDate;SearchKey=$m.SearchKey;DateFileTime=[long]$m.DateFileTime;DateMode=$m.DateMode;SizeBytes=[long]$m.SizeBytes})
        }
        if($items.Count -gt 0){
            $eligible.Add([pscustomobject]@{Year=$g.Year;Quarter=$g.Quarter;SourceFolderId=$g.SourceFolderId;TargetSegments=@($g.TargetSegments);Items=$items.ToArray()})
        }
    }
    $skipped=$missingKey+$duplicateKey+$unknownSize+$exceptional+$sourceChanged
    $filtered=[pscustomobject]@{Selected=($RoutePlan.Selected-$skipped);Groups=$eligible.ToArray()}
    $allocation=New-Fast6c2AllocationPlan -SourcePst $SourcePst -RoutePlan $filtered -ArchiveParts $ArchiveParts -GrowthByEntryId $growth -FreeBytes $FreeBytes -DisableArchivePstSizeLimit $DisableArchivePstSizeLimit -MaxArchiveBytes $MaxArchiveBytes -SafetyMarginBytes $SafetyMarginBytes -MinimumFreeBytes $MinimumFreeBytes
    if($allocation.Allocated+$allocation.Deferred.Count+$skipped -ne $RoutePlan.Selected){throw 'Fast6d1AllocationAccounting'}
    [pscustomobject]@{Allocation=$allocation;Selected=$RoutePlan.Selected;MissingSearchKey=$missingKey;DuplicateSourceKey=$duplicateKey;UnknownSize=$unknownSize;ExceptionalClassOrDate=$exceptional;SourceIdentityChanged=$sourceChanged;MetadataEligible=$filtered.Selected;MetadataSkipped=$skipped}
}
function Get-Fast6d1MetadataSummary($Result){
    $a=$Result.Allocation
    [pscustomobject]@{Selected=$Result.Selected;MetadataEligible=$Result.MetadataEligible;MetadataSkipped=$Result.MetadataSkipped;MissingSearchKey=$Result.MissingSearchKey;DuplicateSourceKey=$Result.DuplicateSourceKey;UnknownSize=$Result.UnknownSize;ExceptionalClassOrDate=$Result.ExceptionalClassOrDate;SourceIdentityChanged=$Result.SourceIdentityChanged;Allocated=$a.Allocated;CapacityDeferred=$a.Deferred.Count;NewArchiveParts=$a.NewArchiveParts;AllocationGroups=$a.Groups.Count;EstimatedReservedBytes=$a.ReservedBytes;RemainingBudgetBytes=$a.RemainingBudgetBytes;GrowthEstimateFactor=1.5;LimitDisabled=$a.LimitDisabled;Groups=@($a.Groups | ForEach-Object {[pscustomobject]@{Year=$_.Year;Quarter=$_.Quarter;Part=$_.Part;Existing=$_.Existing;Items=$_.Items.Count;EstimatedGrowthBytes=$_.EstimatedGrowthBytes;DateModes=(@($_.Items | ForEach-Object {$_.DateMode} | Sort-Object -Unique) -join ',')}});WriterPermit=$false}
}
