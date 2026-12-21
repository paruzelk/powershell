#requires -Version 5.1
Describe 'FAST6e2f controlled indexed batch' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'Tests/Fast6e2RouteFixture.ps1')
        . (Join-Path $package 'Fast6e2fRuntime.ps1')
        . (Join-Path $package 'Fast6e2fPilot.ps1')

        # Use the packaged planner, classifier, routing, claim and receipt code.
        # Only Outlook, the reader channel and native process calls are simulated.
        function Open-OPAFast6e2b2Channel {
            $bits=(Get-Content (Join-Path $package 'BUILD-INFO.json') -Raw | ConvertFrom-Json).NativeBits
            @{Count=0;Bits=$bits;Fixture=$false;StartupMs=0;InitMs=0;ResponseBytes=0;SessionMs=0;TableScanMs=0;FingerprintMs=0}
        }
        function Close-Fast5dChannel {}
        function Stop-OPAFast6e2b2Channel {
            @{SessionOpens=2;MapiInitializations=1;MapiUninitializations=1;MapiUninitializeMs=0;LibraryUnloadMs=0;ShutdownMs=0}
        }
        function Invoke-OPAFast6e2b2Scan($Channel,$Nonce){
            $Channel.Count++
            $rows=@("OPA-FAST6D1/1 $Nonce ParityRows $($Channel.Bits) 2","F 0 $($sim.Count)")
            for($i=1;$i -le $sim.Count;$i++){
                $ticks=if($i -le $sim.Split){133850000000000000L}else{133995600000000000L}
                $rows+=('R A0{0:X4} {1} B0{0:X4} 100' -f ($i+$sim.Offset),$ticks)
            }
            $text=($rows+@('F 1 0',"Z $($sim.Count)")) -join [char]10
            @{Output=$text;Digest='D'*64}
        }
        function Invoke-Fast5bNative($Exe,$Mode,$Request,$Seconds){
            $lines=$Request.Split([char]10)
            $nonce=$lines[1]
            $key=$lines[10]
            $n=[int]$lines[15]
            $tail=@('Timing 1 1 1 1 2','Lifecycle 1 1 5 1 1 1')
            if($Mode -like '--move *'){
                if($Exe -notlike '*OPAFast6e2Writer.exe' -or $lines[0] -cne 'OPA-FAST6E2/1'){throw 'UnexpectedWriter'}
                $sim.Calls++
                $guard=Open-Fast6d3RecoveryGuard (Get-Fast6d3GroupPaths $journal ($sim.Seed+$sim.Calls)).Guard
                $guard.Dispose()
                $sim.Sent[$key]=$true
                if($sim.Interrupt){throw 'LostReturn'}
                return @{ExitCode=0;Output=(@("OPA-FAST2C/1 $nonce Returned 0 1")+$tail -join [char]10)}
            }
            if($Mode -cne '--observe' -or $Exe -notlike '*OPAFast6e1Observer.exe'){throw 'UnexpectedAction'}
            $m=0;$u=0;$rows=@('N')*$n
            if($sim.Sent.ContainsKey($key)){
                if($sim.Unknown){$rows[0]='U';$u=1}
                elseif(-not $sim.Skip){
                    $m=$n
                    for($i=0;$i -lt $n;$i++){$rows[$i]='M CC'+$lines[16+3*$i]}
                    if($sim.Duplicate){$rows[0]='M AB'}
                }
            }elseif($sim.Conflict -and $key -ne '0205'){$rows[0]='U';$u=1}
            $head="OPA-FAST2C/1 $nonce Observed $m $($n-$m-$u) $u 600 1000"
            @{ExitCode=0;Output=(@($head)+$rows+$tail -join [char]10)}
        }
        function Enable-FolderCreation($Node){
            $Node.Folders | Add-Member NoteProperty Container $Node
            $Node.Folders | Add-Member ScriptMethod Add {param($segment,$type)
                if($type -ne 6){throw 'WrongFolderType'}
                $child=New-RouteFolder $segment ('03{0:X2}' -f $segment.Length) $this.Container
                Enable-FolderCreation $child
                return $child
            }
        }
        function Invoke-TestPilot {
            param($Plan,[switch]$Recovery)
            Set-StrictMode -Version Latest
            $ErrorActionPreference='Stop'
            if($Recovery){return Invoke-OPAFast6e2fPilot @opts -RecoverOnly}
            if($null -ne $Plan){return Invoke-OPAFast6e2fPilot @opts -Execute -ApprovedPlan $Plan -ConfirmBackup -AcceptReducedVerification -ConfirmDirectoryFence}
            Invoke-OPAFast6e2fPilot @opts
        }
    }
    BeforeEach {
        . Initialize-RouteFixture
        Enable-FolderCreation $yearFolder
        $opts=@{SourcePst=$src;ProfileName='Test';ConfirmTestPst=$true;BatchSize=10;OlderThanMonths=1}
        $sim=@{Calls=0;Count=2;Split=1;Offset=0;Sent=@{};Seed=0;Interrupt=$false;Unknown=$false;Skip=$false;Duplicate=$false;Conflict=$false}
    }
    AfterEach {
        if(Test-Path -LiteralPath $lock){[IO.File]::SetAttributes($lock,[IO.FileAttributes]::Normal)}
    }
    It 'keeps the approved plan private and read-only' {
        $p=Invoke-TestPilot
        $p.Status | Should -Be PlanReady -Because $p.Reason
        $p.PlanDigest | Should -Match '^[0-9A-F]{64}$'
        $p.FolderCreationItems | Should -Be 1
        $p.JournalWrites | Should -Be 0
        $yearFolder.Folders.Count | Should -Be 1
        (ConvertTo-Json $p -Depth 8) | Should -Not -Match 'demo\.pst|A00001|__OPA_ROOT_MAIL__|ArchiveEntryId'
    }
    It 'rejects mixed modes and missing consent' {
        $p=Invoke-TestPilot
        (Invoke-OPAFast6e2fPilot @opts -Execute -ApprovedPlan $p -ConfirmBackup -ConfirmDirectoryFence).Reason | Should -Be ExplicitAdmissionRequired
        (Invoke-OPAFast6e2fPilot @opts -Execute -RecoverOnly).Reason | Should -Be ChooseOneMode
        $sim.Calls | Should -Be 0
    }
    It 'keeps the ten-item first pilot limit' {
        $opts.BatchSize=500
        (Invoke-TestPilot).Reason | Should -Be Fast6e2FirstBatchLimit10
    }
    It 'blocks changed identities even at identical counts' {
        $p=Invoke-TestPilot
        $sim.Offset=1
        (Invoke-TestPilot $p).Reason | Should -Be ApprovedPlanChanged
        $yearFolder.Folders.Count | Should -Be 1
        $sim.Calls | Should -Be 0
    }
    It 'blocks a replaced destination even with two stable new observations' {
        $p=Invoke-TestPilot
        $flags.Leaf.EntryID='0BAD'
        (Invoke-TestPilot $p).Reason | Should -Be ApprovedPlanChanged
        $sim.Calls | Should -Be 0
    }
    It 'does not start the first group if the newly bound second group conflicts' {
        $p=Invoke-TestPilot
        $sim.Conflict=$true
        $r=Invoke-TestPilot $p
        $r.Reason | Should -Be PreclaimConflict
        $r.CreatedFolders | Should -Be 2
        $sim.Calls | Should -Be 0
        $r.JournalWrites | Should -Be 0
    }
    It 'commits two groups including a new path and reads back 500 receipts after prior success' {
        $sim.Count=1
        $first=Invoke-TestPilot
        $seed=Invoke-TestPilot $first
        $seed.Status | Should -Be BatchCompleted -Because $seed.Reason
        $sim.Sent.Clear()
        $sim.Count=500;$sim.Split=368;$sim.Offset=1
        $opts.BatchSize=500
        $p=Invoke-TestPilot
        $p.ReadyItems | Should -Be 368
        $p.FolderCreationItems | Should -Be 132
        $r=Invoke-TestPilot $p
        $r.Status | Should -Be BatchCompleted -Because $r.Reason
        $r.MovedObserved | Should -Be 500
        $r.MoveInvocations | Should -Be 2
        $r.LedgerGroups | Should -Be 3
        $r.Pending | Should -BeFalse
        $r.CreatedFolders | Should -Be 2
        $r.JournalWrites | Should -Be 6
        $r.SafeHistoryRead | Should -BeFalse
        $r.ProductionReady | Should -BeFalse
        (Invoke-TestPilot -Recovery).Reason | Should -Be NoPendingClaim
        $sim.Calls | Should -Be 3
    }
    It 'reconciles after a lost return without launching another writer' {
        $p=Invoke-TestPilot
        $sim.Interrupt=$true
        $r=Invoke-TestPilot $p
        $r.Status | Should -Be RecoveryRequired
        $r.CallOutcomeUncertain | Should -BeTrue
        (Invoke-TestPilot $p).Reason | Should -Be Fast6e2RecoverOnlyRequired
        $rec=Invoke-TestPilot -Recovery
        $rec.Status | Should -Be RecoveryCompleted -Because $rec.Reason
        $rec.MovedObserved | Should -Be 1
        $rec.WriterLaunches | Should -Be 0
        (Invoke-TestPilot -Recovery).Reason | Should -Be NoPendingClaim
        $sim.Calls | Should -Be 1
    }
    It 'preserves unknown outcomes until independent observation succeeds' {
        $p=Invoke-TestPilot
        $sim.Unknown=$true
        (Invoke-TestPilot $p).Reason | Should -Be Fast6e2UnknownOutcome
        (Invoke-TestPilot -Recovery).Pending | Should -BeTrue
        $sim.Unknown=$false
        (Invoke-TestPilot -Recovery).MovedObserved | Should -Be 1
        $sim.Calls | Should -Be 1
    }
    It 'rejects a Safe archive identity collision during execution and recovery' {
        $p=Invoke-TestPilot
        $sim.Duplicate=$true
        (Invoke-TestPilot $p).Reason | Should -Be Fast6e2DuplicateDestination
        (Invoke-TestPilot -Recovery).Reason | Should -Be Fast6e2DuplicateDestination
        Test-Path (Join-Path $journal 'G0001.receipt.json') | Should -BeFalse
        $sim.Calls | Should -Be 1
    }
    It 'continues after known non-moves and prevents immediate retry' {
        $p=Invoke-TestPilot
        $sim.Skip=$true
        $r=Invoke-TestPilot $p
        $r.Status | Should -Be CompletedWithSkips
        $r.NotMovedObserved | Should -Be 2
        (Invoke-TestPilot).Status | Should -Be NoEligibleMessages
        $sim.Calls | Should -Be 2
    }
}
