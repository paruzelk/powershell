#requires -Version 5.1
Describe 'FAST6e2b2 staged reader host' {
    BeforeAll {
        $package=$env:OPA_FAST6E2B_PACKAGE
        . (Join-Path $package 'Fast6e2bRuntime.ps1')
        . (Join-Path $package 'Fast6e2bStandalone.ps1')
        . (Join-Path $package 'Fast6e2b2Host.ps1')
        $exePath=Join-Path $package 'OPAFast6d1Reader.exe'
        function New-OPAFastHostWire([string]$Nonce,[string]$Last='S'){
            (@('OPA-FAST1/3',$Nonce,'123','123456','0101','0102','5400','2','0102','R','0103',$Last,'') -join [char]10)
        }
        function New-OPATestFolder($Id,$Name,$Children=@()){
            [pscustomobject]@{EntryID=$Id;Name=$Name;StoreID='0101';FolderPath=('\\Root\'+$Name);DefaultItemType=0;Folders=$Children}
        }
        function Get-Fast6e2Context {
            [pscustomobject]@{Pid=123;Start=[long]123456;Store='0101';Root='0102';ProfileHex='5400'}
        }
        function Assert-Fast6e1SourceContext {}
        function Open-OPAFast6e2aSession($Context,$ProfileName){
            $st.Passes++
            $sent=New-OPATestFolder '0103' 'Sent Items'
            if($st.Rename -and $st.Passes -eq 3){$sent.FolderPath='\\Root\Renamed'}
            if($st.Scope -and $st.Passes -eq 2){$sent.EntryID='0104'}
            $root=New-OPATestFolder '0102' 'Root' @($sent)
            $root.FolderPath='\\Root'
            [pscustomobject]@{App=$null;Namespace=$null;Root=$root;Store=[pscustomobject]@{StoreID='0101';FilePath=$src};Context=$Context;Profile=$ProfileName;Snapshot=$null}
        }
        function Invoke-OPAFixtureSeries {
            Set-StrictMode -Version Latest
            $ErrorActionPreference='Stop'
            Invoke-OPAFast6e2b2Plans $src Test $true ([datetime]'2026-10-01') 500 15 -Fixture
        }
    }
    BeforeEach {
        $src=Join-Path $TestDrive 'demo.pst'
        [IO.File]::WriteAllText($src,'fixture')
        $st=@{Passes=0;Rename=$false;Scope=$false}
        $n=[guid]::NewGuid().ToString('N')
    }
    It 'does five complete 500-item plans via a single real pipe and checks clean exit' {
        $r=Invoke-OPAFixtureSeries
        $r.Reason | Should -Be 'FiveMatchingPlans'
        $r.Status | Should -Be 'FixtureCompleted'
        $r.ReaderProcesses | Should -Be 1
        $r.NativeScans | Should -Be 5
        $r.ShutdownVerified | Should -BeTrue
        $r.MapiInitializations | Should -Be 0
        $r.SessionOpens | Should -Be 0
        $r.Samples.Count | Should -Be 5
        $r.RepeatMedianMs | Should -BeGreaterThan 0
        $r.Groups.Count | Should -Be 2
        $r.Groups[0].Items | Should -Be 300
        $r.Groups[1].Items | Should -Be 200
        $r.JournalWrites | Should -Be 0
        $r.MoveInvocations | Should -Be 0
        foreach($s in $r.Samples){
            $s.ResponseBytes | Should -BeGreaterThan 65536
            $s.Rows | Should -Be 600
            $s.Eligible | Should -Be 599
            $s.ExceptionalRows | Should -Be 1
            $s.Planned | Should -Be 500
        }
        ($r | ConvertTo-Json -Depth 10) | Should -Not -Match 'demo\.pst|EntryID|PlanHash|SnapshotHash|AAAAAAAAAAAAAAAA'
        Test-Path (Join-Path $TestDrive 'OutlookPOP3Archive-Transactions') | Should -BeFalse
    }
    It 'catches a route change despite identical native metadata and group totals' {
        $st.Rename=$true
        $r=Invoke-OPAFixtureSeries
        $r.Reason | Should -Be 'PlanChanged'
        $r.SnapshotStable | Should -BeTrue
        $r.PlanStable | Should -BeFalse
        $r.Samples[2].PlanMatchesFirst | Should -BeFalse
        $r.RepeatMedianMs | Should -BeNullOrEmpty
    }
    It 'rejects changed folder ids before accepting another frame' {
        $st.Scope=$true
        $r=Invoke-OPAFixtureSeries
        $r.Status | Should -Be 'Blocked'
        $r.Reason | Should -Be 'HostScopeChanged'
        $r.PlansCompleted | Should -Be 1
        $r.ShutdownVerified | Should -BeFalse
    }
    It 'rejects mismatched inner and outer nonces and invalidates the channel' {
        $pipe=Open-OPAFast6e2b2Channel $exePath 10 -Fixture
        try{
            {Invoke-OPAFast6e2b2Scan $pipe $n (New-OPAFastHostWire ('b'*32))} | Should -Throw '*HostCorrelation*'
            {Invoke-OPAFast6e2b2Scan $pipe $n (New-OPAFastHostWire $n)} | Should -Throw '*HostRequestState*'
        }finally{Close-Fast5dChannel $pipe}
    }
    It 'rejects a UTF-8 preamble in the middle of the session' {
        $pipe=Open-OPAFast6e2b2Channel $exePath 10 -Fixture
        try{
            [void](Invoke-OPAFast6e2b2Scan $pipe $n (New-OPAFastHostWire $n))
            $bytes=[byte[]]@(239,187,191,10)
            $pipe.Process.StandardInput.BaseStream.Write($bytes,0,$bytes.Length)
            $pipe.Process.StandardInput.BaseStream.Flush()
            (Read-Fast5dHeader $pipe ([Diagnostics.Stopwatch]::StartNew())) | Should -Match 'Blocked Protocol'
        }finally{Close-Fast5dChannel $pipe}
    }
    It 'rejects a repeated nonce' {
        $pipe=Open-OPAFast6e2b2Channel $exePath 10 -Fixture
        try{
            [void](Invoke-OPAFast6e2b2Scan $pipe $n (New-OPAFastHostWire $n))
            {Invoke-OPAFast6e2b2Scan $pipe $n (New-OPAFastHostWire $n)} | Should -Throw '*HostNonce*'
        }finally{Close-Fast5dChannel $pipe}
    }
    It 'refuses a sixth scan at the native boundary' {
        $pipe=Open-OPAFast6e2b2Channel $exePath 10 -Fixture
        try{
            for($i=0;$i -lt 5;$i++){
                $id=[guid]::NewGuid().ToString('N')
                [void](Invoke-OPAFast6e2b2Scan $pipe $id (New-OPAFastHostWire $id))
            }
            $watch=[Diagnostics.Stopwatch]::StartNew()
            Send-OPAFast6e2b2Frame $pipe $n Scan (New-OPAFastHostWire $n) $watch
            (Read-Fast5dHeader $pipe $watch) | Should -Match 'Blocked HostLimit'
        }finally{Close-Fast5dChannel $pipe}
    }
    It 'rejects malformed lengths without waiting for a body' {
        $pipe=Open-OPAFast6e2b2Channel $exePath 10 -Fixture
        try{
            $wire=[Text.Encoding]::ASCII.GetBytes("OPA-FAST6E2B2/1 $n Scan 99999999"+[char]10)
            $pipe.Process.StandardInput.BaseStream.Write($wire,0,$wire.Length)
            $pipe.Process.StandardInput.BaseStream.Flush()
            (Read-Fast5dHeader $pipe ([Diagnostics.Stopwatch]::StartNew())) | Should -Match 'Blocked HostSize'
        }finally{Close-Fast5dChannel $pipe}
    }
    It 'does not expose fixture, live writer or recovery modes on the entry point' {
        $cmd=Get-Command (Join-Path $package 'Invoke-OPAFast6e2b2Plans.ps1')
        foreach($key in @('Fixture','Execute','RecoverOnly','ConfirmDirectoryFence')){$cmd.Parameters.ContainsKey($key) | Should -BeFalse}
    }
}
