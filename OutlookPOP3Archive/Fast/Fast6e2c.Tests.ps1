#requires -Version 5.1
Describe 'FAST6e2c packaged FastHistory index' {
    BeforeAll {
        $package=$env:OPA_FAST6E2B_PACKAGE
        foreach($file in @('Fast6e2bRuntime','Fast6e2bStandalone','Fast6e2b2Host','Fast6e2cRuntime','Fast6e2cIndex')){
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
            if($flags.Change){[IO.File]::WriteAllText((Join-Path $journal 'foreign'),'x')}
            [pscustomobject]@{App=$null;Namespace=$null;Root=$root;Store=[pscustomobject]@{StoreID='0101';FilePath=$src};Context=$Context;Profile=$ProfileName;Snapshot=$null}
        }
        function Invoke-IndexFixture {
            Set-StrictMode -Version Latest
            $ErrorActionPreference='Stop'
            Invoke-OPAFast6e2cIndex $src Test $true ([datetime]'2026-10-01') 500 20 -Fixture
        }
        function New-IndexFixtureGroup {
            param([int]$Number=1,[string]$Previous=$owner.Hash,[string]$Id=$firstId,[string]$Key=$firstKey,
                  [string]$Archive='CF',[string]$Disposition='MovedObserved',[string]$Retry='',
                  [switch]$Pending,[switch]$Recovered,[switch]$BadReturn)
            $paths=Get-Fast6d3GroupPaths $journal $Number
            $date=[datetime]'2026-05-03'
            $when=$epoch.AddHours($Number)
            $claim=[pscustomobject]@{
                Schema='OPA.Fast6e2.Intent.1';OwnerHash=$owner.Hash;PreviousHash=$Previous;Sequence=$Number
                Context=$fixtureContext;Year=2026;Quarter='Q2';Part=1;TargetSegments=@('2026','Q2','Inbox')
                ArchivePst=(Join-Path $rootDir 'demo.Archive-2026.pst');DateMode='R'
                Nonce=[guid]::NewGuid().ToString('N');CutoffFileTime=([datetime]'2026-09-01').ToFileTimeUtc()
                ClaimUtc=$when.ToString('o');RetryOf=@()
                Items=@([pscustomobject]@{EntryId=$Id;SearchKey=$Key;DateFileTime=$date.ToFileTimeUtc()})
            }
            if($Retry){$claim.RetryOf=@(@{EntryId=$Id;PriorIntentHash=$Retry})}
            $request=Convert-Fast6e2ClaimRequest $claim $fixtureContext
            $wire=Get-Fast6e2Wire $request
            $claim | Add-Member NoteProperty RequestSha256 $request.RequestSha256
            $claim | Add-Member NoteProperty WriterSha256 (Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($wire)))
            $intent=Write-IndexFixture $paths.Intent $claim
            [IO.File]::WriteAllText($paths.Guard,'guard')
            $hash=''
            if(-not $Recovered){
                $result=Write-IndexFixture $paths.Return @{Schema='OPA.Fast6d3.Return.1';ProviderHResult=0;MoveInvocations=1;IntentHash=$intent.Hash}
                $hash=$result.Hash
            }
            if($Pending){return}
            if($BadReturn){$hash='0'*64}
            if($Disposition -ne 'MovedObserved'){$Archive=''}
            $obs=@{
                MovedObserved=[int]($Disposition -eq 'MovedObserved');NotMovedObserved=[int]($Disposition -eq 'NotMovedObserved')
                Unknown=[int]($Disposition -eq 'Unknown');SourceRowsAfter=1;DestinationRowsAfter=1
                Rows=@(@{EntryId=$Id;SearchKey=$Key;ArchiveEntryId=$Archive;Disposition=$Disposition})
            }
            Write-IndexFixture $paths.Receipt @{
                Schema='OPA.Fast6d3.Receipt.1';IntentHash=$intent.Hash;ReturnHash=$hash
                ObservationSource='IndependentProcess';Observation=$obs;Utc=$when.AddSeconds(1).ToString('o')
            }
        }
        function Get-IndexBatch($Ledger,[datetimeoffset]$At,[string[]]$Pairs){
            $keys=@{}
            $items=@(foreach($pair in $Pairs){
                $id,$key=$pair.Split('/')
                $keys[$key]=1
                [pscustomobject]@{EntryID=$id;SearchKey=$key;SizeBytes=20;ArchiveDate=$epoch.Date.AddMinutes($keys.Count)}
            })
            Select-OPAFast6e2bBatch @{Older=$items;KeyCounts=$keys} 1 @{Index=$Ledger;AsOf=$At}
        }
    }
    BeforeEach {
        $flags=@{Change=$false}
        $epoch=[datetimeoffset]::new(2026,1,1,0,0,0,[timespan]::Zero)
        $firstId=('A'*64)+'10000000'
        $firstKey=('B'*64)+'10000000'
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
    }
    AfterEach {
        if(Test-Path -LiteralPath $lock){[IO.File]::SetAttributes($lock,[IO.FileAttributes]::Normal)}
    }
    It 'reuses one replay across five real pipe requests and backfills a filtered first row' {
        $saved=New-IndexFixtureGroup
        $safePath=Join-Path $dir 'DuplicateIndex.jsonl'
        $busy=[IO.File]::Open($safePath,'Create','ReadWrite','None')
        try{$r=Invoke-IndexFixture}finally{$busy.Dispose()}
        $r.Reason | Should -Be 'FiveMatchingIndexedPlans'
        $r.Status | Should -Be 'FixtureCompleted'
        $r.IndexLoads | Should -Be 1
        $r.IndexedIds | Should -Be 1
        $r.IndexedArchiveIds | Should -Be 1
        $r.RetryRecords | Should -Be 0
        $r.ReaderProcesses | Should -Be 1
        $r.PlansCompleted | Should -Be 5
        $r.SafeHistoryRead | Should -BeFalse
        $r.WriterPermit | Should -BeFalse
        $r.JournalWrites | Should -Be 0
        $r.MoveInvocations | Should -Be 0
        foreach($p in $r.Samples){
            $p.MovedExcluded | Should -Be 1
            $p.Eligible | Should -Be 598
            $p.Planned | Should -Be 500
        }
        (ConvertTo-Json $r -Depth 8) | Should -Not -Match 'demo\.pst|EntryId|A{64}10000000|IntentHash|ArchiveEntry'
        (Read-Fast5Record (Join-Path $journal 'G0001.receipt.json')).Hash | Should -Be $saved.Hash
        [IO.File]::ReadAllText($lock) | Should -Be 'lock'
    }
    It 'does not publish a pending group or launch a reader' {
        New-IndexFixtureGroup -Pending
        $r=Invoke-IndexFixture
        $r.Status | Should -Be 'RecoveryRequired'
        $r.Pending | Should -BeTrue
        $r.IndexedIds | Should -Be 0
        $r.ReaderProcesses | Should -Be 0
    }
    It 'adds only the next settled group and reconstructs identical state on restart' {
        $one=New-IndexFixtureGroup -Disposition NotMovedObserved
        $index=Read-Fast6e2Ledger $journal $owner -Compact
        $index.Last.Count | Should -Be 1
        $two=New-IndexFixtureGroup -Number 2 -Previous $one.Hash -Retry $one.Record.IntentHash -Recovered
        $busy=[IO.File]::Open((Join-Path $journal 'G0001.intent.json'),'Open','Read','None')
        try{Add-Fast6e2LedgerGroup $index $owner $journal}finally{$busy.Dispose()}
        $rebuilt=Read-Fast6e2Ledger $journal $owner -Compact
        foreach($view in @($index,$rebuilt)){
            $view.Sequence | Should -Be 2
            $view.Ids.Count | Should -Be 1
            $view.Last.Count | Should -Be 0
            $view.Moved | Should -Be 1
            $view.NotMoved | Should -Be 1
            $view.PreviousHash | Should -Be $two.Hash
            $view.ArchiveIds.ContainsKey('0201|CF') | Should -BeTrue
        }
    }
    It 'respects the exact cooldown boundary and fills the next eligible slot' {
        $null=New-IndexFixtureGroup -Id AA -Key BB -Disposition NotMovedObserved
        $index=Read-Fast6e2Ledger $journal $owner -Compact
        $due=$index.Last['AA'].Time.AddMinutes(30)
        $before=Get-IndexBatch $index ($due.AddTicks(-1)) @('AA/BB','CC/DD')
        $before.RetryCooldown | Should -Be 1
        $before.Candidates[0].EntryID | Should -Be CC
        $after=Get-IndexBatch $index $due @('AA/BB','CC/DD')
        $after.RetryDue | Should -Be 1
        $after.Candidates[0].EntryID | Should -Be AA
    }
    It 'keeps collisions separate from confirmed moves and continues selection' {
        $null=New-IndexFixtureGroup -Id AA -Key BB
        $index=Read-Fast6e2Ledger $journal $owner -Compact
        $s=Get-IndexBatch $index $epoch @('AA/EF','FE/BB','CC/DD')
        $s.IdentityConflicts | Should -Be 2
        $s.MovedExcluded | Should -Be 0
        $s.Candidates[0].EntryID | Should -Be CC
    }
    It 'rejects a mismatched return hash and invalidates the index' {
        $index=Read-Fast6e2Ledger $journal $owner -Compact
        $null=New-IndexFixtureGroup -BadReturn
        {Add-Fast6e2LedgerGroup $index $owner $journal} | Should -Throw '*ReceiptScope*'
        $index.Invalid | Should -BeTrue
        $index.Ids.Count | Should -Be 0
        {Get-IndexBatch $index $epoch @('AA/BB')} | Should -Throw '*IndexNotReady*'
    }
    It 'rejects unknown outcomes' {
        $null=New-IndexFixtureGroup -Disposition Unknown
        {Read-Fast6e2Ledger $journal $owner -Compact} | Should -Throw '*UnresolvedReceipt*'
    }
    It 'rejects reuse of a destination identity across groups' {
        $one=New-IndexFixtureGroup
        $null=New-IndexFixtureGroup -Number 2 -Previous $one.Hash -Id AA -Key BB
        {Read-Fast6e2Ledger $journal $owner -Compact} | Should -Throw '*DuplicateArchiveIdentity*'
    }
    It 'rejects another intent after a confirmed move' {
        $one=New-IndexFixtureGroup
        $null=New-IndexFixtureGroup -Number 2 -Previous $one.Hash -Retry $one.Record.IntentHash
        {Read-Fast6e2Ledger $journal $owner -Compact} | Should -Throw '*DuplicateClaim*'
    }
    It 'refuses a broken chain' {
        $null=New-IndexFixtureGroup -Previous ('B'*64)
        (Invoke-IndexFixture).Reason | Should -Be 'Fast6e2Chain'
    }
    It 'requires the enrolled fence and releases all leases after failure' {
        [IO.File]::SetAttributes($lock,[IO.FileAttributes]::Normal)
        (Invoke-IndexFixture).Reason | Should -Be 'Fast6e1SharedLeaseRequired'
        $lease=Open-Fast6e1LiveLease $src
        Close-Fast6e1LiveLease $lease
    }
    It 'blocks mismatched ownership before scanning' {
        $fixtureContext.Root='FF'
        (Invoke-IndexFixture).Reason | Should -Be 'Fast6e2OwnerIdentity'
    }
    It 'does not silently ignore an existing transaction layout without FastHistory' {
        Remove-Item -LiteralPath $journal -Recurse -Force
        (Invoke-IndexFixture).Reason | Should -Be 'HistoryPresent'
    }
    It 'detects journal drift during the series' {
        $flags.Change=$true
        $r=Invoke-IndexFixture
        $r.Status | Should -Be Blocked
        $r.Reason | Should -Be 'IndexHistoryChanged'
    }
    It 'supports a clean empty index without creating files' {
        [IO.File]::SetAttributes($lock,[IO.FileAttributes]::Normal)
        Remove-Item -LiteralPath $dir -Recurse -Force
        $r=Invoke-IndexFixture
        $r.Reason | Should -Be 'FiveMatchingIndexedPlans'
        $r.Layout | Should -Be Clean
        $r.IndexLoads | Should -Be 0
        $r.Samples[0].Eligible | Should -Be 599
        Test-Path -LiteralPath $dir | Should -BeFalse
    }
}
