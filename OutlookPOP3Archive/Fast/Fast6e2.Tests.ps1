#requires -Version 5.1
Describe 'FAST6e2 POP3 controller on a disposable filesystem with simulated Outlook' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'Fast6e2Live.ps1')
        . (Join-Path $PSScriptRoot 'Fast6e2Controller.ps1')
        function Get-Fast6e2Context {
            [pscustomobject]@{Pid=123;Start=[long]123456;Store='0101';Root='0102';ProfileHex='5400650073007400'}
        }
        function Assert-Fast6e1SourceContext {}
        function Get-Fast6d3Folders {
            [pscustomobject]@{Id='0103';Path='Inbox';Sent=$false;Folder=[pscustomobject]@{EntryID='0103';StoreID='0101';FolderPath='Inbox'}}
        }
        function Get-Fast1ParityContext {
            [pscustomobject]@{Namespace='fake';Snapshot=[pscustomobject]@{Folders=@(Get-Fast6d3Folders)}}
        }
        function Open-Fast6e2RecoverySession {
            [pscustomobject]@{Context=(Get-Fast6e2Context);Namespace='fake';Profile='Test'}
        }
        function Close-Fast1ParityContext {}
        function Open-Fast6d3Binary($Name){[pscustomobject]@{Path=$Name;Lease=[IO.MemoryStream]::new()}}
        function Get-Fast6e2Selection($Session,$Lease,$Reader,$Date,$Size,$Seconds,$Report){
            $Report.HistorySnapshotDigest=Get-Fast6e1SnapshotHash (Get-Fast6e1HistorySnapshot $Lease $Lease.Source $Lease.Directory)
            $Report.Planned=1
            $archive=Join-Path $TestDrive 'demo.Archive-2026.pst'
            $d=[datetime]'2026-05-01'
            $item=[pscustomobject]@{EntryID='AA';SearchKey='BB';FolderId='0103';ArchiveDate=$d;DateFileTime=$d.ToFileTimeUtc();DateMode='R'}
            $group=[pscustomobject]@{Year=2026;Quarter='Q2';Part=1;SourceFolderId='0103';ArchivePst=$archive;TargetSegments=@('2026','Q2','Inbox');Items=@($item);Existing=$true}
            $proof=@{};$proof[$archive]='proof'
            @{Allocation=[pscustomobject]@{Groups=@($group)};Proof=$proof;Index=@{}}
        }
        function Get-Fast6e1DestinationBinding {
            [pscustomobject]@{State='FolderBound';StoreId='0201';RootId='0202';FolderId='0203';WriterPermit=$false}
        }
        function Get-Fast6e1ArchiveWitness {return $true}
        function Get-Fast6cRouteSegments {return @('2026','Q2','Inbox')}
        function Invoke-Fast5bNative($Exe,$Mode,$Request,$TimeoutSeconds){
            if($Exe -cne 'OPAFast6e2Writer.exe' -or $Mode -notlike '--move *'){throw 'UnexpectedBinary'}
            $counter.Calls++
            $guard=Open-Fast6d3RecoveryGuard (Join-Path $dir 'FastHistory\G0001.started')
            $guard.Dispose()
            if($counter.Interrupt){throw 'SimulatedDisconnect'}
            $nonce=$Request.Split([char]10)[1]
            $body=@("OPA-FAST2C/1 $nonce Returned 0 1",'Timing 1 1 1 1 2','Lifecycle 1 1 5 1 1 1') -join [char]10
            [pscustomobject]@{ExitCode=0;Output=$body}
        }
        function Read-Fast6e2Observation($Request,$Nonce){
            $line=if($counter.Calls){"OPA-FAST2C/1 $Nonce Observed 1 0 0 0 1"+[char]10+'M CC'}else{"OPA-FAST2C/1 $Nonce Observed 0 1 0 1 0"+[char]10+'N'}
            ConvertFrom-Fast5Observation $line $Nonce @($Request.Intent.Items)
        }
    }
    BeforeEach {
        $SourcePst=Join-Path $TestDrive 'demo.pst'
        [IO.File]::WriteAllText($SourcePst,'fixture')
        $dir=Join-Path $TestDrive 'OutlookPOP3Archive-Transactions'
        [void][IO.Directory]::CreateDirectory($dir)
        foreach($name in @(Get-Fast6e1LeaseNames)){[IO.File]::WriteAllText((Join-Path $dir $name),'original')}
        $ProfileName='Test';$BatchSize=10;$cutoff=[datetime]'2026-09-01';$TimeoutSeconds=30
        $ConfirmTestPst=$true;$ConfirmBackup=$true;$AcceptReducedVerification=$true;$ConfirmDirectoryFence=$true
        $RecoverOnly=$false;$Execute=$false;$counter=@{Calls=0;Interrupt=$false}
        $plan=Invoke-OPAFast6e2Attempt
        $ExpectedHistoryDigest=$plan.HistorySnapshotDigest
    }
    AfterEach {
        if(Test-Path -LiteralPath $dir){Remove-Item -LiteralPath $dir -Recurse -Force}
    }
    It 'plan leaves no owner, journal or writer launch' {
        $plan.Status | Should -Be 'PlanReady'
        $counter.Calls | Should -Be 0
        Test-Path (Join-Path $dir 'FastHistory') | Should -BeFalse
    }
    It 'requires separate directory consent' {
        $Execute=$true;$ConfirmDirectoryFence=$false
        (Invoke-OPAFast6e2Attempt).Reason | Should -Be 'Fast6e2ExplicitAdmissionRequired'
    }
    It 'rejects first large batch and stale history before transition' {
        $Execute=$true;$BatchSize=500
        (Invoke-OPAFast6e2Attempt).Reason | Should -Be 'Fast6e2FirstBatchLimit10'
        $BatchSize=10;$ExpectedHistoryDigest='0'*64
        (Invoke-OPAFast6e2Attempt).Reason | Should -Be 'Fast6e2HistoryChanged'
        Test-Path (Join-Path $dir 'FastHistory') | Should -BeFalse
    }
    It 'settles a group and suppresses a duplicate even with a stale selection' {
        $Execute=$true
        $r=Invoke-OPAFast6e2Attempt
        $r.Status | Should -Be 'BatchCompleted' -Because $r.Reason
        $r.MovedObserved | Should -Be 1
        (Invoke-OPAFast6e2Attempt).Skipped | Should -Be 1
        $counter.Calls | Should -Be 1
    }
    It 'reopens after lost return, independently observes and never reissues the move' {
        $Execute=$true;$counter.Interrupt=$true
        (Invoke-OPAFast6e2Attempt).Status | Should -Be 'RecoveryRequired'
        (Invoke-OPAFast6e2Attempt).Reason | Should -Be 'Fast6e2RecoverOnlyRequired'
        $Execute=$false;$RecoverOnly=$true
        $r=Invoke-OPAFast6e2Attempt
        $r.Status | Should -Be 'RecoveryCompleted' -Because $r.Reason
        $r.MovedObserved | Should -Be 1
        $r.MoveInvocations | Should -Be 0
        (Invoke-OPAFast6e2Attempt).Reason | Should -Be 'NoPendingClaim'
        $counter.Calls | Should -Be 1
    }
}
