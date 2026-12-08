function Get-OPAArchiveGroupParts {
    param(
        [Parameter(Mandatory=$true)][datetime]$Date,
        [ValidateSet('None','Year','YearQuarter','YearMonth')][string]$Grouping = 'YearQuarter'
    )
    switch ($Grouping) {
        'None'        { @() }
        'Year'        { @('{0:D4}' -f $Date.Year) }
        'YearQuarter' { @('{0:D4}' -f $Date.Year; 'Q{0}' -f [int][Math]::Ceiling($Date.Month / 3.0)) }
        'YearMonth'   { @(('{0:D4}' -f $Date.Year), ('{0:D2}' -f $Date.Month)) }
    }
}

function Get-OPAArchiveTargetPath {
    param(
        [Parameter(Mandatory=$true)][datetime]$ReceivedTime,
        [string]$SourceFolderName,
        [string]$SourceFolderPath,
        [ValidateSet('None','Year','YearQuarter','YearMonth')][string]$Grouping = 'YearQuarter'
    )
    $parts = @(Get-OPAArchiveGroupParts -Date $ReceivedTime -Grouping $Grouping)
    $sourceParts = @()
    if ($SourceFolderPath) {
        $sourceParts = @($SourceFolderPath -split '\\' | Where-Object { $_ })
        if ($sourceParts.Count -gt 0) {
            # FolderPath normally starts with the source Store name. Archive
            # PST already supplies its own root, so preserve only the folder
            # hierarchy below that store root.
            try {
                if ($sourceParts.Count -gt 1) { $sourceParts = @($sourceParts | Select-Object -Skip 1) }
                elseif ($SourceFolderPath -match '^\\\\[^\\]+$') { $sourceParts = @('__OPA_ROOT_MAIL__') }
            } catch {}
        }
    }
    # Prevent a user folder from aliasing the reserved root-mail destination.
    if ($SourceFolderPath -and @($SourceFolderPath -split '\\' | Where-Object {$_}).Count -gt 1 -and
        $sourceParts.Count -gt 0 -and $sourceParts[0] -ieq '__OPA_ROOT_MAIL__') {
        throw 'ARCH5 ArchiveRouteMismatch: source folder collides with reserved root mail route.'
    }
    if ($sourceParts.Count -eq 0 -and $SourceFolderName) { $sourceParts = @($SourceFolderName) }
    $parts += $sourceParts
    [string]::Join('\', $parts)
}

# Outlook FolderPath can contain provider-escaped segments (%2F etc.).
# Preserve the real names from the live source ancestry; never split a decoded
# name or blindly URL-decode a literal percent sequence.
function Get-OPAARCH8c6FolderNames {
    param([string]$SourceFolderPath,[object]$SourceFolderObject)
    $pieces=@($SourceFolderPath -split '\\' | Where-Object {$_})
    if($pieces.Count -lt 2 -or $null -eq $SourceFolderObject){throw 'ARCH8c6 FolderRouteUnavailable: original folder ancestry unavailable.'}
    $names=New-Object 'System.Collections.Generic.List[string]'
    $current=$SourceFolderObject
    $storeId=[string]$current.StoreID
    try{
        for($i=$pieces.Count-1;$i -ge 1;$i--){
            $expected='\\'+([string]::Join('\',[string[]]@($pieces[0..$i])))
            if($null -eq $current -or -not $storeId -or [string]$current.StoreID -ine $storeId -or
               [string]$current.FolderPath -ine $expected -or [string]::IsNullOrEmpty([string]$current.Name)){
                throw 'ARCH8c6 FolderRouteUnavailable: original folder ancestry differs.'
            }
            $names.Insert(0,[string]$current.Name)
            if($i -gt 1){
                $parent=$current.Parent
                if($current -ne $SourceFolderObject){Release-OPAComObject -Object $current}
                $current=$parent
            }
        }
        return $names.ToArray()
    }finally{if($null -ne $current -and $current -ne $SourceFolderObject){Release-OPAComObject -Object $current}}
}

function Get-OPAArchiveNestedFolder {
    param(
        [Parameter(Mandatory=$true)][object]$ArchiveStore,
        [Parameter(Mandatory=$true)][datetime]$ReceivedTime,
        [Parameter(Mandatory=$true)][string]$SourceFolderName,
        [string]$SourceFolderPath,
        [object]$SourceFolderObject,
        [ValidateSet('None','Year','YearQuarter','YearMonth')][string]$Grouping = 'YearQuarter'
    )
    $current = $ArchiveStore.GetRootFolder()
    $targetPath = Get-OPAArchiveTargetPath -ReceivedTime $ReceivedTime -SourceFolderName $SourceFolderName -SourceFolderPath $SourceFolderPath -Grouping $Grouping
    $targetParts=@($targetPath -split '\\' | Where-Object { $_ })
    $sourcePieces=@($SourceFolderPath -split '\\' | Where-Object {$_})
    if($sourcePieces.Count -gt 1 -and (($sourcePieces | Select-Object -Skip 1) -join '\') -match '%[0-9a-fA-F]{2}'){
        $targetParts=@(Get-OPAArchiveGroupParts -Date $ReceivedTime -Grouping $Grouping)+@(Get-OPAARCH8c6FolderNames -SourceFolderPath $SourceFolderPath -SourceFolderObject $SourceFolderObject)
    }
    foreach ($part in $targetParts) {
        $next = $null
        $folders = $null
        try {
            $folders = $current.Folders
            foreach ($f in @($folders)) {
                try {
                    if ($null -eq $next -and [string]$f.Name -ieq [string]$part) { $next = $f }
                    else { Release-OPAComObject -Object $f }
                }
                catch { Release-OPAComObject -Object $f }
            }
        }
        finally { Release-OPAComObject -Object $folders }

        if ($null -eq $next) { $next = $current.Folders.Add([string]$part) }
        if ($current -ne $next) {
            $previous = $current
            $current = $next
            Release-OPAComObject -Object $previous
        }
    }
    $current
}
