# FAST1g synthetic-only lease check. No source paths, Outlook, or real writer.
function Test-Fast1gLeaseFixture {
    param([string]$FixtureDirectory)
    $path=Join-Path $FixtureDirectory 'ARCH4.lease'
    $first=$null;$second=$null;$denied=$false;$reopen=$false
    try{
        $first=[IO.FileStream]::new($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        try{$second=[IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
        catch [IO.IOException]{$denied=$true}
    }finally{if($second){$second.Dispose()};if($first){$first.Dispose()}}
    try{$first=[IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None);$reopen=$true}finally{if($first){$first.Dispose()}}
    [pscustomobject]@{ConcurrentSafeLeaseDenied=$denied;LeaseReopenAfterRelease=$reopen;PersistentLegacyWriterFenceProven=$false;WriterPermit=$false}
}
