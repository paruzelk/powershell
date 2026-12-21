#requires -Version 5.1
Describe 'FAST6e2b standalone package' {
    BeforeAll {
        $package=$env:OPA_FAST6E2B_PACKAGE
        . (Join-Path $package 'Fast6e2bRuntime.ps1')
        . (Join-Path $package 'Fast6e2bStandalone.ps1')
        function New-OPATestFolder($Id,$Name,$Children=@()){
            [pscustomobject]@{EntryID=$Id;Name=$Name;StoreID='0101';FolderPath=('\\Root\'+$Name);DefaultItemType=0;Folders=$Children}
        }
        function Get-Fast6e2Context {
            [pscustomobject]@{Pid=123;Start=[long]123456;Store='0101';Root='0102';ProfileHex='5400650073007400'}
        }
        function Assert-Fast6e1SourceContext {}
        function Open-OPAFast6e2aSession($Context,$ProfileName){
            $root=New-OPATestFolder '0102' 'Root' @((New-OPATestFolder '0103' 'Sent Items'))
            $root.FolderPath='\\Root'
            [pscustomobject]@{App=$null;Namespace=$null;Root=$root;Store=[pscustomobject]@{StoreID='0101';FilePath=$src};Context=$Context;Profile=$ProfileName;Snapshot=$null}
        }
        function Invoke-Fast5bNative($Exe,$Action,$Request){
            if($Action -cne '--parity' -or $Exe -notlike '*OPAFast6d1Reader.exe'){throw 'UnexpectedAction'}
            $counter.Calls++
            $n=($Request -split [char]10)[1]
            if(-not $Request.EndsWith((@('2','0102','R','0103','S','') -join [char]10))){throw 'UnexpectedFolders'}
            if($counter.Race){[void][IO.Directory]::CreateDirectory($dir)}
            $rows=@("OPA-FAST6D1/1 $n ParityRows 64 15",'F 0 2',"R AA $early BB 10",'E AB DE 20','F 1 1',"R CC $later DD 10",'Z 3')
            [pscustomobject]@{ExitCode=0;Output=($rows -join [char]10)}
        }
        function Invoke-OPATestPlan($Case){
            Invoke-OPAFast6e2bPlan $src 'Test' $true $Case $boundary 500 20
        }
        function Read-OPATestRows([string[]]$Body){
            $text=(@("OPA-FAST6D1/1 $nonce ParityRows 64 15","F 0 $($Body.Count)")+$Body+@("Z $($Body.Count)")) -join [char]10
            Read-OPAFast6e2bRows $text $nonce $oneFolder $boundary
        }
    }
    BeforeEach {
        $src=Join-Path $TestDrive 'demo.pst'
        $dir=Join-Path $TestDrive 'OutlookPOP3Archive-Transactions'
        [IO.File]::WriteAllText($src,'fixture')
        $nonce='0'*32
        $boundary=[datetime]'2026-09-01'
        $early=([datetime]'2026-05-08').ToFileTimeUtc()
        $later=([datetime]'2026-07-08').ToFileTimeUtc()
        $oneFolder=@([pscustomobject]@{Id='0102';Sent=$false})
        $counter=@{Calls=0;Race=$false}
    }
    AfterEach {
        if(Test-Path -LiteralPath $dir){Remove-Item -LiteralPath $dir -Recurse -Force}
    }
    It 'ships only the reader, standalone scripts and read-only Safe proof validators' {
        $names=@(Get-ChildItem -LiteralPath $package -Recurse -File -Filter '*.ps1' | Sort-Object Name)
        ($names.Name -join ',') | Should -Be 'Fast1OriginalProofReaders.ps1,Fast1ProofReplay.ps1,Fast1SafeHistoryPolicy.ps1,Fast6e2b1Lifecycle.ps1,Fast6e2b2Host.ps1,Fast6e2bRuntime.ps1,Fast6e2bStandalone.ps1,Fast6e2cIndex.ps1,Fast6e2cRuntime.ps1,Fast6e2dImport.ps1,Fast6e2eRoutes.ps1,Invoke-OPAFast6e2b1Lifecycle.ps1,Invoke-OPAFast6e2b2Plans.ps1,Invoke-OPAFast6e2bStandalone.ps1,Invoke-OPAFast6e2cIndex.ps1,Invoke-OPAFast6e2dImport.ps1,Invoke-OPAFast6e2eRoutes.ps1,Test-OPAFast6e1LiveHistory.ps1'
        foreach($item in $names){
            $code=[IO.File]::ReadAllText($item.FullName)
            $code | Should -Not -Match 'Get-Fast1SafeSnapshot|Get-OPAArchiveCandidates|\.Move\(|\.GetTable\(|Write-Fast5Record|Enable-Fast6e2Fence|OPAFast6e2Writer'
            if($item.Name -notin @('Fast1ProofReplay.ps1','Test-OPAFast6e1LiveHistory.ps1')){
                $code | Should -Not -Match 'Invoke-Fast1gReplay'
            }
            if($item.Name -notmatch '6e2[cd]'){
                $code | Should -Not -Match 'FastHistory\\|Open-Fast6e1LiveLease'
            }
        }
    }
    It 'plans two quarters through the packaged binary hash gate without creating files' {
        $r=Invoke-OPATestPlan Clean
        $r.Reason | Should -Be 'ReadOnlyCleanLayout'
        $r.Status | Should -Be 'CleanPlanReady'
        $r.Planned | Should -Be 2
        $r.ExceptionalRows | Should -Be 1
        $r.NewArchiveParts | Should -Be 1
        $r.Groups.Count | Should -Be 2
        ($r.Groups.DateModes -join ',') | Should -Be 'R,S'
        $counter.Calls | Should -Be 1
        $r.MoveInvocations | Should -Be 0
        $r.WriterPermit | Should -BeFalse
        $r.JournalWrites | Should -Be 0
        (ConvertTo-Json $r -Depth 6) | Should -Not -Match 'EntryID|demo\.pst|FolderId|"SearchKey"'
        Test-Path -LiteralPath $dir | Should -BeFalse
        Test-Path (Join-Path $TestDrive 'demo.Archive-2026.pst') | Should -BeFalse
    }
    It 'blocks an empty transaction directory before reading Outlook tables' {
        [void][IO.Directory]::CreateDirectory($dir)
        (Invoke-OPATestPlan Clean).Reason | Should -Be 'HistoryPresent'
        $counter.Calls | Should -Be 0
    }
    It 'never adopts an existing archive' {
        $archive=Join-Path $TestDrive 'demo.Archive-2025-02.pst'
        [IO.File]::WriteAllText($archive,'foreign')
        try{(Invoke-OPATestPlan Clean).Reason | Should -Be 'ArchivePresent'}
        finally{Remove-Item -LiteralPath $archive}
    }
    It 'discards a plan if history appeared during the scan' {
        $counter.Race=$true
        $r=Invoke-OPATestPlan Clean
        $r.Reason | Should -Be 'HistoryPresent'
        $r.Planned | Should -Be 0
        $r.CleanLayoutObserved | Should -BeFalse
    }
    It 'benchmarks with locked invalid history without reading it' {
        [void][IO.Directory]::CreateDirectory($dir)
        $lock=[IO.File]::Open((Join-Path $dir 'DuplicateIndex.json'),'CreateNew','ReadWrite','None')
        try{
            $r=Invoke-OPATestPlan Benchmark
            $r.Status | Should -Be 'BenchmarkCompleted'
            $r.HistoryRead | Should -BeFalse
            $r.CleanLayoutObserved | Should -BeFalse
            $r.SafeScans | Should -Be 0
            $r.NativeScans | Should -Be 1
            $lock.Length | Should -Be 0
        }finally{$lock.Dispose()}
    }
    It 'includes root and sent descendants but prunes system subtrees without Items' {
        $session=Open-OPAFast6e2aSession (Get-Fast6e2Context) 'Test'
        $session.Root.Folders[0].Folders=@((New-OPATestFolder '11' 'Child'))
        $session.Root.Folders+=@(New-OPATestFolder '12' 'Outbox' @((New-OPATestFolder '13' 'Ignored')))
        $session.Root.Folders+=@(New-OPATestFolder '14' 'Drafts')
        $session.Root.Folders+=@(New-OPATestFolder '15' 'Junk')
        $session.Root.Folders+=@(New-OPATestFolder '16' 'Deleted Items')
        $folders=@(Get-OPAFast6e2bFolders $session)
        ($folders.Id -join ',') | Should -Be '0102,0103,11'
        $folders[2].Sent | Should -BeTrue
    }
    It 'filters missing, unknown and ambiguous rows before the limit including recent and exceptional collisions' {
        $at=$boundary.ToFileTimeUtc()
        $d=Read-OPATestRows @("R 01 $early - 5","R 02 $early AA 1","R 03 $at AA 4","R 04 $early BB 0","R 05 $later CC 1",'E 06 CC 1',"R 07 $later DD 3")
        $s=Select-OPAFast6e2bBatch $d 1
        $s.Candidates[0].EntryID | Should -Be '07'
        $s.Skipped | Should -Be 4
        $s.Duplicate | Should -Be 2
        $d.Older.Count | Should -Be 5
    }
    It 'matches full date and identity ordering for tied dates beyond 500' {
        $body=@(foreach($i in 850..1){
            $id=$i.ToString('X4')
            $date=if(($i % 3) -eq 0){$early}else{$later}
            "R $id $date $id 100"
        })
        $d=Read-OPATestRows $body
        $s=Select-OPAFast6e2bBatch $d 500
        $expected=@($d.Older | Sort-Object ArchiveDate,EntryID | Select-Object -First 500)
        ($s.Candidates.EntryID -join ',') | Should -Be ($expected.EntryID -join ',')
    }
    It 'rejects duplicate native identities and malformed totals' {
        {Read-OPATestRows @("R 01 $early FF 1",'E 01 FF 2')} | Should -Throw '*DuplicateNativeIdentity*'
        $bad=@("OPA-FAST6D1/1 $nonce ParityRows 64 15",'F 0 0','Z 2') -join [char]10
        {Read-OPAFast6e2bRows $bad $nonce $oneFolder $boundary} | Should -Throw '*NativeTotalMismatch*'
        {Read-OPAFast6e2bRows $bad ('1'*32) $oneFolder $boundary} | Should -Throw '*NativeHeaderMismatch*'
    }
    It 'returns no candidates for an empty table' {
        $d=Read-OPATestRows @()
        (Select-OPAFast6e2bBatch $d 500).Candidates.Count | Should -Be 0
    }
}
