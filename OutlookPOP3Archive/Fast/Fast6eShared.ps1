#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6d4Performance.ps1')
. (Join-Path $PSScriptRoot 'Fast6eSafeGuard.ps1')
. (Join-Path $PSScriptRoot 'Fast6eJournal.ps1')
function Open-Fast6eSharedLease([string]$PilotRoot){
    $root=Get-Fast2cLocalPath $PilotRoot $true
    if([IO.Path]::GetFileName($root) -cnotmatch '^OPA-FAST6D3-[a-f0-9]{32}$'){throw 'Fast6ePilotOnly'}
    $dir=Join-Path $root 'OutlookPOP3Archive-Transactions'
    if(-not (Test-Path -LiteralPath $dir)){[void][IO.Directory]::CreateDirectory($dir)}
    $dir=Get-Fast2cLocalPath $dir $true
    $streams=[Collections.Generic.List[object]]::new()
    try{
        foreach($name in @('ARCH7d.supervisor.lease','ARCH7d.worker.lease','ARCH4.lease')){
            $path=Join-Path $dir $name
            if(Test-Path -LiteralPath $path){[void](Get-Fast2cLocalPath $path)}
            $streams.Add([IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None))
        }
        [pscustomobject]@{Root=$root;Directory=$dir;Streams=$streams.ToArray();Closed=$false}
    }catch{foreach($stream in $streams){$stream.Dispose()};throw}
}
function Close-Fast6eSharedLease($Lease){
    if($null -eq $Lease -or $Lease.Closed){return}
    for($i=$Lease.Streams.Count-1;$i -ge 0;$i--){$Lease.Streams[$i].Dispose()}
    $Lease.Closed=$true
}
function Assert-Fast6eSharedContents([string]$Directory){
    foreach($entry in @(Get-ChildItem -LiteralPath $Directory -Force -ErrorAction Stop)){
        if($entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Fast6eForeignHistory'}
        if($entry.Name -cnotin @('ARCH7d.supervisor.lease','ARCH7d.worker.lease','ARCH4.lease','Fast6e.owner.json')){throw 'Fast6eForeignHistory'}
    }
}
function Read-Fast6eOwner([string]$Directory,$Session,$Manifest){
    Assert-Fast6eSharedContents $Directory
    $path=Join-Path $Directory 'Fast6e.owner.json'
    if(-not (Test-Path -LiteralPath $path)){return $null}
    $owner=Read-Fast5Record $path;$r=$owner.Record
    if($r.Schema -cne 'OPA.Fast6e.Owner.1' -or $r.Mode -cne 'Fast' -or $r.SourceName -cne 'Fast2c-source.pst' -or $r.Scope -cne [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($Directory)) -or $r.BackupManifestHash -cne $Manifest.Hash){throw 'Fast6eOwnerScope'}
    foreach($name in @('Store','Root','ProfileHex')){if($r.$name -cne $Session.Context.$name){throw 'Fast6eOwnerIdentity'}}
    return $owner
}
function Register-Fast6eOwner($Lease,$Session,$Manifest){
    if($null -eq $Lease -or $Lease.Closed -or $Lease.Streams.Count -ne 3){throw 'Fast6eLeaseRequired'}
    foreach($stream in $Lease.Streams){if(-not $stream.CanWrite){throw 'Fast6eLeaseRequired'}}
    $owner=Read-Fast6eOwner $Lease.Directory $Session $Manifest
    if($null -ne $owner){return $owner}
    Write-Fast5Record (Join-Path $Lease.Directory 'Fast6e.owner.json') ([ordered]@{Schema='OPA.Fast6e.Owner.1';Mode='Fast';Scope=[IO.Path]::GetFileName($Lease.Root);SourceName='Fast2c-source.pst';Store=$Session.Context.Store;Root=$Session.Context.Root;ProfileHex=$Session.Context.ProfileHex;BackupManifestHash=$Manifest.Hash;Utc=[datetime]::UtcNow.ToString('o')})
}
function Get-Fast6eSelection($Scan,$Ledger,[datetimeoffset]$NowUtc){
    $ordinary=[Collections.Generic.List[object]]::new();$retry=[Collections.Generic.List[object]]::new();$cooldown=0;$historical=0
    foreach($c in $Scan.Candidates){
        $id=[string]$c.EntryID;$key=[string]$Scan.Metadata[$id].SearchKey
        if($null -eq $Ledger -or (-not $Ledger.Ids.ContainsKey($id) -and (-not $key -or -not $Ledger.Keys.ContainsKey($key)))){$ordinary.Add($c);continue}
        if($key -and $Ledger.Last.ContainsKey($id)){
            $last=$Ledger.Last[$id]
            if($last.SearchKey -ceq $key -and $last.Disposition -ceq 'NotMovedObserved'){
                if($NowUtc -ge $last.Time.AddMinutes(30)){$retry.Add($c)}else{$cooldown++}
                continue
            }
        }
        $historical++
    }
    [pscustomobject]@{Ordinary=$ordinary.ToArray();Retry=$retry.ToArray();Cooldown=$cooldown;HistoricalExcluded=$historical}
}
function New-Fast6eGuardedSafeSource([string]$Original,[string]$GuardSource){
    $body=$Original.Replace([string][char]13,'')
    $needle="    try {"+[char]10+'        $proc=Get-OPAARCH4OutlookProcess'
    $anchor='$lease=[IO.FileStream]::new((Join-Path $dir ''ARCH4.lease''),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)'
    if(([regex]::Matches($body,[regex]::Escape($needle))).Count -ne 1 -or $body.IndexOf($anchor) -lt 0 -or $body.IndexOf($anchor) -gt $body.IndexOf($needle)){throw 'Fast6eSafeAnchorChanged'}
    $insert="    try {"+[char]10+'        Assert-OPAFast6eSafeAdmission -Directory $dir'+[char]10+'        $proc=Get-OPAARCH4OutlookProcess'
    # Guard source is embedded after the original body so original script
    # requirements/header stay in place; function definitions resolve at call time.
    return $body.Replace($needle,$insert)+[char]10+$GuardSource.TrimStart([char]0xfeff).Replace('#requires -Version 5.1','')+[char]10
}
