#requires -Version 5.1
$package=$env:OPA_FAST6E2B_PACKAGE
foreach($file in @('Fast6e2bRuntime','Fast6e2bStandalone','Fast6e2b2Host','Fast6e2cRuntime','Fast6e2cIndex','Fast6e2dImport','Fast6e2eRoutes')){
    . (Join-Path $package ($file+'.ps1'))
}
function Write-IndexFixture($Path,$Data){
    $json=(ConvertTo-Json -InputObject $Data -Depth 12 -Compress)+[char]10
    [IO.File]::WriteAllText($Path,$json,[Text.UTF8Encoding]::new($false))
    Read-Fast5Record $Path
}
function Get-Fast6e2Context {return $fixtureContext}
function Assert-Fast6e1SourceContext {}
function Open-OPAFast6e2aSession($Context,$ProfileName){
    $sent=[pscustomobject]@{EntryID='0103';Name='Sent Items';StoreID='0101';FolderPath='\\Root\Sent Items';DefaultItemType=0;Folders=@()}
    $root=[pscustomobject]@{EntryID='0102';Name='Root';StoreID='0101';FolderPath='\\Root';DefaultItemType=0;Folders=@($sent)}
    $flags.Pass++
    if($flags.Pass -eq 2 -and $flags.Change){$flags.Leaf.EntryID='AC01'}
    if($flags.Pass -eq 2 -and $flags.Grow){[IO.File]::AppendAllText($archive,'x')}
    [pscustomobject]@{App=$null;Namespace=$fakeNamespace;Root=$root;Store=[pscustomobject]@{StoreID='0101';FilePath=$src};Context=$Context;Profile=$ProfileName;Snapshot=$null}
}
function New-RouteCollection {
    $result=[pscustomobject]@{Rows=[Collections.Generic.List[object]]::new();Count=0}
    $result | Add-Member ScriptMethod Item {param([int]$n) return $this.Rows[$n-1]}
    return $result
}
function New-RouteFolder($Name,$Id,$Parent){
    $folder=[pscustomobject]@{Name=$Name;EntryID=$Id;StoreID='0201';DefaultItemType=0;Parent=$Parent;Folders=(New-RouteCollection)}
    if($null -ne $Parent){
        $Parent.Folders.Rows.Add($folder)
        $Parent.Folders.Count++
    }
    return $folder
}

function Initialize-RouteFixture {
    $flags=@{Change=$false;Pass=0;Grow=$false;Response='Ready';Calls=0}
    $rootDir=Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    $src=Join-Path $rootDir 'demo.pst'
    $dir=Join-Path $rootDir 'OutlookPOP3Archive-Transactions'
    $journal=Join-Path $dir 'FastHistory'
    [void][IO.Directory]::CreateDirectory($journal)
    [IO.File]::WriteAllText($src,'fixture')
    foreach($name in @(Get-Fast6e1LeaseNames)){[IO.File]::WriteAllText((Join-Path $dir $name),'lock')}
    $lock=Join-Path $dir 'ARCH4.lease'
    [IO.File]::SetAttributes($lock,[IO.FileAttributes]::ReadOnly)
    $fixtureContext=[pscustomobject]@{Pid=123;Start=[long]123456;Store='0101';Root='0102';ProfileHex='5400';SourceFolder='0102';DestinationStore='0201';DestinationRoot='0202';DestinationFolder='0203'}
    $owner=Write-IndexFixture (Join-Path $journal 'owner.json') @{
        Schema='OPA.Fast6e2.Owner.1';Source=$src;Store=$fixtureContext.Store;Root=$fixtureContext.Root;ProfileHex=$fixtureContext.ProfileHex;HistoryDigest=('A'*64)
    }
    $archive=Join-Path $rootDir 'demo.Archive-2025.pst'
    [IO.File]::WriteAllText($archive,'existing')
    $cache=$src+'.opa-fast-v1.bin'
    $lease=Open-Fast6e1LiveLease $src -Enrolled
    try{
        $lease | Add-Member NoteProperty Fast6e2Directory $journal
        $stamp=Get-OPAFast6e2dStamp $lease
    }finally{Close-Fast6e1LiveLease $lease}
    Add-Type -AssemblyName System.Security
    $data=@{Moved=@('AA');Records=@{AA=@{SourcePst=$src;ArchivePst=$archive;ArchiveEntryId='AB'}}
        Deferred=@();Held=@();Threat=@();RetryTicks=@{}}
    [IO.File]::WriteAllBytes($cache,(ConvertTo-OPAFast6e2dBytes $data $owner $stamp 1))
    $top=New-RouteFolder 'Archive' '0202' $null
    $yearFolder=New-RouteFolder '2025' '0203' $top
    $quarterFolder=New-RouteFolder 'Q1' '0204' $yearFolder
    $flags.Leaf=New-RouteFolder '__OPA_ROOT_MAIL__' '0205' $quarterFolder
    $archiveStore=[pscustomobject]@{FilePath=$archive;StoreID='0201';Tree=$top}
    $archiveStore | Add-Member ScriptMethod GetRootFolder {return $this.Tree}
    $fakeNamespace=[pscustomobject]@{
        Stores=(New-RouteCollection);Accounts=(New-RouteCollection);DefaultStore=$null
        Witness=[pscustomobject]@{EntryID='AB';Parent=$flags.Leaf}
    }
    $fakeNamespace.Stores.Rows.Add($archiveStore)
    $fakeNamespace.Stores.Count=1
    $fakeNamespace | Add-Member ScriptMethod GetItemFromID {param($itemId,$storeId)
        if($itemId -ceq 'AB' -and $storeId -ceq '0201'){return $this.Witness}
    }
}
