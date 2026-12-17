# Frozen ARCH8e5a scanner with one extra return field. CI compares both function bodies.
# Retain the existing set in memory only until the three-way comparison finishes.
function Get-Fast6e1aFolderRows {
    [CmdletBinding()]
    param([object]$Folder,[int]$Limit,[System.Collections.Generic.HashSet[string]]$ExcludeSet,
          [object]$OlderThanCutoff,[switch]$PreferSentOn,[object]$Namespace)
    $table=$null;$columns=$null;$column=$null
    $seen=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $rows=New-Object 'System.Collections.Generic.List[object]'
    $visited=0;$blocks=0;$exceptional=0
    try{
        $items=$Folder.Items
        $count=$items.Count
        if($count -isnot [int] -or $count -lt 0 -or $count -gt 250000){throw 'ARCH8e5a invalid or oversized folder count.'}
        $path=[string]$Folder.FolderPath;$folderId=[string]$Folder.EntryID;$storeId=[string]$Folder.StoreID
        if(-not $path -or -not $folderId -or -not $storeId){throw 'ARCH8e5a missing folder identity.'}
        $table=$Folder.GetTable('',0)
        if($null -eq $table){throw 'ARCH8e5a table unavailable.'}
        $columns=$table.Columns
        [void]$columns.RemoveAll()
        $dateName=if($PreferSentOn){'SentOn'}else{'ReceivedTime'}
        foreach($name in @('EntryID','MessageClass',$dateName)){
            try{
                $column=$columns.Add($name)
                if([string]$column.Name -ine $name){throw 'ARCH8e5a unexpected column.'}
            }finally{Release-OPAComObject -Object $column;$column=$null}
        }
        if([int]$columns.Count -ne 3 -or [int]$table.GetRowCount() -ne $count -or [int]$items.Count -ne $count){throw 'ARCH8e5a table count mismatch.'}
        while(-not [bool]$table.EndOfTable){
            $remaining=$count-$visited
            if($remaining -le 0){throw 'ARCH8e5a excess table rows.'}
            $take=[Math]::Min(512,$remaining)
            $block=$table.GetArray($take)
            if($block -isnot [Array] -or $block.Rank -ne 2 -or $block.GetLength(1) -ne 3 -or $block.GetLength(0) -lt 1 -or $block.GetLength(0) -gt $take){throw 'ARCH8e5a invalid table array.'}
            $blocks++;$col=$block.GetLowerBound(1)
            for($i=$block.GetLowerBound(0);$i -le $block.GetUpperBound(0);$i++){
                $id=$block.GetValue($i,$col);$visited++
                if($id -isnot [string] -or [string]::IsNullOrWhiteSpace($id) -or -not $seen.Add($id)){throw 'ARCH8e5a missing or duplicate EntryID.'}
                if($null -ne $ExcludeSet -and $ExcludeSet.Contains($id)){continue}
                # ARCH8e5ab1: unusual rows need a live Class/date check, not
                # an assumption that every custom message class is non-mail.
                $ordinary=($block.GetValue($i,$col+1) -ceq 'IPM.Note')
                $date=$block.GetValue($i,$col+2)
                $validDate=($date -is [datetime] -and $date -gt [datetime]::MinValue -and $date.Year -lt 4500)
                if(-not $ordinary -or -not $validDate){
                    if($null -eq $Namespace){
                        if(-not $ordinary){throw 'ARCH8e5a nonstandard message class.'}
                        throw 'ARCH8e5a invalid primary date.'
                    }
                    $exceptional++
                    # Bound exceptional COM work. Discard the partial table
                    # result and fall back to the full selector if exceeded.
                    if($exceptional -gt 128){throw 'ARCH8e5ab1 exceptional row budget exceeded.'}
                    $live=Get-OPAARCH8e5ab1ExceptionalRow -Namespace $Namespace -EntryId $id -FolderId $folderId -StoreId $storeId -FolderPath $path -PreferSentOn:$PreferSentOn
                    if(-not $live.IsMail){continue}
                    $date=$live.Date
                }
                if($null -ne $OlderThanCutoff -and $date -ge [datetime]$OlderThanCutoff){continue}
                [void]$rows.Add([pscustomobject]@{EntryID=$id;ArchiveDate=$date;SourceFolderPath=$path;ARCH8e5aTableRow=$true;FolderId=$folderId;StoreId=$storeId;PreferSentOn=[bool]$PreferSentOn})
            }
        }
        if($visited -ne $count -or $seen.Count -ne $count -or [int]$items.Count -ne $count -or [int]$table.GetRowCount() -ne $count -or [string]$Folder.FolderPath -cne $path -or [string]$Folder.EntryID -ine $folderId -or [string]$Folder.StoreID -ine $storeId){throw 'ARCH8e5a incomplete or changed folder table.'}
        return [pscustomobject]@{Candidates=@($rows | Sort-Object ArchiveDate,EntryID | Select-Object -First $Limit);SeenIds=$seen;Rows=$visited;Blocks=$blocks;ExceptionalRows=$exceptional}
    }finally{
        Release-OPAComObject -Object $column
        Release-OPAComObject -Object $columns
        Release-OPAComObject -Object $table
    }
}
