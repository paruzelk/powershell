#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6e1Pop3.ps1')
. (Join-Path $PSScriptRoot 'Fast6eJournal.ps1')

function Assert-Fast6e2Owner($Owner,$Lease,$Context){
    $r=$Owner.Record
    if($r.Schema -cne 'OPA.Fast6e2.Owner.1' -or $r.Source -ine $Lease.Source -or $r.HistoryDigest -cnotmatch '^[A-F0-9]{64}$'){throw 'Fast6e2OwnerScope'}
    foreach($key in @('Store','Root','ProfileHex')){
        if($r.$key -cne $Context.$key){throw 'Fast6e2OwnerIdentity'}
    }
}
function Assert-Fast6e2Fence($Lease,$Owner,$Context){
    Assert-Fast6e1LiveLease $Lease $Lease.Source $Lease.Directory
    $dir=Get-Fast2cLocalPath $Lease.Fast6e2Directory $true
    if($dir -ine (Join-Path $Lease.Directory 'FastHistory') -or -not ([IO.File]::GetAttributes($Lease.Streams[2].Name) -band [IO.FileAttributes]::ReadOnly)){throw 'Fast6e2FenceLost'}
    $stored=Read-Fast5Record (Join-Path $dir 'owner.json')
    Assert-Fast6e2Owner $stored $Lease $Context
    if($stored.Hash -cne $Owner.Hash){throw 'Fast6e2OwnerChanged'}
    foreach($name in @('ARCH4.pending','Fast.pending')){
        if(Test-Path -LiteralPath (Join-Path $Lease.Directory $name)){throw 'Fast6e2PendingConflict'}
    }
}
function Enable-Fast6e2Fence($Lease,$Context,[string]$Digest){
    Assert-Fast6e1LiveLease $Lease $Lease.Source $Lease.Directory
    if($Digest -cnotmatch '^[A-F0-9]{64}$'){throw 'Fast6e2HistoryDigest'}
    $dir=Join-Path $Lease.Directory 'FastHistory'
    if(Test-Path -LiteralPath $dir){throw 'Fast6e2OwnerExists'}
    $snap=Get-Fast6e1HistorySnapshot $Lease $Lease.Source $Lease.Directory
    if($snap.ContainsKey('ARCH4.pending') -or $snap.ContainsKey('Fast.pending') -or (Get-Fast6e1SnapshotHash $snap) -cne $Digest){throw 'Fast6e2HistoryChanged'}
    $path=$Lease.Streams[2].Name
    $attributes=[IO.File]::GetAttributes($path)
    if($attributes -band [IO.FileAttributes]::ReadOnly){throw 'Fast6e2UnownedFence'}
    [void](New-Item -ItemType Directory -Path $dir -ErrorAction Stop)
    [void](Get-Fast2cLocalPath $dir $true)
    $owner=Write-Fast5Record (Join-Path $dir 'owner.json') ([ordered]@{
        Schema='OPA.Fast6e2.Owner.1';Source=$Lease.Source;Store=$Context.Store;Root=$Context.Root
        ProfileHex=$Context.ProfileHex;HistoryDigest=$Digest;PriorLeaseAttributes=[int]$attributes
        CreatedUtc=[datetimeoffset]::UtcNow.ToString('o')
    })
    # Keep supervisor and worker locked. Set the attribute before releasing
    # ARCH4, then test the frozen writer's exact open mode without our handle.
    [IO.File]::SetAttributes($path,($attributes -bor [IO.FileAttributes]::ReadOnly))
    $Lease.Streams[2].Dispose()
    $denied=$false
    try{
        $probe=[IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        $probe.Dispose()
    }catch [UnauthorizedAccessException]{$denied=$true}
    if(-not $denied){throw 'Fast6e2LegacyOpenAllowed'}
    $Lease.Streams[2]=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
    $Lease | Add-Member NoteProperty Fast6e2Directory $dir
    Assert-Fast6e2Fence $Lease $owner $Context
    return $owner
}
function Get-Fast6e2EnrolledOwner($Lease,$Context){
    $dir=Get-Fast2cLocalPath (Join-Path $Lease.Directory 'FastHistory') $true
    $owner=Read-Fast5Record (Join-Path $dir 'owner.json')
    Assert-Fast6e2Owner $owner $Lease $Context
    $Lease | Add-Member NoteProperty Fast6e2Directory $dir
    Assert-Fast6e2Fence $Lease $owner $Context
    return $owner
}
