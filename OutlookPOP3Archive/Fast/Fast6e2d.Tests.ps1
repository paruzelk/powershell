#requires -Version 5.1
Describe 'FAST6e2d original proof import and standalone reuse' {
    BeforeAll {
        $package=$env:OPA_FAST6E2B_PACKAGE
        foreach($file in @('Fast6e2bRuntime','Fast6e2bStandalone','Fast6e2b2Host','Fast6e2cRuntime','Fast6e2cIndex','Fast6e2dImport')){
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
        function Invoke-ImportTest([switch]$Import){
            Set-StrictMode -Version Latest
            $ErrorActionPreference='Stop'
            Invoke-OPAFast6e2cIndex $src Test $true ([datetime]'2026-10-01') 500 25 -Fixture -UseSafeIndex -ImportSafeHistory:$Import
        }
        function New-RecordedFixture {
            $d=$dir
            $id='20261209-101010-abcd1234'
            $archive=Join-Path $rootDir 'demo.Archive-2025.pst'
            function Write-Text([string]$Path,[string]$Text){[IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))}
            function Json($Object){ConvertTo-Json -InputObject $Object -Compress -Depth 12}
            function New-Row([string]$ArchiveId='B1',[string]$Source=$src){
                [ordered]@{SourceEntryId=$firstId;SourcePst=$Source;TransactionId=$id;ArchiveEntryId=$ArchiveId;ArchivePst=$archive;TargetFolderPath='\Archive\2025';SourceFolderPath='\Inbox';ArchiveGrouping='YearQuarter'}
            }
            function Index([string]$Directory,$Rows){
                $lines=@(foreach($row in $Rows){Json $row})
                Write-Text (Join-Path $Directory 'DuplicateIndex.jsonl') (($lines -join [string][char]10)+[char]10)
            }
                $w=[ordered]@{Schema='2.6.5-ARCH2b.MailSemanticWitness.1';ItemClass=43}
                foreach($key in @('InternetMessageIdSha256','SubjectSha256','SenderSha256','ToSha256','CcSha256','BccSha256','OrderedRecipientDigestSha256','BodySha256','HtmlBodySha256','CategoriesSha256')){$w[$key]='a'*64}
                foreach($key in @('BodyUtf16Length','HtmlBodyUtf16Length','RecipientCount','AttachmentCount','ReceivedUtcTicks','SentUtcTicks','MailItemSizeDiagnosticBytes')){$w[$key]=0}
                $w.UnRead=$false;$w.Attachments=@()
                $plan=[ordered]@{EntryId=$firstId;SourceFolderPath='\Inbox';InternetMessageId='fixture';Subject='fixture';Sender='fixture';Size=1;ArchiveDate='2020-01-01T00:00:00'}
                $cp=[ordered]@{TransactionId=$id;SourcePst=$src;SchemaVersion='2.5.4';Status='Completed';Verified=1;Executed=1;Planned=1;Limit=500;PlannedItems=@($plan);Skipped=0;SkippedEntryIds=@();SkippedItems=@()}
                Write-Text (Join-Path $d ($id+'.json')) (Json $cp)
                $steps=@(
                    [ordered]@{Step='ARCH4 Batch Started';EntryId=''},
                    [ordered]@{Step='Candidates';EntryId=''},
                    [ordered]@{Step='Move Started';EntryId=$firstId;SourceFolderPath='\Inbox';ArchivePst=$archive;TargetFolderPath='\Archive\2025';SourceSemanticWitness=$w;ReceivedTime='2020-01-01T00:00:00'},
                    [ordered]@{Step='ARCH4 Move Returned';EntryId=$firstId;SourceFolderPath='\Inbox';ArchivePst=$archive;TargetFolderPath='\Archive\2025';ArchiveEntryId='B1'},
                    [ordered]@{Step='ARCH4 Awaiting Restart';EntryId=''},
                    [ordered]@{Step='ARCH4 Batch Verified';EntryId=''}
                )
                Write-Text (Join-Path $d ($id+'.steps.jsonl')) ((@($steps | ForEach-Object {Json $_}) -join [string][char]10)+[char]10)
                . (Join-Path $package 'Fast1OriginalProofReaders.ps1')
                $opLines=@(foreach($seq in 1..2){
                    $event=[ordered]@{SchemaVersion='1.0';TransactionId=$id;OperationId=$firstId;OperationKind='MailMove';Sequence=$seq;Phase=$(if($seq -eq 1){'Intent'}else{'Reconciled'});SourceEntryId=$firstId;ArchiveEntryId=$(if($seq -eq 1){''}else{'B1'});SourceStoreId='0101';ArchivePst=$archive;SourceFolderPath='\Inbox';TargetFolderPath='\Archive\2025'}
                    $bytes=[Text.Encoding]::UTF8.GetBytes((Json $event))
                    Json ([ordered]@{V=1;Payload=[Convert]::ToBase64String($bytes);Sha256=(Get-OPAOperationJournalSha256 -Bytes $bytes)})
                })
                $opFile=Join-Path $d ($id+'.arch4.operations.jsonl')
                Write-Text $opFile (($opLines -join [string][char]10)+[char]10)
                Index $d @((New-Row))
        }
        function Get-ImportedBatch([string[]]$Ids,[datetimeoffset]$AsOf){
            $keys=@{}
            $rows=@(foreach($id in $Ids){
                $key='FF'+$id
                $keys[$key]=1
                [pscustomobject]@{EntryID=$id;SearchKey=$key;SizeBytes=10;ArchiveDate=[datetime]'2020-01-01'}
            })
            Select-OPAFast6e2bBatch @{Older=$rows;KeyCounts=$keys} 1 @{Safe=$legacy;Index=$fastIndex;AsOf=$AsOf}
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
        $cache=$src+'.opa-fast-v1.bin'
        New-RecordedFixture
        $lease=Open-Fast6e1LiveLease $src -Enrolled
        try{
            $lease | Add-Member NoteProperty Fast6e2Directory $journal
            $digest=Get-Fast6e1SnapshotHash (Get-Fast6e1HistorySnapshot $lease $src $dir)
        }finally{Close-Fast6e1LiveLease $lease}
        $owner=Write-IndexFixture (Join-Path $journal 'owner.json') @{
            Schema='OPA.Fast6e2.Owner.1';Source=$src;Store=$fixtureContext.Store;Root=$fixtureContext.Root;ProfileHex=$fixtureContext.ProfileHex;HistoryDigest=$digest
        }
        $fastIndex=New-Fast6e2LedgerState $owner $true
        $legacy=@{Moved=@{AA='0/EF'};Held=@{BB=$true};Threat=@{CC=$true};Deferred=@{AA=1;BB=1;CC=1;DD=0;EE=$epoch.UtcDateTime.Ticks}}
    }
    AfterEach {
        if(Test-Path -LiteralPath $lock){[IO.File]::SetAttributes($lock,[IO.FileAttributes]::Normal)}
    }
    It 'replays a Safe proof, then reuses the protected cache with the journal locked' {
        $r=Invoke-ImportTest -Import
        $r | Format-List -Property Status,Reason,Stage,ProofReplayStatus,SafeProofReason | Out-Host
        $r.ProofReplayStatus | Should -Be 'RecordedProofMatched'
        $r.Reason | Should -Be 'FiveMatchingImportedPlans'
        $r.SafeIndexMode | Should -Be Import
        $r.SafeMoved | Should -Be 1
        $r.CacheWrites | Should -Be 1
        $r.SafeHistoryRead | Should -BeTrue
        $r.SafeHistoryImported | Should -BeTrue
        $r.SafeArchivePaths | Should -Be 1
        $r.SafeIndexBytes | Should -BeGreaterThan 0
        $r.SafeScans | Should -Be 0
        $r.WriterPermit | Should -BeFalse
        $r.JournalWrites | Should -Be 0
        $r.MoveInvocations | Should -Be 0
        $busy=[IO.File]::Open((Join-Path $dir 'DuplicateIndex.jsonl'),'Open','Read','None')
        try{$next=Invoke-ImportTest}finally{$busy.Dispose()}
        $next.Reason | Should -Be 'FiveMatchingImportedPlans'
        $next.SafeIndexMode | Should -Be Reuse
        $next.SafeHistoryRead | Should -BeFalse
        $next.SafeHistoryImported | Should -BeFalse
        $next.ProofReplayStatus | Should -Be NotRun
        $next.SafeIndexDigest | Should -Be $r.SafeIndexDigest
        $next.CacheWrites | Should -Be 0
        $next.SafeCheckpoints | Should -Be 1
        foreach($p in @($r.Samples)+@($next.Samples)){
            $p.SafeMovedExcluded | Should -Be 1
            $p.SafeExcluded | Should -Be 1
            $p.Planned | Should -Be 500
            $p.Eligible | Should -Be 598
        }
        (ConvertTo-Json $next -Depth 8) | Should -Not -Match 'demo\.pst|A{64}10000000|EntryId|Subject'
        [IO.File]::ReadAllText($lock) | Should -Be 'lock'
    }
    It 'requires an explicit import before creating a cache' {
        (Invoke-ImportTest).Reason | Should -Be SafeImportRequired
        Test-Path -LiteralPath $cache | Should -BeFalse
    }
    It 'rejects an unsupported entry without publishing anything' {
        [IO.File]::WriteAllText((Join-Path $dir 'unknown.dat'),'x')
        (Invoke-ImportTest -Import).Reason | Should -Be SafeReplayRejected
        Test-Path -LiteralPath $cache | Should -BeFalse
    }
    It 'rejects broken original proof even when the duplicate index still exists' {
        [IO.File]::WriteAllText((Join-Path $dir '20261209-101010-abcd1234.arch4.operations.jsonl'),'{}')
        (Invoke-ImportTest -Import).Reason | Should -Be SafeReplayRejected
        Test-Path -LiteralPath $cache | Should -BeFalse
    }
    It 'rejects valid proof which differs from the enrolled digest' {
        [IO.File]::WriteAllText((Join-Path $dir 'DuplicateIndex.ARCH8e4b.cache.bin'),'x')
        (Invoke-ImportTest -Import).Reason | Should -Be SafeDigestMismatch
        Test-Path -LiteralPath $cache | Should -BeFalse
    }
    It 'does not overwrite a damaged cache even on explicit import' {
        [IO.File]::WriteAllText($cache,'broken')
        (Invoke-ImportTest -Import).Reason | Should -Be SafeIndexProtection
        [IO.File]::ReadAllText($cache) | Should -Be 'broken'
    }
    It 'round trips overlaps and times and rejects drift, changed owner or corruption' {
        Add-Type -AssemblyName System.Security
        $data=@{Moved=@('AA');Records=@{AA=@{SourcePst=$src;ArchivePst=$src+'.archive';ArchiveEntryId='AB'}}
                Deferred=@('AA','BB','DD','EE');Held=@('BB');Threat=@('CC');RetryTicks=@{AA=1;EE=$epoch.UtcDateTime.Ticks}}
        $bytes=ConvertTo-OPAFast6e2dBytes $data $owner 'stamp' 1
        [IO.File]::WriteAllBytes($cache,$bytes)
        $loaded=Read-OPAFast6e2dCache $cache $owner 'stamp'
        $loaded.Exclusions | Should -Be 5
        $loaded.Deferred['DD'] | Should -Be 0
        $loaded.Deferred['EE'] | Should -Be $epoch.UtcDateTime.Ticks
        $loaded.Moved['AA'] | Should -Be '0/AB'
        $loaded.Held.Count | Should -Be 1
        $loaded.Threat.Count | Should -Be 1
        {Read-OPAFast6e2dCache $cache $owner 'other'} | Should -Throw '*SafeInventoryChanged*'
        {Read-OPAFast6e2dCache $cache @{Hash='different'} 'stamp'} | Should -Throw '*SafeIndexProtection*'
        $bytes[100]=$bytes[100] -bxor 1
        [IO.File]::WriteAllBytes($cache,$bytes)
        {Read-OPAFast6e2dCache $cache $owner 'stamp'} | Should -Throw '*SafeIndexProtection*'
    }
    It 'prioritizes ordinary mail over due retries and skips terminal overlaps' {
        $s=Get-ImportedBatch @('AA','BB','CC','DD','EE','FF') $epoch
        $s.Candidates[0].EntryID | Should -Be FF
        $s.SafeMovedExcluded | Should -Be 1
        $s.SafeHeldExcluded | Should -Be 1
        $s.SafeThreatExcluded | Should -Be 1
        $s.SafeDeferredExcluded | Should -Be 2
        $s.SafeRetryCandidates | Should -Be 1
        $s.SelectionPhase | Should -Be Ordinary
    }
    It 'recomputes eligibility at the exact UTC boundary after ordinary exhaustion' {
        (Get-ImportedBatch @('DD','EE') ($epoch.AddTicks(-1))).SelectionPhase | Should -Be None
        $s=Get-ImportedBatch @('AA','BB','CC','DD','EE') $epoch
        $s.SelectionPhase | Should -Be Retry
        $s.SafeExcluded | Should -Be 4
        $s.Candidates[0].EntryID | Should -Be EE
    }
    It 'never revives a Safe retry already moved by Fast' {
        $fastIndex.Ids['EE']='FFEE'
        $fastIndex.Keys['FFEE']=$true
        (Get-ImportedBatch @('EE') $epoch).Eligible | Should -Be 0
    }
    It 'blocks pending before import' {
        [IO.File]::WriteAllText((Join-Path $dir 'Fast.pending'),'x')
        (Invoke-ImportTest -Import).Reason | Should -Be Fast6e2PendingConflict
        Test-Path -LiteralPath $cache | Should -BeFalse
    }
    It 'leaves clean standalone operation independent of Safe and creates nothing' {
        [IO.File]::SetAttributes($lock,[IO.FileAttributes]::Normal)
        Remove-Item -LiteralPath $dir -Recurse -Force
        $r=Invoke-ImportTest
        $r.Reason | Should -Be FiveMatchingIndexedPlans
        $r.SafeIndexMode | Should -Be Clean
        $r.SafeHistoryRead | Should -BeFalse
        $r.CacheWrites | Should -Be 0
        Test-Path -LiteralPath $cache | Should -BeFalse
    }
}
