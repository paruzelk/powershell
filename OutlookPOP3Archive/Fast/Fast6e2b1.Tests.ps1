#requires -Version 5.1
Describe 'FAST6e2b1 lifecycle in the staged package' {
    BeforeAll {
        $package=$env:OPA_FAST6E2B_PACKAGE
        . (Join-Path $package 'Fast6e2bRuntime.ps1')
        . (Join-Path $package 'Fast6e2bStandalone.ps1')
        . (Join-Path $package 'Fast6e2b1Lifecycle.ps1')
        $exePath=Join-Path $package 'OPAFast6d1Reader.exe'
        $architecture=(Get-Content -LiteralPath (Join-Path $package 'BUILD-INFO.json') -Raw | ConvertFrom-Json).NativeBits
        $token='0'*32
        $frames=@(& $exePath --selftest-lifecycle)
        if($LASTEXITCODE -ne 0 -or $frames.Count -ne 8){throw 'NativeLifecycleSelftest'}
        $single=($frames[0..2] -join [char]10)+[char]10
        $triple=($frames[3..7] -join [char]10)+[char]10
    }
    It 'accepts real native serialization including one shutdown per three scans' {
        $one=ConvertFrom-OPAFast6e2b1Run $single $token 1 2 $architecture 1
        $many=ConvertFrom-OPAFast6e2b1Run $triple $token 3 2 $architecture 4
        $one.Samples.Count | Should -Be 1
        $many.Samples.Count | Should -Be 3
        $many.Info.MapiUninitializeMs | Should -Be 60000
        $many.Samples[1].TableScanMs | Should -Be 0.1
        $many.Info.SessionsMs | Should -Be 0.6
        $many.Fingerprints[2] | Should -Be $one.Fingerprints[0]
    }
    It 'rejects nonce, folder count and architecture mismatch' {
        {ConvertFrom-OPAFast6e2b1Run $single ('f'*32) 1 2 $architecture 1} | Should -Throw '*LifecycleHeader*'
        {ConvertFrom-OPAFast6e2b1Run $single $token 1 1 $architecture 1} | Should -Throw '*LifecycleHeader*'
        {ConvertFrom-OPAFast6e2b1Run $single $token 1 2 (96-$architecture) 1} | Should -Throw '*LifecycleHeader*'
    }
    It 'rejects a missing shutdown, trailing data and out of sequence samples' {
        {ConvertFrom-OPAFast6e2b1Run ($single.TrimEnd()) $token 1 2 $architecture 1} | Should -Throw
        {ConvertFrom-OPAFast6e2b1Run ($single+'X') $token 1 2 $architecture 1} | Should -Throw
        {ConvertFrom-OPAFast6e2b1Run ($triple.Replace('S 2 ','S 1 ')) $token 3 2 $architecture 4} | Should -Throw '*LifecycleSample*'
    }
    It 'rejects overlapping or impossible elapsed intervals' {
        {ConvertFrom-OPAFast6e2b1Run ($single.Replace(' 100 0 0 0 0 200',' 300 0 0 0 0 200')) $token 1 2 $architecture 1} | Should -Throw '*LifecycleSampleTime*'
        {ConvertFrom-OPAFast6e2b1Run ($single.Replace('60000300','100')) $token 1 2 $architecture 1} | Should -Throw '*LifecycleProcessTime*'
    }
    It 'blocks trailing input and a non-root request without MAPI' {
        $request=(@('OPA-FAST1/3',$token,'1','1','01','02','5400','1','03','R','') -join [char]10)
        $bad=Invoke-Fast5bNative $exePath '--lifecycle-three' $request 15
        $bad.ExitCode | Should -Be 2
        $bad.Output | Should -Match 'Blocked LifecycleScope'
        $bad=Invoke-Fast5bNative $exePath '--lifecycle-one' ($request+'X') 15
        $bad.Output | Should -Match 'Blocked TrailingInput'
    }
    Context 'simulated Outlook and process transport' {
        BeforeAll {
            function Get-Fast6e2Context {[pscustomobject]@{Pid=123;Start=123456;Store='0101';Root='0102';ProfileHex='5400'}}
            function Assert-Fast6e1SourceContext {}
            function Open-OPAFast6e2aSession {
                [pscustomobject]@{App=$null;Namespace=$null;Root=@{EntryID='0102'};Store=@{StoreID='0101';FilePath=$src};Snapshot=$null}
            }
            function Get-OPAFast6e2bFolders {
                [pscustomobject]@{Id='0102';Sent=$false}
                [pscustomobject]@{Id='0103';Sent=$true}
            }
            function Invoke-Fast5bNative($Path,$Action,$Wire,$Timeout){
                $nonce=($Wire -split [char]10)[1]
                $state.Order.Add($Action)
                if(-not $state.Nonces.Add($nonce)){throw 'RepeatedNonce'}
                if($state.Stop -and $state.Order.Count -eq 2){throw 'PilotHelperTimeout'}
                $frame=if($Action -ceq '--lifecycle-one'){$single}elseif($Action -ceq '--lifecycle-three'){$triple}else{throw 'UnexpectedAction'}
                if($state.Change -and $state.Order.Count -eq 3){$frame=$frame.Replace('S 1 3 2 ','S 1 3 3 ')}
                [pscustomobject]@{Output=$frame.Replace($token,$nonce);ExitCode=0;LaunchMs=1;WriteMs=1;WaitExitMs=60100;DrainMs=1;TransportMs=60103}
            }
        }
        BeforeEach {
            $src=Join-Path $TestDrive 'private.pst'
            [IO.File]::WriteAllText($src,'sample')
            $state=@{Stop=$false;Change=$false;Order=[Collections.Generic.List[string]]::new();Nonces=[Collections.Generic.HashSet[string]]::new()}
        }
        It 'compares three independent processes with one three-session process' {
            $r=Invoke-OPAFast6e2b1Comparison $src Test $true 120 $false
            $r.Reason | Should -Be 'SixMatchingScans'
            $r.NativeScansCompleted | Should -Be 6
            $r.Processes.Count | Should -Be 4
            $r.Samples.Count | Should -Be 6
            $r.Speedup | Should -Be 3
            $r.JournalWrites | Should -Be 0
            $r.MoveInvocations | Should -Be 0
            $r.WriterPermit | Should -BeFalse
            ($r | ConvertTo-Json -Depth 6) | Should -Not -Match 'private\.pst|[A-F0-9]{64}|EntryID'
            $state.Order[3] | Should -Be '--lifecycle-three'
        }
        It 'allows shared first and suppresses the comparison on drift' {
            $state.Change=$true
            $r=Invoke-OPAFast6e2b1Comparison $src Test $true 120 $true
            $state.Order[0] | Should -Be '--lifecycle-three'
            $r.Status | Should -Be 'Inconclusive'
            $r.Speedup | Should -BeNullOrEmpty
            $r.Samples.Count | Should -Be 6
        }
        It 'preserves the last completed process on timeout and never retries' {
            $state.Stop=$true
            $r=Invoke-OPAFast6e2b1Comparison $src Test $true 120 $false
            $r.Status | Should -Be 'Blocked'
            $r.Reason | Should -Be 'PilotHelperTimeout'
            $state.Order.Count | Should -Be 2
            $r.Processes.Count | Should -Be 1
            $r.Speedup | Should -BeNullOrEmpty
        }
    }
}
