#requires -Version 5.1
Describe 'FAST6e2e read-only archive binding' {
    BeforeAll {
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
        function Invoke-Fast5bNative($Exe,$Mode,$Request,$Seconds){
            $flags.Calls++
            if($Mode -cne '--observe' -or $Exe -notlike '*OPAFast6e1Observer.exe'){throw 'UnexpectedObserver'}
            $lines=$Request.Split([char]10)
            if($lines[0] -cne 'OPA-FAST6E1/1' -or $lines[8] -cne '0201'){throw 'UnexpectedWire'}
            $n=[int]$lines[15]
            $rows=@('N')*$n
            $m=0;$u=0
            if($flags.Response -eq 'Conflict'){$rows[0]='M CC';$m=1;$rows[1]='U';$u=1}
            if($flags.Response -eq 'Failure'){return @{ExitCode=2;Output=''}}
            $nonce=if($flags.Response -eq 'WrongNonce'){'bad'}else{$lines[1]}
            $header="OPA-FAST2C/1 $nonce Observed $m $($n-$m-$u) $u 600 1000"
            $body=(@($header)+$rows+@('Timing 1 1 1 1 2','Lifecycle 1 1 5 1 1 1')) -join [char]10
            return @{ExitCode=0;Output=$body}
        }
        function Invoke-RouteTest([int]$Limit=10){
            Set-StrictMode -Version Latest
            $ErrorActionPreference='Stop'
            Invoke-OPAFast6e2cIndex $src Test $true ([datetime]'2026-10-01') $Limit 20 -Fixture -UseSafeIndex -CheckRoutes
        }
    }
    BeforeEach {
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
    AfterEach {
        if(Test-Path -LiteralPath $lock){[IO.File]::SetAttributes($lock,[IO.FileAttributes]::Normal)}
    }
    It 'reuses the imported cache and separates matched and missing folders in a 500-row plan' {
        $digest=(Get-FileHash -LiteralPath $cache).Hash
        $r=Invoke-RouteTest 500
        $r | Format-List Status,Stage,Reason,RouteStatus,DestinationStates | Out-Host
        $r.Status | Should -Be FixtureCompleted
        $r.RouteStatus | Should -Be PreparationRequired
        $r.BindingsStable | Should -BeTrue
        $r.SafeIndexMode | Should -Be Reuse
        $r.HypotheticalNewArchives | Should -BeFalse
        $r.SafeHistoryRead | Should -BeFalse
        $r.Planned | Should -Be 500
        $r.ReadyItems | Should -Be 300
        $r.FolderCreationItems | Should -Be 200
        $r.DestinationStates[0].State | Should -Be PreclaimMatched
        $r.DestinationStates[1].State | Should -Be FolderMissing
        $r.DestinationStates[1].MissingSegments | Should -Be 2
        $r.DestinationStates[1].HistoricalWitnessObserved | Should -BeTrue
        $r.IndexedPartsFound | Should -Be 1
        $r.ReaderProcesses | Should -Be 1
        $r.ObserverCalls | Should -Be 1
        $r.NativeScans | Should -Be 2
        $r.ShutdownVerified | Should -BeTrue
        $r.AllAllocatedRowsReady | Should -BeFalse
        $r.CacheWrites | Should -Be 0
        $r.CreatedFolders | Should -Be 0
        $r.JournalWrites | Should -Be 0
        $r.MoveInvocations | Should -Be 0
        (Get-FileHash -LiteralPath $cache).Hash | Should -Be $digest
        (ConvertTo-Json $r -Depth 9) | Should -Not -Match 'demo\.pst|ArchiveEntryId|SourceFolder|__OPA_ROOT_MAIL__|Sent Items'
    }
    It 'requires all observed rows for a ready group without enabling a writer' {
        $r=Invoke-RouteTest
        $r.RouteStatus | Should -Be ReadyReadOnly
        $r.AllAllocatedRowsReady | Should -BeTrue
        $r.ReadyItems | Should -Be 10
        $r.WriterPermit | Should -BeFalse
        $r.ProductionReady | Should -BeFalse
    }
    It 'does not attach a detached store' {
        $fakeNamespace.Stores.Count=0
        $r=Invoke-RouteTest
        $r.DestinationStates[0].State | Should -Be ArchiveNotAttached
        $r.ReviewItems | Should -Be 10
        $flags.Calls | Should -Be 0
    }
    It 'rejects delivery stores' {
        $fakeNamespace.Accounts.Rows.Add([pscustomobject]@{DeliveryStore=$archiveStore})
        $fakeNamespace.Accounts.Count=1
        (Invoke-RouteTest).DestinationStates[0].State | Should -Be Fast6d3DeliveryStoreForbidden
        $flags.Calls | Should -Be 0
    }
    It 'rejects the default store' {
        $fakeNamespace.DefaultStore=$archiveStore
        (Invoke-RouteTest).DestinationStates[0].State | Should -Be Fast6d3DefaultStoreForbidden
    }
    It 'rejects ambiguous Outlook paths' {
        $fakeNamespace.Stores.Rows.Add($archiveStore)
        $fakeNamespace.Stores.Count=2
        (Invoke-RouteTest).DestinationStates[0].State | Should -Be Fast6d3AttachedStore
    }
    It 'rejects a missing historical witness even for an existing folder' {
        $fakeNamespace.Witness=$null
        $r=Invoke-RouteTest
        $r.DestinationStates[0].State | Should -Be HistoricalWitnessUnavailable
        $r.ReadyItems | Should -Be 0
        $flags.Calls | Should -Be 0
    }
    It 'does not fall back to creating a missing indexed archive' {
        Remove-Item -LiteralPath $archive
        $r=Invoke-RouteTest
        $r.IndexedPartsMissing | Should -Be 1
        $r.DestinationStates[0].State | Should -Be IndexedArchiveMissing
        $r.NewArchiveItems | Should -Be 0
    }
    It 'does not trust an unindexed later part' {
        [IO.File]::WriteAllText((Join-Path $rootDir 'demo.Archive-2025-02.pst'),'x')
        $r=Invoke-RouteTest
        $r.DestinationStates[0].Part | Should -Be 2
        $r.DestinationStates[0].State | Should -Be ArchiveOwnershipUnproven
        $r.UnindexedParts | Should -Be 1
        $flags.Calls | Should -Be 0
    }
    It 'reports mixed outcomes without admitting a partial group' {
        $flags.Response='Conflict'
        $r=Invoke-RouteTest
        $r.DestinationStates[0].State | Should -Be PreclaimContainsConflicts
        $r.DestinationStates[0].AlreadyMovedObserved | Should -Be 1
        $r.DestinationStates[0].UnknownObserved | Should -Be 1
        $r.ReadyItems | Should -Be 0
        $r.ReviewItems | Should -Be 10
    }
    It 'rejects an unrelated observer response' {
        $flags.Response='WrongNonce'
        (Invoke-RouteTest).DestinationStates[0].State | Should -Be ObservationFailed
    }
    It 'isolates an observer failure from other routes' {
        $flags.Response='Failure'
        $r=Invoke-RouteTest 500
        $r.ReviewItems | Should -Be 300
        $r.FolderCreationItems | Should -Be 200
        $r.RouteStatus | Should -Be ReviewRequired
    }
    It 'invalidates a changed folder identity' {
        $flags.Change=$true
        $r=Invoke-RouteTest
        $r.Status | Should -Be Inconclusive
        $r.Reason | Should -Be DestinationChanged
        $r.AllAllocatedRowsReady | Should -BeFalse
    }
    It 'blocks a changed inventory' {
        $flags.Grow=$true
        $r=Invoke-RouteTest
        $r.Reason | Should -Be ArchiveInventoryChanged
        $r.Status | Should -Be Blocked
    }
    It 'does not implicitly import Safe' {
        Remove-Item -LiteralPath $cache
        (Invoke-RouteTest).Reason | Should -Be SafeImportRequired
        Test-Path -LiteralPath $cache | Should -BeFalse
    }
    It 'does not create a PST on a clean layout' {
        [IO.File]::SetAttributes($lock,[IO.FileAttributes]::Normal)
        Remove-Item -LiteralPath $dir -Recurse -Force
        Remove-Item -LiteralPath $cache,$archive
        $r=Invoke-RouteTest
        $r.NewArchiveItems | Should -Be 10
        $r.SafeIndexMode | Should -Be Clean
        Test-Path -LiteralPath $archive | Should -BeFalse
    }
}
