#requires -Version 5.1
Describe 'FAST6e1a bounded preflight retries' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'Fast6e1aStability.ps1')
        function New-AttemptFixture([string]$Status='Inconclusive',[string]$Reason='SafeSnapshotChanged'){
            [pscustomobject]@{
                Status=$Status
                Reason=$Reason
                OriginalSafeHistoryRead=$false
                WriterPermit=$false
                JournalWrites=0
                MoveInvocations=0
                SafeRows=10
                NativeRows=11
                SafeSecondRows=12
                Secret='private-fixture'
            }
        }
    }
    It 'retries drift until a new complete attempt succeeds' {
        $counter=@{Calls=0}
        $r=Invoke-Fast6e1aAttempts -MaxAttempts 5 -DelaySeconds 0 -Operation {
            $counter.Calls++
            if($counter.Calls -lt 3){New-AttemptFixture}else{New-AttemptFixture 'Pop3PreflightCompleted' 'Validated'}
        }
        $r.AttemptCount | Should -Be 3
        $r.Status | Should -Be 'Pop3PreflightCompleted'
        $r.RetryExhausted | Should -BeFalse
        $r.Attempts[0].SafeSecondRows | Should -Be 12
        ($r.Attempts | ConvertTo-Json) | Should -Not -Match 'private-fixture'
    }
    It 'stops at the bound and preserves the last inconclusive result' {
        $r=Invoke-Fast6e1aAttempts -MaxAttempts 3 -DelaySeconds 0 -Operation {New-AttemptFixture}
        $r.Attempts.Count | Should -Be 3
        $r.RetryExhausted | Should -BeTrue
        $r.Status | Should -Be 'Inconclusive'
    }
    It 'never retries history or lease errors or native mismatches' {
        foreach($reason in @('HistoryUnavailableOrLocked','SelectionMismatch','Fast6e1LeaseMissing','ProfileMismatch')){
            $r=Invoke-Fast6e1aAttempts -MaxAttempts 3 -DelaySeconds 0 -Operation {New-AttemptFixture 'Inconclusive' $reason}
            $r.AttemptCount | Should -Be 1
            $r.RetryExhausted | Should -BeFalse
        }
    }
    It 'cannot retry an attempt with history, writer or side effects' {
        foreach($property in @('OriginalSafeHistoryRead','WriterPermit','JournalWrites','MoveInvocations')){
            $r=Invoke-Fast6e1aAttempts -MaxAttempts 3 -DelaySeconds 0 -Operation {
                $fixture=New-AttemptFixture
                $fixture.$property=1
                $fixture
            }
            $r.AttemptCount | Should -Be 1
        }
    }
    It 'refuses an unbounded setting' {
        {Invoke-Fast6e1aAttempts -MaxAttempts 6 -DelaySeconds 0 -Operation {New-AttemptFixture}} | Should -Throw
    }
    It 'does not retry exceptions' {
        $counter=@{Calls=0}
        {Invoke-Fast6e1aAttempts -MaxAttempts 5 -DelaySeconds 0 -Operation {$counter.Calls++;throw 'probe'}} | Should -Throw
        $counter.Calls | Should -Be 1
    }
}
