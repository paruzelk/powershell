#requires -Version 5.1
Describe 'FAST6e2e read-only archive binding' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'Tests/Fast6e2RouteFixture.ps1')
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
        . Initialize-RouteFixture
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
