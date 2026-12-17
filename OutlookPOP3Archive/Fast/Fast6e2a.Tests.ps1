#requires -Version 5.1
Describe 'FAST6e2a diagnostics with simulated Outlook' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'Fast6e2aDiagnostics.ps1')
        function Get-Fast6e2Context {
            [pscustomobject]@{Pid=123;Start=[long]123456;Store='0101';Root='0102';ProfileHex='5400650073007400'}
        }
        function Assert-Fast6e1SourceContext {}
        function Open-OPAFast6e2aSession($Context,$ProfileName){
            [pscustomobject]@{App=$null;Namespace=$null;Root=$null;Store=$null;Context=$Context;Profile=$ProfileName;Snapshot=$null}
        }
        function Get-Fast6d3Folders {
            [pscustomobject]@{Id='0103';Name='Inbox';Path='\\Root\Inbox';Sent=$false;Folder=$null}
        }
        function Open-Fast6d3Binary($Name){
            if($Name -cne 'OPAFast6d1Reader.exe'){throw 'UnexpectedBinary'}
            [pscustomobject]@{Path=$Name;Lease=[IO.MemoryStream]::new()}
        }
        function Invoke-Fast5bNative($Reader,$Action,$Request){
            if($Action -cne '--parity'){throw 'UnexpectedAction'}
            $n=($Request -split [char]10)[1]
            $ticks=([datetime]'2025-01-08').ToFileTimeUtc()
            [pscustomobject]@{ExitCode=0;Output=(@("OPA-FAST6D1/1 $n ParityRows 64 15",'F 0 1',"R AA $ticks BB 10",'Z 1') -join [char]10)}
        }
        function Get-Fast1SafeSnapshot {
            $counter.Safe++
            [pscustomobject]@{Folders=@(Get-Fast6d3Folders)}
        }
        function New-OPAFixtureLeases {
            [void][IO.Directory]::CreateDirectory($dir)
            foreach($name in @(Get-Fast6e1LeaseNames)){[IO.File]::WriteAllText((Join-Path $dir $name),'original')}
        }
        function Invoke-OPAFixture($Case){
            Invoke-OPAFast6e2aMode $Case $src 'Test' $true ([datetime]'2026-09-01') 500 30 2 0
        }
    }
    BeforeEach {
        $src=Join-Path $TestDrive 'demo.pst'
        $dir=Join-Path $TestDrive 'OutlookPOP3Archive-Transactions'
        [IO.File]::WriteAllText($src,'fixture')
        $counter=@{Safe=0}
    }
    AfterEach {
        if(Test-Path -LiteralPath $dir){Remove-Item -LiteralPath $dir -Recurse -Force}
    }
    It 'plans a native row without leases, history or Safe scans' {
        $r=Invoke-OPAFixture FastOnly
        $r.Reason | Should -Be 'RawPlanWithoutHistory'
        $r.Planned | Should -Be 1
        $r.NativeScans | Should -Be 1
        $counter.Safe | Should -Be 0
        $r.SnapshotPasses | Should -Be 0
        $r.HistoryFiltered | Should -BeFalse
        $r.NativeObservations | Should -Be 0
        $r.Timings.SafeFirstScanMs | Should -Be 0
        $r.Timings.SafeSecondScanMs | Should -Be 0
        $r.WriterPermit | Should -BeFalse
        ($r | ConvertTo-Json -Depth 8) | Should -Not -Match 'EntryID|"SearchKey":|demo\.pst|Root\\'
        Test-Path -LiteralPath $dir | Should -BeFalse
    }
    It 'reads original history twice and cannot promote empty proof or scan mail' {
        New-OPAFixtureLeases
        $r=Invoke-OPAFixture HistoryOnly
        $r.SnapshotPasses | Should -Be 2
        $r.OriginalSafeHistoryRead | Should -BeTrue
        $r.Status | Should -Be 'Blocked'
        $r.NativeScans | Should -Be 0
        $counter.Safe | Should -Be 0
        $r.JournalWrites | Should -Be 0
        @(Get-ChildItem -LiteralPath $dir).Count | Should -Be 3
    }
    It 'rejects an owner digest change after recorded proof replay' {
        New-OPAFixtureLeases
        function Get-OPAFast6e2aHistory {
            [pscustomobject]@{ProofReplayStatus='RecordedProofMatched';SnapshotUnchanged=$true;UnclassifiedEntries=0;RecordedProofReplayMatched=$true;HistorySnapshotDigest='AA'}
        }
        $r=Invoke-OPAFixture HistoryOnly
        $r.Status | Should -Be 'DiagnosticsCompleted'
        $r.NativeScans | Should -Be 0
        {Set-OPAFast6e2aHistoryReport $r (Get-OPAFast6e2aHistory) @{Record=@{HistoryDigest='BB'}}} | Should -Throw '*Fast6e2HistoryChanged*'
    }
    It 'stops before selection on a pending Fast group without recovering it' {
        New-OPAFixtureLeases
        [void][IO.Directory]::CreateDirectory((Join-Path $dir 'FastHistory'))
        function Get-Fast6e2EnrolledOwner {@{Record=@{HistoryDigest='AA'}}}
        function Read-Fast6e2Ledger {[pscustomobject]@{Sequence=1;Pending='claim'}}
        $r=Invoke-OPAFixture Integrated
        $r.Reason | Should -Be 'Fast6e2RecoverOnlyRequired'
        $r.NativeScans | Should -Be 0
        $r.AttemptCount | Should -Be 1
        $r.MoveInvocations | Should -Be 0
    }
    It 'retries only an unstable integrated snapshot and retains both scan counters' {
        New-OPAFixtureLeases
        function Compare-Fast1Parity {
            param($PlanSink)
            $PlanSink.Allocation=@{Allocated=1}
            $h=[pscustomobject]@{ProofReplayStatus='RecordedProofMatched';SnapshotUnchanged=$true;UnclassifiedEntries=0;RecordedProofReplayMatched=$true;HistorySnapshotDigest='AA';RouteHistoryFiltered=$true;ProjectedSetsMatch=$true;MetadataAllocation=$null;RouteSummary=$null;DestinationStates=@()}
            [pscustomobject]@{NativeRows=1;NativeCandidates=1;ExceptionalNativeRows=0;Status=$(if($counter.Safe -eq 1){'Inconclusive'}else{'RawSelectionMatched'});Reason='SafeSnapshotChanged';Stability=@{SnapshotChange='Stable'};HistoryResult=$h}
        }
        $r=Invoke-OPAFixture Integrated
        $r.Reason | Should -Be 'IntegratedReadOnlyPlan'
        $r.HistoryFiltered | Should -BeTrue
        $r.AttemptCount | Should -Be 2
        $r.NativeScans | Should -Be 2
        $r.WriterLaunches | Should -Be 0
        Test-Path (Join-Path $dir 'FastHistory') | Should -BeFalse
    }
    It 'accounts for repeated phases once and keeps replay details nested' {
        $m=New-OPAFast6e2aMeter
        $r=[pscustomobject]@{}
        Set-OPAFast6e2aPhase $m HistorySnapshotMs
        Set-OPAFast6e2aPhase $m ProofReplayMs Checkpoint
        Set-OPAFast6e2aPhase $m ProofReplayMs IndexReceipt
        Set-OPAFast6e2aPhase $m HistorySnapshotMs
        Complete-OPAFast6e2aMeter $m $r
        $r.SnapshotPasses | Should -Be 2
        $sum=($r.Timings.PSObject.Properties.Value | Measure-Object -Sum).Sum
        [math]::Abs($sum-$r.TotalMs) | Should -BeLessThan 0.03
        [math]::Abs($r.ProofBreakdown.CheckpointMs+$r.ProofBreakdown.IndexReceiptMs-$r.Timings.ProofReplayMs) | Should -BeLessThan 0.005
    }
    It 'offers no execution or recovery parameters' {
        $cmd=Get-Command (Join-Path $PSScriptRoot 'Invoke-OPAFast6e2aDiagnostics.ps1')
        foreach($name in @('Execute','RecoverOnly','ConfirmDirectoryFence','ConfirmBackup')){$cmd.Parameters.ContainsKey($name) | Should -BeFalse}
    }
}
