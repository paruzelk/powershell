#requires -Version 5.1
BeforeAll {
    $script:root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    . (Join-Path $script:root 'Core/Version.ps1')
    . (Join-Path $script:root 'Core/Runtime/JsonSupport.ps1')
    . (Join-Path $script:root 'Core/Runtime/ComManager.ps1')
    . (Join-Path $script:root 'Core/Archive/SystemFolders.ps1')
    . (Join-Path $script:root 'Core/Archive/ArchiveSelector.ps1')
    . (Join-Path $script:root 'Core/Archive/ArchiveGrouping.ps1')
    . (Join-Path $script:root 'Core/Archive/ArchiveTransaction.ps1')
    . (Join-Path $script:root 'Core/Archive/DuplicateIndex.ps1')
    . (Join-Path $script:root 'Core/Archive/ARCH2bSemanticWitness.ps1')
    . (Join-Path $script:root 'Core/Archive/MailMover.ps1')
    . (Join-Path $script:root 'Core/Archive/ArchiveVerifier.ps1')
    . (Join-Path $script:root 'Core/Archive/ARCH4Batch.ps1')
    . (Join-Path $script:root 'Core/Archive/ARCH6Orchestration.ps1')
    . (Join-Path $script:root 'Core/Archive/ARCH7dSupervisor.ps1')
    . (Join-Path $script:root 'Core/Archive/ARCH7eAuto.ps1')
    # ARCH7b1: the production folder adapter lives in the main entrypoint,
    # not a dot-sourceable module. Load exactly its declaration (never execute
    # the CLI, discovery, or a real COM operation) so Pester can mock it.
    $tokens=$null;$parseErrors=$null
    $mainAst=[System.Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $script:root 'OutlookPOP3Archive.ps1'),[ref]$tokens,[ref]$parseErrors)
    if(@($parseErrors).Count -ne 0){throw 'ARCH7b1 main entrypoint syntax invalid.'}
    $folderAdapter=@($mainAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -ceq 'Get-OPAPop3SourceFolders'
    },$false))
    if($folderAdapter.Count -ne 1){throw 'ARCH7b1 exact original folder adapter definition required.'}
    . ([scriptblock]::Create($folderAdapter[0].Extent.Text))
    $script:sourceFolder='\\Fake POP3\Inbox'
    $script:targetFolder='\\Fake Archive\2020\Inbox'
    function New-ARCH4Fixture {
        param([int]$Count=3,[int]$Returned=$Count)
        $dir=Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($dir)
        $source=Join-Path $dir 'fake.pst';$archive=Join-Path $dir 'fake.Archive-2020.pst'
        $tx=New-OPAArchiveTransaction -SourcePst $source -ArchivePst '' -Limit $Count -ArchiveGrouping Year -AccountEmail 'fake@invalid' -DurabilityMode Safe
        $plan=New-Object 'System.Collections.Generic.List[object]'
        $steps=New-Object 'System.Collections.Generic.List[object]'
        $events=New-Object 'System.Collections.Generic.List[object]'
        for($i=1;$i -le $Count;$i++){
            $id='S'+$i
            $p=[pscustomobject]@{EntryId=$id;Subject='Fake';Sender='';InternetMessageId='';Size=100;SourceFolderPath=$script:sourceFolder;ReceivedTime='2020-01-01T00:00:00'}
            [void]$plan.Add($p)
            if($i -gt $Returned){continue}
            [void]$steps.Add([pscustomobject]@{Step='Move Started';EntryId=$id;SourceFolderPath=$script:sourceFolder;TargetFolderPath=$script:targetFolder;ArchivePst=$archive;ReceivedTime=$p.ReceivedTime;SourceSemanticWitness=[pscustomobject]@{Synthetic=$true}})
            [void]$steps.Add([pscustomobject]@{Step='ARCH4 Move Returned';EntryId=$id;ArchiveEntryId=('A'+$i);SourceFolderPath=$script:sourceFolder;TargetFolderPath=$script:targetFolder;ArchivePst=$archive;ReceivedTime=$p.ReceivedTime})
            [void]$events.Add([pscustomobject]@{Sequence=$i;TransactionId=$tx.TransactionId;OperationKind='MailMove';OperationId=$id;Phase='Intent';SourceEntryId=$id;SourceStoreId='STORE';SourceFolderPath=$script:sourceFolder;TargetFolderPath=$script:targetFolder;ArchivePst=$archive})
        }
        $tx.State.PlannedItems=@($plan.ToArray());$tx.State.Planned=$Count
        return [pscustomobject]@{Transaction=$tx;Steps=@($steps.ToArray());Events=@($events.ToArray());Archive=$archive}
    }
    function Save-ARCH4Fixture {
        param([object]$Fixture,[switch]$Interrupted)
        $tx=$Fixture.Transaction
        if($Interrupted){Save-OPAArchiveTransaction -Transaction $tx -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint}
        $prior=0
        Save-OPAArchiveTransaction -Transaction $tx -Status Planned -Step Candidates -WriteCheckpoint
        foreach($s in $Fixture.Steps){
            $params=@{Transaction=$tx;Status='Running';Step=$s.Step;EntryId=$s.EntryId;SourceFolderPath=$s.SourceFolderPath;TargetFolderPath=$s.TargetFolderPath;ArchivePst=$s.ArchivePst;ReceivedTime=[datetime]$s.ReceivedTime}
            if($s.Step -eq 'Move Started'){
                $params.SemanticWitness=$s.SourceSemanticWitness
                if($Interrupted){$tx.State.Executed=$prior;$params.WriteCheckpoint=$true;$prior++}
            }elseif($s.Step -ceq 'Skipped'){$params.Message=$s.Message}
            else{$params.ArchiveEntryId=$s.ArchiveEntryId}
            Save-OPAArchiveTransaction @params
        }
        foreach($e in $Fixture.Events){
            [void](Write-OPAOperationJournalEvent -Path (Get-OPAARCH4OperationPath -Transaction $tx) -TransactionId $tx.TransactionId -OperationId $e.OperationId -Sequence $e.Sequence -Phase Intent -SourceEntryId $e.SourceEntryId -SourceStoreId $e.SourceStoreId -SourceFolderPath $e.SourceFolderPath -TargetFolderPath $e.TargetFolderPath -ArchivePst $e.ArchivePst)
        }
        Sync-OPAStepJournalStreams
        if(-not $Interrupted){Save-OPAArchiveTransaction -Transaction $tx -Status Running -Step 'ARCH4 Awaiting Restart' -WriteCheckpoint}
    }
    function New-ARCH4Verification {
        param([int]$Count)
        return [pscustomobject]@{Verified=$true;EntryIdsVerified=$true;SemanticWitnessRequired=$true;AllRequiredOriginalSemanticWitnessesPresent=$true;ExpectedMoved=$Count;ExpectedEntryIdsChecked=$Count;MissingEntryIds=@();WarningEntryIds=@()}
    }
}
Describe 'ARCH4 controlled original batch development integration' {
BeforeEach {
    $global:OPADurabilityMode='Safe'
    Mock Test-OPA265ARCH2bWitnessSchema {$true}
}
AfterEach {
    Close-OPADuplicateJournalStreams
    Close-OPAStepJournalStreams
}
Describe 'ARCH4 general batch receipt/reconciliation contract' {
    It 'accepts 100 durable returned messages, no historical GUID or physical size' {
        $f=New-ARCH4Fixture -Count 100
        $s=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE
        $s.Returned | Should -Be 100
        $s.Reconciled | Should -Be 0
    }
    It 'accepts 500 durable returned messages without a fixed total Inbox count' {
        $f=New-ARCH4Fixture -Count 500
        $s=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE
        $s.Rows.Count | Should -Be 500
    }
    It 'allows safe non-attempted items and preserves the planned batch size' {
        $f=New-ARCH4Fixture -Count 100 -Returned 98
        $s=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE
        $s.Planned | Should -Be 100
        $s.Returned | Should -Be 98
    }
    It 'rejects missing provider return after durable claim' {
        $f=New-ARCH4Fixture
        {Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps @($f.Steps | Select-Object -First 5) -Events $f.Events -SourceStoreId STORE} | Should -Throw
    }
    It 'rejects duplicate claim before any reconciliation' {
        $f=New-ARCH4Fixture
        {Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps ($f.Steps+@($f.Steps[0])) -Events $f.Events -SourceStoreId STORE} | Should -Throw
    }
    It 'rejects missing operation Intent even with three returned receipts' {
        $f=New-ARCH4Fixture
        {Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events @($f.Events | Select-Object -First 2) -SourceStoreId STORE} | Should -Throw
    }
    It 'rejects changed archive folder between claim and return' {
        $f=New-ARCH4Fixture
        $f.Steps[1].TargetFolderPath='wrong'
        {Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE} | Should -Throw
    }
    It 'rejects duplicate archive EntryID' {
        $f=New-ARCH4Fixture
        $f.Steps[3].ArchiveEntryId=$f.Steps[1].ArchiveEntryId
        {Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE} | Should -Throw
    }
    It 'rejects explicit indeterminate Move even when other receipts exist' {
        $f=New-ARCH4Fixture
        {Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps ($f.Steps+@([pscustomobject]@{Step='Move Indeterminate';EntryId='S3'})) -Events $f.Events -SourceStoreId STORE} | Should -Throw
    }
    It 'does not accept a torn step journal' {
        $p=Join-Path $TestDrive 'torn.jsonl'
        [IO.File]::WriteAllText($p,'{"Step":"Move Started"}')
        {Read-OPAARCH4StepRecords -Path $p} | Should -Throw
    }
    It 'does not overwrite an existing pending batch marker' {
        $p=Join-Path $TestDrive 'existing.pending'
        Write-OPAARCH4Pending -Path $p -Record @{TransactionId='one'}
        {Write-OPAARCH4Pending -Path $p -Record @{TransactionId='two'}} | Should -Throw
        (ConvertFrom-Json ([IO.File]::ReadAllText($p))).TransactionId | Should -BeExactly 'one'
    }
    It 'fails before any Reconciled or index append when original verifier fails' {
        $f=New-ARCH4Fixture
        $s=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 3
        $v.Verified=$false
        Mock Write-OPAOperationJournalEvent {throw 'unexpected write'}
        Mock Add-OPADuplicateEntry {throw 'unexpected write'}
        {Complete-OPAARCH4VerifiedBatch -Transaction $f.Transaction -State $s -Verification $v -SourceStoreId STORE} | Should -Throw
        Should -Invoke Write-OPAOperationJournalEvent -Exactly -Times 0
        Should -Invoke Add-OPADuplicateEntry -Exactly -Times 0
    }
    It 'rejects a stale archived EntryID warning rather than indexing the wrong ID' {
        $f=New-ARCH4Fixture
        $s=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 3
        $v.WarningEntryIds=@('STALE_ARCHIVE_ENTRYID_VERIFIED_BY_FINGERPRINT:S1')
        {Complete-OPAARCH4VerifiedBatch -Transaction $f.Transaction -State $s -Verification $v -SourceStoreId STORE} | Should -Throw
    }
    It 'writes and reads original Reconciled and DuplicateIndex only after full verifier success, idempotently' {
        $f=New-ARCH4Fixture
        Save-ARCH4Fixture -Fixture $f
        $s=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $s.Reconciled | Should -Be 0
        $v=New-ARCH4Verification -Count 3
        $result=Complete-OPAARCH4VerifiedBatch -Transaction $f.Transaction -State $s -Verification $v -SourceStoreId STORE
        $result.Indexed | Should -Be 3
        $result.Reconciled | Should -Be 3
        $s2=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $s2.Reconciled | Should -Be 3
        $hash=(Get-FileHash -LiteralPath (Get-OPADuplicateIndexJournalPath -ArchivePst $f.Archive)).Hash
        $r2=Complete-OPAARCH4VerifiedBatch -Transaction $f.Transaction -State $s2 -Verification $v -SourceStoreId STORE
        $r2.Indexed | Should -Be 3
        (Get-FileHash -LiteralPath (Get-OPADuplicateIndexJournalPath -ArchivePst $f.Archive)).Hash | Should -BeExactly $hash
    }
    It 'recovers a partially committed journal and index without repeating provider Move' {
        $f=New-ARCH4Fixture
        Save-ARCH4Fixture -Fixture $f
        $tx=$f.Transaction;$r=$f.Events[0]
        [void](Write-OPAOperationJournalEvent -Path (Get-OPAARCH4OperationPath -Transaction $tx) -TransactionId $tx.TransactionId -OperationId S1 -Sequence 4 -Phase Reconciled -SourceEntryId S1 -ArchiveEntryId A1 -ArchivePst $f.Archive -SourceStoreId STORE -SourceFolderPath $r.SourceFolderPath -TargetFolderPath $r.TargetFolderPath)
        $idx=Import-OPADuplicateIndex -ArchivePst $f.Archive
        Add-OPADuplicateEntry -Index $idx -SourceEntryId S1 -ArchiveEntryId A1 -ArchivePst $f.Archive -SourcePst $tx.State.SourcePst -SourceFolderPath $r.SourceFolderPath -TargetFolderPath $r.TargetFolderPath -TransactionId $tx.TransactionId
        Close-OPADuplicateJournalStreams
        $s=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        $s.Reconciled | Should -Be 1
        $result=Complete-OPAARCH4VerifiedBatch -Transaction $tx -State $s -Verification (New-ARCH4Verification -Count 3) -SourceStoreId STORE
        $result.Reconciled | Should -Be 3
        (Import-OPADuplicateIndex -ArchivePst $f.Archive).Entries.Count | Should -Be 3
    }
    It 'blocks conflicting existing shared index mapping before journal mutation' {
        $f=New-ARCH4Fixture
        Save-ARCH4Fixture -Fixture $f
        $idx=Import-OPADuplicateIndex -ArchivePst $f.Archive
        Add-OPADuplicateEntry -Index $idx -SourceEntryId S1 -ArchiveEntryId WRONG -ArchivePst $f.Archive -TransactionId other
        Close-OPADuplicateJournalStreams
        $s=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        {Complete-OPAARCH4VerifiedBatch -Transaction $f.Transaction -State $s -Verification (New-ARCH4Verification -Count 3) -SourceStoreId STORE} | Should -Throw
        (Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE).Reconciled | Should -Be 0
    }
}
Describe 'ARCH4 original MailMover integration without real Outlook' {
    It 'moves only selected batch, skips unavailable source and leaves index untouched until restart verification' {
        $f=New-ARCH4Fixture -Count 3
        $tx=$f.Transaction
        $script:fakeFolder=[pscustomobject]@{Name='Inbox';FolderPath=$script:sourceFolder;StoreID='STORE';EntryID='F1'}
        $script:fakeDest=[pscustomobject]@{Store=[pscustomobject]@{StoreID='ARCHIVE'};Folder=[pscustomobject]@{FolderPath=$script:targetFolder;StoreID='ARCHIVE'};Path=$f.Archive}
        $script:fakeCandidates=@(1..4 | ForEach-Object {
            [pscustomobject]@{EntryID=('S'+$_);ArchiveDate=[datetime]'2020-01-01';ReceivedTime=[datetime]'2020-01-01';SourceFolderPath=$script:sourceFolder;FolderName='Inbox';Subject='Fake';Sender='';InternetMessageId='';Size=100}
        })
        Mock Get-OPAArchiveCandidates {return $script:fakeCandidates}
        Mock Get-OPAArchivePstPartsOnDiskAll {return @()}
        Mock Get-OPAItemByEntryIdFromSourceFolder {
            if($EntryId -eq 'S2'){throw 'Unavailable before claim'}
            $item=[pscustomobject]@{EntryID=$EntryId;Class=43;Size=100}
            $item | Add-Member -MemberType ScriptMethod -Name Move -Value {param($Folder) return [pscustomobject]@{EntryID=('A'+$this.EntryID)}}
            return $item
        }
        Mock Assert-OPAARCH4Candidate {}
        Mock Assert-OPAARCH4Destination {}
        Mock Get-OPAArchiveDestination {return $script:fakeDest}
        Mock Get-OPA265ARCH2bMailSemanticWitness {return [pscustomobject]@{Synthetic=$true}}
        Mock Get-OPAArchivePstSizeBytes {return 1000}
        Mock Update-OPAArchivePstTelemetry {}
        Mock Add-OPADuplicateEntry {throw 'index must not be written before restart'}
        $n=Move-OPAItemsWithLimit -Namespace ([pscustomobject]@{Fake=$true}) -SourceFolders @($script:fakeFolder) -Transaction $tx -Limit 3 -ArchiveGrouping Year -ARCH4Batch
        $n | Should -Be 2
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        $state.Rows.Count | Should -Be 2
        $state.Rows.SourceEntryId | Should -Not -Contain S4
        $state.Reconciled | Should -Be 0
        Should -Invoke Add-OPADuplicateEntry -Exactly -Times 0
    }
}

Describe 'ARCH4 main command safety before discovery' {
    It 'main Archive WhatIf returns without source PST or Outlook changes' {
        $source=Join-Path $TestDrive 'not-created.pst'
        $r=& (Join-Path $script:root 'OutlookPOP3Archive.ps1') -Mode Archive -ProfileName Outlook -SourcePst $source -ConfirmTestArchive -Limit 100 -WhatIf
        $r.Status | Should -BeExactly 'NoOutlookOrPersistentWrites'
        Test-Path -LiteralPath $source | Should -BeFalse
    }
    It 'requires explicit test consent for the selected PST' {
        $source=Join-Path $TestDrive 'not-created.pst'
        {& (Join-Path $script:root 'OutlookPOP3Archive.ps1') -Mode Archive -ProfileName Outlook -SourcePst $source -Limit 100 -WhatIf} | Should -Throw
    }
    It 'does not allow an unbounded controlled test batch' {
        {& (Join-Path $script:root 'OutlookPOP3Archive.ps1') -Mode Archive -ProfileName Outlook -SourcePst (Join-Path $TestDrive 'test.pst') -ConfirmTestArchive -Limit 501 -WhatIf} | Should -Throw
    }
}

Describe 'ARCH5a zero-Move terminal completion' {
    It 'closes a real durable zero-claim transaction without writing a duplicate entry or operation event' {
        $f=New-ARCH4Fixture -Count 1 -Returned 0
        Save-ARCH4Fixture -Fixture $f
        $s=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $s.AwaitingRestart | Should -BeTrue
        Mock Add-OPADuplicateEntry {throw 'must never write index for zero returns'}
        Mock Write-OPAOperationJournalEvent {throw 'must never append reconciliation without Move'}
        $r=Complete-OPAARCH5aZeroMoveBatch -Transaction $f.Transaction -State $s -SourceStoreId STORE
        $r.Status | Should -BeExactly 'BatchCompletedNoMoves'
        $r.Verified | Should -Be 0
        $r.Indexed | Should -Be 0
        $r.RestartRequired | Should -BeFalse
        $f.Transaction.State.Status | Should -BeExactly 'Completed'
        Should -Invoke Add-OPADuplicateEntry -Exactly -Times 0
        Should -Invoke Write-OPAOperationJournalEvent -Exactly -Times 0
    }
    It 'refuses zero-return completion before durable selection termination' {
        $f=New-ARCH4Fixture -Count 1 -Returned 0
        $s=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps @() -Events @() -SourceStoreId STORE
        {Complete-OPAARCH5aZeroMoveBatch -Transaction $f.Transaction -State $s -SourceStoreId STORE} | Should -Throw '*durable finished selection*'
    }
    It 'refuses zero-Move completion when a claim exists' {
        $f=New-ARCH4Fixture -Count 1 -Returned 1
        {Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps @($f.Steps[0]) -Events $f.Events -SourceStoreId STORE} | Should -Throw '*unresolved claim*'
    }
}

Describe 'ARCH6f3c1 interrupted recovery with exact skip-free journal prefix' {
    It 'accepts 311 paired receipts of 500 while checkpoint lags by one' {
        $f=New-ARCH4Fixture -Count 500 -Returned 311
        $f.Transaction.State.Status='Running';$f.Transaction.State.Executed=310
        $steps=@([pscustomobject]@{Step='ARCH4 Batch Started'},[pscustomobject]@{Step='Candidates'})+@($f.Steps)
        $state=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $steps -Events $f.Events -SourceStoreId STORE
        $r=Assert-OPAARCH6InterruptedState -Transaction $f.Transaction -State $state -Steps $steps -ExpectedPlanned 500 -ExpectedReturned 311
        $r.Unprocessed | Should -Be 189
        $r.RecoveryMarkerPresent | Should -BeFalse
    }
    It 'rejects a different expected receipt count' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        Save-ARCH4Fixture -Fixture $f -Interrupted
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $f.Transaction))
        {Assert-OPAARCH6InterruptedState -Transaction $f.Transaction -State $state -Steps $steps -ExpectedPlanned 3 -ExpectedReturned 1} | Should -Throw '*counts or termination*'
    }
    It 'rejects previous skips and unknown suffix instead of classifying the unprocessed tail as deferred' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        Save-ARCH4Fixture -Fixture $f -Interrupted
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $f.Transaction))
        $f.Transaction.State.Skipped=1
        {Assert-OPAARCH6InterruptedState -Transaction $f.Transaction -State $state -Steps $steps -ExpectedPlanned 3 -ExpectedReturned 2} | Should -Throw '*skip-free*'
        $f.Transaction.State.Skipped=0
        {Assert-OPAARCH6InterruptedState -Transaction $f.Transaction -State $state -Steps ($steps+@([pscustomobject]@{Step='Skipped'})) -ExpectedPlanned 3 -ExpectedReturned 2} | Should -Throw '*suffix*'
    }
    It 'rejects a returned set that is not the ordered prefix of the original plan' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        Save-ARCH4Fixture -Fixture $f -Interrupted
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $f.Transaction))
        $plan=@($f.Transaction.State.PlannedItems)
        $f.Transaction.State.PlannedItems=@($plan[1],$plan[0],$plan[2])
        {Assert-OPAARCH6InterruptedState -Transaction $f.Transaction -State $state -Steps $steps -ExpectedPlanned 3 -ExpectedReturned 2} | Should -Throw '*exact planned prefix*'
    }
    It 'rejects a normally terminated partial selection in interrupted mode' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        Save-ARCH4Fixture -Fixture $f
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $f.Transaction))
        {Assert-OPAARCH6InterruptedState -Transaction $f.Transaction -State $state -Steps $steps -ExpectedPlanned 3 -ExpectedReturned 2} | Should -Throw '*counts or termination*'
    }
    It 'commits only the returned prefix after full verification and reads back idempotently' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        Save-ARCH4Fixture -Fixture $f -Interrupted
        $tx=Get-OPAArchiveTransaction -SourcePst $f.Transaction.State.SourcePst -TransactionId $f.Transaction.TransactionId
        $tx.State.Executed | Should -Be 1
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        Mock Move-OPAItemsWithLimit {throw 'never move on recovery'}
        $r=Complete-OPAARCH6InterruptedBatch -Transaction $tx -State $state -Verification (New-ARCH4Verification -Count 2) -SourceStoreId STORE -ExpectedPlanned 3 -ExpectedReturned 2
        $r.Status | Should -BeExactly 'InterruptedBatchRecovered'
        $r.Verified | Should -Be 2
        $r.Indexed | Should -Be 2
        $r.Unprocessed | Should -Be 1
        $r.Deferred | Should -Be 0
        $r.MoveInvocations | Should -Be 0
        $indexPath=Get-OPADuplicateIndexJournalPath -ArchivePst $f.Archive
        $hash=(Get-FileHash -LiteralPath $indexPath).Hash
        $s2=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        $r2=Complete-OPAARCH6InterruptedBatch -Transaction $tx -State $s2 -Verification (New-ARCH4Verification -Count 2) -SourceStoreId STORE -ExpectedPlanned 3 -ExpectedReturned 2
        $r2.Reconciled | Should -Be 2
        (Get-FileHash -LiteralPath $indexPath).Hash | Should -BeExactly $hash
        $idx=Import-OPADuplicateIndex -ArchivePst $f.Archive
        $idx.Entries.Count | Should -Be 2
        Test-OPADuplicateEntry -Index $idx -SourceEntryId S3 | Should -BeNullOrEmpty
        @((Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx)) | Where-Object {$_.Step -ceq 'ARCH6f3c1 Interrupted Batch Verified'}).Count | Should -Be 1
        Should -Invoke Move-OPAItemsWithLimit -Exactly -Times 0
    }
    It 'keeps journal and index unchanged if independent verifier fails' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        Save-ARCH4Fixture -Fixture $f -Interrupted
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 2
        $v.Verified=$false
        Mock Write-OPAOperationJournalEvent {throw 'unexpected append'}
        Mock Add-OPADuplicateEntry {throw 'unexpected index append'}
        {Complete-OPAARCH6InterruptedBatch -Transaction $f.Transaction -State $state -Verification $v -SourceStoreId STORE -ExpectedPlanned 3 -ExpectedReturned 2} | Should -Throw '*verification failed*'
        Should -Invoke Write-OPAOperationJournalEvent -Exactly -Times 0
        Should -Invoke Add-OPADuplicateEntry -Exactly -Times 0
    }
    It 'recovers a partially appended Reconciled prefix without reissuing Move' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        Save-ARCH4Fixture -Fixture $f -Interrupted
        $tx=$f.Transaction;$e=$f.Events[0]
        [void](Write-OPAOperationJournalEvent -Path (Get-OPAARCH4OperationPath -Transaction $tx) -TransactionId $tx.TransactionId -OperationId S1 -Sequence 3 -Phase Reconciled -SourceEntryId S1 -ArchiveEntryId A1 -ArchivePst $f.Archive -SourceStoreId STORE -SourceFolderPath $e.SourceFolderPath -TargetFolderPath $e.TargetFolderPath)
        $s=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        $s.Reconciled | Should -Be 1
        $r=Complete-OPAARCH6InterruptedBatch -Transaction $tx -State $s -Verification (New-ARCH4Verification -Count 2) -SourceStoreId STORE -ExpectedPlanned 3 -ExpectedReturned 2
        $r.Indexed | Should -Be 2
        $r.Unprocessed | Should -Be 1
    }
    It 'requires explicit interrupted transaction and counts before Outlook or writes' {
        $src=Join-Path $TestDrive 'not-created.pst'
        $id='20261125-135508-913b789a'
        $r=& (Join-Path $script:root 'Invoke-OPAArchiveBatches.ps1') -SourcePst $src -ProfileName Outlook -ConfirmTestArchive -ConfirmOutlookRestart -RecoverTransaction $id -RecoverInterrupted -ExpectedInterruptedPlanned 500 -ExpectedInterruptedReturned 311 -WhatIf
        $r.Status | Should -BeExactly 'NoOutlookOrPersistentWrites'
        $r.RecoverInterrupted | Should -BeTrue
        Test-Path -LiteralPath $src | Should -BeFalse
        {& (Join-Path $script:root 'Invoke-OPAArchiveBatches.ps1') -SourcePst $src -ProfileName Outlook -ConfirmTestArchive -ConfirmOutlookRestart -RecoverTransaction $id -RecoverInterrupted -WhatIf} | Should -Throw '*expected planned/returned counts*'
        {& (Join-Path $script:root 'OutlookPOP3Archive.ps1') -Mode Archive -SourcePst $src -ProfileName Outlook -ConfirmTestArchive -RecoverInterrupted -ExpectedInterruptedPlanned 500 -ExpectedInterruptedReturned 311 -WhatIf} | Should -Throw
    }
}


Describe 'ARCH6f3c2 antivirus evidence and historical hold' {
    It 'recognizes only the two explicit Windows antivirus HRESULTs through exception wrappers' {
        $a=[Runtime.InteropServices.COMException]::new('blocked',-2147024671)
        $b=[Runtime.InteropServices.COMException]::new('deleted',-2147024670)
        Get-OPAARCH6VirusHResult -Exception ([Exception]::new('wrapper',$a)) | Should -BeExactly '800700E1'
        Get-OPAARCH6VirusHResult -Exception $b | Should -BeExactly '800700E2'
        Get-OPAARCH6VirusHResult -Exception ([UnauthorizedAccessException]::new('denied')) | Should -BeNullOrEmpty
    }
    It 'defers exact antivirus HRESULT even if Defender history is unavailable' {
        Mock Get-OPAARCH6DefenderMatches {}
        $now=Get-Date
        $e=New-OPAARCH6AntivirusEvidence -EntryId '0011223344556677' -AttachmentName 'fake.doc' -Index 2 -From $now -To $now -Exception ([Runtime.InteropServices.COMException]::new('blocked',-2147024671))
        $e.Reason | Should -BeExactly 'AttachmentBlockedByAntivirus'
        $e.MoveAttempted | Should -BeFalse
        $msg=ConvertTo-OPAARCH6AntivirusMessage -Evidence $e
        Get-OPAARCH6DeferredReason -Message $msg | Should -BeExactly 'AttachmentBlockedByAntivirus'
        (ConvertFrom-OPAARCH6AntivirusMessage -Message $msg -ExpectedEntryId '0011223344556677').AttachmentIndex | Should -Be 2
        ConvertFrom-OPAARCH6AntivirusMessage -Message $msg -ExpectedEntryId '0011223344556688' | Should -BeNullOrEmpty
    }
    It 'classifies explicit virus deletion without retry' {
        Mock Get-OPAARCH6DefenderMatches {}
        $now=Get-Date
        $e=New-OPAARCH6AntivirusEvidence -EntryId '0011223344556677' -AttachmentName 'fake.doc' -Index 1 -From $now -To $now -Exception ([Runtime.InteropServices.COMException]::new('deleted',-2147024670))
        $e.Reason | Should -BeExactly 'AttachmentQuarantined'
        Get-OPAARCH6DeferredReason -Message (ConvertTo-OPAARCH6AntivirusMessage -Evidence $e) | Should -BeExactly 'AttachmentQuarantined'
    }
    It 'does not classify generic save failure or missing file without matching evidence' {
        Mock Get-OPAARCH6DefenderMatches {}
        $now=Get-Date
        New-OPAARCH6AntivirusEvidence -EntryId '0011223344556677' -AttachmentName 'fake.doc' -Index 1 -From $now -To $now -Exception ([Exception]::new('save failed')) | Should -BeNullOrEmpty
        New-OPAARCH6AntivirusEvidence -EntryId '0011223344556677' -AttachmentName 'fake.doc' -Index 1 -From $now -To $now -Exception ([IO.FileNotFoundException]::new('missing')) | Should -BeNullOrEmpty
        Get-OPAARCH6DeferredReason -Message 'ARCH5 AttachmentExportUnverified: unknown' | Should -BeNullOrEmpty
    }
    It 'accepts a unique correlated Defender event for generic save failure' {
        Mock Get-OPAARCH6DefenderMatches {[pscustomobject]@{DetectionId='9870e0c5-6cbd-4b8b-be43-3590a6c861ba';ThreatId=42;ThreatName='Synthetic';ActionSuccess=$true}}
        $now=Get-Date
        $e=New-OPAARCH6AntivirusEvidence -EntryId '0011223344556677' -AttachmentName 'fake.doc' -Index 1 -From $now -To $now -Exception ([Exception]::new('save failed'))
        $e.Defender.ThreatId | Should -Be 42
        Get-OPAARCH6DeferredReason -Message (ConvertTo-OPAARCH6AntivirusMessage -Evidence $e) | Should -BeExactly 'AttachmentBlockedByAntivirus'
    }
    It 'rejects ambiguous Defender events and forged plain marker' {
        Mock Get-OPAARCH6DefenderMatches {[pscustomobject]@{ThreatId=1};[pscustomobject]@{ThreatId=2}}
        $now=Get-Date
        New-OPAARCH6AntivirusEvidence -EntryId '0011223344556677' -AttachmentName 'fake.doc' -Index 1 -From $now -To $now -Exception ([Exception]::new('save failed')) | Should -BeNullOrEmpty
        Get-OPAARCH6DeferredReason -Message 'ARCH6f3c2 AttachmentBlockedByAntivirus: invalid' | Should -BeNullOrEmpty
    }
    It 'registers historical first unprocessed mail from metadata and reads back hold without exporting or moving' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        $id='0011223344556677'
        $f.Transaction.State.PlannedItems[2].EntryId=$id
        Save-ARCH4Fixture -Fixture $f -Interrupted
        $tx=$f.Transaction
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        [void](Complete-OPAARCH6InterruptedBatch -Transaction $tx -State $state -Verification (New-ARCH4Verification -Count 2) -SourceStoreId STORE -ExpectedPlanned 3 -ExpectedReturned 2)
        $a=[pscustomobject]@{Type=1;FileName='fake.doc'}
        $a | Add-Member ScriptMethod SaveAsFile {throw 'must never export historical attachment'}
        $collection=[pscustomobject]@{Count=1;FakeAttachment=$a}
        $collection | Add-Member ScriptMethod Item {param($i) $this.FakeAttachment}
        $mail=[pscustomobject]@{Attachments=$collection}
        $mail | Add-Member ScriptMethod Move {throw 'must never move historical mail'}
        $ns=[pscustomobject]@{FakeMail=$mail}
        $ns | Add-Member ScriptMethod GetItemFromID {param($id,$store) $this.FakeMail}
        $folder=[pscustomobject]@{FolderPath=$script:sourceFolder}
        Mock Assert-OPAARCH4Candidate {}
        Mock Get-OPAARCH6DefenderMatches {
            [pscustomobject][ordered]@{DetectionId='9870e0c5-6cbd-4b8b-be43-3590a6c861ba';ThreatId=42;ThreatName='Synthetic';DetectionTime=$From.AddSeconds(1).ToString('o');Resource='file:_fake.doc';ProcessName='C:\OUTLOOK.EXE';ActionSuccess=$true}
        }
        $params=@{Transaction=$tx;SourceStoreId='STORE';ProfileName='Outlook';Namespace=$ns;Folders=@($folder);EntryId=$id;DetectionId='9870e0c5-6cbd-4b8b-be43-3590a6c861ba';AttachmentName='fake.doc'}
        $r=Save-OPAARCH6HistoricalThreat @params
        $r.Status | Should -BeExactly 'HistoricalThreatDeferred'
        $r.MoveInvocations | Should -Be 0
        $r.AttachmentExports | Should -Be 0
        $dir=[IO.Path]::GetDirectoryName($tx.Path)
        @(Get-OPAARCH6DeferredIds -SourcePst $tx.State.SourcePst -SourceStoreId STORE -ProfileName Outlook -Directory $dir) | Should -Contain $id
        (Save-OPAARCH6HistoricalThreat @params).Deferred | Should -Be 1
        $params.EntryId='0011223344556688'
        {Save-OPAARCH6HistoricalThreat @params} | Should -Throw '*first unprocessed identity*'
        $params.EntryId=$id;$params.AttachmentName='other.doc'
        {Save-OPAARCH6HistoricalThreat @params} | Should -Throw '*metadata not unique*'
    }
    It 'requires all historical import arguments before any Outlook access' {
        $src=Join-Path $TestDrive 'not-created.pst'
        $common=@{SourcePst=$src;ProfileName='Outlook';ConfirmTestArchive=$true;ConfirmOutlookRestart=$true;ImportDeferredTransaction='20261125-135508-913b789a';HistoricalThreatEntryId='0011223344556677';HistoricalDetectionId='9870e0c5-6cbd-4b8b-be43-3590a6c861ba';HistoricalAttachmentName='fake.doc';WhatIf=$true}
        $r=& (Join-Path $script:root 'Invoke-OPAArchiveBatches.ps1') @common
        $r.Status | Should -BeExactly 'NoOutlookOrPersistentWrites'
        Test-Path -LiteralPath $src | Should -BeFalse
        $common.Remove('HistoricalDetectionId')
        {& (Join-Path $script:root 'Invoke-OPAArchiveBatches.ps1') @common} | Should -Throw '*exact EntryID*'
    }
}


Describe 'ARCH6f3c3 vendor-independent attachment export failure deferral' {
    BeforeEach {
        $script:localId='0011223344556677'
        $script:localMail=[pscustomobject]@{Class=43;EntryID=$script:localId}
        $script:localAttachment=[pscustomobject]@{Type=1;FileName='fake.doc';Size=100}
        $localParams=@{Mail=$script:localMail;Attachment=$script:localAttachment;EntryId=$script:localId;AttachmentName='fake.doc';Index=1;AttachmentBytes=100;Workspace=$TestDrive;Exception=[Runtime.InteropServices.COMException]::new('generic save failed',-2147467259)}
    }
    It 'classifies a generic Outlook COM export failure without any antivirus provider lookup' {
        Mock Assert-OPAARCH6ExportWorkspaceHealthy {}
        Mock Get-OPAARCH6DefenderMatches {throw 'must not query antivirus'}
        $e=New-OPAARCH6LocalExportEvidence @localParams
        $e.Reason | Should -BeExactly 'AttachmentExportFailed'
        $e.MoveAttempted | Should -BeFalse
        $e.Defender | Should -BeNullOrEmpty
        $msg=ConvertTo-OPAARCH6LocalExportMessage -Evidence $e
        Get-OPAARCH6DeferredReason -Message $msg | Should -BeExactly 'AttachmentExportFailed'
        (ConvertFrom-OPAARCH6LocalExportMessage -Message $msg -ExpectedEntryId $script:localId).ErrorDetail | Should -BeExactly 'generic save failed'
        ConvertFrom-OPAARCH6LocalExportMessage -Message $msg -ExpectedEntryId '0011223344556688' | Should -BeNullOrEmpty
        Should -Invoke Get-OPAARCH6DefenderMatches -Exactly -Times 0
    }
    It 'classifies missing output separately without claiming a virus' {
        Mock Assert-OPAARCH6ExportWorkspaceHealthy {}
        $localParams.Exception=[Exception]::new('no output')
        $e=New-OPAARCH6LocalExportEvidence @localParams -MissingOutput
        $e.Reason | Should -BeExactly 'AttachmentPayloadUnavailable'
        Get-OPAARCH6DeferredReason -Message (ConvertTo-OPAARCH6LocalExportMessage -Evidence $e) | Should -BeExactly 'AttachmentPayloadUnavailable'
    }
    It 'never treats disk full access denied or disconnected Outlook as a local skip' {
        Mock Assert-OPAARCH6ExportWorkspaceHealthy {throw 'unexpected probe'}
        foreach($code in @(-2147024784,-2147024891,-2147417848,-2147023174)){
            $localParams.Exception=[Runtime.InteropServices.COMException]::new('system fault',[int]$code)
            New-OPAARCH6LocalExportEvidence @localParams | Should -BeNullOrEmpty
        }
        Should -Invoke Assert-OPAARCH6ExportWorkspaceHealthy -Exactly -Times 0
    }
    It 'rejects changed mail identity and changed attachment metadata' {
        Mock Assert-OPAARCH6ExportWorkspaceHealthy {throw 'unexpected probe'}
        $script:localMail.EntryID='0011223344556688'
        New-OPAARCH6LocalExportEvidence @localParams | Should -BeNullOrEmpty
        $script:localMail.EntryID=$script:localId
        $script:localAttachment.Size=101
        New-OPAARCH6LocalExportEvidence @localParams | Should -BeNullOrEmpty
        Should -Invoke Assert-OPAARCH6ExportWorkspaceHealthy -Exactly -Times 0
    }
    It 'stops when workspace write or cleanup health check fails' {
        Mock Assert-OPAARCH6ExportWorkspaceHealthy {throw 'workspace probe failed'}
        {New-OPAARCH6LocalExportEvidence @localParams} | Should -Throw '*workspace probe failed*'
    }
    It 'preserves explicit Windows virus codes without querying Defender' {
        Mock Assert-OPAARCH6ExportWorkspaceHealthy {}
        Mock Get-OPAARCH6DefenderMatches {throw 'must not query antivirus'}
        $localParams.Exception=[Runtime.InteropServices.COMException]::new('deleted',-2147024670)
        $e=New-OPAARCH6LocalExportEvidence @localParams
        $e.Reason | Should -BeExactly 'AttachmentQuarantined'
        Get-OPAARCH6DeferredReason -Message (ConvertTo-OPAARCH6LocalExportMessage -Evidence $e) | Should -BeExactly 'AttachmentQuarantined'
        Should -Invoke Get-OPAARCH6DefenderMatches -Exactly -Times 0
    }
    It 'only permits the real attachment witness missing-output deferral on explicit pre-Move opt-in' {
        $a=$script:localAttachment
        $a | Add-Member ScriptMethod SaveAsFile {param($path) }
        $collection=[pscustomobject]@{Count=1;FakeAttachment=$a}
        $collection | Add-Member ScriptMethod Item {param($i) $this.FakeAttachment}
        $mail=$script:localMail
        $mail | Add-Member NoteProperty Attachments $collection
        Mock Assert-OPAARCH6ExportWorkspaceHealthy {}
        {Get-OPA265ARCH2bAttachmentWitnesses -Mail $mail -ExtendedAttachmentWitness -TemporaryDirectory $TestDrive} | Should -Throw '*SaveAsFile did not create a file*'
        $message=''
        try{Get-OPA265ARCH2bAttachmentWitnesses -Mail $mail -ExtendedAttachmentWitness -AllowLocalExportDeferral -TemporaryDirectory $TestDrive}
        catch{$message=$_.Exception.Message}
        Get-OPAARCH6DeferredReason -Message $message | Should -BeExactly 'AttachmentPayloadUnavailable'
        @(Get-ChildItem -LiteralPath $TestDrive -Directory -Filter 'OPA-ARCH2c1-*').Count | Should -Be 0
    }
    It 'stops only after the verified batch for a high proportion of generic export failures' {
        $result=[pscustomobject]@{Planned=20;SkipReasons=@([pscustomobject]@{Reason='AttachmentExportFailed';Count=10})}
        Test-OPAARCH6ExportFailureBurst -Result $result | Should -BeTrue
        $result.Planned=500
        Test-OPAARCH6ExportFailureBurst -Result $result | Should -BeFalse
        $result.Planned=10;$result.SkipReasons[0].Count=9
        Test-OPAARCH6ExportFailureBurst -Result $result | Should -BeFalse
        $result.SkipReasons[0].Count=10;$result.SkipReasons[0].Reason='AttachmentBlockedByAntivirus'
        Test-OPAARCH6ExportFailureBurst -Result $result | Should -BeFalse
    }
}


Describe 'ARCH7b independent worker live Outlook verification fences' {
    BeforeEach {
        $livePending=[pscustomobject]@{VerificationPolicy='ARCH7bFreshWorkerSameOutlook';MoveProcessId=100;MoveProcessStartUtcTicks=1000L;MoveWorkerId=200;MoveWorkerStartUtcTicks=2000L;MoveWorkerSessionId=3}
        $liveOutlook=[pscustomobject]@{Id=100;StartUtcTicks=1000L}
        $liveWorker=[pscustomobject]@{Id=201;StartUtcTicks=3000L;SessionId=3}
        Mock Test-OPAARCH7bMoveWorkerAlive {$false}
    }
    It 'accepts fresh worker only with exactly the original Outlook identity and dead Move worker' {
        {Assert-OPAARCH7bLiveFence -Pending $livePending -Outlook $liveOutlook -Worker $liveWorker} | Should -Not -Throw
        Should -Invoke Test-OPAARCH7bMoveWorkerAlive -Exactly -Times 1
    }
    It 'rejects any different Outlook PID or start time before verification' {
        $liveOutlook.Id=101
        {Assert-OPAARCH7bLiveFence -Pending $livePending -Outlook $liveOutlook -Worker $liveWorker} | Should -Throw '*Outlook process identity changed*'
        $liveOutlook.Id=100;$liveOutlook.StartUtcTicks=1001
        {Assert-OPAARCH7bLiveFence -Pending $livePending -Outlook $liveOutlook -Worker $liveWorker} | Should -Throw '*Outlook process identity changed*'
        Should -Invoke Test-OPAARCH7bMoveWorkerAlive -Exactly -Times 0
    }
    It 'rejects same old worker, earlier worker and different Windows session' {
        $liveWorker.Id=200
        {Assert-OPAARCH7bLiveFence -Pending $livePending -Outlook $liveOutlook -Worker $liveWorker} | Should -Throw '*new PowerShell worker*'
        $liveWorker.Id=201;$liveWorker.StartUtcTicks=1999
        {Assert-OPAARCH7bLiveFence -Pending $livePending -Outlook $liveOutlook -Worker $liveWorker} | Should -Throw '*new PowerShell worker*'
        $liveWorker.StartUtcTicks=3000;$liveWorker.SessionId=4
        {Assert-OPAARCH7bLiveFence -Pending $livePending -Outlook $liveOutlook -Worker $liveWorker} | Should -Throw '*new PowerShell worker*'
    }
    It 'refuses verification if original Move worker still lives' {
        Mock Test-OPAARCH7bMoveWorkerAlive {$true}
        {Assert-OPAARCH7bLiveFence -Pending $livePending -Outlook $liveOutlook -Worker $liveWorker} | Should -Throw '*still running*'
    }
    It 'does not allow switching between legacy restart policy and live verification policy' {
        {Assert-OPAARCH7bPendingPolicy -Pending $livePending} | Should -Throw '*policy mismatch*'
        {Assert-OPAARCH7bPendingPolicy -Pending ([pscustomobject]@{MoveProcessId=100}) -ConfirmLiveOutlookVerification} | Should -Throw '*policy mismatch*'
        {Assert-OPAARCH7bPendingPolicy -Pending $livePending -ConfirmLiveOutlookVerification} | Should -Not -Throw
        $livePending.VerificationPolicy='unknown'
        {Assert-OPAARCH7bPendingPolicy -Pending $livePending -ConfirmLiveOutlookVerification} | Should -Throw '*unknown pending*'
    }
    It 'legacy restart helper refuses tagged pending before inspecting or quitting Outlook' {
        Mock Get-Process {throw 'unexpected process access'}
        Mock Get-OPAARCH6RestartApplication {throw 'unexpected Outlook access'}
        {Restart-OPAARCH6OutlookForResume -Pending $livePending} | Should -Throw '*live verification pending*'
        Should -Invoke Get-Process -Exactly -Times 0
        Should -Invoke Get-OPAARCH6RestartApplication -Exactly -Times 0
    }

    It 'validates the explicit DEV CLI without COM or persistent writes and leaves Auto closed' {
        $src=Join-Path $TestDrive 'arch7b-not-created.pst'
        $main=Join-Path $script:root 'OutlookPOP3Archive.ps1'
        $params=@{ProfileName='Outlook';SourcePst=$src;ConfirmTestArchive=$true;ConfirmLiveOutlookVerification=$true;WhatIf=$true}
        (& $main -Mode Archive @params -Limit 10).Status | Should -BeExactly 'NoOutlookOrPersistentWrites'
        (& $main -Mode Resume @params -Transaction '20261125-135508-913b789a').Status | Should -BeExactly 'NoOutlookOrPersistentWrites'
        {& $main -Mode Archive @params -Limit 11} | Should -Throw '*ARCH7b*'
        {& $main -Mode Resume @params} | Should -Throw '*ARCH7b*'
        {& $main -Mode Auto @params} | Should -Throw '*ARCH7b*'
        Test-Path -LiteralPath $src | Should -BeFalse
    }
    It 'keeps original legacy no-restart gate and attach-only no activation branch in source' {
        $main=[IO.File]::ReadAllText((Join-Path $script:root 'OutlookPOP3Archive.ps1'))
        $com=[IO.File]::ReadAllText((Join-Path $script:root 'Core/Runtime/ComManager.ps1'))
        $batch=[IO.File]::ReadAllText((Join-Path $script:root 'Core/Archive/ARCH4Batch.ps1'))
        $main | Should -Match 'New-OPAComSession -ProfileName \$ProfileName -AttachOnly'
        $com.Contains("if("+'$AttachOnly'+"){throw 'ARCH7b running Outlook is not registered in ROT") | Should -BeTrue
        $batch | Should -Match 'ARCH4 fully restart Outlook before Resume'
        $batch | Should -Not -Match '\.Quit\('
    }
    It 'commits original journal/index in the same Outlook from a fresh worker and clears pending' {
        $f=New-ARCH4Fixture -Count 3
        foreach($step in @($f.Steps | Where-Object {$_.Step -eq 'Move Started'})){$step.SourceSemanticWitness | Add-Member NoteProperty Schema 'Synthetic'}
        Save-ARCH4Fixture -Fixture $f
        $tx=$f.Transaction
        $source=[string]$tx.State.SourcePst
        [IO.File]::WriteAllBytes($source,[byte[]]@(1))
        [IO.File]::WriteAllBytes($f.Archive,[byte[]]@(1))
        $store=[pscustomobject]@{StoreID='STORE';FilePath=$source}
        $dest=[pscustomobject]@{StoreID='ARCHIVE';FilePath=$f.Archive}
        $account=[pscustomobject]@{AccountType=2;DeliveryStore=$store}
        $session=[pscustomobject]@{Attached=$true;Namespace=[pscustomobject]@{CurrentProfileName='Outlook';Accounts=@($account);Stores=@($store,$dest)}}
        $discovery=[pscustomobject]@{Profile='Outlook';Pop3Sources=@([pscustomobject]@{FilePath=$source;Protocol='POP3';StoreHandle=$store})}
        $script:liveFolder=[pscustomobject]@{StoreID='STORE';FolderPath=$script:sourceFolder}
        Mock Get-OPAPop3SourceFolders {$script:liveFolder}
        Mock Get-OPAARCH4OutlookProcess {[pscustomobject]@{Id=100;StartUtcTicks=1000L}}
        Mock Get-OPAARCH7bWorkerIdentity {[pscustomobject]@{Id=201;StartUtcTicks=3000L;SessionId=3}}
        Mock Test-OPAArchiveMoves {New-ARCH4Verification -Count 3}
        Mock Move-OPAItemsWithLimit {throw 'Resume must not call Move'}
        $pending=Join-Path ([IO.Path]::GetDirectoryName($tx.Path)) 'ARCH4.pending'
        # Explicit full fixture; read back every field before Resume.
        $livePending=[pscustomobject]@{
            Schema='2.6.5-ARCH4.Pending.1';TransactionId=[string]$tx.TransactionId
            SourcePst=[IO.Path]::GetFullPath($source);SourceStoreId='STORE';Profile='Outlook'
            MoveProcessId=100;MoveProcessStartUtcTicks=1000L;DeferredPolicy=$false
            VerificationPolicy='ARCH7bFreshWorkerSameOutlook';MoveWorkerId=200
            MoveWorkerStartUtcTicks=2000L;MoveWorkerSessionId=3
        }
        Write-OPAARCH4Pending -Path $pending -Record $livePending
        $disk=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($pending,[Text.Encoding]::UTF8))
        foreach($prop in $livePending.PSObject.Properties){
            $disk.PSObject.Properties.Name | Should -Contain $prop.Name
            $disk.($prop.Name) | Should -Be $prop.Value
        }
        $disk.TransactionId | Should -Match '^\d{8}-\d{6}-[a-f0-9]{8}$'
        $disk.SourcePst | Should -BeExactly ([IO.Path]::GetFullPath($source))
        Assert-OPAARCH7bPendingPolicy -Pending $disk -ConfirmLiveOutlookVerification
        $params=@{Mode='Resume';Session=$session;Discovery=$discovery;SourcePst=$source;TransactionId=$tx.TransactionId;ARCH5Batch=$true;ConfirmLiveOutlookVerification=$true}
        $r=Invoke-OPAARCH4Batch @params
        $r.Status | Should -BeExactly 'BatchVerifiedReconciledAndIndexed'
        $r.Verified | Should -Be 3
        $r.Indexed | Should -Be 3
        $r.MoveInvocations | Should -Be 0
        $r.OutlookProcessId | Should -Be 100
        $r.MoveWorkerId | Should -Be 200
        $r.VerifyWorkerId | Should -Be 201
        $r.PendingCleared | Should -BeTrue
        Test-Path -LiteralPath $pending | Should -BeFalse
        @(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx) | Where-Object {$_.Step -ceq 'ARCH7b Fresh Worker Verified'}).Count | Should -Be 1
        Should -Invoke Get-OPAPop3SourceFolders -Exactly -Times 1 -ParameterFilter {$IncludeEmptyFolders -and $IncludeRootForVerification}
        Should -Invoke Test-OPAArchiveMoves -Exactly -Times 1
        Should -Invoke Move-OPAItemsWithLimit -Exactly -Times 0
    }
    It 'fails original verifier before commit and preserves pending in live worker mode' {
        $f=New-ARCH4Fixture -Count 3
        foreach($step in @($f.Steps | Where-Object {$_.Step -eq 'Move Started'})){$step.SourceSemanticWitness | Add-Member NoteProperty Schema 'Synthetic'}
        Save-ARCH4Fixture -Fixture $f
        $tx=$f.Transaction;$source=[string]$tx.State.SourcePst
        [IO.File]::WriteAllBytes($source,[byte[]]@(1));[IO.File]::WriteAllBytes($f.Archive,[byte[]]@(1))
        $store=[pscustomobject]@{StoreID='STORE';FilePath=$source}
        $dest=[pscustomobject]@{StoreID='ARCHIVE';FilePath=$f.Archive}
        $session=[pscustomobject]@{Attached=$true;Namespace=[pscustomobject]@{CurrentProfileName='Outlook';Accounts=@([pscustomobject]@{AccountType=2;DeliveryStore=$store});Stores=@($store,$dest)}}
        $discovery=[pscustomobject]@{Profile='Outlook';Pop3Sources=@([pscustomobject]@{FilePath=$source;Protocol='POP3';StoreHandle=$store})}
        $script:liveFolder=[pscustomobject]@{StoreID='STORE';FolderPath=$script:sourceFolder}
        Mock Get-OPAPop3SourceFolders {$script:liveFolder}
        Mock Get-OPAARCH4OutlookProcess {[pscustomobject]@{Id=100;StartUtcTicks=1000L}}
        Mock Get-OPAARCH7bWorkerIdentity {[pscustomobject]@{Id=201;StartUtcTicks=3000L;SessionId=3}}
        Mock Test-OPAArchiveMoves {$v=New-ARCH4Verification -Count 3;$v.Verified=$false;$v}
        Mock Move-OPAItemsWithLimit {throw 'Resume must not call Move'}
        $pending=Join-Path ([IO.Path]::GetDirectoryName($tx.Path)) 'ARCH4.pending'
        # Explicit full fixture; read back every field before Resume.
        $livePending=[pscustomobject]@{
            Schema='2.6.5-ARCH4.Pending.1';TransactionId=[string]$tx.TransactionId
            SourcePst=[IO.Path]::GetFullPath($source);SourceStoreId='STORE';Profile='Outlook'
            MoveProcessId=100;MoveProcessStartUtcTicks=1000L;DeferredPolicy=$false
            VerificationPolicy='ARCH7bFreshWorkerSameOutlook';MoveWorkerId=200
            MoveWorkerStartUtcTicks=2000L;MoveWorkerSessionId=3
        }
        Write-OPAARCH4Pending -Path $pending -Record $livePending
        $disk=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($pending,[Text.Encoding]::UTF8))
        foreach($prop in $livePending.PSObject.Properties){
            $disk.PSObject.Properties.Name | Should -Contain $prop.Name
            $disk.($prop.Name) | Should -Be $prop.Value
        }
        $disk.TransactionId | Should -Match '^\d{8}-\d{6}-[a-f0-9]{8}$'
        $disk.SourcePst | Should -BeExactly ([IO.Path]::GetFullPath($source))
        Assert-OPAARCH7bPendingPolicy -Pending $disk -ConfirmLiveOutlookVerification
        $params=@{Mode='Resume';Session=$session;Discovery=$discovery;SourcePst=$source;TransactionId=$tx.TransactionId;ARCH5Batch=$true;ConfirmLiveOutlookVerification=$true}
        {Invoke-OPAARCH4Batch @params} | Should -Throw '*independent full verification failed*'
        Test-Path -LiteralPath $pending | Should -BeTrue
        (Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE).Reconciled | Should -Be 0
        Should -Invoke Move-OPAItemsWithLimit -Exactly -Times 0
    }
}


Describe 'ARCH7c recover proven interrupted mixed live batches' {
    BeforeAll {
        function New-ARCH7cMixedFixture {
            $f=New-ARCH4Fixture -Count 4 -Returned 2
            $plan=@($f.Transaction.State.PlannedItems)
            $f.Transaction.State.PlannedItems=@($plan[0],$plan[2],$plan[1],$plan[3])
            $skip=[pscustomobject]@{Step='Skipped';EntryId='S3';SourceFolderPath=$script:sourceFolder;ReceivedTime='2020-01-01T00:00:00';Message='ARCH6f3a deferred AttachmentTypeUnsupported: ARCH5 AttachmentTypeUnsupported: index=1 type=5 bytes=100'}
            $f.Steps=@($f.Steps[0],$f.Steps[1],$skip,$f.Steps[2],$f.Steps[3])
            foreach($step in @($f.Steps | Where-Object {$_.Step -ceq 'Move Started'})){$step.SourceSemanticWitness | Add-Member -NotePropertyName Schema -NotePropertyValue Synthetic}
            Save-ARCH4Fixture -Fixture $f -Interrupted
            return $f
        }
    }
    It 'separates verified returned, deferred and never claimed planned items' {
        $f=New-ARCH7cMixedFixture
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $f.Transaction))
        $r=Get-OPAARCH7cInterruptedReview -Transaction $f.Transaction -State $state -Steps $steps
        $r.Planned | Should -Be 4
        $r.Returned | Should -Be 2
        $r.Deferred | Should -Be 1
        $r.Unprocessed | Should -Be 1
        $r.DeferredRows[0].EntryId | Should -BeExactly S3
    }
    It 'rejects unknown or unproven skip, reordered prefix and unknown journal suffix' {
        $f=New-ARCH7cMixedFixture
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $f.Transaction))
        $skip=@($steps | Where-Object {$_.Step -ceq 'Skipped'})[0]
        $original=$skip.Message;$skip.Message='unknown error'
        {Get-OPAARCH7cInterruptedReview -Transaction $f.Transaction -State $state -Steps $steps} | Should -Throw '*unsafe skipped*'
        $skip.Message=$original;$skip.EntryId='S4'
        {Get-OPAARCH7cInterruptedReview -Transaction $f.Transaction -State $state -Steps $steps} | Should -Throw '*exact planned prefix*'
        $skip.EntryId='S3'
        {Get-OPAARCH7cInterruptedReview -Transaction $f.Transaction -State $state -Steps ($steps+@([pscustomobject]@{Step='Move Indeterminate'}))} | Should -Throw
    }
    It 'does not treat an unresolved claim or a torn journal as an unprocessed item' {
        $f=New-ARCH7cMixedFixture
        $tx=$f.Transaction
        $path=Get-OPAStepJournalPath -Transaction $tx
        # Simulate the former writer exiting before independent disk replay.
        Sync-OPAStepJournalStreams
        Close-OPAStepJournalStreams
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        $state.Returned | Should -Be 2
        $state.Reconciled | Should -Be 0
        $steps=@(Read-OPAARCH4StepRecords -Path $path)
        $steps[-1].Step | Should -BeExactly 'ARCH4 Move Returned'
        # Remove exactly the last receipt while retaining its original claim.
        {Get-OPAARCH4ReturnedState -Transaction $tx -Steps @($steps | Select-Object -SkipLast 1) -Events $f.Events -SourceStoreId STORE} | Should -Throw '*unresolved claim*'
        # Append an unterminated JSON record to the actual fixture journal.
        [IO.File]::AppendAllText($path,'{"Step":"Move Started"}',[Text.UTF8Encoding]::new($false))
        $bytes=[IO.File]::ReadAllBytes($path)
        $bytes[-1] | Should -Not -Be 10
        {Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE} | Should -Throw '*incomplete tail*'
        # Also reject complete-line malformed JSON, not just a missing newline.
        [IO.File]::AppendAllText($path,([string][char]10+'{"Step":'+[char]10),[Text.UTF8Encoding]::new($false))
        $bytes=[IO.File]::ReadAllBytes($path)
        $bytes[-1] | Should -Be 10
        {Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE} | Should -Throw
        @(Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($tx.Path)) -Filter 'ARCH6-deferred-*.jsonl').Count | Should -Be 0
    }
    It 'accepts a durable plan before the first Move and leaves all items unprocessed' {
        $f=New-ARCH4Fixture -Count 3 -Returned 0
        Save-ARCH4Fixture -Fixture $f -Interrupted
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $f.Transaction))
        $r=Get-OPAARCH7cInterruptedReview -Transaction $f.Transaction -State $state -Steps $steps
        $r.Returned | Should -Be 0
        $r.Deferred | Should -Be 0
        $r.Unprocessed | Should -Be 3
    }
    It 'commits only verified receipts and durable skipped IDs, resumes idempotently' {
        $f=New-ARCH7cMixedFixture
        $tx=$f.Transaction
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 2
        $r=Complete-OPAARCH7cInterruptedBatch -Transaction $tx -State $state -Verification $v -SourceStoreId STORE -ProfileName Outlook
        $r.Status | Should -BeExactly 'LiveInterruptedBatchRecovered'
        $r.Verified | Should -Be 2
        $r.Indexed | Should -Be 2
        $r.DeferredRecorded | Should -Be 1
        $r.Unprocessed | Should -Be 1
        $r.MoveInvocations | Should -Be 0
        $idx=Import-OPADuplicateIndex -ArchivePst $f.Archive
        $idx.Entries.Count | Should -Be 2
        Test-OPADuplicateEntry -Index $idx -SourceEntryId S3 | Should -BeNullOrEmpty
        Test-OPADuplicateEntry -Index $idx -SourceEntryId S4 | Should -BeNullOrEmpty
        $reopened=Get-OPAArchiveTransaction -SourcePst $tx.State.SourcePst -TransactionId $tx.TransactionId
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $reopened -SourceStoreId STORE
        $r2=Complete-OPAARCH7cInterruptedBatch -Transaction $reopened -State $state -Verification $v -SourceStoreId STORE -ProfileName Outlook
        $r2.Indexed | Should -Be 2
        $r2.DeferredRecorded | Should -Be 1
        @(Get-OPAARCH6DeferredIds -SourcePst $tx.State.SourcePst -SourceStoreId STORE -ProfileName Outlook -Directory ([IO.Path]::GetDirectoryName($tx.Path))) | Should -BeExactly S3
        @((Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx)) | Where-Object {$_.Step -ceq 'ARCH7c Recovery Verified'}).Count | Should -Be 1
    }
    It 'fails verifier without writing Reconciled or deferred ledger' {
        $f=New-ARCH7cMixedFixture
        $tx=$f.Transaction;$state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 2;$v.Verified=$false
        {Complete-OPAARCH7cInterruptedBatch -Transaction $tx -State $state -Verification $v -SourceStoreId STORE -ProfileName Outlook} | Should -Throw '*verification failed*'
        (Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE).Reconciled | Should -Be 0
        @(Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($tx.Path)) -Filter 'ARCH6-deferred-*.jsonl').Count | Should -Be 0
    }
    It 'accepts a newer naturally opened Outlook only with explicit recovery and both prior processes gone' {
        $pending=[pscustomobject]@{VerificationPolicy='ARCH7bFreshWorkerSameOutlook';MoveProcessId=100;MoveProcessStartUtcTicks=1000L;MoveWorkerId=200;MoveWorkerStartUtcTicks=2000L;MoveWorkerSessionId=3}
        $outlook=[pscustomobject]@{Id=101;StartUtcTicks=2500L}
        $worker=[pscustomobject]@{Id=201;StartUtcTicks=3000L;SessionId=4}
        Mock Test-OPAARCH7bMoveWorkerAlive {$false}
        {Assert-OPAARCH7bLiveFence -Pending $pending -Outlook $outlook -Worker $worker} | Should -Throw '*Outlook process identity changed*'
        {Assert-OPAARCH7bLiveFence -Pending $pending -Outlook $outlook -Worker $worker -AllowNaturalOutlookRestart} | Should -Not -Throw
        Mock Test-OPAARCH7bMoveWorkerAlive {$true}
        {Assert-OPAARCH7bLiveFence -Pending $pending -Outlook $outlook -Worker $worker -AllowNaturalOutlookRestart} | Should -Throw '*original Outlook process still running*'
    }
    It 'exposes only explicit live recovery CLI, with no COM or files on WhatIf' {
        $src=Join-Path $TestDrive 'arch7c-no-file.pst'
        $main=Join-Path $script:root 'OutlookPOP3Archive.ps1'
        $params=@{ProfileName='Outlook';SourcePst=$src;ConfirmTestArchive=$true;ConfirmLiveOutlookVerification=$true;RecoverLiveInterrupted=$true;WhatIf=$true}
        (& $main -Mode Resume @params -Transaction '20261125-161734-1d203d2f').Status | Should -BeExactly 'NoOutlookOrPersistentWrites'
        {& $main -Mode Archive @params -Limit 1} | Should -Throw '*ARCH7c*'
        {& $main -Mode Auto @params} | Should -Throw '*ARCH7c*'
        Test-Path -LiteralPath $src | Should -BeFalse
    }
    It 'runs the actual Resume recovery branch and clears pending after original verifier and ledger' {
        $f=New-ARCH7cMixedFixture
        $tx=$f.Transaction;$source=[string]$tx.State.SourcePst
        [IO.File]::WriteAllBytes($source,[byte[]]@(1));[IO.File]::WriteAllBytes($f.Archive,[byte[]]@(1))
        $store=[pscustomobject]@{StoreID='STORE';FilePath=$source}
        $dest=[pscustomobject]@{StoreID='ARCHIVE';FilePath=$f.Archive}
        $session=[pscustomobject]@{Attached=$true;Namespace=[pscustomobject]@{CurrentProfileName='Outlook';Accounts=@([pscustomobject]@{AccountType=2;DeliveryStore=$store});Stores=@($store,$dest)}}
        $discovery=[pscustomobject]@{Profile='Outlook';Pop3Sources=@([pscustomobject]@{FilePath=$source;Protocol='POP3';StoreHandle=$store})}
        $script:liveFolder=[pscustomobject]@{StoreID='STORE';FolderPath=$script:sourceFolder}
        Mock Get-OPAPop3SourceFolders {$script:liveFolder}
        Mock Get-OPAARCH4OutlookProcess {[pscustomobject]@{Id=100;StartUtcTicks=1000L}}
        Mock Get-OPAARCH7bWorkerIdentity {[pscustomobject]@{Id=201;StartUtcTicks=3000L;SessionId=3}}
        Mock Test-OPAARCH7bMoveWorkerAlive {$false}
        Mock Test-OPAArchiveMoves {New-ARCH4Verification -Count 2}
        Mock Move-OPAItemsWithLimit {throw 'Resume must not call Move'}
        $pending=Join-Path ([IO.Path]::GetDirectoryName($tx.Path)) 'ARCH4.pending'
        $record=[pscustomobject]@{Schema='2.6.5-ARCH4.Pending.1';TransactionId=$tx.TransactionId;SourcePst=[IO.Path]::GetFullPath($source);SourceStoreId='STORE';Profile='Outlook';DeferredPolicy=$true;VerificationPolicy='ARCH7bFreshWorkerSameOutlook';MoveProcessId=100;MoveProcessStartUtcTicks=1000L;MoveWorkerId=200;MoveWorkerStartUtcTicks=2000L;MoveWorkerSessionId=3}
        Write-OPAARCH4Pending -Path $pending -Record $record
        $params=@{Mode='Resume';Session=$session;Discovery=$discovery;SourcePst=$source;TransactionId=$tx.TransactionId;ARCH5Batch=$true;ConfirmLiveOutlookVerification=$true;RecoverLiveInterrupted=$true}
        $r=Invoke-OPAARCH4Batch @params
        $r.Status | Should -BeExactly 'LiveInterruptedBatchRecovered'
        $r.Verified | Should -Be 2
        $r.DeferredRecorded | Should -Be 1
        $r.Unprocessed | Should -Be 1
        $r.PendingCleared | Should -BeTrue
        $r.NaturalOutlookRestart | Should -BeFalse
        $r.MoveInvocations | Should -Be 0
        Test-Path -LiteralPath $pending | Should -BeFalse
        Should -Invoke Test-OPAArchiveMoves -Exactly -Times 1
        Should -Invoke Move-OPAItemsWithLimit -Exactly -Times 0
    }
}


Describe 'ARCH7d supervisor recovery-only child lifecycle' {
    BeforeEach {
        $script:supervisorCase=[pscustomobject]@{Pending=$null;Archives=0;Resumes=0;ExitCode=1;Timeout=$false;ResumeFails=0;InvalidResult=$false;ClearOnFailure=$false;Unprocessed=1;SwapPending=$false;ForeignWorker=$false}
        $script:supervisorId='20261125-161734-1d203d2f'
        $script:supervisorRead={ $script:supervisorCase.Pending }
        $script:supervisorArchive={
            $script:supervisorCase.Archives++
            if($script:supervisorCase.Timeout){return [pscustomobject]@{Exited=$false;WorkerId=200;ExitCode=$null;Result=$null}}
            $script:supervisorCase.Pending=[pscustomobject]@{TransactionId=$script:supervisorId;MoveWorkerId=200}
            if($script:supervisorCase.ForeignWorker){$script:supervisorCase.Pending.MoveWorkerId=999}
            [pscustomobject]@{Exited=$true;WorkerId=200;ExitCode=$script:supervisorCase.ExitCode;Result=$(if($script:supervisorCase.ExitCode -eq 0){[pscustomobject]@{Status='BatchReturnedFreshWorkerResumeRequired';TransactionId=$script:supervisorId}})}
        }
        $script:supervisorResume={
            param($id)
            $script:supervisorCase.Resumes++
            if($script:supervisorCase.SwapPending){$script:supervisorCase.Pending.TransactionId='20261125-161735-00000000'}
            if($script:supervisorCase.Resumes -le $script:supervisorCase.ResumeFails){
                if($script:supervisorCase.ClearOnFailure){$script:supervisorCase.Pending=$null}
                return [pscustomobject]@{Exited=$true;WorkerId=201;ExitCode=1;Result=$null}
            }
            $script:supervisorCase.Pending=$null
            $r=[pscustomobject]@{Schema='2.6.5-ARCH4.Completed.1';Status='LiveInterruptedBatchRecovered';TransactionId=$id;PendingCleared=$true;OutlookRestartRequired=$false;VerifyWorkerId=201;MoveWorkerId=200;MoveInvocations=0;Planned=(3+$script:supervisorCase.Unprocessed);Verified=2;Reconciled=2;Indexed=2;Deferred=1;DeferredRecorded=1;Unprocessed=$script:supervisorCase.Unprocessed}
            if($script:supervisorCase.InvalidResult){$r.MoveInvocations=1}
            [pscustomobject]@{Exited=$true;WorkerId=201;ExitCode=0;Result=$r}
        }
        $script:supervisorOptions=@{ReadPending=$script:supervisorRead;Archive=$script:supervisorArchive;Resume=$script:supervisorResume;Record={param($phase,$data)};MaxBatches=2;MaxResumeAttempts=3;RetryDelaySeconds=0}
    }
    It 'recovers a failed Archive with exactly one new Resume worker and no repeated Archive' {
        $opts=$script:supervisorOptions
        $r=Invoke-OPAARCH7dSequence @opts
        $r.Status | Should -BeExactly 'RecoveredPendingBatch'
        $r.Verified | Should -Be 2
        $r.Unprocessed | Should -Be 1
        $r.Deferred | Should -Be 1
        $r.ArchiveWorkers | Should -Be 1
        $r.ResumeWorkers | Should -Be 1
        $r.LastArchiveExitCode | Should -Be 1
        $r.LastRecovery.MoveInvocations | Should -Be 0
    }
    It 'uses fresh verification workers for normal returned batches and respects batch limit' {
        $opts=$script:supervisorOptions
        $script:supervisorCase.ExitCode=0;$script:supervisorCase.Unprocessed=0
        $r=Invoke-OPAARCH7dSequence @opts
        $r.Status | Should -BeExactly 'BatchLimitReached'
        $r.Batches | Should -Be 2
        $r.Verified | Should -Be 4
        $r.ArchiveWorkers | Should -Be 2
        $r.ResumeWorkers | Should -Be 2
    }
    It 'recovers existing pending before any Archive and supports recovery-only with no pending' {
        $opts=$script:supervisorOptions
        $script:supervisorCase.Pending=[pscustomobject]@{TransactionId=$script:supervisorId;MoveWorkerId=200}
        $r=Invoke-OPAARCH7dSequence @opts -RecoverOnly
        $r.Status | Should -BeExactly 'RecoveredPendingBatch'
        $r.ArchiveWorkers | Should -Be 0
        $r.ResumeWorkers | Should -Be 1
        (Invoke-OPAARCH7dSequence @opts -RecoverOnly).Status | Should -BeExactly 'NoPendingBatch'
    }
    It 'retries only Resume with a bounded attempt count and preserves pending' {
        $opts=$script:supervisorOptions
        $script:supervisorCase.ResumeFails=10
        $r=Invoke-OPAARCH7dSequence @opts
        $r.Status | Should -BeExactly 'RecoveryAttemptsExhausted'
        $r.ArchiveWorkers | Should -Be 1
        $r.ResumeWorkers | Should -Be 3
        $script:supervisorCase.Pending.TransactionId | Should -BeExactly $script:supervisorId
    }
    It 'recovers after transient verification failure without invoking a second Archive' {
        $opts=$script:supervisorOptions
        $script:supervisorCase.ResumeFails=1
        $r=Invoke-OPAARCH7dSequence @opts
        $r.Status | Should -BeExactly 'RecoveredPendingBatch'
        $r.ArchiveWorkers | Should -Be 1
        $r.ResumeWorkers | Should -Be 2
    }
    It 'does not restart or launch a second worker on a still running timeout' {
        $opts=$script:supervisorOptions
        $script:supervisorCase.Timeout=$true
        $r=Invoke-OPAARCH7dSequence @opts
        $r.Status | Should -BeExactly 'WorkerStillRunning'
        $r.ArchiveWorkers | Should -Be 1
        $r.ResumeWorkers | Should -Be 0
    }
    It 'stops when failed Archive leaves no pending or recovery loses pending without evidence' {
        $opts=$script:supervisorOptions
        $opt=$script:supervisorOptions.Clone()
        $opt.Archive={[pscustomobject]@{Exited=$true;ExitCode=1;WorkerId=200;Result=$null}}
        (Invoke-OPAARCH7dSequence @opt).Status | Should -BeExactly 'ArchiveFailedWithoutPending'
        $script:supervisorCase.ResumeFails=1;$script:supervisorCase.ClearOnFailure=$true
        $r=Invoke-OPAARCH7dSequence @opts
        $r.Status | Should -BeExactly 'RecoveryExitWithoutEvidence'
        $r.ArchiveWorkers | Should -Be 1
        $r.ResumeWorkers | Should -Be 1
    }
    It 'rejects foreign Archive worker ownership, changed pending and invalid recovery evidence' {
        $opts=$script:supervisorOptions
        $script:supervisorCase.ForeignWorker=$true
        {Invoke-OPAARCH7dSequence @opts} | Should -Throw '*not owned*'
        $script:supervisorCase.Pending=$null;$script:supervisorCase.ForeignWorker=$false
        $script:supervisorCase.ResumeFails=10;$script:supervisorCase.SwapPending=$true
        {Invoke-OPAARCH7dSequence @opts} | Should -Throw '*identity changed*'
        $script:supervisorCase.Pending=$null;$script:supervisorCase.SwapPending=$false;$script:supervisorCase.ResumeFails=0;$script:supervisorCase.InvalidResult=$true
        {Invoke-OPAARCH7dSequence @opts} | Should -Throw '*invalid recovery result*'
    }
    It 'reads only exact live pending for source and profile, without modifying it' {
        $opts=$script:supervisorOptions
        $dir=Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($dir)
        $source=Join-Path $dir 'source.pst'
        $path=Join-Path $dir 'ARCH4.pending'
        Get-OPAARCH7dPending -Directory $dir -SourcePst $source -ProfileName Outlook | Should -BeNullOrEmpty
        $record=[pscustomobject]@{Schema='2.6.5-ARCH4.Pending.1';TransactionId=$script:supervisorId;SourcePst=$source;SourceStoreId='STORE';Profile='Outlook';DeferredPolicy=$true;VerificationPolicy='ARCH7bFreshWorkerSameOutlook';MoveWorkerId=200}
        Write-OPAARCH4Pending -Path $path -Record $record
        $hash=(Get-FileHash -LiteralPath $path).Hash
        (Get-OPAARCH7dPending -Directory $dir -SourcePst $source -ProfileName Outlook).TransactionId | Should -BeExactly $script:supervisorId
        {Get-OPAARCH7dPending -Directory $dir -SourcePst $source -ProfileName Other} | Should -Throw '*invalid pending*'
        (Get-FileHash -LiteralPath $path).Hash | Should -BeExactly $hash
    }
    It 'launches a real STA PowerShell child with Unicode parameters and isolated JSON response, without Outlook' {
        $opts=$script:supervisorOptions
        $dir=Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($dir)
        $stub=Join-Path $dir 'stub.ps1'
        $code='param([string]$SourcePst,[switch]$ConfirmTestArchive); Write-Host "diagnostic"; [pscustomobject]@{Schema="Fake.1";Status="OK";SourcePst=$SourcePst;Confirmed=[bool]$ConfirmTestArchive;Pid=$PID;Apartment=[Threading.Thread]::CurrentThread.GetApartmentState().ToString()}'
        [IO.File]::WriteAllText($stub,$code,[Text.UTF8Encoding]::new($true))
        $source=Join-Path $dir 'Файлы Outlook\почта.pst'
        $r=Invoke-OPAARCH7dWorker -Main $stub -Parameters @{SourcePst=$source;ConfirmTestArchive=$true} -Directory $dir -LogDirectory $dir -TimeoutSeconds 30
        $r.Exited | Should -BeTrue
        ($r.ExitCode -is [int]) | Should -BeTrue
        $r.ExitCode | Should -Be 0
        $r.Result.SourcePst | Should -BeExactly $source
        $r.Result.Confirmed | Should -BeTrue
        $r.Result.Pid | Should -Be $r.WorkerId
        $r.Result.Pid | Should -Not -Be $PID
        $r.Result.Apartment | Should -BeExactly STA
    }
    It 'retains numeric nonzero exit code and refuses a result from a failed real child' {
        $dir=Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($dir)
        $stub=Join-Path $dir 'failure.ps1'
        [IO.File]::WriteAllText($stub,'throw "ARCH7d1 controlled child failure"',[Text.UTF8Encoding]::new($true))
        $r=Invoke-OPAARCH7dWorker -Main $stub -Parameters @{} -Directory $dir -LogDirectory $dir -TimeoutSeconds 30
        $r.Exited | Should -BeTrue
        ($r.ExitCode -is [int]) | Should -BeTrue
        $r.ExitCode | Should -Be 1
        $r.Result | Should -BeNullOrEmpty
        [IO.File]::ReadAllText($r.ErrorLog) | Should -Match 'ARCH7d1 controlled child failure'
        @(Get-ChildItem -LiteralPath $dir -Filter '*.result.json').Count | Should -Be 0
        $probe=[IO.FileStream]::new((Join-Path $dir 'ARCH7d.worker.lease'),[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        $probe.Dispose()
    }
    It 'stops without launching another worker if either exit code is unknown' {
        $opt=$script:supervisorOptions.Clone()
        $opt.Archive={
            $script:supervisorCase.Archives++
            $script:supervisorCase.Pending=[pscustomobject]@{TransactionId=$script:supervisorId;MoveWorkerId=200}
            [pscustomobject]@{Exited=$true;WorkerId=200;ExitCode=$null;Result=$null}
        }
        $r=Invoke-OPAARCH7dSequence @opt
        $r.Status | Should -BeExactly 'WorkerExitCodeUnavailable'
        $r.ArchiveWorkers | Should -Be 1
        $r.ResumeWorkers | Should -Be 0
        $script:supervisorCase.Pending.TransactionId | Should -BeExactly $script:supervisorId
        $opt=$script:supervisorOptions.Clone()
        $opt.Resume={
            $script:supervisorCase.Resumes++
            [pscustomobject]@{Exited=$true;WorkerId=201;ExitCode=$null;Result=$null}
        }
        $r=Invoke-OPAARCH7dSequence @opt
        $r.Status | Should -BeExactly 'WorkerExitCodeUnavailable'
        $r.ArchiveWorkers | Should -Be 0
        $r.ResumeWorkers | Should -Be 1
        $script:supervisorCase.Pending.TransactionId | Should -BeExactly $script:supervisorId
    }
    It 'validates supervisor and controlled interruption CLI before COM or writes' {
        $opts=$script:supervisorOptions
        $src=Join-Path $TestDrive 'arch7d-not-created.pst'
        $supervisor=Join-Path $script:root 'Invoke-OPALiveArchiveBatches.ps1'
        $main=Join-Path $script:root 'OutlookPOP3Archive.ps1'
        $params=@{ProfileName='Outlook';SourcePst=$src;ConfirmTestArchive=$true;ConfirmLiveOutlookVerification=$true;WhatIf=$true}
        (& $supervisor @params -BatchSize 10 -InterruptAfterReturned 2).Status | Should -BeExactly 'NoOutlookOrPersistentWrites'
        {& $supervisor @params -BatchSize 2 -InterruptAfterReturned 2} | Should -Throw '*interruption scope*'
        {& $supervisor @params -RecoverOnly -BatchSize 10} | Should -Throw '*recovery-only*'
        (& $main @params -Mode Archive -Limit 10 -ARCH7dInterruptAfterReturned 2).Status | Should -BeExactly 'NoOutlookOrPersistentWrites'
        {& $main @params -Mode Resume -Transaction $script:supervisorId -ARCH7dInterruptAfterReturned 1} | Should -Throw '*controlled interruption*'
        Test-Path -LiteralPath $src | Should -BeFalse
    }
    It 'places the controlled interruption strictly after durable original return and before next candidate' {
        $opts=$script:supervisorOptions
        $m=[IO.File]::ReadAllText((Join-Path $script:root 'Core/Archive/MailMover.ps1'))
        $receipt=$m.IndexOf("-Step 'ARCH4 Move Returned'")
        $flush=$m.IndexOf('Sync-OPAStepJournalStreams',$receipt)
        $stop=$m.IndexOf("throw 'ARCH7d controlled interruption after durable paired receipt")
        ($receipt -ge 0 -and $flush -gt $receipt -and $stop -gt $flush) | Should -BeTrue
        $controller=[IO.File]::ReadAllText((Join-Path $script:root 'Core/Archive/ARCH7dSupervisor.ps1'))
        $controller | Should -Not -Match '\.Quit\(|\.Kill\(|Stop-Process'
    }
}


Describe 'ARCH7d2 public controller end-to-end with isolated real PowerShell children' {
    BeforeAll {
        function New-ARCH7d2PublicFixture {
            # Copy the actual public controller and actual supervisor unchanged.
            # Substitute ONLY its sibling main entrypoint inside a unique temp tree.
            # No production test injection parameter, no Outlook, no real PST.
            $fixture=Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $core=Join-Path $fixture 'Core\Archive'
            [void][IO.Directory]::CreateDirectory($core)
            $controller=Join-Path $fixture 'Invoke-OPALiveArchiveBatches.ps1'
            [IO.File]::Copy((Join-Path $script:root 'Invoke-OPALiveArchiveBatches.ps1'),$controller)
            [IO.File]::Copy((Join-Path $script:root 'Core/Archive/ARCH7dSupervisor.ps1'),(Join-Path $core 'ARCH7dSupervisor.ps1'))
            $mailDir=Join-Path $fixture 'Файлы Outlook'
            [void][IO.Directory]::CreateDirectory($mailDir)
            $source=Join-Path $mailDir 'почта.pst'
            [IO.File]::WriteAllBytes($source,[byte[]]@(1,2,3))
            $stub=Join-Path $fixture 'OutlookPOP3Archive.ps1'
            $code=@'
param([string]$Mode,[string]$SourcePst,[string]$ProfileName,[switch]$ConfirmTestArchive,
      [switch]$ConfirmLiveOutlookVerification,[int]$Limit,[int]$OlderThanMonths,[string]$ArchiveGrouping,
      [string[]]$IncludeFolderPath,[switch]$IncludeRootMail,[switch]$DisableArchivePstSizeLimit,
      [int]$ARCH7dInterruptAfterReturned,[string]$Transaction,[switch]$RecoverLiveInterrupted)
$ErrorActionPreference='Stop'
$expected=Join-Path $PSScriptRoot 'Файлы Outlook\почта.pst'
if($SourcePst -cne $expected -or $ProfileName -cne 'Outlook' -or -not $ConfirmTestArchive -or
   -not $ConfirmLiveOutlookVerification -or [Threading.Thread]::CurrentThread.GetApartmentState().ToString() -cne 'STA'){
    throw 'ARCH7d2 fixture common parameter mismatch'
}
$dir=Join-Path ([IO.Path]::GetDirectoryName($SourcePst)) 'OutlookPOP3Archive-Transactions'
$pending=Join-Path $dir 'ARCH4.pending'
$trace=Join-Path $dir 'fixture-trace.jsonl'
$tx='20261125-161734-1d203d2f'
if($Mode -ceq 'Archive'){
    if($Limit -ne 10 -or $OlderThanMonths -ne 60 -or $ArchiveGrouping -cne 'YearQuarter' -or
       -not $DisableArchivePstSizeLimit -or -not $IncludeRootMail -or $RecoverLiveInterrupted -or $Transaction -or
       $IncludeFolderPath.Count -ne 2 -or $IncludeFolderPath[0] -cne '\\почта\Входящие' -or $IncludeFolderPath[1] -cne '\\почта\Отправленные' -or
       $ARCH7dInterruptAfterReturned -notin @(0,2)){throw 'ARCH7d2 fixture Archive parameter mismatch'}
    $returned=if($ARCH7dInterruptAfterReturned -eq 2){2}else{10}
    $p=[ordered]@{Schema='2.6.5-ARCH4.Pending.1';VerificationPolicy='ARCH7bFreshWorkerSameOutlook';DeferredPolicy=$true;SourcePst=$SourcePst;Profile=$ProfileName;SourceStoreId='FAKE';TransactionId=$tx;MoveWorkerId=$PID;FixtureReturned=$returned}
    $json=ConvertTo-Json -InputObject $p -Compress
    $fs=[IO.FileStream]::new($pending,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
    try{$bytes=[Text.UTF8Encoding]::new($false).GetBytes($json);$fs.Write($bytes,0,$bytes.Length);$fs.Flush($true)}finally{$fs.Dispose()}
    $row=[ordered]@{Mode=$Mode;Pid=$PID;SourcePst=$SourcePst;Folders=$IncludeFolderPath;Interrupt=$ARCH7dInterruptAfterReturned}
    [IO.File]::AppendAllText($trace,((ConvertTo-Json -InputObject $row -Compress)+[char]10),[Text.UTF8Encoding]::new($false))
    if($ARCH7dInterruptAfterReturned -eq 2){throw 'ARCH7d2 fixture controlled interruption'}
    [pscustomobject]@{Schema='2.6.5-ARCH4.Returned.1';Status='BatchReturnedFreshWorkerResumeRequired';TransactionId=$tx}
    return
}
if($Mode -cne 'Resume' -or $Transaction -cne $tx -or -not $RecoverLiveInterrupted -or $Limit -ne 0 -or
   $OlderThanMonths -ne 0 -or $ArchiveGrouping -or $IncludeFolderPath -or $IncludeRootMail -or
   $DisableArchivePstSizeLimit -or $ARCH7dInterruptAfterReturned -ne 0){throw 'ARCH7d2 fixture Resume parameter mismatch'}
$p=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($pending,[Text.Encoding]::UTF8))
if($p.MoveWorkerId -eq $PID -or $p.TransactionId -cne $Transaction){throw 'ARCH7d2 fixture worker identity mismatch'}
$row=[ordered]@{Mode=$Mode;Pid=$PID;SourcePst=$SourcePst;TransactionId=$Transaction}
[IO.File]::AppendAllText($trace,((ConvertTo-Json -InputObject $row -Compress)+[char]10),[Text.UTF8Encoding]::new($false))
[IO.File]::Delete($pending)
[pscustomobject]@{Schema='2.6.5-ARCH4.Completed.1';Status='LiveInterruptedBatchRecovered';TransactionId=$Transaction;PendingCleared=$true;OutlookRestartRequired=$false;VerifyWorkerId=$PID;MoveWorkerId=[int]$p.MoveWorkerId;MoveInvocations=0;Planned=10;Verified=[int]$p.FixtureReturned;Reconciled=[int]$p.FixtureReturned;Indexed=[int]$p.FixtureReturned;Deferred=0;DeferredRecorded=0;Unprocessed=(10-[int]$p.FixtureReturned)}
'@
            [IO.File]::WriteAllText($stub,$code,[Text.UTF8Encoding]::new($true))
            $parameters=@{SourcePst=$source;ProfileName='Outlook';ConfirmTestArchive=$true;ConfirmLiveOutlookVerification=$true;BatchSize=10;MaxBatches=1;OlderThanMonths=60;ArchiveGrouping='YearQuarter';IncludeFolderPath=@('\\почта\Входящие','\\почта\Отправленные');IncludeRootMail=$true;MaxResumeAttempts=1;WorkerTimeoutSeconds=30}
            [pscustomobject]@{Controller=$controller;Source=$source;Directory=(Join-Path $mailDir 'OutlookPOP3Archive-Transactions');Parameters=$parameters;SourceHash=(Get-FileHash -LiteralPath $source).Hash}
        }
        function Assert-ARCH7d2PublicResult {
            param([object]$Fixture,[object]$Result,[int]$ExpectedExit,[int]$ExpectedVerified)
            $Result.ArchiveWorkers | Should -Be 1
            $Result.ResumeWorkers | Should -Be 1
            $Result.LastArchiveExitCode | Should -Be $ExpectedExit
            $Result.Verified | Should -Be $ExpectedVerified
            $Result.LastRecovery.Indexed | Should -Be $ExpectedVerified
            $Result.LastRecovery.MoveInvocations | Should -Be 0
            $Result.LastRecovery.PendingCleared | Should -BeTrue
            $Result.LastRecovery.MoveWorkerId | Should -Not -Be $Result.LastRecovery.VerifyWorkerId
            $Result.LastRecovery.MoveWorkerId | Should -Be $Result.LastArchiveWorkerId
            $Result.LastRecovery.VerifyWorkerId | Should -Not -Be $PID
            $Result.Unprocessed | Should -Be (10-$ExpectedVerified)
            [IO.File]::Exists((Join-Path $Fixture.Directory 'ARCH4.pending')) | Should -BeFalse
            (Get-FileHash -LiteralPath $Fixture.Source).Hash | Should -BeExactly $Fixture.SourceHash
            $trace=@(Get-Content -LiteralPath (Join-Path $Fixture.Directory 'fixture-trace.jsonl') -Encoding UTF8 | ForEach-Object {ConvertFrom-Json -InputObject $_})
            $trace.Count | Should -Be 2
            $trace[0].Mode | Should -BeExactly Archive
            $trace[1].Mode | Should -BeExactly Resume
            $trace[0].Pid | Should -Be $Result.LastArchiveWorkerId
            $trace[1].Pid | Should -Be $Result.LastRecovery.VerifyWorkerId
            $trace[0].SourcePst | Should -BeExactly $Fixture.Source
            $trace[0].Folders[1] | Should -BeExactly '\\почта\Отправленные'
            $journal=@(Get-Content -LiteralPath (Join-Path $Result.LogDirectory 'supervisor.jsonl') -Encoding UTF8 | ForEach-Object {ConvertFrom-Json -InputObject $_})
            $journal.Count | Should -Be 3
            $journal[0].Phase | Should -BeExactly ArchiveWorker
            $journal[1].Phase | Should -BeExactly ResumeWorker
            $journal[2].Phase | Should -BeExactly SupervisorCompleted
            @(Get-ChildItem -LiteralPath $Result.LogDirectory -Filter '*.stdout.log').Count | Should -Be 2
            @(Get-ChildItem -LiteralPath $Result.LogDirectory -Filter '*.stderr.log').Count | Should -Be 2
        }
    }
    It 'runs the unmodified public controller with real Archive and Resume child processes and Unicode options' {
        $fixture=New-ARCH7d2PublicFixture
        $parameters=$fixture.Parameters
        $r=& $fixture.Controller @parameters
        $r.Status | Should -BeExactly BatchLimitReached
        Assert-ARCH7d2PublicResult -Fixture $fixture -Result $r -ExpectedExit 0 -ExpectedVerified 10
    }
    It 'runs the public controller after a failed Archive and automatically recovers with a fresh child' {
        $fixture=New-ARCH7d2PublicFixture
        $parameters=$fixture.Parameters
        $r=& $fixture.Controller @parameters -InterruptAfterReturned 2
        $r.Status | Should -BeExactly RecoveredPendingBatch
        Assert-ARCH7d2PublicResult -Fixture $fixture -Result $r -ExpectedExit 1 -ExpectedVerified 2
        $logs=@(Get-ChildItem -LiteralPath $r.LogDirectory -Filter '*.stderr.log' | Select-String -Pattern 'ARCH7d2 fixture controlled interruption')
        $logs.Count | Should -Be 1
    }
    It 'executes public RecoverOnly with no pending and does not launch any child' {
        $fixture=New-ARCH7d2PublicFixture
        $r=& $fixture.Controller -SourcePst $fixture.Source -ProfileName Outlook -ConfirmTestArchive -ConfirmLiveOutlookVerification -RecoverOnly
        $r.Status | Should -BeExactly NoPendingBatch
        $r.ArchiveWorkers | Should -Be 0
        $r.ResumeWorkers | Should -Be 0
        @(Get-ChildItem -LiteralPath $r.LogDirectory -Filter '*.stdout.log').Count | Should -Be 0
        (Get-FileHash -LiteralPath $fixture.Source).Hash | Should -BeExactly $fixture.SourceHash
    }
}


Describe 'ARCH7e guarded all-POP3 age-only dispatcher' {
    BeforeAll {
        function New-ARCH7eFixture {
            $d=Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            [void][IO.Directory]::CreateDirectory($d)
            $other=Join-Path $d 'other'
            [void][IO.Directory]::CreateDirectory($other)
            $a=Join-Path $d 'a.pst';$b=Join-Path $d 'b.pst';$c=Join-Path $other 'c.pst'
            $imap=Join-Path $d 'imap.ost';$archive=Join-Path $d 'a.Archive-2020.pst'
            foreach($path in @($a,$b,$c,$imap,$archive)){[IO.File]::WriteAllBytes($path,[byte[]]@(1))}
            $sa=[pscustomobject]@{StoreID='A';FilePath=$a;DisplayName='A'}
            $sb=[pscustomobject]@{StoreID='B';FilePath=$b;DisplayName='B'}
            $sc=[pscustomobject]@{StoreID='C';FilePath=$c;DisplayName='C'}
            $si=[pscustomobject]@{StoreID='IMAP';FilePath=$imap;DisplayName='IMAP'}
            $sx=[pscustomobject]@{StoreID='ARCHIVE';FilePath=$archive;DisplayName='Archive'}
            $ns=[pscustomobject]@{CurrentProfileName='Outlook';Accounts=@([pscustomobject]@{AccountType=2;DeliveryStore=$sa},[pscustomobject]@{AccountType=1;DeliveryStore=$si},[pscustomobject]@{AccountType=2;DeliveryStore=$sb},[pscustomobject]@{AccountType=2;DeliveryStore=$sc});Stores=@($sa,$sb,$sc,$si,$sx)}
            $rows=@(Get-OPAARCH7eSourceRows -Namespace $ns -ProfileName Outlook)
            [pscustomobject]@{Namespace=$ns;Rows=$rows;A=$a;B=$b;C=$c;ArchiveStore=$sx;SourceStore=$sa}
        }
        function New-ARCH7eResult {
            param([string]$Status='NoEligibleMessages',[int]$Verified=0,[int]$Deferred=0,[int]$Unprocessed=0,[int]$Batches=0)
            [pscustomobject]@{Schema='2.6.5-ARCH7d.Supervisor.1';Status=$Status;Verified=$Verified;Deferred=$Deferred;Unprocessed=$Unprocessed;Batches=$Batches;ProductionReady=$false;AutomaticMoveRetryAllowed=$false;OutlookRestartRequired=$false;LastBatchResult=$null}
        }
    }
    It 'discovers only unique direct POP3 delivery stores without size gating or archive and IMAP selection' {
        $f=New-ARCH7eFixture
        $f.Rows.Count | Should -Be 3
        $f.Rows.SourcePst | Should -Contain $f.A
        $f.Rows.SourcePst | Should -Contain $f.B
        $f.Rows.SourcePst | Should -Contain $f.C
        $f.Rows.SourcePst | Should -Not -Contain $f.ArchiveStore.FilePath
        @($f.Rows | Where-Object {$_.Protocol -cne 'POP3'}).Count | Should -Be 0
        @($f.Rows | Group-Object Directory).Count | Should -Be 2
    }
    It 'rejects ambiguous shared POP3 delivery, archive as delivery, and cross-protocol store ownership' {
        $f=New-ARCH7eFixture
        $original=$f.Namespace.Accounts
        $f.Namespace.Accounts=$original+@([pscustomobject]@{AccountType=2;DeliveryStore=$f.SourceStore})
        {Get-OPAARCH7eSourceRows -Namespace $f.Namespace -ProfileName Outlook} | Should -Throw '*ambiguous POP3*'
        $f.Namespace.Accounts=$original+@([pscustomobject]@{AccountType=2;DeliveryStore=$f.ArchiveStore})
        {Get-OPAARCH7eSourceRows -Namespace $f.Namespace -ProfileName Outlook} | Should -Throw '*unsafe POP3*'
        $f.Namespace.Accounts=$original+@([pscustomobject]@{AccountType=1;DeliveryStore=$f.SourceStore})
        {Get-OPAARCH7eSourceRows -Namespace $f.Namespace -ProfileName Outlook} | Should -Throw '*non-POP3 account*'
        $f.Namespace.Accounts=$original+@([pscustomobject]@{AccountType=2;DeliveryStore=$null})
        {Get-OPAARCH7eSourceRows -Namespace $f.Namespace -ProfileName Outlook} | Should -Throw '*identity unavailable*'
    }
    It 'resolves exact shared-directory pending owner without modifying evidence and blocks foreign owners' {
        $f=New-ARCH7eFixture
        $members=@($f.Rows | Where-Object {$_.SourcePst -in @($f.A,$f.B)})
        $b=@($members | Where-Object {$_.SourcePst -eq $f.B})[0]
        [void][IO.Directory]::CreateDirectory($b.Directory)
        $path=Join-Path $b.Directory 'ARCH4.pending'
        Get-OPAARCH7ePendingOwner -Directory $b.Directory -Sources $members | Should -BeNullOrEmpty
        $record=[pscustomobject]@{Schema='2.6.5-ARCH4.Pending.1';TransactionId='20261125-173959-49d4a7fb';SourcePst=$b.SourcePst;SourceStoreId=$b.StoreId;Profile='Outlook';DeferredPolicy=$true;VerificationPolicy='ARCH7bFreshWorkerSameOutlook';MoveWorkerId=200}
        Write-OPAARCH4Pending -Path $path -Record $record
        $hash=(Get-FileHash -LiteralPath $path).Hash
        (Get-OPAARCH7ePendingOwner -Directory $b.Directory -Sources $members).SourcePst | Should -BeExactly $f.B
        {Get-OPAARCH7ePendingOwner -Directory $b.Directory -Sources @($members | Where-Object {$_.SourcePst -eq $f.A})} | Should -Throw '*not a uniquely discovered*'
        (Get-FileHash -LiteralPath $path).Hash | Should -BeExactly $hash
    }
    It 'processes pending owner first and selects fresh batches after proven partial recovery until exhaustion' {
        $f=New-ARCH7eFixture
        $script:eOwner=@($f.Rows | Where-Object {$_.SourcePst -eq $f.B})[0]
        $script:eCalls=New-Object 'System.Collections.Generic.List[string]'
        $r=Invoke-OPAARCH7eSourceSequence -Sources $f.Rows -MaxBatchesPerSource 3 -PendingOwner {
            param($directory,$members)
            if($null -ne $script:eOwner -and $script:eOwner.Directory -eq $directory){$script:eOwner}
        } -RunSource {
            param($row)
            $script:eCalls.Add($row.StoreId)
            if($row.StoreId -ceq 'B' -and $null -ne $script:eOwner){
                $script:eOwner=$null
                New-ARCH7eResult -Status RecoveredPendingBatch -Verified 2 -Deferred 1 -Unprocessed 7 -Batches 1
            }else{New-ARCH7eResult}
        }
        $r.Status | Should -BeExactly AllSourcesExhausted
        $r.SourcesExhausted | Should -Be 3
        $r.Verified | Should -Be 2
        $r.Deferred | Should -Be 1
        (@($script:eCalls.ToArray() | Where-Object {$_ -ne 'C'}) -join ',') | Should -BeExactly 'B,B,A'
        @($script:eCalls.ToArray() | Where-Object {$_ -eq 'C'}).Count | Should -Be 1
    }
    It 'holds other PSTs sharing a failed pending but continues independent directory' {
        $f=New-ARCH7eFixture
        $script:eOwner=@($f.Rows | Where-Object {$_.SourcePst -eq $f.B})[0]
        $script:eCalls=New-Object 'System.Collections.Generic.List[string]'
        $r=Invoke-OPAARCH7eSourceSequence -Sources $f.Rows -MaxBatchesPerSource 3 -PendingOwner {
            param($directory,$members)
            if($script:eOwner.Directory -eq $directory){$script:eOwner}
        } -RunSource {
            param($row)
            $script:eCalls.Add($row.StoreId)
            if($row.StoreId -ceq 'B'){New-ARCH7eResult -Status RecoveryAttemptsExhausted}else{New-ARCH7eResult}
        }
        $r.Status | Should -BeExactly PartialOrBlocked
        $script:eCalls.Count | Should -Be 2
        $script:eCalls.ToArray() | Should -Contain B
        $script:eCalls.ToArray() | Should -Contain C
        $script:eCalls.ToArray() | Should -Not -Contain A
        @($r.Sources | Where-Object {$_.SourcePst -eq $f.A})[0].Status | Should -BeExactly NotRunBlocked
        $r.SourcesExhausted | Should -Be 1
    }
    It 'never launches another source when child is still running or exit code unknown' {
        $f=New-ARCH7eFixture
        foreach($state in @('WorkerStillRunning','WorkerExitCodeUnavailable','RecoveryExitWithoutEvidence')){
            $script:eState=$state
            $script:eCalls=0
            $r=Invoke-OPAARCH7eSourceSequence -Sources $f.Rows -MaxBatchesPerSource 3 -PendingOwner {param($directory,$members)} -RunSource {
                param($row)
                $script:eCalls++
                New-ARCH7eResult -Status $script:eState
            }
            $script:eCalls | Should -Be 1
            $r.Status | Should -BeExactly PartialOrBlocked
            @($r.Sources | Where-Object {$_.Status -ceq 'NotRunBlocked'}).Count | Should -Be 2
        }
    }
    It 'honors per-source bounded batch cap, skip-only progress and zero-progress stop' {
        $f=New-ARCH7eFixture
        $script:eCalls=0
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 2 -PendingOwner {param($directory,$members)} -RunSource {
            param($row)
            $script:eCalls++
            New-ARCH7eResult -Status BatchLimitReached -Deferred 1 -Batches 1
        }
        $r.Status | Should -BeExactly PartialOrBlocked
        $r.Deferred | Should -Be 2
        $script:eCalls | Should -Be 2
        $r.Sources[0].Status | Should -BeExactly BatchLimitReached
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 3 -PendingOwner {param($directory,$members)} -RunSource {
            param($row)
            New-ARCH7eResult -Status RecoveredPendingBatch -Unprocessed 10 -Batches 1
        }
        $r.Sources[0].Status | Should -BeExactly StoppedNoProgress
        $r.Sources[0].Attempts | Should -Be 1
    }
    It 'ARCH8c5 waits through Outlook absence and not-ready then recognizes new process generation' {
        $script:c5probes=0;$script:c5delays=0;$script:c5notices=0
        $r=Wait-OPAARCH8c5Outlook -PreviousIdentity '100:1000' -Probe {
            $script:c5probes++
            if($script:c5probes -lt 3){[pscustomobject]@{ExitCode=40;MayInvokeAuto=$false}}
            else{[pscustomobject]@{ExitCode=0;MayInvokeAuto=$true;ProcessId=200;ProcessStartUtcTicks=2000}}
        } -Delay {$script:c5delays++} -OnWait {$script:c5notices++}
        $r.Identity | Should -BeExactly '200:2000'
        $r.Changed | Should -BeTrue
        $r.Waited | Should -BeTrue
        $script:c5delays | Should -Be 2
        $script:c5notices | Should -Be 1
    }
    It 'ARCH8c5 does not wait on wrong session or group and rejects missing identity' {
        foreach($code in @(30,41)){
            {Wait-OPAARCH8c5Outlook -Probe {[pscustomobject]@{ExitCode=$code;MayInvokeAuto=$false}} -Delay {throw 'unexpected delay'}} | Should -Throw '*unsafe session or group*'
        }
        {Wait-OPAARCH8c5Outlook -Probe {[pscustomobject]@{ExitCode=0;MayInvokeAuto=$true;ProcessId=0;ProcessStartUtcTicks=0}} -Delay {throw 'unexpected delay'}} | Should -Throw '*generation unavailable*'
    }
    It 'ARCH8c5 detects a quick Outlook restart even without observing the absent process' {
        $r=Wait-OPAARCH8c5Outlook -PreviousIdentity '100:1000' -Probe {[pscustomobject]@{ExitCode=0;MayInvokeAuto=$true;ProcessId=100;ProcessStartUtcTicks=2000}} -Delay {throw 'unexpected delay'}
        $r.Changed | Should -BeTrue
        $r.Waited | Should -BeFalse
        $r=Wait-OPAARCH8c5Outlook -PreviousIdentity '100:2000' -Probe {[pscustomobject]@{ExitCode=0;MayInvokeAuto=$true;ProcessId=100;ProcessStartUtcTicks=2000}} -Delay {throw 'unexpected delay'}
        $r.Changed | Should -BeFalse
    }
    It 'ARCH8c5 resumes pending after a confirmed reconnect and continues remaining mail' {
        $f=New-ARCH7eFixture
        $script:c5calls=0;$script:c5ready=0;$script:c5owner=$f.Rows[0]
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 0 -ConfirmDevLongArchive -PendingOwner {param($directory,$members) $script:c5owner} -OutlookReady {
            param($row,$previous)
            $script:c5ready++
            if($script:c5ready -eq 1){[pscustomobject]@{Identity='100:1000';Changed=$false}}
            else{[pscustomobject]@{Identity='200:2000';Changed=($previous -ceq '100:1000')}}
        } -RunSource {
            param($row)
            $script:c5calls++
            if($script:c5calls -eq 1){New-ARCH7eResult -Status RecoveryAttemptsExhausted}
            elseif($script:c5calls -eq 2){
                $script:c5owner=$null
                New-ARCH7eResult -Status RecoveredPendingBatch -Verified 103 -Deferred 1 -Unprocessed 396 -Batches 1
            }else{New-ARCH7eResult -Status NoEligibleMessages}
        }
        $r.Status | Should -BeExactly AllSourcesExhausted
        $r.Verified | Should -Be 103
        $r.Deferred | Should -Be 1
        $script:c5calls | Should -Be 3
    }
    It 'ARCH8c5 blocks failures with unchanged Outlook and never waits after uncertain worker exit' {
        $f=New-ARCH7eFixture
        foreach($status in @('RecoveryAttemptsExhausted','ArchiveFailedWithoutPending','WorkerStillRunning','WorkerExitCodeUnavailable','RecoveryExitWithoutEvidence')){
            $script:c5status=$status;$script:c5calls=0;$script:c5ready=0
            $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 0 -ConfirmDevLongArchive -PendingOwner {param($directory,$members)} -OutlookReady {
                param($row,$previous)
                $script:c5ready++
                [pscustomobject]@{Identity='100:1000';Changed=$false}
            } -RunSource {param($row) $script:c5calls++;New-ARCH7eResult -Status $script:c5status}
            $r.Status | Should -BeExactly PartialOrBlocked
            $r.Sources[0].Status | Should -BeExactly $status
            $script:c5calls | Should -Be 1
            $script:c5ready | Should -Be $(if($status -in @('RecoveryAttemptsExhausted','ArchiveFailedWithoutPending')){2}else{1})
        }
    }
    It 'ARCH8c4 continues long Auto after a closed empty interruption and reaches exhaustion' {
        $f=New-ARCH7eFixture
        $script:c4calls=0
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 0 -ConfirmDevLongArchive -PendingOwner {param($directory,$members)} -RunSource {
            param($row)
            $script:c4calls++
            if($script:c4calls -eq 1){New-ARCH7eResult -Status RecoveredPendingBatch -Unprocessed 10 -Batches 1}
            elseif($script:c4calls -eq 2){New-ARCH7eResult -Status BatchLimitReached -Verified 10 -Batches 1}
            else{New-ARCH7eResult -Status NoEligibleMessages}
        }
        $r.Status | Should -BeExactly AllSourcesExhausted
        $r.Verified | Should -Be 10
        $script:c4calls | Should -Be 3
    }
    It 'ARCH8c4 bounds consecutive empty recoveries and does not claim exhaustion' {
        $f=New-ARCH7eFixture
        $script:c4calls=0
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 0 -ConfirmDevLongArchive -PendingOwner {param($directory,$members)} -RunSource {
            param($row)
            $script:c4calls++
            New-ARCH7eResult -Status RecoveredPendingBatch -Unprocessed 10 -Batches 1
        }
        $r.Status | Should -BeExactly PartialOrBlocked
        $r.Sources[0].Status | Should -BeExactly StoppedNoProgress
        $r.Verified | Should -Be 0
        $r.Deferred | Should -Be 0
        $script:c4calls | Should -Be 3
    }
    It 'ARCH8c4 preserves the explicit cap and resets the empty recovery counter on progress' {
        $f=New-ARCH7eFixture
        $script:c4calls=0
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 1 -ConfirmDevLongArchive -PendingOwner {param($directory,$members)} -RunSource {
            param($row)
            $script:c4calls++
            New-ARCH7eResult -Status RecoveredPendingBatch -Unprocessed 10 -Batches 1
        }
        $r.Sources[0].Status | Should -BeExactly StoppedNoProgress
        $script:c4calls | Should -Be 1
        $script:c4calls=0
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 0 -ConfirmDevLongArchive -PendingOwner {param($directory,$members)} -RunSource {
            param($row)
            $script:c4calls++
            if($script:c4calls -in @(1,2,4,5)){New-ARCH7eResult -Status RecoveredPendingBatch -Unprocessed 10 -Batches 1}
            elseif($script:c4calls -eq 3){New-ARCH7eResult -Status BatchLimitReached -Deferred 1 -Batches 1}
            else{New-ARCH7eResult -Status NoEligibleMessages}
        }
        $r.Status | Should -BeExactly AllSourcesExhausted
        $r.Deferred | Should -Be 1
        $script:c4calls | Should -Be 6
    }
    It 'blocks a burst of attachment export failures and does not report exhaustion' {
        $f=New-ARCH7eFixture
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 3 -PendingOwner {param($directory,$members)} -RunSource {
            param($row)
            $x=New-ARCH7eResult -Status BatchLimitReached -Deferred 10 -Batches 1
            $x.LastBatchResult=[pscustomobject]@{Planned=10;SkipReasons=@([pscustomobject]@{Reason='AttachmentExportFailed';Count=10})}
            $x
        }
        $r.Sources[0].Status | Should -BeExactly StoppedOnExportFailureBurst
        $r.Sources[0].Attempts | Should -Be 1
    }
    It 'continues long Auto after a durable export failure burst and reaches exhaustion' {
        $f=New-ARCH7eFixture
        $script:c3calls=0
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($f.Rows[0]) -MaxBatchesPerSource 0 -ConfirmDevLongArchive -PendingOwner {param($directory,$members)} -RunSource {
            param($row)
            $script:c3calls++
            if($script:c3calls -eq 1){
                $x=New-ARCH7eResult -Status BatchLimitReached -Deferred 10 -Batches 1
                $x.LastBatchResult=[pscustomobject]@{Planned=10;SkipReasons=@([pscustomobject]@{Reason='AttachmentExportFailed';Count=10})}
                $x
            }else{New-ARCH7eResult -Status NoEligibleMessages}
        }
        $r.Status | Should -BeExactly AllSourcesExhausted
        $r.Deferred | Should -Be 10
        $script:c3calls | Should -Be 2
    }
    It 'accepts only explicit DEV Auto age-only defaults and rejects legacy policy or writer keys before COM' {
        $main=Join-Path $script:root 'OutlookPOP3Archive.ps1'
        $r=& $main -Mode Auto -ConfirmDevAutoArchive -WhatIf
        $r.Status | Should -BeExactly NoOutlookOrPersistentWrites
        $r.BatchSize | Should -Be 10
        $r.OlderThanMonths | Should -Be 12
        $r.ArchiveGrouping | Should -BeExactly YearQuarter
        $r.IncludeRootMail | Should -BeTrue
        $r.DisableStoragePolicy | Should -BeTrue
        $r.DisableArchivePstSizeLimit | Should -BeTrue
        $r.DurabilityMode | Should -BeExactly Safe
        $r.ProductionReady | Should -BeFalse
        {& $main -Mode Auto -ConfirmDevAutoArchive -WhatIf -Limit 11} | Should -Throw '*age-only*'
        {& $main -Mode Auto -ConfirmDevAutoArchive -WhatIf -SourcePst 'fake.pst'} | Should -Throw '*unsupported Auto DEV parameter*'
        {& $main -Mode Auto -ConfirmDevAutoArchive -WhatIf -DisableStoragePolicy:$false} | Should -Throw '*age-only*'
        {& $main -Mode Auto -ConfirmDevAutoArchive -WhatIf -DurabilityMode Fast} | Should -Throw '*age-only*'
        {& $main -Mode Auto -WhatIf -AutoDevMaxBatches 1} | Should -Throw '*requires ConfirmDevAutoArchive*'
        {& $main -Mode Auto -WhatIf} | Should -Throw
    }
    It 'runs actual public Auto entry and controller on isolated fake discovery with two real child processes' {
        $fixture=Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        foreach($dirName in @('Core\Archive','Core\Runtime','mail')){[void][IO.Directory]::CreateDirectory((Join-Path $fixture $dirName))}
        foreach($relative in @('Core/Archive/ARCH2aMoveOutcomeFence.ps1','Core/Archive/ARCH7eAuto.ps1','Core/Archive/ARCH7dSupervisor.ps1','Core/Archive/ARCH6Orchestration.ps1','Invoke-OPALiveArchiveBatches.ps1')){
            [IO.File]::Copy((Join-Path $script:root $relative),(Join-Path $fixture $relative))
        }
        $autoMain=Join-Path $fixture 'AutoEntry.ps1'
        [IO.File]::Copy((Join-Path $script:root 'OutlookPOP3Archive.ps1'),$autoMain)
        $a=Join-Path $fixture 'mail\a.pst';$b=Join-Path $fixture 'mail\b.pst';$imap=Join-Path $fixture 'mail\imap.ost'
        foreach($path in @($a,$b,$imap)){[IO.File]::WriteAllBytes($path,[byte[]]@(1,2,3))}
        # Fake only the COM boundary in a disposable copy; no Outlook activation.
        $com=@'
function New-OPAComSession {
    param([string]$ProfileName,[switch]$AttachOnly)
    if(-not $AttachOnly){throw 'fixture requires AttachOnly'}
    $root='__FIXTURE_ROOT__'
    $sa=[pscustomobject]@{StoreID='A';FilePath=(Join-Path $root 'mail\a.pst')}
    $sb=[pscustomobject]@{StoreID='B';FilePath=(Join-Path $root 'mail\b.pst')}
    $si=[pscustomobject]@{StoreID='I';FilePath=(Join-Path $root 'mail\imap.ost')}
    $ns=[pscustomobject]@{CurrentProfileName='Outlook';Accounts=@([pscustomobject]@{AccountType=2;DeliveryStore=$sa},[pscustomobject]@{AccountType=1;DeliveryStore=$si},[pscustomobject]@{AccountType=2;DeliveryStore=$sb});Stores=@($sa,$sb,$si)}
    [pscustomobject]@{Attached=$true;ProfileName='Outlook';Namespace=$ns}
}
function Close-OPAComSession {param($Session)}
'@
        [IO.File]::WriteAllText((Join-Path $fixture 'Core/Runtime/ComManager.ps1'),$com.Replace('__FIXTURE_ROOT__',$fixture.Replace("'","''")),[Text.UTF8Encoding]::new($true))
        $stub=@'
param([string]$Mode,[string]$SourcePst,[string]$ProfileName,[switch]$ConfirmTestArchive,[switch]$ConfirmLiveOutlookVerification,[int]$Limit,[int]$OlderThanMonths,[string]$ArchiveGrouping,[switch]$DisableArchivePstSizeLimit,[switch]$IncludeRootMail)
if($Mode -cne 'Archive' -or $ProfileName -cne 'Outlook' -or -not $ConfirmTestArchive -or -not $ConfirmLiveOutlookVerification -or
   $Limit -ne 10 -or $OlderThanMonths -ne 12 -or $ArchiveGrouping -cne 'YearQuarter' -or -not $IncludeRootMail -or -not $DisableArchivePstSizeLimit -or
   [IO.Path]::GetFileName($SourcePst) -cnotin @('a.pst','b.pst')){throw 'ARCH7e fixture invalid worker options'}
[IO.File]::AppendAllText((Join-Path $PSScriptRoot 'calls.txt'),([IO.Path]::GetFileName($SourcePst)+[char]10),[Text.UTF8Encoding]::new($false))
[pscustomobject]@{Schema='2.6.5-ARCH4.Completed.1';Status='BatchCompletedNoMoves';Planned=0;Verified=0;Indexed=0;DeferredRecorded=0}
'@
        [IO.File]::WriteAllText((Join-Path $fixture 'OutlookPOP3Archive.ps1'),$stub,[Text.UTF8Encoding]::new($true))
        $r=& $autoMain -Mode Auto -ConfirmDevAutoArchive -AutoDevMaxBatches 1
        $r.Status | Should -BeExactly AllSourcesExhausted
        $r.SourcesDiscovered | Should -Be 2
        $r.SourcesExhausted | Should -Be 2
        ((Get-Content -LiteralPath (Join-Path $fixture 'calls.txt')) -join ',') | Should -BeExactly 'a.pst,b.pst'
        $r.Verified | Should -Be 0
        $r.ProductionReady | Should -BeFalse
    }
    It 'returns NoPop3Sources without any write or Archive callback' {
        $r=Invoke-OPAARCH7eSourceSequence -Sources @() -MaxBatchesPerSource 1 -PendingOwner {throw 'unexpected pending'} -RunSource {throw 'unexpected Archive'}
        $r.Status | Should -BeExactly NoPop3Sources
        $r.SourcesDiscovered | Should -Be 0
        $r.Verified | Should -Be 0
    }
}

}


Describe 'ARCH8a3 isolated post-Move exception disposition' {
    BeforeEach {
        $global:OPADurabilityMode='Safe'
        Mock Test-OPA265ARCH2bWitnessSchema {$true}
    }
    AfterEach {
        Close-OPADuplicateJournalStreams
        Close-OPAStepJournalStreams
    }
    It 'commits 498 verified receipts, holds one failed receipt, and never indexes it' {
        $f=New-ARCH4Fixture -Count 500 -Returned 499
        $f.Transaction.State.PlannedItems[499] | Add-Member -NotePropertyName ArchiveDate -NotePropertyValue '2020-01-01T00:00:00'
        $f.Steps+=@([pscustomobject]@{Step='Skipped';EntryId='S500';SourceFolderPath=$script:sourceFolder;TargetFolderPath=$script:targetFolder;ArchivePst=$f.Archive;ReceivedTime='2020-01-01T00:00:00';Message='ARCH6f3a deferred AttachmentTypeUnsupported: ARCH5 AttachmentTypeUnsupported: index=1 type=5 bytes=1'})
        Save-ARCH4Fixture -Fixture $f -Interrupted
        Save-OPAArchiveTransaction -Transaction $f.Transaction -Status Running -Step 'ARCH4 Awaiting Restart' -WriteCheckpoint
        $s=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 499
        $v.Verified=$false;$v.EntryIdsVerified=$false;$v.MissingEntryIds=@('ARCHIVE_ITEM_NOT_VERIFIED:S250')
        $r=Complete-OPAARCH7cInterruptedBatch -Transaction $f.Transaction -State $s -Verification $v -SourceStoreId STORE -ProfileName Outlook -ConfirmDevLongArchive
        $r.Verified | Should -Be 498
        $r.Reconciled | Should -Be 498
        $r.Indexed | Should -Be 498
        $r.VerificationHeld | Should -Be 1
        $r.Deferred | Should -Be 2
        $r.DeferredRecorded | Should -Be 2
        $r.MoveInvocations | Should -Be 0
        $index=Import-OPADuplicateIndex -ArchivePst $f.Archive
        (Test-OPADuplicateEntry -Index $index -SourceEntryId S250) | Should -BeNullOrEmpty
        (Test-OPADuplicateEntry -Index $index -SourceEntryId S251) | Should -Not -BeNullOrEmpty
        $ids=@(Get-OPAARCH6DeferredIds -SourcePst $f.Transaction.State.SourcePst -SourceStoreId STORE -ProfileName Outlook -Directory ([IO.Path]::GetDirectoryName($f.Transaction.Path)))
        $ids.Count | Should -Be 2
        $ids | Should -Contain S250
        $ids | Should -Contain S500
        $s=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $r2=Complete-OPAARCH7cInterruptedBatch -Transaction $f.Transaction -State $s -Verification $v -SourceStoreId STORE -ProfileName Outlook -ConfirmDevLongArchive
        $r2.Verified | Should -Be 498
        $r2.VerificationHeld | Should -Be 1
    }
    It 'rejects global source failure even alongside an item failure' {
        $f=New-ARCH4Fixture
        $s=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 3
        $v.Verified=$false;$v.EntryIdsVerified=$false;$v.MissingEntryIds=@('ARCHIVE_ITEM_NOT_VERIFIED:S1','SOURCE_FOLDER_UNREADABLE:fake')
        {Complete-OPAARCH4VerifiedBatch -Transaction $f.Transaction -State $s -Verification $v -SourceStoreId STORE -AllowItemHold} | Should -Throw '*non-item verification failure*'
        Test-Path -LiteralPath (Get-OPAARCH8a3HoldPath -Transaction $f.Transaction) | Should -BeFalse
    }
    It 'holds multiple item-local failures without relying on a known root cause' {
        $f=New-ARCH4Fixture
        $s=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 3
        $v.Verified=$false;$v.EntryIdsVerified=$false;$v.MissingEntryIds=@('ARCHIVE_ITEM_NOT_VERIFIED:S1','STILL_IN_SOURCE:S2')
        $v.WarningEntryIds=@('STALE_ARCHIVE_ENTRYID_VERIFIED_BY_FINGERPRINT:S3')
        $h=@(Get-OPAARCH8a3ItemFailures -State $s -Verification $v)
        $h.Count | Should -Be 3
        $h[0].Reasons[0] | Should -BeExactly ARCHIVE_ITEM_NOT_VERIFIED
    }
    It 'refuses a new failed identity after durable hold is sealed' {
        $f=New-ARCH4Fixture
        $s=Get-OPAARCH4ReturnedState -Transaction $f.Transaction -Steps $f.Steps -Events $f.Events -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 3
        $v.Verified=$false;$v.EntryIdsVerified=$false;$v.MissingEntryIds=@('ARCHIVE_ITEM_NOT_VERIFIED:S1')
        $h=@(Get-OPAARCH8a3ItemFailures -State $s -Verification $v)
        @(Save-OPAARCH8a3Hold -Transaction $f.Transaction -State $s -Failures $h -SourceStoreId STORE).Count | Should -Be 1
        $v.MissingEntryIds=@('ARCHIVE_ITEM_NOT_VERIFIED:S2')
        $h=@(Get-OPAARCH8a3ItemFailures -State $s -Verification $v)
        {Save-OPAARCH8a3Hold -Transaction $f.Transaction -State $s -Failures $h -SourceStoreId STORE} | Should -Throw '*additional failure*'
    }
    It 'recognizes a sanitized unknown pre-claim read failure only in the new evidence form' {
        Get-OPAARCH6DeferredReason -Message 'ARCH8a3 item read failed: System.Runtime.InteropServices.COMException; HResult=-2147467259' | Should -BeExactly UnknownItemPreMove
        Get-OPAARCH6DeferredReason -Message 'unknown journal write failure' | Should -BeNullOrEmpty
    }
}


Describe 'ARCH8c1 completed all-Held history and missing-index fence' {
    BeforeEach {
        $global:OPADurabilityMode='Safe'
        Mock Test-OPA265ARCH2bWitnessSchema {$true}
        $script:c1=New-ARCH4Fixture -Count 10
        Save-ARCH4Fixture -Fixture $script:c1 -Interrupted
        Save-OPAArchiveTransaction -Transaction $script:c1.Transaction -Status Running -Step 'ARCH4 Awaiting Restart' -WriteCheckpoint
        [IO.File]::WriteAllBytes($script:c1.Archive,[byte[]]@(1,2,3))
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $script:c1.Transaction -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 10
        $v.Verified=$false;$v.EntryIdsVerified=$false
        $v.MissingEntryIds=@(1..10 | ForEach-Object {'ARCHIVE_ITEM_NOT_VERIFIED:S'+$_})
        $script:c1result=Complete-OPAARCH7cInterruptedBatch -Transaction $script:c1.Transaction -State $state -Verification $v -SourceStoreId STORE -ProfileName Outlook -ConfirmDevLongArchive
        $script:c1dir=[IO.Path]::GetDirectoryName($script:c1.Transaction.Path)
        $script:c1ids=@(Get-OPAARCH6DeferredIds -SourcePst $script:c1.Transaction.State.SourcePst -SourceStoreId STORE -ProfileName Outlook -Directory $script:c1dir)
        $script:c1next=New-OPAArchiveTransaction -SourcePst $script:c1.Transaction.State.SourcePst -ArchivePst '' -Limit 500 -ArchiveGrouping Year -AccountEmail 'fake@invalid' -DurabilityMode Safe
        Save-OPAArchiveTransaction -Transaction $script:c1next -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint
        $script:c1parts=@([pscustomobject]@{Path=$script:c1.Archive;Year=2020;Part=1})
    }
    AfterEach {
        Close-OPADuplicateJournalStreams
        Close-OPAStepJournalStreams
    }
    It 'permits fresh 500 batch after 10 held returns without manufacturing an index or verified receipt' {
        $script:c1result.Verified | Should -Be 0
        $script:c1result.VerificationHeld | Should -Be 10
        $script:c1ids.Count | Should -Be 10
        $proof=Assert-OPAARCH8c1MissingIndexProof -Transaction $script:c1next -SourceStoreId STORE -ExistingArchiveParts $script:c1parts -DeferredEntryIds $script:c1ids
        $proof.Status | Should -BeExactly MissingIndexProvenAllHeld
        $proof.Held | Should -Be 10
        $proof.ArchiveParts | Should -Be 1
        $proof.IndexCreated | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:c1dir 'DuplicateIndex.json') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:c1dir 'DuplicateIndex.jsonl') | Should -BeFalse
    }
    It 'reuses an additional correctly named archive part without historical Held evidence' {
        $extra=Join-Path ([IO.Path]::GetDirectoryName($script:c1.Archive)) 'fake.Archive-2021.pst'
        [IO.File]::WriteAllBytes($extra,[byte[]]@(1))
        $parts=$script:c1parts+@([pscustomobject]@{Path=$extra;Year=2021;Part=1})
        $proof=Assert-OPAARCH8c1MissingIndexProof -Transaction $script:c1next -SourceStoreId STORE -ExistingArchiveParts $parts -DeferredEntryIds $script:c1ids
        $proof.Status | Should -BeExactly MissingIndexProvenAllHeld
        $proof.ArchiveParts | Should -Be 2
        $proof.ExistingPartsWithoutHeldHistory | Should -Be 1
    }
    It 'refuses a missing exclusion or mismatched store identity' {
        $ids=@($script:c1ids | Where-Object {$_ -ne 'S1'})
        {Assert-OPAARCH8c1MissingIndexProof -Transaction $script:c1next -SourceStoreId STORE -ExistingArchiveParts $script:c1parts -DeferredEntryIds $ids} | Should -Throw '*not uniquely excluded*'
        {Assert-OPAARCH8c1MissingIndexProof -Transaction $script:c1next -SourceStoreId FOREIGN -ExistingArchiveParts $script:c1parts -DeferredEntryIds $script:c1ids} | Should -Throw
    }
    It 'refuses orphan journals and never silently recreates a missing verified index' {
        $orphan=Join-Path $script:c1dir '20000101-000000-abcdef00.steps.jsonl'
        [IO.File]::WriteAllText($orphan,'synthetic orphan')
        {Assert-OPAARCH8c1MissingIndexProof -Transaction $script:c1next -SourceStoreId STORE -ExistingArchiveParts $script:c1parts -DeferredEntryIds $script:c1ids} | Should -Throw '*orphan journal*'
        Remove-Item -LiteralPath $orphan
        $script:c1.Transaction.State.Verified=1
        Save-OPAArchiveTransaction -Transaction $script:c1.Transaction -Status Completed -Step 'ARCH4 Batch Verified' -WriteCheckpoint
        {Assert-OPAARCH8c1MissingIndexProof -Transaction $script:c1next -SourceStoreId STORE -ExistingArchiveParts $script:c1parts -DeferredEntryIds $script:c1ids} | Should -Throw '*verified history*'
    }
    It 'keeps sender mismatch unverified while reporting only safe diagnostic codes' {
        $mail=[pscustomobject]@{Class=43;Subject='Fake';SenderEmailAddress=''}
        $expected=[pscustomobject]@{Subject='Fake';Sender='synthetic@invalid';SourceEntryId='S1';ArchiveEntryId='A1';SourceSemanticWitness=[pscustomobject]@{SenderSha256=(Get-OPA265ARCH2bTextSha256 -Text 'synthetic@invalid')}}
        $out=@(Test-OPAArchiveItemFingerprint -Item $mail -Expected $expected -ReportDirectFailure -DiagnoseSenderMismatch 6>&1)
        $out[-1] | Should -BeFalse
        $diag=($out | Where-Object {$_ -is [System.Management.Automation.InformationRecord]} | Out-String -Width 4096)
        $diag | Should -Match 'DestinationSenderEmpty'
        $diag | Should -Match 'PlanMatchesSourceWitness'
        $diag | Should -Match 'DestinationDiffersFromSourceWitness'
        $diag | Should -Not -Match 'synthetic@invalid'
    }
}


Describe 'ARCH8c2 new accounting epoch for existing archive PSTs' {
    BeforeEach {
        $global:OPADurabilityMode='Safe'
        $script:c2dir=Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($script:c2dir)
        $script:c2source=Join-Path $script:c2dir 'clean.pst'
        $script:c2archive=Join-Path $script:c2dir 'clean.Archive-2020.pst'
        $script:c2part2=Join-Path $script:c2dir 'clean.Archive-2020-02.pst'
        $script:c2foreign=Join-Path $script:c2dir 'PersonalArchive.pst'
        foreach($p in @($script:c2source,$script:c2archive,$script:c2part2,$script:c2foreign)){[IO.File]::WriteAllBytes($p,[byte[]]@(1,2,3))}
        $script:c2next=New-OPAArchiveTransaction -SourcePst $script:c2source -ArchivePst '' -Limit 500 -ArchiveGrouping YearQuarter -AccountEmail 'clean@invalid' -DurabilityMode Safe
        Save-OPAArchiveTransaction -Transaction $script:c2next -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint
        $script:c2parts=@(Get-OPAArchivePstPartsOnDiskAll -SourcePst $script:c2source)
        $script:c2txdir=[IO.Path]::GetDirectoryName($script:c2next.Path)
    }
    AfterEach {
        Close-OPADuplicateJournalStreams
        Close-OPAStepJournalStreams
    }
    It 'uses existing named parts with no history and ignores unrelated personal archive' {
        $script:c2parts.Count | Should -Be 2
        @($script:c2parts.Path) | Should -Contain $script:c2archive
        @($script:c2parts.Path) | Should -Contain $script:c2part2
        @($script:c2parts.Path) | Should -Not -Contain $script:c2foreign
        $proof=Assert-OPAARCH8c1MissingIndexProof -Transaction $script:c2next -SourceStoreId STORE -ExistingArchiveParts $script:c2parts -DeferredEntryIds @()
        $proof.Status | Should -BeExactly MissingIndexNewHistory
        $proof.ArchiveParts | Should -Be 2
        $proof.ExistingPartsWithoutHeldHistory | Should -Be 2
        $proof.Held | Should -Be 0
        $proof.IndexCreated | Should -BeFalse
        $proof.HistoricalIndexReconstructed | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:c2txdir 'DuplicateIndex.jsonl') | Should -BeFalse
        (Get-Item -LiteralPath $script:c2archive).Length | Should -Be 3
        (Get-Item -LiteralPath $script:c2part2).Length | Should -Be 3
    }
    It 'refuses an unrelated filename even if explicitly supplied as an archive part' {
        $parts=$script:c2parts+@([pscustomobject]@{Path=$script:c2foreign;Year=2020;Part=3})
        {Assert-OPAARCH8c1MissingIndexProof -Transaction $script:c2next -SourceStoreId STORE -ExistingArchiveParts $parts -DeferredEntryIds @()} | Should -Throw '*invalid existing archive part*'
    }
    It 'allows another fresh batch after a completed zero-move recovery with no index' {
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $script:c2next -SourceStoreId STORE
        $v=New-ARCH4Verification -Count 0
        $r=Complete-OPAARCH7cInterruptedBatch -Transaction $script:c2next -State $state -Verification $v -SourceStoreId STORE -ProfileName Outlook -ConfirmDevLongArchive
        $r.Verified | Should -Be 0
        $next=New-OPAArchiveTransaction -SourcePst $script:c2source -ArchivePst '' -Limit 500 -ArchiveGrouping YearQuarter -AccountEmail 'clean@invalid' -DurabilityMode Safe
        Save-OPAArchiveTransaction -Transaction $next -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint
        $proof=Assert-OPAARCH8c1MissingIndexProof -Transaction $next -SourceStoreId STORE -ExistingArchiveParts $script:c2parts -DeferredEntryIds @()
        $proof.Status | Should -BeExactly MissingIndexNewHistory
    }
    It 'does not treat surviving incomplete historical checkpoint as deleted history' {
        $next=New-OPAArchiveTransaction -SourcePst $script:c2source -ArchivePst '' -Limit 500 -ArchiveGrouping YearQuarter -AccountEmail 'clean@invalid' -DurabilityMode Safe
        Save-OPAArchiveTransaction -Transaction $next -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint
        {Assert-OPAARCH8c1MissingIndexProof -Transaction $next -SourceStoreId STORE -ExistingArchiveParts $script:c2parts -DeferredEntryIds @()} | Should -Throw '*incomplete or verified history*'
    }
    It 'does not accept orphan deferred history as a clean reset' {
        [IO.File]::WriteAllText((Join-Path $script:c2txdir 'ARCH6-deferred-20000101-000000-abcdef00.jsonl'),'orphan')
        {Assert-OPAARCH8c1MissingIndexProof -Transaction $script:c2next -SourceStoreId STORE -ExistingArchiveParts $script:c2parts -DeferredEntryIds @()} | Should -Throw '*orphan journal*'
    }
}


Describe 'ARCH8c3 autonomous terminal Move exception disposition' {
    BeforeEach {
        $global:OPADurabilityMode='Safe'
        Mock Test-OPA265ARCH2bWitnessSchema {$true}
        $script:c3=New-ARCH4Fixture -Count 500 -Returned 104
        $script:c3.Steps=@($script:c3.Steps | Select-Object -SkipLast 1)
        $script:c3claim=$script:c3.Steps[-1]
        $script:c3tx=$script:c3.Transaction
        $script:c3dir=[IO.Path]::GetDirectoryName($script:c3tx.Path)
    }
    AfterEach {
        Close-OPADuplicateJournalStreams
        Close-OPAStepJournalStreams
    }
    It 'recovers real 103-return plus one indeterminate claim shape, indexes only verified returns and excludes the unknown item' {
        Save-ARCH4Fixture -Fixture $script:c3 -Interrupted
        $c=$script:c3claim
        Save-OPAArchiveTransaction -Transaction $script:c3tx -Status Failed -Step 'Move Indeterminate' -EntryId $c.EntryId -SourceFolderPath $c.SourceFolderPath -TargetFolderPath $c.TargetFolderPath -ArchivePst $c.ArchivePst -Message 'Outlook COM Move outcome unknown; independent reconciliation required; no automatic retry.' -WriteCheckpoint
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $script:c3tx -SourceStoreId STORE -AllowIndeterminateItem
        $state.Claimed | Should -Be 104
        $state.Returned | Should -Be 103
        $state.IndeterminateRows.Count | Should -Be 1
        $v=New-ARCH4Verification -Count 103
        $r=Complete-OPAARCH7cInterruptedBatch -Transaction $script:c3tx -State $state -Verification $v -SourceStoreId STORE -ProfileName Outlook -ConfirmDevLongArchive
        $r.Verified | Should -Be 103
        $r.Indeterminate | Should -Be 1
        $r.Deferred | Should -Be 1
        $r.Unprocessed | Should -Be 396
        $r.MoveInvocations | Should -Be 0
        $r.DeferredRecorded | Should -Be 1
        $ids=@(Get-OPAARCH6DeferredIds -SourcePst $script:c3tx.State.SourcePst -SourceStoreId STORE -ProfileName Outlook -Directory $script:c3dir)
        $ids.Count | Should -Be 1
        $ids | Should -Contain S104
        $idx=Import-OPADuplicateIndex -ArchivePst $script:c3.Archive
        (Test-OPADuplicateEntry -Index $idx -SourceEntryId S103).ArchiveEntryId | Should -BeExactly A103
        (Test-OPADuplicateEntry -Index $idx -SourceEntryId S104) | Should -BeNullOrEmpty
    }
    It 'retains a terminal claim without return as unknown after worker interruption' {
        $state=Get-OPAARCH4ReturnedState -Transaction $script:c3tx -Steps $script:c3.Steps -Events $script:c3.Events -SourceStoreId STORE -AllowIndeterminateItem
        $state.IndeterminateRows[0].EntryId | Should -BeExactly S104
        $state.Returned | Should -Be 103
        {Get-OPAARCH4ReturnedState -Transaction $script:c3tx -Steps $script:c3.Steps -Events $script:c3.Events -SourceStoreId STORE} | Should -Throw '*unresolved claim*'
    }
    It 'does not accept a claim missing its durable intent' {
        {Get-OPAARCH4ReturnedState -Transaction $script:c3tx -Steps $script:c3.Steps -Events @($script:c3.Events | Select-Object -SkipLast 1) -SourceStoreId STORE -AllowIndeterminateItem} | Should -Throw '*Intent missing*'
    }
    It 'does not accept unknown claim route substitution' {
        $c=$script:c3claim
        $steps=$script:c3.Steps+@([pscustomobject]@{Step='Move Indeterminate';EntryId=$c.EntryId;ArchivePst=$c.ArchivePst;SourceFolderPath=$c.SourceFolderPath;TargetFolderPath='wrong'})
        {Get-OPAARCH4ReturnedState -Transaction $script:c3tx -Steps $steps -Events $script:c3.Events -SourceStoreId STORE -AllowIndeterminateItem} | Should -Throw '*route mismatch*'
    }
    It 'recovers prior returned items as Held plus one unknown, without inventing an index, and permits next archive' {
        $f=New-ARCH4Fixture -Count 4 -Returned 2
        $f.Steps=@($f.Steps | Select-Object -SkipLast 1)
        Save-ARCH4Fixture -Fixture $f -Interrupted
        [IO.File]::WriteAllBytes($f.Archive,[byte[]]@(1,2,3))
        $tx=$f.Transaction
        $s=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE -AllowIndeterminateItem
        $v=New-ARCH4Verification -Count 1
        $v.Verified=$false;$v.EntryIdsVerified=$false;$v.MissingEntryIds=@('ARCHIVE_ITEM_NOT_VERIFIED:S1')
        $r=Complete-OPAARCH7cInterruptedBatch -Transaction $tx -State $s -Verification $v -SourceStoreId STORE -ProfileName Outlook -ConfirmDevLongArchive
        $r.Verified | Should -Be 0
        $r.Deferred | Should -Be 2
        $r.Unprocessed | Should -Be 2
        $dir=[IO.Path]::GetDirectoryName($tx.Path)
        $ids=@(Get-OPAARCH6DeferredIds -SourcePst $tx.State.SourcePst -SourceStoreId STORE -ProfileName Outlook -Directory $dir)
        $ids | Should -Contain S1
        $ids | Should -Contain S2
        $next=New-OPAArchiveTransaction -SourcePst $tx.State.SourcePst -ArchivePst '' -Limit 500 -ArchiveGrouping YearQuarter -AccountEmail 'fake@invalid' -DurabilityMode Safe
        Save-OPAArchiveTransaction -Transaction $next -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint
        $proof=Assert-OPAARCH8c1MissingIndexProof -Transaction $next -SourceStoreId STORE -ExistingArchiveParts @([pscustomobject]@{Path=$f.Archive}) -DeferredEntryIds $ids
        $proof.Status | Should -BeExactly MissingIndexProvenAllHeld
        Test-Path -LiteralPath (Join-Path $dir 'DuplicateIndex.jsonl') | Should -BeFalse
    }
}

Describe 'ARCH8c6 real folder names and historical Held review' {
    BeforeAll {. (Join-Path $script:root 'Core/Archive/ARCH8c6HeldReview.ps1')}
    It 'uses original names for slash, literal percent sequence, and nested backslash' {
        $parent=[pscustomobject]@{Name='Dept/2020';FolderPath='\\DeptStore\Dept%2F2020';StoreID='S'}
        $middle=[pscustomobject]@{Name='Literal%2F';FolderPath='\\DeptStore\Dept%2F2020\Literal%252F';StoreID='S';Parent=$parent}
        $leaf=[pscustomobject]@{Name='A\B';FolderPath='\\DeptStore\Dept%2F2020\Literal%252F\A%5CB';StoreID='S';Parent=$middle}
        $names=@(Get-OPAARCH8c6FolderNames -SourceFolderPath $leaf.FolderPath -SourceFolderObject $leaf)
        ($names -join '|') | Should -BeExactly 'Dept/2020|Literal%2F|A\B'
    }
    It 'rejects missing or changed real ancestry rather than creating an encoded lookalike' {
        $leaf=[pscustomobject]@{Name='Wrong';FolderPath='\\Store\Wrong';StoreID='S'}
        {Get-OPAARCH8c6FolderNames -SourceFolderPath '\\Store\A%2FB' -SourceFolderObject $leaf} | Should -Throw '*FolderRouteUnavailable*'
        {Get-OPAARCH8c6FolderNames -SourceFolderPath '\\Store\A%2FB'} | Should -Throw '*FolderRouteUnavailable*'
    }
    It 'finds the actual encoded provider path and not a literal percent lookalike' {
        $wrong=[pscustomobject]@{Name='A%2FB';FolderPath='\\Archive\A%252FB'}
        $right=[pscustomobject]@{Name='A/B';FolderPath='\\Archive\A%2FB'}
        $rootFolder=[pscustomobject]@{Name='Archive';Folders=@($wrong,$right)}
        (Get-OPAFolderByPath -Root $rootFolder -RelativePath 'A%2FB').Name | Should -BeExactly 'A/B'
    }
    It 'defers local hierarchy mismatch before Move but rejects wrong year or PST' {
        $o=@{SourcePst='C:\Test\source.pst';ArchiveDate=[datetime]'2021-02-01';SourceFolderPath='\\Store\Inbox\A%2FB';Grouping='YearQuarter';AllowLocalFolderDeferral=$true}
        {Assert-OPAARCH5Route @o -TargetFolderPath '\\Archive\2021\Q1\Inbox\A%2FB' -ArchivePst 'C:\Test\source.Archive-2021.pst'} | Should -Not -Throw
        {Assert-OPAARCH5Route @o -TargetFolderPath '\\Archive\2021\Q1\Inbox\A%252FB' -ArchivePst 'C:\Test\source.Archive-2021.pst'} | Should -Throw '*FolderRouteUnavailable*'
        {Assert-OPAARCH5Route @o -TargetFolderPath '\\Archive\2021\Q1\Inbox\A%252FB' -ArchivePst 'C:\Test\source.Archive-2020.pst'} | Should -Throw '*ArchiveRouteMismatch*'
        Get-OPAARCH6DeferredReason -Message 'ARCH8c6 FolderRouteUnavailable: destination folder hierarchy differs before Move.' | Should -BeExactly FolderRouteUnavailable
        Get-OPAARCH6DeferredReason -Message 'ARCH5 ArchiveRouteMismatch: destination year/part or folder hierarchy differs from selected source.' | Should -BeNullOrEmpty
    }
    It 'rechecks historical Held without granting Move or rewriting proof, and rejects incomplete review' {
        $rows=@([pscustomobject]@{SourceEntryId='S1';ArchiveEntryId='A1';ArchivePst='A.pst'},[pscustomobject]@{SourceEntryId='S2';ArchiveEntryId='A2';ArchivePst='A.pst'})
        $v=[pscustomobject]@{SemanticWitnessRequired=$true;AllRequiredOriginalSemanticWitnessesPresent=$true;ExpectedMoved=2;ExpectedEntryIdsChecked=2;Verified=$false;EntryIdsVerified=$false;MissingEntryIds=@('ARCHIVE_ITEM_NOT_VERIFIED:S2');WarningEntryIds=@()}
        $r=@(Get-OPAARCH8c6HeldReviewRows -Rows $rows -Verification $v)
        $r[0].Status | Should -BeExactly Reverified
        $r[1].Status | Should -BeExactly StillHeld
        $v.MissingEntryIds=@('SOURCE_FOLDER_UNREADABLE:Inbox')
        @((Get-OPAARCH8c6HeldReviewRows -Rows $rows -Verification $v) | Where-Object Status -ceq ReviewIncomplete).Count | Should -Be 2
    }
}

Describe 'ARCH8c6a all-empty read protection' {
    BeforeAll {. (Join-Path $script:root 'Core/Archive/ARCH8c6HeldReview.ps1')}
    It 'recognizes the observed all-empty source pattern without guessing based on size' {
        $empty=Get-OPA265ARCH2bTextSha256 -Text ''
        $w=[pscustomobject]@{Schema='2.6.5-ARCH5a.MailSemanticWitness.3';SenderSha256=$empty;RecipientCount=0;BodyUtf16Length=0;HtmlBodyUtf16Length=0;BodySha256=$empty;HtmlBodySha256=$empty}
        Test-OPAARCH8c6SuspectWitness -Witness $w | Should -BeTrue
        $w.RecipientCount=1
        Test-OPAARCH8c6SuspectWitness -Witness $w | Should -BeFalse
        $w.RecipientCount=0;$w.SenderSha256=Get-OPA265ARCH2bTextSha256 -Text 'synthetic@example.invalid'
        Test-OPAARCH8c6SuspectWitness -Witness $w | Should -BeFalse
        Get-OPAARCH6DeferredReason -Message 'ARCH8c6a SemanticReadUnavailable: sender, recipients, body and HTML all empty before Move.' | Should -BeExactly SemanticReadUnavailable
    }
    It 'never promotes historical all-empty content evidence even when comparison returns equal' {
        $empty=Get-OPA265ARCH2bTextSha256 -Text ''
        $w=[pscustomobject]@{Schema='2.6.5-ARCH5a.MailSemanticWitness.3';SenderSha256=$empty;RecipientCount=0;BodyUtf16Length=0;HtmlBodyUtf16Length=0;BodySha256=$empty;HtmlBodySha256=$empty}
        $row=[pscustomobject]@{SourceEntryId='S1';ArchiveEntryId='A1';ArchivePst='A.pst';SourceSemanticWitness=$w}
        $v=[pscustomobject]@{SemanticWitnessRequired=$true;AllRequiredOriginalSemanticWitnessesPresent=$true;ExpectedMoved=1;ExpectedEntryIdsChecked=1;Verified=$true;EntryIdsVerified=$true;MissingEntryIds=@();WarningEntryIds=@()}
        $r=Get-OPAARCH8c6HeldReviewRows -Rows @($row) -Verification $v
        $r.Status | Should -BeExactly StillHeld
        $r.OriginalWitnessSuspect | Should -BeTrue
    }
}

Describe 'ARCH8c7 retryable pre-Move deferred history' {
    It 'releases only the specified temporary errors after thirty minutes' {
        $stamp=[datetimeoffset]'2026-12-02T12:00:00+00:00'
        foreach($reason in @('FolderRouteUnavailable','SemanticReadUnavailable','UnknownItemPreMove')){
            $row=[pscustomobject]@{Reason=$reason;Message='ARCH8a3 item read failed: System.Runtime.InteropServices.COMException; HResult=-2147467259';Time=$stamp.ToString('o')}
            (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc $stamp.AddMinutes(29)).Eligible | Should -BeFalse
            (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc $stamp.AddMinutes(30)).Eligible | Should -BeTrue
        }
    }
    It 'keeps unknown Move, antivirus, unsupported attachment and ambiguous export permanently excluded' {
        foreach($reason in @('MoveOutcomeUnknown','AttachmentBlockedByAntivirus','AttachmentQuarantined','AttachmentTypeUnsupported','AttachmentExportFailed','AttachmentPayloadUnavailable','UnknownItemPreMove')){
            $row=[pscustomobject]@{Reason=$reason;Message='unknown failure';Time='2026-12-02T12:00:00+00:00'}
            (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc ([datetimeoffset]'2026-12-03T12:00:00+00:00')).Eligible | Should -BeFalse
        }
    }
    It 'retains the cooldown after four failures instead of permanently excluding the item' {
        $stamp=[datetimeoffset]'2026-12-02T12:00:00+00:00'
        $rows=@(0..3 | ForEach-Object {[pscustomobject]@{Reason='FolderRouteUnavailable';Time=$stamp.AddMinutes(30*$_).ToString('o')}})
        (Get-OPAARCH8c7RetryDecision -Rows @($rows[0..2]) -NowUtc $stamp.AddHours(2)).Eligible | Should -BeTrue
        (Get-OPAARCH8c7RetryDecision -Rows $rows -NowUtc $stamp.AddMinutes(119)).Eligible | Should -BeFalse
        (Get-OPAARCH8c7RetryDecision -Rows $rows -NowUtc $stamp.AddMinutes(120)).Eligible | Should -BeTrue
        {Get-OPAARCH8c7RetryDecision -Rows @($rows+$rows[0])} | Should -Throw '*conflicting or premature*'
    }
    It 'validates historical order and never retries after a terminal disposition' {
        $a=[pscustomobject]@{Reason='SemanticReadUnavailable';Time='2026-12-02T12:00:00+00:00'}
        $b=[pscustomobject]@{Reason='MoveOutcomeUnknown';Time='2026-12-02T12:30:00+00:00'}
        (Get-OPAARCH8c7RetryDecision -Rows @($b,$a) -NowUtc ([datetimeoffset]'2026-12-03T12:00:00+00:00')).Eligible | Should -BeFalse
        $c=[pscustomobject]@{Reason='SemanticReadUnavailable';Time='2026-12-02T13:00:00+00:00'}
        {Get-OPAARCH8c7RetryDecision -Rows @($a,$b,$c)} | Should -Throw '*conflicting or premature*'
        $c.Time='2026-12-02T12:01:00+00:00'
        {Get-OPAARCH8c7RetryDecision -Rows @($a,$c)} | Should -Throw '*conflicting or premature*'
    }
}

Describe 'ARCH8c8 continuous stop policy' {
    BeforeAll {
        function New-ARCH8c8Result {
            param([string]$Status,[int]$Batches=0,[int]$Verified=0,[int]$Deferred=0,[int]$Unprocessed=0,[string]$Transient='',[object]$Recovery=$null)
            [pscustomobject]@{Schema='2.6.5-ARCH7d.Supervisor.1';Status=$Status;Batches=$Batches;Verified=$Verified;Deferred=$Deferred;Unprocessed=$Unprocessed;LastTransientFailure=$Transient;LastRecovery=$Recovery;LastBatchResult=$null;ProductionReady=$false;AutomaticMoveRetryAllowed=$false;OutlookRestartRequired=$false}
        }
    }
    It 'recognizes the actual zero-plan natural Outlook restart as wait, never exhaustion' {
        $recovery=[pscustomobject]@{PendingCleared=$true;MoveInvocations=0;NaturalOutlookRestart=$true}
        $r=New-ARCH8c8Result -Status RecoveredPendingBatch -Batches 1 -Recovery $recovery
        Get-OPAARCH8c8RunDecision -Result $r -PendingExists $false | Should -BeExactly Wait
        {Get-OPAARCH8c8RunDecision -Result $r -PendingExists $true} | Should -Throw '*incomplete batch proof*'
        $recovery.NaturalOutlookRestart=$false
        Get-OPAARCH8c8RunDecision -Result $r -PendingExists $false | Should -BeExactly UnknownNoProgress
    }
    It 'backs off through four temporary failures and a recovered zero-plan batch, then archives and exhausts' {
        $row=[pscustomobject]@{SourcePst='C:\fake.pst';Directory='C:\fake';StoreId='S'}
        $script:c8calls=0;$script:c8delays=New-Object 'System.Collections.Generic.List[int]'
        $r=Invoke-OPAARCH7eSourceSequence -Sources @($row) -MaxBatchesPerSource 0 -ConfirmDevLongArchive -PendingOwner {param($directory,$members)} -RetryWait {param($seconds) $script:c8delays.Add($seconds)} -RunSource {
            param($member)
            $script:c8calls++
            if($script:c8calls -le 4){New-ARCH8c8Result -Status TransientWorkerFailure -Transient SelectionIncomplete}
            elseif($script:c8calls -eq 5){New-ARCH8c8Result -Status RecoveredPendingBatch -Batches 1 -Recovery ([pscustomobject]@{PendingCleared=$true;MoveInvocations=0;NaturalOutlookRestart=$true})}
            elseif($script:c8calls -eq 6){New-ARCH8c8Result -Status BatchLimitReached -Batches 1 -Verified 10}
            else{New-ARCH8c8Result -Status NoEligibleMessages}
        }
        $r.Status | Should -BeExactly AllSourcesExhausted
        $r.Verified | Should -Be 10
        ($script:c8delays.ToArray() -join ',') | Should -BeExactly '30,60,120,240,300'
        $script:c8calls | Should -Be 7
    }
    It 'blocks uncertain worker results and refuses an exhaustion claim with a pending transaction' {
        foreach($status in @('WorkerStillRunning','WorkerExitCodeUnavailable','RecoveryExitWithoutEvidence','RecoveryAttemptsExhausted','ArchiveFailedWithoutPending')){
            Get-OPAARCH8c8RunDecision -Result (New-ARCH8c8Result -Status $status) -PendingExists $false | Should -BeExactly Block
        }
        {Get-OPAARCH8c8RunDecision -Result (New-ARCH8c8Result -Status NoEligibleMessages) -PendingExists $true} | Should -Throw '*exhaustion proof*'
    }
    It 'preserves an interrupted empty recovery status instead of overwriting it with BatchLimitReached' {
        $script:c8pending=$null
        $r=Invoke-OPAARCH7dSequence -ConfirmDevLongArchive -MaxBatches 1 -ReadPending {$script:c8pending} -Record {param($phase,$data)} -Archive {
            $script:c8pending=[pscustomobject]@{TransactionId='20261203-092157-c1b3e59f';MoveWorkerId=100}
            [pscustomobject]@{Exited=$true;ExitCode=1;WorkerId=100;Result=$null}
        } -Resume {
            param($id)
            $script:c8pending=$null
            [pscustomobject]@{Exited=$true;ExitCode=0;WorkerId=200;Result=[pscustomobject]@{Schema='2.6.5-ARCH4.Completed.1';Status='LiveInterruptedBatchRecovered';TransactionId=$id;PendingCleared=$true;OutlookRestartRequired=$false;VerifyWorkerId=200;MoveWorkerId=100;MoveInvocations=0;Verified=0;Indexed=0;Reconciled=0;Deferred=0;DeferredRecorded=0;Planned=0;Unprocessed=0;NaturalOutlookRestart=$true}}
        }
        $r.Status | Should -BeExactly RecoveredPendingBatch
        $r.Batches | Should -Be 1
        $r.LastRecovery.NaturalOutlookRestart | Should -BeTrue
    }
    It 'never confuses a structured transient worker response with proven completion' {
        $worker=[pscustomobject]@{Exited=$true;ExitCode=0;WorkerId=100;Result=[pscustomobject]@{Schema='2.6.5-ARCH8c8.Transient.1';Status='SelectionIncomplete';ProductionReady=$false}}
        Test-OPAARCH8c8TransientResponse -Worker $worker | Should -BeTrue
        $script:c8worker=$worker
        $r=Invoke-OPAARCH7dSequence -ConfirmDevLongArchive -MaxBatches 1 -ReadPending {$null} -Record {param($phase,$data)} -Archive {$script:c8worker} -Resume {throw 'unexpected recovery'}
        $r.Status | Should -BeExactly TransientWorkerFailure
        $r.Batches | Should -Be 0
        Get-OPAARCH8c8RunDecision -Result $r -PendingExists $false | Should -BeExactly Wait
        $worker.Result.Status='UnknownError'
        Test-OPAARCH8c8TransientResponse -Worker $worker | Should -BeFalse
    }
}
 
Describe 'ARCH8e1 aggregate diagnostic timing' {
    It 'creates independent zeroed per-worker metrics' {
        $a=New-OPAARCH8eMetrics
        $b=New-OPAARCH8eMetrics
        $a.MoveCalls++
        $a.MoveTicks=123L
        $b.MoveCalls | Should -Be 0
        $b.MoveTicks | Should -Be 0
        $b.SourceItemsVisited | Should -Be 0
    }
    It 'converts stopwatch ticks to milliseconds and preserves counters and incomplete status' {
        $m=New-OPAARCH8eMetrics
        $m.MoveTicks=[Diagnostics.Stopwatch]::Frequency
        $m.MoveCalls=2
        $m.MoveReturns=1
        $m.SourceItemsVisited=500
        $r=ConvertTo-OPAARCH8eMetrics -Metrics $m -TotalTicks (2*[Diagnostics.Stopwatch]::Frequency) -Mode Archive -TransactionId 'fixture' -Completed $false
        $r.Schema | Should -BeExactly '2.6.5-ARCH8e1.Performance.1'
        $r.MoveMs | Should -Be 1000
        $r.TotalMs | Should -Be 2000
        $r.MoveCalls | Should -Be 2
        $r.MoveReturns | Should -Be 1
        $r.SourceItemsVisited | Should -Be 500
        $r.Completed | Should -BeFalse
        $m.MoveTicks | Should -Be ([Diagnostics.Stopwatch]::Frequency)
    }
    It 'keeps profiling optional and emits no per-message telemetry files' {
        $mover=Get-Command Move-OPAItemsWithLimit
        $verifier=Get-Command Test-OPAArchiveMoves
        $mover.Parameters.ContainsKey('ARCH8eMetrics') | Should -BeTrue
        $verifier.Parameters.ContainsKey('ARCH8eMetrics') | Should -BeTrue
        $r=ConvertTo-OPAARCH8eMetrics -Metrics (New-OPAARCH8eMetrics) -TotalTicks 0 -Mode Resume -TransactionId 'fixture' -Completed $true
        $r.SelectionMs | Should -Be 0
        $r.SourceVerificationMs | Should -Be 0
        $r.ArchiveVerificationMs | Should -Be 0
        $r.Completed | Should -BeTrue
        $r.PSObject.Properties.Name | Should -Not -Contain 'Subject'
        $r.PSObject.Properties.Name | Should -Not -Contain 'Body'
    }
}

Describe 'ARCH8e2 source table and index readback' {
    BeforeAll {
        function New-ARCH8e2FakeTableFolder {
            param([AllowEmptyCollection()][string[]]$Ids,[int]$Count=-1,[switch]$BadArray)
            if($Count -lt 0){$Count=$Ids.Count}
            $columns=[pscustomobject]@{Count=4}
            $columns | Add-Member ScriptMethod RemoveAll {$this.Count=0}
            $columns | Add-Member ScriptMethod Add {param($name) $this.Count=1;[pscustomobject]@{Name=$name}}
            $table=[pscustomobject]@{Ids=$Ids;Cursor=0;Columns=$columns;BadArray=[bool]$BadArray}
            $table | Add-Member ScriptProperty EndOfTable {$this.Cursor -ge $this.Ids.Count}
            $table | Add-Member ScriptMethod GetRowCount {$this.Ids.Count}
            $table | Add-Member ScriptMethod GetArray {
                param([int]$take)
                if($this.BadArray){return ,@('bad')}
                $n=[Math]::Min($take,$this.Ids.Count-$this.Cursor)
                $arr=[Array]::CreateInstance([object],[int[]]@($n,1))
                for($i=0;$i -lt $n;$i++){$arr.SetValue($this.Ids[$this.Cursor+$i],$i,0)}
                $this.Cursor += $n
                return ,$arr
            }
            $items=[pscustomobject]@{Count=$Count;Ids=$Ids;Calls=0}
            $items | Add-Member ScriptMethod Item {param($i) $this.Calls++;[pscustomobject]@{EntryID=$this.Ids[$i-1]}}
            $folder=[pscustomobject]@{FolderPath='\\Fake POP3\Inbox';Items=$items;Table=$table}
            $folder | Add-Member ScriptMethod GetTable {param($filter,$kind) if($filter -ne '' -or $kind -ne 0){throw 'unexpected scope'}; $this.Table}
            return $folder
        }
        function New-ARCH8e2ExpectedIds {
            $ids=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            [void]$ids.Add('A001');[void]$ids.Add('A600');[void]$ids.Add('ABSENT')
            return ,$ids
        }
    }
    It 'reads multiple blocks and retains only matching original identities' {
        $ids=@(1..600 | ForEach-Object {'A{0:D3}' -f $_})
        $f=New-ARCH8e2FakeTableFolder -Ids $ids
        $r=Get-OPAARCH8e2SourceTable -Folder $f -Items $f.Items -ExpectedCount 600 -ExpectedSourceIds (New-ARCH8e2ExpectedIds)
        $r.Count | Should -Be 600
        $r.Blocks | Should -Be 2
        $r.Ids.Count | Should -Be 2
        $r.Ids.Contains('a001') | Should -BeTrue
        $r.Ids.Contains('A600') | Should -BeTrue
        $r.Ids.Contains('ABSENT') | Should -BeFalse
        $f.Items.Calls | Should -Be 0
    }
    It 'accepts an actually empty folder without requesting a zero-length array' {
        $f=New-ARCH8e2FakeTableFolder -Ids @()
        $r=Get-OPAARCH8e2SourceTable -Folder $f -Items $f.Items -ExpectedCount 0 -ExpectedSourceIds (New-ARCH8e2ExpectedIds)
        $r.Count | Should -Be 0
        $r.Blocks | Should -Be 0
    }
    It 'rejects unequal collection and table counts' {
        $f=New-ARCH8e2FakeTableFolder -Ids @('A001') -Count 2
        {Get-OPAARCH8e2SourceTable -Folder $f -Items $f.Items -ExpectedCount 2 -ExpectedSourceIds (New-ARCH8e2ExpectedIds)} | Should -Throw '*count mismatch*'
    }
    It 'rejects duplicate identities and blank EntryID' {
        foreach($bad in @('a001','')){
            $f=New-ARCH8e2FakeTableFolder -Ids @('A001',$bad)
            {Get-OPAARCH8e2SourceTable -Folder $f -Items $f.Items -ExpectedCount 2 -ExpectedSourceIds (New-ARCH8e2ExpectedIds)} | Should -Throw '*missing or duplicate*'
        }
    }
    It 'rejects malformed arrays rather than accepting absence' {
        $f=New-ARCH8e2FakeTableFolder -Ids @('A001') -BadArray
        {Get-OPAARCH8e2SourceTable -Folder $f -Items $f.Items -ExpectedCount 1 -ExpectedSourceIds (New-ARCH8e2ExpectedIds)} | Should -Throw '*invalid source table array*'
    }
    It 'falls back to original item scan and still detects the source identity' {
        $f=New-ARCH8e2FakeTableFolder -Ids @('A001','A002') -BadArray
        $m=New-OPAARCH8eMetrics
        $expected=[pscustomobject]@{SourceEntryId='A001';ArchiveEntryId='B001';SourceFolderPath=$f.FolderPath;ArchivePst='';TargetFolderPath='';SourceSemanticWitness=$null}
        $r=Test-OPAArchiveMoves -Namespace ([pscustomobject]@{Fake=$true}) -SourceFolder $f -ExpectedMoved 1 -ExpectedMoves @($expected) -BoundedSourceIdMemory -RequireSourceAbsentAcrossFolders -UseARCH8e2SourceTable -ARCH8eMetrics $m
        $r.MissingEntryIds | Should -Contain 'STILL_IN_SOURCE:A001'
        $r.Verified | Should -BeFalse
        $m.SourceTableFallbackFolders | Should -Be 1
        $m.SourceLegacyItemsVisited | Should -Be 2
        $f.Items.Calls | Should -Be 2
    }
    It 'preserves source presence across folders through the fast path' {
        $f=New-ARCH8e2FakeTableFolder -Ids @('A002')
        $g=New-ARCH8e2FakeTableFolder -Ids @('A001')
        $g.FolderPath='\\Fake POP3\Other'
        $m=New-OPAARCH8eMetrics
        $expected=[pscustomobject]@{SourceEntryId='A001';ArchiveEntryId='B001';SourceFolderPath=$f.FolderPath;ArchivePst='';TargetFolderPath='';SourceSemanticWitness=$null}
        $r=Test-OPAArchiveMoves -Namespace ([pscustomobject]@{Fake=$true}) -SourceFolder @($f,$g) -ExpectedMoved 1 -ExpectedMoves @($expected) -BoundedSourceIdMemory -RequireSourceAbsentAcrossFolders -UseARCH8e2SourceTable -ARCH8eMetrics $m
        $r.MissingEntryIds | Should -Contain 'STILL_IN_SOURCE:A001'
        $m.SourceTableFolders | Should -Be 2
        $m.SourceTableRowsVisited | Should -Be 2
        $m.SourceLegacyItemsVisited | Should -Be 0
    }
    It 'preserves case-insensitive first match for fresh index lookups' {
        $a=[pscustomobject]@{SourceEntryId='AB12';ArchiveEntryId='first'}
        $b=[pscustomobject]@{SourceEntryId='ab12';ArchiveEntryId='second'}
        $c=[pscustomobject]@{SourceEntryId='CD34';ArchiveEntryId='other'}
        $lookup=Get-OPAARCH8e2IndexLookup -Index ([pscustomobject]@{Entries=@($a,$b,$c)})
        $lookup.Count | Should -Be 2
        $lookup['ab12'].ArchiveEntryId | Should -BeExactly 'first'
        $lookup.ContainsKey('unknown') | Should -BeFalse
    }
}

Describe 'ARCH8e3 cached completed proof and linear source index preparation' {
    BeforeAll {
        function New-ARCH8e3ProofFixture {
            param([switch]$Held)
            if($Held){
                $f=New-ARCH4Fixture -Count 3
            }else{
                $f=New-ARCH4Fixture -Count 3 -Returned 2
                $skip=[pscustomobject]@{Step='Skipped';EntryId='S3';SourceFolderPath=$script:sourceFolder;ReceivedTime='2020-01-01T00:00:00';Message='ARCH6f3a deferred AttachmentTypeUnsupported: ARCH5 AttachmentTypeUnsupported: index=1 type=6 bytes=100'}
                $f.Steps=@($f.Steps)+@($skip)
            }
            foreach($step in @($f.Steps | Where-Object {$_.Step -ceq 'Move Started'})){$step.SourceSemanticWitness | Add-Member -NotePropertyName Schema -NotePropertyValue Synthetic}
            Save-ARCH4Fixture -Fixture $f -Interrupted
            $tx=$f.Transaction
            $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
            $v=New-ARCH4Verification -Count $state.Returned
            if($Held){$v.Verified=$false;$v.EntryIdsVerified=$false;$v.MissingEntryIds=@('ARCHIVE_ITEM_NOT_VERIFIED:S3')}
            $result=Complete-OPAARCH7cInterruptedBatch -Transaction $tx -State $state -Verification $v -SourceStoreId STORE -ProfileName Outlook -ConfirmDevLongArchive
            Close-OPAStepJournalStreams
            $dir=[IO.Path]::GetDirectoryName($tx.Path)
            return [pscustomobject]@{Tx=$tx;Dir=$dir;Params=@{SourcePst=$tx.State.SourcePst;SourceStoreId='STORE';ProfileName='Outlook';Directory=$dir;UseARCH8e3ProofCache=$true;IncludeRetryPlan=$true};Result=$result}
        }
    }
    BeforeEach {
        $global:OPADurabilityMode='Safe'
        Mock Test-OPA265ARCH2bWitnessSchema {$true}
    }
    AfterEach {
        Close-OPADuplicateJournalStreams
        Close-OPAStepJournalStreams
    }
    It 'validates a real completed deferred fixture once and reuses only identical evidence' {
        $f=New-ARCH8e3ProofFixture
        $p=$f.Params
        $m=New-OPAARCH8eMetrics
        $a=Get-OPAARCH6DeferredIds @p -ARCH8eMetrics $m
        $a.ExcludedIds | Should -BeExactly S3
        $m.DeferredProofCacheMisses | Should -Be 1
        $m.DeferredProofCacheWrites | Should -Be 1
        Mock Get-OPAARCH6DeferredProof {throw 'unexpected full replay on memo hit'}
        $b=Get-OPAARCH6DeferredIds @p -ARCH8eMetrics $m
        $b.ExcludedIds | Should -BeExactly S3
        @($b.RetryIds).Count | Should -Be 0
        $m.DeferredProofCacheHits | Should -Be 1
        Should -Invoke Get-OPAARCH6DeferredProof -Exactly -Times 0
    }
    It 'replays and rejects a changed original step journal despite a warm memo' {
        $f=New-ARCH8e3ProofFixture;$p=$f.Params
        [void](Get-OPAARCH6DeferredIds @p)
        $path=Get-OPAStepJournalPath -Transaction $f.Tx
        [IO.File]::AppendAllText($path,'{"Step":"Move Started"}',[Text.UTF8Encoding]::new($false))
        {Get-OPAARCH6DeferredIds @p} | Should -Throw
    }
    It 'does not trust a warm memo when the original operation journal is missing' {
        $f=New-ARCH8e3ProofFixture;$p=$f.Params
        [void](Get-OPAARCH6DeferredIds @p)
        [IO.File]::Delete((Get-OPAARCH4OperationPath -Transaction $f.Tx))
        {Get-OPAARCH6DeferredIds @p} | Should -Throw
    }
    It 'rejects changed ledger rows even with a warm memo' {
        $f=New-ARCH8e3ProofFixture;$p=$f.Params
        [void](Get-OPAARCH6DeferredIds @p)
        $ledger=Join-Path $f.Dir ('ARCH6-deferred-'+$f.Tx.TransactionId+'.jsonl')
        $raw=[IO.File]::ReadAllText($ledger).Replace('AttachmentTypeUnsupported','FolderRouteUnavailable')
        [IO.File]::WriteAllText($ledger,$raw,[Text.UTF8Encoding]::new($false))
        {Get-OPAARCH6DeferredIds @p} | Should -Throw '*proof differs*'
    }
    It 'rebuilds a damaged disposable memo without changing any original evidence' {
        $f=New-ARCH8e3ProofFixture;$p=$f.Params
        [void](Get-OPAARCH6DeferredIds @p)
        $cache=Join-Path $f.Dir ('ARCH8e3-proof-Deferred-'+$f.Tx.TransactionId+'.cache')
        $path=Get-OPAARCH4OperationPath -Transaction $f.Tx
        $hash=(Get-FileHash -LiteralPath $path).Hash
        [IO.File]::WriteAllText($cache,'invalid')
        $m=New-OPAARCH8eMetrics
        (Get-OPAARCH6DeferredIds @p -ARCH8eMetrics $m).ExcludedIds | Should -BeExactly S3
        $m.DeferredProofCacheMisses | Should -Be 1
        $m.DeferredProofCacheWrites | Should -Be 1
        (Get-FileHash -LiteralPath $path).Hash | Should -BeExactly $hash
    }
    It 'reuses a proven Held exclusion without claiming Verified or retry' {
        $f=New-ARCH8e3ProofFixture -Held;$p=$f.Params
        $m=New-OPAARCH8eMetrics
        (Get-OPAARCH6DeferredIds @p -ARCH8eMetrics $m).ExcludedIds | Should -BeExactly S3
        $f.Result.VerificationHeld | Should -Be 1
        $m.DeferredProofCacheWrites | Should -Be 1
        Mock Get-OPAARCH4ReturnedFromDisk {throw 'unexpected full Held replay'}
        $b=Get-OPAARCH6DeferredIds @p -ARCH8eMetrics $m
        $b.ExcludedIds | Should -BeExactly S3
        @($b.RetryIds).Count | Should -Be 0
        $m.DeferredProofCacheHits | Should -Be 1
        Should -Invoke Get-OPAARCH4ReturnedFromDisk -Exactly -Times 0
    }
    It 'retains original store and profile validation on cached deferred history' {
        $f=New-ARCH8e3ProofFixture;$p=$f.Params
        [void](Get-OPAARCH6DeferredIds @p)
        $p.SourceStoreId='OTHER'
        {Get-OPAARCH6DeferredIds @p} | Should -Throw '*source/profile/store mismatch*'
        $p.SourceStoreId='STORE';$p.ProfileName='OtherProfile'
        {Get-OPAARCH6DeferredIds @p} | Should -Throw '*source/profile/store mismatch*'
    }
    It 'selects only the matching source IDs in a single pass through a shared index' {
        $source=Join-Path $TestDrive 'one.pst'
        $other=Join-Path $TestDrive 'two.pst'
        $idx=[pscustomobject]@{Entries=@(
            [pscustomobject]@{SourcePst=$source;SourceEntryId='A'},
            [pscustomobject]@{SourcePst=$source.ToUpperInvariant();SourceEntryId='a'},
            [pscustomobject]@{SourcePst=$other;SourceEntryId='OTHER'},
            [pscustomobject]@{SourcePst='';SourceEntryId='INVALID'},
            [pscustomobject]@{SourcePst=$source;SourceEntryId=''},
            [pscustomobject]@{SourcePst=$source;SourceEntryId='B'}
        )}
        (@(Get-OPAARCH8e3SourceIndexIds -Index $idx -SourcePst $source) -join ',') | Should -BeExactly 'A,B'
        @(Get-OPAARCH8e3SourceIndexIds -Index $null -SourcePst $source).Count | Should -Be 0
    }
}

Describe 'ARCH8e4 sparse claim checkpoints and bounded verified index append' {
    BeforeEach {
        $global:OPADurabilityMode='Safe'
        Mock Test-OPA265ARCH2bWitnessSchema {$true}
    }
    AfterEach {
        Close-OPADuplicateJournalStreams
        Close-OPAStepJournalStreams
    }
    It 'keeps every short claim checkpoint and at most ten long claim checkpoints in 500 positions' {
        @(1..500 | Where-Object {Test-OPAARCH8e4ClaimCheckpoint -CandidateIndex $_}).Count | Should -Be 500
        @(1..500 | Where-Object {Test-OPAARCH8e4ClaimCheckpoint -CandidateIndex $_ -LongArchive}).Count | Should -Be 10
        Test-OPAARCH8e4ClaimCheckpoint -CandidateIndex 51 -LongArchive | Should -BeTrue
        Test-OPAARCH8e4ClaimCheckpoint -CandidateIndex 50 -LongArchive | Should -BeFalse
    }
    It 'recovers durable returned prefix with a stale checkpoint and no provider replay' {
        $f=New-ARCH4Fixture -Count 5 -Returned 3
        $tx=$f.Transaction
        Save-OPAArchiveTransaction -Transaction $tx -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint
        Save-OPAArchiveTransaction -Transaction $tx -Status Planned -Step Candidates
        foreach($step in $f.Steps){
            $p=@{Transaction=$tx;Status='Running';Step=$step.Step;EntryId=$step.EntryId;ArchivePst=$step.ArchivePst;SourceFolderPath=$step.SourceFolderPath;TargetFolderPath=$step.TargetFolderPath;ReceivedTime=[datetime]$step.ReceivedTime}
            if($step.Step -ceq 'Move Started'){
                $p.SemanticWitness=$step.SourceSemanticWitness
                $p.WriteCheckpoint=($step.EntryId -ceq 'S1')
            }else{$p.ArchiveEntryId=$step.ArchiveEntryId}
            Save-OPAArchiveTransaction @p
        }
        foreach($e in $f.Events){
            [void](Write-OPAOperationJournalEvent -Path (Get-OPAARCH4OperationPath -Transaction $tx) -TransactionId $tx.TransactionId -OperationId $e.OperationId -Sequence $e.Sequence -Phase Intent -SourceEntryId $e.SourceEntryId -SourceStoreId $e.SourceStoreId -SourceFolderPath $e.SourceFolderPath -TargetFolderPath $e.TargetFolderPath -ArchivePst $e.ArchivePst)
        }
        Close-OPAStepJournalStreams
        $reopened=Get-OPAArchiveTransaction -SourcePst $tx.State.SourcePst -TransactionId $tx.TransactionId
        $reopened.State.Executed | Should -Be 0
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $reopened -SourceStoreId STORE -IncludeSteps
        $state.Returned | Should -Be 3
        $r=Complete-OPAARCH7cInterruptedBatch -Transaction $reopened -State $state -Verification (New-ARCH4Verification -Count 3) -SourceStoreId STORE -ProfileName Outlook -ConfirmDevLongArchive
        $r.Verified | Should -Be 3
        $r.Unprocessed | Should -Be 2
        $r.MoveInvocations | Should -Be 0
    }
    It 'preserves unknown terminal Intent even when the checkpoint predates the claim' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        $tx=$f.Transaction
        Save-OPAArchiveTransaction -Transaction $tx -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint
        Save-OPAArchiveTransaction -Transaction $tx -Status Planned -Step Candidates
        foreach($step in @($f.Steps | Select-Object -First 3)){
            $p=@{Transaction=$tx;Status='Running';Step=$step.Step;EntryId=$step.EntryId;ArchivePst=$step.ArchivePst;SourceFolderPath=$step.SourceFolderPath;TargetFolderPath=$step.TargetFolderPath;ReceivedTime=[datetime]$step.ReceivedTime}
            if($step.Step -ceq 'Move Started'){$p.SemanticWitness=$step.SourceSemanticWitness}
            else{$p.ArchiveEntryId=$step.ArchiveEntryId}
            Save-OPAArchiveTransaction @p
        }
        foreach($e in $f.Events){
            [void](Write-OPAOperationJournalEvent -Path (Get-OPAARCH4OperationPath -Transaction $tx) -TransactionId $tx.TransactionId -OperationId $e.OperationId -Sequence $e.Sequence -Phase Intent -SourceEntryId $e.SourceEntryId -SourceStoreId $e.SourceStoreId -SourceFolderPath $e.SourceFolderPath -TargetFolderPath $e.TargetFolderPath -ArchivePst $e.ArchivePst)
        }
        Close-OPAStepJournalStreams
        $reopened=Get-OPAArchiveTransaction -SourcePst $tx.State.SourcePst -TransactionId $tx.TransactionId
        {Get-OPAARCH4ReturnedFromDisk -Transaction $reopened -SourceStoreId STORE} | Should -Throw
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $reopened -SourceStoreId STORE -AllowIndeterminateItem -IncludeSteps
        $state.Returned | Should -Be 1
        $state.IndeterminateRows.Count | Should -Be 1
        $review=Get-OPAARCH7cInterruptedReview -Transaction $reopened -State $state -Steps $state.DiskSteps -ConfirmDevLongArchive
        $review.Indeterminate | Should -Be 1
        $review.Unprocessed | Should -Be 1
    }
    It 'rejects a claim with missing Intent even after a sparse checkpoint' {
        $f=New-ARCH4Fixture -Count 3 -Returned 2
        Save-OPAArchiveTransaction -Transaction $f.Transaction -Status Running -Step 'ARCH4 Batch Started' -WriteCheckpoint
        Save-OPAArchiveTransaction -Transaction $f.Transaction -Status Planned -Step Candidates
        $step=$f.Steps[0]
        Save-OPAArchiveTransaction -Transaction $f.Transaction -Status Running -Step 'Move Started' -EntryId $step.EntryId -ArchivePst $step.ArchivePst -SourceFolderPath $step.SourceFolderPath -TargetFolderPath $step.TargetFolderPath -SemanticWitness $step.SourceSemanticWitness -ReceivedTime ([datetime]$step.ReceivedTime)
        Close-OPAStepJournalStreams
        $tx=Get-OPAArchiveTransaction -SourcePst $f.Transaction.State.SourcePst -TransactionId $f.Transaction.TransactionId
        {Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE -AllowIndeterminateItem} | Should -Throw '*Intent missing*'
    }
    It 'shares the same fully parsed steps with the returned state only when requested' {
        $f=New-ARCH4Fixture -Count 3
        Save-ARCH4Fixture -Fixture $f -Interrupted
        $a=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE
        $a.PSObject.Properties.Name | Should -Not -Contain DiskSteps
        $b=Get-OPAARCH4ReturnedFromDisk -Transaction $f.Transaction -SourceStoreId STORE -IncludeSteps
        $b.Returned | Should -Be $a.Returned
        $b.DiskSteps.Count | Should -Be 8
        $b.DiskSteps[-1].Step | Should -BeExactly 'ARCH4 Move Returned'
    }
    It 'appends to a buffered index without copying historical entries per row and reloads original JSONL' {
        $f=New-ARCH4Fixture
        $idx=Import-OPADuplicateIndex -ArchivePst $f.Archive
        Add-OPADuplicateEntry -Index $idx -SourceEntryId S0 -ArchiveEntryId A0 -ArchivePst $f.Archive
        $lookup=Get-OPAARCH8e2IndexLookup -Index $idx
        $buffer=[System.Collections.Generic.List[object]]::new()
        $p=@{Index=$idx;ARCH8e4Lookup=$lookup;ARCH8e4AppendBuffer=$buffer;ArchivePst=$f.Archive}
        Add-OPADuplicateEntry @p -SourceEntryId S1 -ArchiveEntryId A1
        Add-OPADuplicateEntry @p -SourceEntryId S2 -ArchiveEntryId A2
        Add-OPADuplicateEntry @p -SourceEntryId s1 -ArchiveEntryId A1
        $idx.Entries.Count | Should -Be 1
        $buffer.Count | Should -Be 2
        $lookup.Count | Should -Be 3
        Close-OPADuplicateJournalStreams
        $loaded=Import-OPADuplicateIndex -ArchivePst $f.Archive
        $loaded.Entries.Count | Should -Be 3
        (Test-OPADuplicateEntry -Index $loaded -SourceEntryId S2).ArchiveEntryId | Should -BeExactly A2
    }
    It 'does not add a buffered entry after a failed durable append' {
        $f=New-ARCH4Fixture
        $idx=Import-OPADuplicateIndex -ArchivePst $f.Archive
        $lookup=Get-OPAARCH8e2IndexLookup -Index $idx
        $buffer=[System.Collections.Generic.List[object]]::new()
        Mock Append-OPADuplicateEntryLine {throw 'simulated disk failure'}
        {Add-OPADuplicateEntry -Index $idx -SourceEntryId S1 -ArchiveEntryId A1 -ArchivePst $f.Archive -ARCH8e4Lookup $lookup -ARCH8e4AppendBuffer $buffer} | Should -Throw '*simulated disk failure*'
        $buffer.Count | Should -Be 0
        $lookup.Count | Should -Be 0
    }
    It 'retains full idempotent disk readback with the long index commit path' {
        $f=New-ARCH4Fixture -Count 3
        Save-ARCH4Fixture -Fixture $f
        $tx=$f.Transaction
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        $m=New-OPAARCH8eMetrics
        $v=New-ARCH4Verification -Count 3
        $r=Complete-OPAARCH4VerifiedBatch -Transaction $tx -State $state -Verification $v -SourceStoreId STORE -AllowItemHold -ARCH8eMetrics $m
        $r.Indexed | Should -Be 3
        $p=Get-OPADuplicateIndexJournalPath -ArchivePst $f.Archive
        $hash=(Get-FileHash -LiteralPath $p).Hash
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId STORE
        $r=Complete-OPAARCH4VerifiedBatch -Transaction $tx -State $state -Verification $v -SourceStoreId STORE -AllowItemHold -ARCH8eMetrics $m
        $r.Indexed | Should -Be 3
        (Get-FileHash -LiteralPath $p).Hash | Should -BeExactly $hash
    }
}

Describe 'ARCH8e4b incremental projected index from authoritative disk journal' {
    BeforeEach {
        $global:OPADurabilityMode='Safe'
        $script:e4bFixture=New-ARCH4Fixture
        $script:e4bPst=$script:e4bFixture.Archive
        $script:e4bJournal=Get-OPADuplicateIndexJournalPath -ArchivePst $script:e4bPst
        $script:e4bCache=Join-Path ([IO.Path]::GetDirectoryName($script:e4bJournal)) 'DuplicateIndex.ARCH8e4b.cache.bin'
        $script:e4bSource=$script:e4bFixture.Transaction.State.SourcePst
        $script:e4bOther=Join-Path ([IO.Path]::GetDirectoryName($script:e4bSource)) 'other.pst'
        $idx=Import-OPADuplicateIndex -ArchivePst $script:e4bPst
        Add-OPADuplicateEntry -Index $idx -SourceEntryId S1 -ArchiveEntryId A1 -ArchivePst $script:e4bPst -SourcePst $script:e4bSource -TransactionId T1 -TargetFolderPath Inbox
        Add-OPADuplicateEntry -Index $idx -SourceEntryId S2 -ArchiveEntryId A2 -ArchivePst $script:e4bPst -SourcePst $script:e4bOther -TransactionId T2 -TargetFolderPath Sent
        Close-OPADuplicateJournalStreams
        $script:e4bMetrics=New-OPAARCH8eMetrics
    }
    AfterEach {
        Close-OPADuplicateJournalStreams
        Close-OPAStepJournalStreams
    }
    It 'cold projection matches all six original fields and writes only a derived cache' {
        $original=Import-OPADuplicateIndex -ArchivePst $script:e4bPst
        $hash=(Get-FileHash -LiteralPath $script:e4bJournal).Hash
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
        $p.ARCH8e4bProjection | Should -BeTrue
        $p.Entries.Count | Should -Be 2
        foreach($e in $original.Entries){
            $v=Test-OPADuplicateEntry -Index $p -SourceEntryId $e.SourceEntryId
            foreach($key in @('SourceEntryId','SourcePst','ArchiveEntryId','ArchivePst','TargetFolderPath','TransactionId')){[string]$v.$key | Should -BeExactly ([string]$e.$key)}
        }
        $script:e4bMetrics.IndexCacheMisses | Should -Be 1
        $script:e4bMetrics.IndexCacheParsedRows | Should -Be 2
        $script:e4bMetrics.IndexCacheWrites | Should -Be 1
        (Get-FileHash -LiteralPath $script:e4bJournal).Hash | Should -BeExactly $hash
        @(Get-OPAARCH8e3SourceIndexIds -Index $p -SourcePst $script:e4bSource) | Should -Be S1
    }
    It 'warm new import validates the prefix and parses zero old rows' {
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst)
        Mock Read-OPAARCH8e4bIndexTail {throw 'unexpected history replay'}
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
        $p.ARCH8e4bProjection | Should -BeTrue
        $p.Entries.Count | Should -Be 2
        $script:e4bMetrics.IndexCacheHits | Should -Be 1
        $script:e4bMetrics.IndexCacheParsedRows | Should -Be 0
        $script:e4bMetrics.IndexCacheHashedBytes | Should -Be ([IO.FileInfo]::new($script:e4bJournal).Length)
        Should -Invoke Read-OPAARCH8e4bIndexTail -Exactly -Times 0
    }
    It 'parses only appended records and preserves case-insensitive last wins across sources' {
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst)
        Append-OPADuplicateEntryLine -ArchivePst $script:e4bPst -Entry ([pscustomobject]@{SourceEntryId='s1';SourcePst=$script:e4bOther;ArchiveEntryId='A3';ArchivePst=$script:e4bPst;TargetFolderPath='New';TransactionId='T3'})
        Close-OPADuplicateJournalStreams
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
        $p.Entries.Count | Should -Be 2
        (Test-OPADuplicateEntry -Index $p -SourceEntryId S1).ArchiveEntryId | Should -BeExactly A3
        @(Get-OPAARCH8e3SourceIndexIds -Index $p -SourcePst $script:e4bSource).Count | Should -Be 0
        $script:e4bMetrics.IndexCacheHits | Should -Be 1
        $script:e4bMetrics.IndexCacheParsedRows | Should -Be 1
        $script:e4bMetrics.IndexCacheWrites | Should -Be 1
        $m=New-OPAARCH8eMetrics
        $warm=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $m
        (Test-OPADuplicateEntry -Index $warm -SourceEntryId S1).ArchiveEntryId | Should -BeExactly A3
        $m.IndexCacheHits | Should -Be 1
        $m.IndexCacheParsedRows | Should -Be 0
        @(Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($script:e4bCache)) -Filter 'DuplicateIndex.ARCH8e4b.cache.bin.tmp.*' -File).Count | Should -Be 0
    }
    It 'rejects same-length prefix edits regardless of timestamps' {
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst)
        $time=[IO.File]::GetLastWriteTimeUtc($script:e4bJournal)
        $raw=[IO.File]::ReadAllText($script:e4bJournal)
        [IO.File]::WriteAllText($script:e4bJournal,$raw.Replace('"A1"','"Z1"'),[Text.UTF8Encoding]::new($false))
        [IO.File]::SetLastWriteTimeUtc($script:e4bJournal,$time)
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
        (Test-OPADuplicateEntry -Index $p -SourceEntryId S1).ArchiveEntryId | Should -BeExactly Z1
        $script:e4bMetrics.IndexCacheHits | Should -Be 0
        $script:e4bMetrics.IndexCacheParsedRows | Should -Be 2
    }
    It 'does not retain deleted rows after journal truncation' {
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst)
        $first=[IO.File]::ReadAllLines($script:e4bJournal)[0]
        [IO.File]::WriteAllText($script:e4bJournal,$first+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
        $p.Entries.Count | Should -Be 1
        Test-OPADuplicateEntry -Index $p -SourceEntryId S2 | Should -BeNullOrEmpty
        $script:e4bMetrics.IndexCacheHits | Should -Be 0
    }
    It 'rebuilds a damaged cache from original bytes' {
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst)
        $b=[IO.File]::ReadAllBytes($script:e4bCache);$b[10]=$b[10] -bxor 1
        [IO.File]::WriteAllBytes($script:e4bCache,$b)
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
        $p.Entries.Count | Should -Be 2
        $script:e4bMetrics.IndexCacheHits | Should -Be 0
        $script:e4bMetrics.IndexCacheWrites | Should -Be 1
        $m=New-OPAARCH8eMetrics
        $warm=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $m
        $warm.Entries.Count | Should -Be 2
        $m.IndexCacheHits | Should -Be 1
        $m.IndexCacheParsedRows | Should -Be 0
    }
    It 'continues from original tail when cache replacement is locked and repairs it next time' {
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst)
        Append-OPADuplicateEntryLine -ArchivePst $script:e4bPst -Entry ([pscustomobject]@{SourceEntryId='S3';SourcePst=$script:e4bSource;ArchiveEntryId='A3';ArchivePst=$script:e4bPst;TargetFolderPath='Inbox';TransactionId='T3'})
        Close-OPADuplicateJournalStreams
        $hash=(Get-FileHash -LiteralPath $script:e4bJournal).Hash
        $lock=[IO.FileStream]::new($script:e4bCache,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        try{
            $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
            $p.Entries.Count | Should -Be 3
            (Test-OPADuplicateEntry -Index $p -SourceEntryId S3).ArchiveEntryId | Should -BeExactly A3
            $script:e4bMetrics.IndexCacheWrites | Should -Be 0
        }finally{$lock.Dispose()}
        $m=New-OPAARCH8eMetrics
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $m
        $p.Entries.Count | Should -Be 3
        $m.IndexCacheParsedRows | Should -Be 1
        $m.IndexCacheWrites | Should -Be 1
        $warm=New-OPAARCH8eMetrics
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $warm)
        $warm.IndexCacheHits | Should -Be 1
        $warm.IndexCacheParsedRows | Should -Be 0
        (Get-FileHash -LiteralPath $script:e4bJournal).Hash | Should -BeExactly $hash
    }
    It 'falls back on a malformed last line and does not mask later middle corruption' {
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst)
        $hash=(Get-FileHash -LiteralPath $script:e4bCache).Hash
        [IO.File]::AppendAllText($script:e4bJournal,'{broken'+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
        $p.Entries.Count | Should -Be 2
        $script:e4bMetrics.IndexCacheFallbacks | Should -Be 1
        (Get-FileHash -LiteralPath $script:e4bCache).Hash | Should -BeExactly $hash
        [IO.File]::AppendAllText($script:e4bJournal,'{}'+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
        {Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst} | Should -Throw '*corrupted at line*'
    }
    It 'retains original legacy-base merge and never consults the cache instead of it' {
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst)
        $legacy=Get-OPADuplicateIndexPath -ArchivePst $script:e4bPst
        [IO.File]::WriteAllText($legacy,'{"SchemaVersion":"1.2","Entries":[{"SourceEntryId":"BASE","ArchiveEntryId":"OLD"}]}',[Text.UTF8Encoding]::new($false))
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
        $p.Entries.Count | Should -Be 3
        (Test-OPADuplicateEntry -Index $p -SourceEntryId BASE).ArchiveEntryId | Should -BeExactly OLD
        $script:e4bMetrics.IndexCacheFallbacks | Should -Be 1
        $script:e4bMetrics.IndexCacheHits | Should -Be 0
    }
    It 'never uses a cache as evidence when the authoritative index is absent' {
        [void](Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst)
        [IO.File]::Delete($script:e4bJournal)
        $p=Import-OPAARCH8e4bDuplicateIndex -ArchivePst $script:e4bPst -ARCH8eMetrics $script:e4bMetrics
        @($p.Entries).Count | Should -Be 0
        $script:e4bMetrics.IndexCacheHits | Should -Be 0
        $script:e4bMetrics.IndexCacheFallbacks | Should -Be 1
        Test-Path -LiteralPath $script:e4bJournal | Should -BeFalse
    }
}

Describe 'ARCH8e5 fresh route identity cache and unchanged attachment witness' {
    BeforeEach {
        $script:e5Archive=Join-Path $TestDrive 'fake.Archive-2020.pst'
        $script:e5Store=[pscustomobject]@{StoreID='ARCHIVE';FilePath=$script:e5Archive}
        $script:e5Folder=[pscustomobject]@{EntryID='F1';StoreID='ARCHIVE';FolderPath='\\Archive\2020\Q1\Inbox'}
        $script:e5Namespace=[pscustomobject]@{Folder=$script:e5Folder;Fail=$false;Calls=0}
        $script:e5Namespace | Add-Member ScriptMethod GetFolderFromID {
            param($id,$storeId)
            $this.Calls++
            if($this.Fail){throw 'stale folder identity'}
            return $this.Folder
        }
        $script:e5Metrics=New-OPAARCH8eMetrics
        $script:e5Params=@{Namespace=$script:e5Namespace;ArchiveStore=$script:e5Store;ArchivePst=$script:e5Archive;SourceFolderName='Inbox';SourceFolderPath='\\Source\Inbox';ReceivedTime=[datetime]'2020-01-01';Grouping='YearQuarter';RouteCache=@{};Metrics=$script:e5Metrics}
        Mock Get-OPAArchiveFolder {return $script:e5Folder}
    }
    It 'reopens the exact folder by ID and avoids repeated hierarchy traversal' {
        $params=$script:e5Params
        (Get-OPAARCH8e5RouteFolder @params).EntryID | Should -BeExactly F1
        (Get-OPAARCH8e5RouteFolder @params).EntryID | Should -BeExactly F1
        $script:e5Namespace.Calls | Should -Be 1
        $script:e5Metrics.RouteCacheHits | Should -Be 1
        $script:e5Metrics.RouteCacheMisses | Should -Be 1
        Should -Invoke Get-OPAArchiveFolder -Exactly -Times 1
        $record=@($script:e5Params.RouteCache.Values)[0]
        @($record.PSObject.Properties.Name).Count | Should -Be 3
        $record.FolderId | Should -BeExactly F1
    }
    It 'separates grouping periods and archive parts' {
        $params=$script:e5Params
        [void](Get-OPAARCH8e5RouteFolder @params)
        $script:e5Params.ReceivedTime=[datetime]'2020-04-01'
        $script:e5Folder=[pscustomobject]@{EntryID='F2';StoreID='ARCHIVE';FolderPath='\\Archive\2020\Q2\Inbox'}
        (Get-OPAARCH8e5RouteFolder @params).EntryID | Should -BeExactly F2
        $part=Join-Path $TestDrive 'fake.Archive-2020-02.pst'
        $script:e5Params.ArchivePst=$part
        $script:e5Params.ArchiveStore=[pscustomobject]@{StoreID='PART2';FilePath=$part}
        $script:e5Folder=[pscustomobject]@{EntryID='F3';StoreID='PART2';FolderPath='\\Part2\2020\Q2\Inbox'}
        (Get-OPAARCH8e5RouteFolder @params).EntryID | Should -BeExactly F3
        $script:e5Metrics.RouteCacheHits | Should -Be 0
        Should -Invoke Get-OPAArchiveFolder -Exactly -Times 3
    }
    It 'invalidates a renamed cached folder and resolves the original route afresh' {
        $params=$script:e5Params
        [void](Get-OPAARCH8e5RouteFolder @params)
        $script:e5Namespace.Folder.FolderPath='\\Archive\2020\Q1\Renamed'
        $script:e5Folder=[pscustomobject]@{EntryID='NEW';StoreID='ARCHIVE';FolderPath='\\Archive\2020\Q1\Inbox'}
        (Get-OPAARCH8e5RouteFolder @params).EntryID | Should -BeExactly NEW
        $script:e5Metrics.RouteCacheInvalidations | Should -Be 1
        $script:e5Metrics.RouteCacheHits | Should -Be 0
        Should -Invoke Get-OPAArchiveFolder -Exactly -Times 2
    }
    It 'falls back on stale COM ID and never reuses an old StoreID after reopening' {
        $params=$script:e5Params
        [void](Get-OPAARCH8e5RouteFolder @params)
        $script:e5Namespace.Fail=$true
        [void](Get-OPAARCH8e5RouteFolder @params)
        $script:e5Namespace.Fail=$false
        $script:e5Store.StoreID='NEWSTORE'
        $script:e5Folder=[pscustomobject]@{EntryID='F2';StoreID='NEWSTORE';FolderPath='\\Archive\2020\Q1\Inbox'}
        (Get-OPAARCH8e5RouteFolder @params).EntryID | Should -BeExactly F2
        $script:e5Metrics.RouteCacheInvalidations | Should -Be 2
        $script:e5Metrics.RouteCacheHits | Should -Be 0
        Should -Invoke Get-OPAArchiveFolder -Exactly -Times 3
    }
    It 'leaves escaped ancestry on the original resolver and does not cache it' {
        $params=$script:e5Params
        $script:e5Params.SourceFolderPath='\\Source\Inbox\A%2FB'
        $script:e5Params.SourceFolderObject=[pscustomobject]@{Name='A/B'}
        [void](Get-OPAARCH8e5RouteFolder @params)
        [void](Get-OPAARCH8e5RouteFolder @params)
        $script:e5Params.RouteCache.Count | Should -Be 0
        $script:e5Metrics.RouteCacheBypasses | Should -Be 2
        Should -Invoke Get-OPAArchiveFolder -Exactly -Times 2
    }
    It 'skips temporary workspace only for observed integer zero attachment count' {
        $mail=[pscustomobject]@{Attachments=[pscustomobject]@{Count=[int]0}}
        Mock New-OPA265ARCH2c2PrivateWorkspace {throw 'must not allocate for zero'}
        @(Get-OPA265ARCH2bAttachmentWitnesses -Mail $mail -SkipEmptyAttachmentWorkspace -ARCH8eMetrics $script:e5Metrics).Count | Should -Be 0
        $script:e5Metrics.EmptyAttachmentWorkspacesSkipped | Should -Be 1
        Should -Invoke New-OPA265ARCH2c2PrivateWorkspace -Exactly -Times 0
    }
    It 'never treats unavailable collection or count as an empty attachment set' {
        Mock New-OPA265ARCH2c2PrivateWorkspace {throw 'unexpected workspace'}
        {Get-OPA265ARCH2bAttachmentWitnesses -Mail ([pscustomobject]@{Attachments=$null}) -SkipEmptyAttachmentWorkspace} | Should -Throw '*collection unavailable*'
        {Get-OPA265ARCH2bAttachmentWitnesses -Mail ([pscustomobject]@{Attachments=[pscustomobject]@{Count=$null}}) -SkipEmptyAttachmentWorkspace} | Should -Throw '*count unavailable*'
        Should -Invoke New-OPA265ARCH2c2PrivateWorkspace -Exactly -Times 0
    }
    It 'retains original private export and exact payload SHA for a nonempty collection' {
        $att=[pscustomobject]@{Type=1;Size=4L;FileName='sample.bin';Bytes=[byte[]]@(0,1,2,255)}
        $att | Add-Member ScriptMethod SaveAsFile {param($path) [IO.File]::WriteAllBytes($path,$this.Bytes)}
        $collection=[pscustomobject]@{Count=1;Attachment=$att}
        $collection | Add-Member ScriptMethod Item {param($n) return $this.Attachment}
        $mail=[pscustomobject]@{Attachments=$collection}
        $a=@(Get-OPA265ARCH2bAttachmentWitnesses -Mail $mail -ExtendedAttachmentWitness -TemporaryDirectory $TestDrive)
        $b=@(Get-OPA265ARCH2bAttachmentWitnesses -Mail $mail -ExtendedAttachmentWitness -TemporaryDirectory $TestDrive -SkipEmptyAttachmentWorkspace -ARCH8eMetrics $script:e5Metrics)
        $a.Count | Should -Be 1
        (ConvertTo-Json -InputObject $b -Depth 8 -Compress) | Should -BeExactly (ConvertTo-Json -InputObject $a -Depth 8 -Compress)
        $b[0].PayloadByteCount | Should -Be 4
        $script:e5Metrics.EmptyAttachmentWorkspacesSkipped | Should -Be 0
    }
    It 'keeps full empty-attachment witness identical and independently detects a body change' {
        $mail=[pscustomobject]@{Class=43;Subject='test';SenderEmailAddress='fake@example.test';To='test';CC='';BCC='';Body='original';HTMLBody='<p>original</p>';ReceivedTime=[datetime]'2020-01-01';SentOn=[datetime]'2020-01-01';UnRead=$false;Importance=1;Sensitivity=0;Categories='';Recipients=[pscustomobject]@{Count=0};Attachments=[pscustomobject]@{Count=0};Size=1024}
        Mock Get-OPAInternetMessageId {'<synthetic@example.test>'}
        $a=Get-OPA265ARCH2bMailSemanticWitness -Mail $mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -TemporaryDirectory $TestDrive
        $b=Get-OPA265ARCH2bMailSemanticWitness -Mail $mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -SkipEmptyAttachmentWorkspace -ARCH8eMetrics $script:e5Metrics
        (ConvertTo-Json -InputObject $b -Depth 8 -Compress) | Should -BeExactly (ConvertTo-Json -InputObject $a -Depth 8 -Compress)
        $expected=[pscustomobject]@{Subject='test';Sender='fake@example.test';InternetMessageId='<synthetic@example.test>';SourceSemanticWitness=$a}
        Test-OPAArchiveItemFingerprint -Item $mail -Expected $expected -SkipEmptyAttachmentWorkspace -ARCH8eMetrics $script:e5Metrics | Should -BeTrue
        $mail.Body='changed'
        Test-OPAArchiveItemFingerprint -Item $mail -Expected $expected -SkipEmptyAttachmentWorkspace -ARCH8eMetrics $script:e5Metrics | Should -BeFalse
        $script:e5Metrics.EmptyAttachmentWorkspacesSkipped | Should -Be 3
    }
}

Describe 'ARCH8e6a repeated safe pre-claim deferrals' {
    It 'allows a long validated temporary history only when the last cooldown expires' {
        $stamp=[datetimeoffset]'2026-12-02T12:00:00+00:00'
        $rows=@(0..99 | ForEach-Object {[pscustomobject]@{Reason='FolderRouteUnavailable';Time=$stamp.AddMinutes(30*$_).ToString('o')}})
        $before=Get-OPAARCH8c7RetryDecision -Rows $rows -NowUtc $stamp.AddMinutes(2999)
        $before.Eligible | Should -BeFalse
        $before.Attempts | Should -Be 100
        $before.MayHaveLaterTerminalDisposition | Should -BeTrue
        (Get-OPAARCH8c7RetryDecision -Rows $rows -NowUtc $stamp.AddMinutes(3000)).Eligible | Should -BeTrue
    }
    It 'keeps a terminal disposition after five safe failures excluded and rejects later retries' {
        $stamp=[datetimeoffset]'2026-12-02T12:00:00+00:00'
        $rows=@(0..4 | ForEach-Object {[pscustomobject]@{Reason='SemanticReadUnavailable';Time=$stamp.AddMinutes(30*$_).ToString('o')}})
        $rows+= [pscustomobject]@{Reason='MoveOutcomeUnknown';Time=$stamp.AddMinutes(150).ToString('o')}
        $decision=Get-OPAARCH8c7RetryDecision -Rows $rows -NowUtc $stamp.AddDays(7)
        $decision.Eligible | Should -BeFalse
        $decision.MayHaveLaterTerminalDisposition | Should -BeFalse
        $rows+= [pscustomobject]@{Reason='FolderRouteUnavailable';Time=$stamp.AddMinutes(180).ToString('o')}
        {Get-OPAARCH8c7RetryDecision -Rows $rows} | Should -Throw '*conflicting or premature*'
    }
    It 'rejects an invalid timestamp in extended retry history' {
        $stamp=[datetimeoffset]'2026-12-02T12:00:00+00:00'
        $rows=@(0..5 | ForEach-Object {[pscustomobject]@{Reason='FolderRouteUnavailable';Time=$stamp.AddMinutes(30*$_).ToString('o')}})
        $rows[4].Time='invalid'
        {Get-OPAARCH8c7RetryDecision -Rows $rows} | Should -Throw '*invalid deferred retry time*'
    }
    It 'rejects a premature fifth retry even though there is no lifetime cap' {
        $stamp=[datetimeoffset]'2026-12-02T12:00:00+00:00'
        $rows=@(0..4 | ForEach-Object {[pscustomobject]@{Reason='FolderRouteUnavailable';Time=$stamp.AddMinutes(30*$_).ToString('o')}})
        $rows+= [pscustomobject]@{Reason='FolderRouteUnavailable';Time=$stamp.AddMinutes(149).ToString('o')}
        {Get-OPAARCH8c7RetryDecision -Rows $rows} | Should -Throw '*conflicting or premature*'
    }
}

Describe 'ARCH8e5a bounded table ranking and hydration' {
    BeforeAll {
        function New-ARCH8e5aTestFolder {
            param([object[]]$Rows,[int]$Count=-1)
            if($Count -lt 0){$Count=$Rows.Count}
            $columns=[pscustomobject]@{Count=3;Names=@()}
            $columns | Add-Member ScriptMethod RemoveAll {$this.Count=0;$this.Names=@()}
            $columns | Add-Member ScriptMethod Add {param($name) $this.Count++;$this.Names+= $name;[pscustomobject]@{Name=$name}}
            $table=[pscustomobject]@{Rows=$Rows;Cursor=0;Columns=$columns}
            $table | Add-Member ScriptProperty EndOfTable {$this.Cursor -ge $this.Rows.Count}
            $table | Add-Member ScriptMethod GetRowCount {$this.Rows.Count}
            $table | Add-Member ScriptMethod GetArray {
                param([int]$take)
                $n=[Math]::Min($take,$this.Rows.Count-$this.Cursor)
                $a=[Array]::CreateInstance([object],[int[]]@($n,3))
                for($i=0;$i -lt $n;$i++){
                    $r=$this.Rows[$this.Cursor+$i]
                    $a.SetValue($r.Id,$i,0);$a.SetValue($r.Class,$i,1);$a.SetValue($r.Date,$i,2)
                }
                $this.Cursor+=$n
                return ,$a
            }
            $f=[pscustomobject]@{Name='Inbox';FolderPath='\\Fake\Inbox';EntryID='F1';StoreID='S1';Items=[pscustomobject]@{Count=$Count};Table=$table}
            $f | Add-Member ScriptMethod GetTable {param($filter,$kind) if($filter -ne '' -or $kind -ne 0){throw 'unexpected scope'};$this.Table}
            return $f
        }
        function New-ARCH8e5aRow {
            param([string]$Id,[object]$Date,[string]$Class='IPM.Note')
            [pscustomobject]@{Id=$Id;Date=$Date;Class=$Class}
        }
        function New-ARCH8e5aHydrationFixture {
            $date=[datetime]'2020-01-01'
            $folder=New-ARCH8e5aTestFolder -Rows @((New-ARCH8e5aRow A $date))
            $row=(Get-OPAARCH8e5aRankedFolderRows -Folder $folder -Limit 1).Candidates[0]
            $mail=[pscustomobject]@{Class=43;EntryID='A';Parent=$folder;Subject=('x'*300);ReceivedTime=$date;SentOn=$date;SenderEmailAddress='fake@example.test';Size=123L}
            $ns=[pscustomobject]@{Mail=$mail}
            $ns | Add-Member ScriptMethod GetItemFromID {param($id,$store) if($id -ne 'A' -or $store -ne 'S1'){throw 'wrong scope'};$this.Mail}
            [pscustomobject]@{Folder=$folder;Row=$row;Mail=$mail;Namespace=$ns}
        }
    }
    It 'sorts deterministic oldest rows, excludes duplicate-index IDs and applies exact age' {
        $date=[datetime]'2020-01-01'
        $f=New-ARCH8e5aTestFolder -Rows @((New-ARCH8e5aRow B $date),(New-ARCH8e5aRow A $date),(New-ARCH8e5aRow X $date.AddDays(-1)),(New-ARCH8e5aRow Y $date.AddDays(1)))
        $excluded=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase);[void]$excluded.Add('x')
        $r=Get-OPAARCH8e5aRankedFolderRows -Folder $f -Limit 2 -ExcludeSet $excluded -OlderThanCutoff $date.AddDays(1)
        ($r.Candidates.EntryID -join ',') | Should -BeExactly 'A,B'
        $r.Rows | Should -Be 4
    }
    It 'uses local built-in SentOn for the sent-like route and reads bounded blocks' {
        $rows=@(1..600 | ForEach-Object {New-ARCH8e5aRow ('A{0:D3}' -f $_) ([datetime]'2020-01-01')})
        $f=New-ARCH8e5aTestFolder -Rows $rows
        $r=Get-OPAARCH8e5aRankedFolderRows -Folder $f -Limit 3 -PreferSentOn
        $r.Blocks | Should -Be 2
        $r.Rows | Should -Be 600
        $r.Candidates.Count | Should -Be 3
        $f.Table.Columns.Names[2] | Should -BeExactly SentOn
    }
    It 'rejects count mismatch and duplicate identities without returning partial rank rows' {
        $d=[datetime]'2020-01-01'
        $f=New-ARCH8e5aTestFolder -Rows @((New-ARCH8e5aRow A $d)) -Count 2
        {Get-OPAARCH8e5aRankedFolderRows -Folder $f -Limit 5} | Should -Throw '*count mismatch*'
        $f=New-ARCH8e5aTestFolder -Rows @((New-ARCH8e5aRow A $d),(New-ARCH8e5aRow a $d))
        {Get-OPAARCH8e5aRankedFolderRows -Folder $f -Limit 5} | Should -Throw '*duplicate EntryID*'
    }
    It 'rejects unusual classes and provider dates rather than treating them as ineligible' {
        $f=New-ARCH8e5aTestFolder -Rows @((New-ARCH8e5aRow A ([datetime]'2020-01-01') 'IPM.Note.Custom'))
        {Get-OPAARCH8e5aRankedFolderRows -Folder $f -Limit 5} | Should -Throw '*nonstandard message class*'
        $f=New-ARCH8e5aTestFolder -Rows @((New-ARCH8e5aRow A 'unknown'))
        {Get-OPAARCH8e5aRankedFolderRows -Folder $f -Limit 5} | Should -Throw '*invalid primary date*'
    }
    It 'hydrates original full live metadata without table fields in the persisted candidate' {
        $f=New-ARCH8e5aHydrationFixture
        Mock Get-OPAInternetMessageId {'<synthetic@example.test>'}
        $r=ConvertTo-OPAARCH8e5aLiveCandidate -Namespace $f.Namespace -Folder $f.Folder -Row $f.Row
        $r.Subject.Length | Should -Be 300
        $r.InternetMessageId | Should -BeExactly '<synthetic@example.test>'
        $r.Size | Should -Be 123
        $r.PSObject.Properties.Name | Should -Not -Contain ARCH8e5aTableRow
    }
    It 'rejects a moved item or changed date before a table row can become a plan' {
        $f=New-ARCH8e5aHydrationFixture
        $f.Mail.ReceivedTime=$f.Mail.ReceivedTime.AddDays(1)
        {ConvertTo-OPAARCH8e5aLiveCandidate -Namespace $f.Namespace -Folder $f.Folder -Row $f.Row} | Should -Throw '*date changed*'
        $f.Mail.Parent=[pscustomobject]@{EntryID='OTHER';StoreID='S1';FolderPath=$f.Folder.FolderPath}
        {ConvertTo-OPAARCH8e5aLiveCandidate -Namespace $f.Namespace -Folder $f.Folder -Row $f.Row} | Should -Throw '*identity changed*'
    }
}
Describe 'ARCH8e5b scoped witness SHA and phase metrics' {
    It 'produces the original exact hashes for multiple different and repeated strings' {
        $sha=[Security.Cryptography.SHA256]::Create()
        try{
            foreach($value in @('', 'тест 😀', ('x'*200000), 'тест 😀', '')){
                (Get-OPA265ARCH2bTextSha256 -Text $value -Hasher $sha) | Should -BeExactly (Get-OPA265ARCH2bTextSha256 -Text $value)
            }
        }finally{$sha.Dispose()}
    }
    It 'preserves the serialized witness with ordered recipients and Unicode body and reports phase metrics' {
        $recipients=[pscustomobject]@{Count=2;Rows=@([pscustomobject]@{Type=1;Name='Первый';Address='first@example.test'},[pscustomobject]@{Type=2;Name='Второй';Address='second@example.test'})}
        $recipients | Add-Member ScriptMethod Item {param($i) $this.Rows[$i-1]}
        $mail=[pscustomobject]@{Class=43;Subject='Тест';SenderEmailAddress='fake@example.test';To='Первый';CC='Второй';BCC='';Body=('тест '*1000);HTMLBody='<p>тест</p>';ReceivedTime=[datetime]'2020-01-01';SentOn=[datetime]'2020-01-01';UnRead=$false;Importance=1;Sensitivity=0;Categories='Категория';Recipients=$recipients;Attachments=[pscustomobject]@{Count=0};Size=1234}
        Mock Get-OPAInternetMessageId {'<synthetic@example.test>'}
        $a=Get-OPA265ARCH2bMailSemanticWitness -Mail $mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -TemporaryDirectory $TestDrive
        $metrics=New-OPAARCH8eMetrics
        $b=Get-OPA265ARCH2bMailSemanticWitness -Mail $mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -SkipEmptyAttachmentWorkspace -ARCH8eMetrics $metrics
        (ConvertTo-Json -InputObject $b -Depth 8 -Compress) | Should -BeExactly (ConvertTo-Json -InputObject $a -Depth 8 -Compress)
        $metrics.WitnessTextReadTicks | Should -BeGreaterThan 0
        $metrics.WitnessRecipientTicks | Should -BeGreaterThan 0
        $metrics.WitnessAttachmentTicks | Should -BeGreaterThan 0
        $metrics.WitnessFinalizeTicks | Should -BeGreaterThan 0
        $mail.Recipients.Rows[1].Address='changed@example.test'
        $c=Get-OPA265ARCH2bMailSemanticWitness -Mail $mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -SkipEmptyAttachmentWorkspace
        (Compare-OPA265ARCH2bMailSemanticWitness -Source $a -Destination $c).CriticalContentMatches | Should -BeFalse
    }
}

Describe 'ARCH8e5ab1 mixed Table row read and privacy-safe diagnostics' {
    BeforeAll {
        function New-ARCH8e5ab1Scope {
            $folder=[pscustomobject]@{EntryID='F1';StoreID='S1';FolderPath='\\Fake\Inbox'}
            $mail=[pscustomobject]@{Class=43;EntryID='A';Parent=$folder;ReceivedTime=[datetime]'2020-01-01';SentOn=[datetime]'2020-02-01'}
            $ns=[pscustomobject]@{Mail=$mail}
            $ns | Add-Member ScriptMethod GetItemFromID {param($id,$store) if($id -ne 'A' -or $store -ne 'S1'){throw 'bad identity'};$this.Mail}
            [pscustomobject]@{Mail=$mail;Namespace=$ns;Params=@{Namespace=$ns;EntryId='A';FolderId='F1';StoreId='S1';FolderPath=$folder.FolderPath}}
        }
    }
    It 'uses live Class and original date helper for an exceptional mail' {
        $f=New-ARCH8e5ab1Scope;$p=$f.Params
        (Get-OPAARCH8e5ab1ExceptionalRow @p).Date | Should -Be ([datetime]'2020-01-01')
        (Get-OPAARCH8e5ab1ExceptionalRow @p -PreferSentOn).Date | Should -Be ([datetime]'2020-02-01')
        $f.Mail.Class=46
        (Get-OPAARCH8e5ab1ExceptionalRow @p).IsMail | Should -BeFalse
    }
    It 'rejects changed exceptional row identity and never fabricates eligibility' {
        $f=New-ARCH8e5ab1Scope;$p=$f.Params;$f.Mail.EntryID='B'
        {Get-OPAARCH8e5ab1ExceptionalRow @p} | Should -Throw '*identity changed*'
    }
    It 'reports fixed diagnostics and suppresses raw provider messages' {
        $a=Get-OPAARCH8e5ab1SelectionFailure -Exception ([Exception]::new('ARCH8e5a invalid primary date.'))
        $a.Reason | Should -BeExactly 'invalid primary date'
        $b=Get-OPAARCH8e5ab1SelectionFailure -Exception ([Exception]::new('private subject fake@example.test'))
        $b.Reason | Should -BeExactly ProviderError
        (ConvertTo-Json $b -Compress) | Should -Not -Match 'fake@example'
    }
}
Describe 'ARCH8e5b1 and b2 embedded MailItem policy and proven deferred retry' {
    It 'allows only exact proven historical type 5 policy refusals after cooldown' {
        $stamp=[datetimeoffset]'2026-12-02T12:00:00+00:00'
        $row=[pscustomobject]@{Reason='AttachmentTypeUnsupported';Message='ARCH5 AttachmentTypeUnsupported: index=1 type=5 bytes=123';Time=$stamp.ToString('o')}
        (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc $stamp.AddMinutes(29)).Eligible | Should -BeFalse
        (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc $stamp.AddMinutes(30)).Eligible | Should -BeTrue
        $row.Message='ARCH5 AttachmentTypeUnsupported: index=1 type=6 bytes=123'
        (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc $stamp.AddDays(1)).Eligible | Should -BeFalse
    }
    It 'allows a later terminal disposition but never retries an antivirus or unknown Move outcome' {
        $a=[pscustomobject]@{Reason='AttachmentTypeUnsupported';Message='ARCH5 AttachmentTypeUnsupported: index=1 type=5 bytes=123';Time='2026-12-02T12:00:00+00:00'}
        foreach($reason in @('AttachmentBlockedByAntivirus','AttachmentQuarantined','MoveOutcomeUnknown','AttachmentExportFailed')){
            $b=[pscustomobject]@{Reason=$reason;Message='blocked';Time='2026-12-02T12:31:00+00:00'}
            (Get-OPAARCH8c7RetryDecision -Rows @($a,$b) -NowUtc ([datetimeoffset]'2026-12-03T12:00:00+00:00')).Eligible | Should -BeFalse
        }
    }
    It 'captures a type 5 witness using the existing recursive proof and keeps legacy default refusal' {
        $att=[pscustomobject]@{Type=5;Size=1024L;FileName='sample.msg'}
        $collection=[pscustomobject]@{Count=1;Attachment=$att}
        $collection | Add-Member ScriptMethod Item {param($i) $this.Attachment}
        $mail=[pscustomobject]@{Attachments=$collection}
        Mock Get-OPAARCH5aEmbeddedProof {[pscustomobject]@{Sha=('a'*64)}}
        {Get-OPA265ARCH2bAttachmentWitnesses -Mail $mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -TemporaryDirectory $TestDrive} | Should -Throw '*AttachmentTypeUnsupported*'
        $r=@(Get-OPA265ARCH2bAttachmentWitnesses -Mail $mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -AllowEmbeddedMail -EmbeddedBudget @{Remaining=128} -TemporaryDirectory $TestDrive)
        $r.Count | Should -Be 1
        $r[0].Type | Should -Be 5
        $r[0].PayloadKind | Should -BeExactly EmbeddedMailSemanticSha256
        $r[0].PayloadSha256 | Should -BeExactly ('a'*64)
        Should -Invoke Get-OPAARCH5aEmbeddedProof -Exactly -Times 1 -ParameterFilter {$EmbeddedOnly}
    }
    It 'does not enable OLE or nonrecursive embedded export in the new automatic policy' {
        $att=[pscustomobject]@{Type=6;Size=1024L;FileName='sample.bin'}
        $collection=[pscustomobject]@{Count=1;Attachment=$att}
        $collection | Add-Member ScriptMethod Item {param($i) $this.Attachment}
        $mail=[pscustomobject]@{Attachments=$collection}
        Mock Get-OPAARCH5ComplexExportProof {throw 'OLE export must not run'}
        {Get-OPA265ARCH2bAttachmentWitnesses -Mail $mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -AllowEmbeddedMail -TemporaryDirectory $TestDrive} | Should -Throw '*AttachmentTypeUnsupported*'
        $att.Type=5
        {Get-OPA265ARCH2bAttachmentWitnesses -Mail $mail -ExtendedAttachmentWitness -AllowEmbeddedMail -TemporaryDirectory $TestDrive} | Should -Throw '*AttachmentTypeUnsupported*'
        Should -Invoke Get-OPAARCH5ComplexExportProof -Exactly -Times 0
    }
    It 'classifies only known preclaim plan drift for a later fresh selection' {
        $stamp=[datetimeoffset]'2026-12-02T12:00:00+00:00'
        foreach($message in @('ARCH4 selected mail no longer matches source identity/folder.','ARCH4 selected mail date/cutoff changed before claim.')){
            (Get-OPAARCH6DeferredReason -Message $message) | Should -BeExactly SourcePlanChanged
            $row=[pscustomobject]@{Reason='SourcePlanChanged';Message=$message;Time=$stamp.ToString('o')}
            (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc $stamp.AddMinutes(30)).Eligible | Should -BeTrue
        }
        $row.Message='unknown Move'
        (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc $stamp.AddDays(1)).Eligible | Should -BeFalse
    }
}

Describe 'ARCH8e6Final safe preclaim changes, read-only Held observations and readiness races' {
    BeforeAll {
        . (Join-Path $script:root 'Core/Archive/ARCH8c6HeldReview.ps1')
        function New-ARCH8e6FinalWitnessPair {
            $mail=[pscustomobject]@{Class=43;Subject='Synthetic';SenderEmailAddress='fake@example.test';To='';CC='';BCC='';Body='body';HTMLBody='<p>body</p>';ReceivedTime=[datetime]'2020-01-01';SentOn=[datetime]'2020-01-01';UnRead=$false;Importance=1;Sensitivity=0;Categories='A';Recipients=[pscustomobject]@{Count=0};Attachments=[pscustomobject]@{Count=0};Size=1234}
            $original=Get-OPA265ARCH2bMailSemanticWitness -Mail $mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -SkipEmptyAttachmentWorkspace
            [pscustomobject]@{Mail=$mail;Original=$original;Review=[pscustomobject]@{Status='StillHeld';Reasons=@('ARCHIVE_ITEM_NOT_VERIFIED')}}
        }
    }
    BeforeEach {Mock Get-OPAInternetMessageId {'<synthetic@example.test>'}}
    It 'releases only explicit preclaim source changes with the existing cooldown' {
        $stamp=[datetimeoffset]'2026-12-02T12:00:00+00:00'
        foreach($message in @('ARCH4 source item disappeared before claim.','ARCH6f3a selected item class changed.','ARCH8e6 source item could not be reopened before claim.','ARCH8e6 source folder unavailable before claim.')){
            Get-OPAARCH6DeferredReason -Message $message | Should -BeExactly SourcePlanChanged
            $row=[pscustomobject]@{Reason='SourcePlanChanged';Message=$message;Time=$stamp.ToString('o')}
            (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc $stamp.AddMinutes(29)).Eligible | Should -BeFalse
            (Get-OPAARCH8c7RetryDecision -Rows @($row) -NowUtc $stamp.AddMinutes(30)).Eligible | Should -BeTrue
        }
        Get-OPAARCH6DeferredReason -Message 'ARCH6f3a source folder unavailable.' | Should -BeNullOrEmpty
    }
    It 'records an exact original full witness match as read-only Reverified' {
        $f=New-ARCH8e6FinalWitnessPair
        $r=Get-OPAARCH8e6HeldObservation -ReviewRow $f.Review -Original $f.Original -Observed $f.Original
        $r.Status | Should -BeExactly Reverified
        $r.MoveInvocations | Should -Be 0
        $r.IndexChanged | Should -BeFalse
        $r.OriginalEvidenceChanged | Should -BeFalse
    }
    It 'separates read state and category differences without promoting them' {
        $f=New-ARCH8e6FinalWitnessPair
        $f.Mail.UnRead=$true;$f.Mail.Categories='B'
        $observed=Get-OPA265ARCH2bMailSemanticWitness -Mail $f.Mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -SkipEmptyAttachmentWorkspace
        $r=Get-OPAARCH8e6HeldObservation -ReviewRow $f.Review -Original $f.Original -Observed $observed
        $r.Status | Should -BeExactly ArchivePresentMetadataDrift
        $r.IssueCodes | Should -Contain DifferentUnRead
        $r.IssueCodes | Should -Contain DifferentCategoriesSha256
        (Compare-OPA265ARCH2bMailSemanticWitness -Source $f.Original -Destination $observed).CriticalContentMatches | Should -BeFalse
    }
    It 'keeps body or subject changes as content differences even with mutable metadata drift' {
        $f=New-ARCH8e6FinalWitnessPair
        $f.Mail.UnRead=$true;$f.Mail.Subject='Changed';$f.Mail.Body='other'
        $observed=Get-OPA265ARCH2bMailSemanticWitness -Mail $f.Mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -SkipEmptyAttachmentWorkspace
        $r=Get-OPAARCH8e6HeldObservation -ReviewRow $f.Review -Original $f.Original -Observed $observed
        $r.Status | Should -BeExactly ArchivePresentContentMismatch
        $r.IssueCodes | Should -Contain DifferentSubjectSha256
    }
    It 'never promotes a suspect original baseline even with readable present archive content' {
        $f=New-ARCH8e6FinalWitnessPair
        $f.Mail.SenderEmailAddress='';$f.Mail.Body='';$f.Mail.HTMLBody=''
        $suspect=Get-OPA265ARCH2bMailSemanticWitness -Mail $f.Mail -ExtendedAttachmentWitness -RecursiveEmbeddedWitness -SkipEmptyAttachmentWorkspace
        (Get-OPAARCH8e6HeldObservation -ReviewRow $f.Review -Original $suspect -Observed $f.Original).Status | Should -BeExactly ArchivePresentOriginalWitnessSuspect
        (Get-OPAARCH8e6HeldObservation -ReviewRow $f.Review -Original $suspect -Observed $suspect).Status | Should -BeExactly StillHeld
    }
    It 'never treats source presence, a stale archive identity or incomplete review as successful' {
        $f=New-ARCH8e6FinalWitnessPair
        foreach($reason in @('STILL_IN_SOURCE','STALE_ARCHIVE_ENTRYID_VERIFIED_BY_FINGERPRINT')){
            $f.Review.Reasons=@($reason)
            (Get-OPAARCH8e6HeldObservation -ReviewRow $f.Review -Original $f.Original -Observed $f.Original).Status | Should -BeExactly StillHeld
        }
        $f.Review.Status='ReviewIncomplete';$f.Review.Reasons=@()
        (Get-OPAARCH8e6HeldObservation -ReviewRow $f.Review -Original $f.Original -Observed $f.Original).Status | Should -BeExactly StillHeld
    }
    It 'rechecks readiness after a known attach race and never dispatches Move' {
        $script:e6Ready=0;$script:e6Attach=0;$script:e6Delay=0;$script:e6Notice=0
        $r=Invoke-OPAARCH8e6ReadyAttach -Ready {$script:e6Ready++;[pscustomobject]@{Identity='10:20'}} -Attach {
            $script:e6Attach++
            if($script:e6Attach -eq 1){throw 'ARCH7b running Outlook is not registered in ROT; no activation attempted.'}
            [pscustomobject]@{ProfileName='Outlook'}
        } -Delay {$script:e6Delay++} -OnRetry {param($decision) $decision.ReadinessReason | Should -BeExactly AttachReadinessRace;$script:e6Notice++}
        $r.Session.ProfileName | Should -BeExactly Outlook
        $r.Retried | Should -BeTrue
        $script:e6Ready | Should -Be 2
        $script:e6Attach | Should -Be 2
        $script:e6Delay | Should -Be 1
        $script:e6Notice | Should -Be 1
    }
    It 'does not retry profile mismatch, unsafe readiness or unrecognized exceptions' {
        {Invoke-OPAARCH8e6ReadyAttach -Ready {[pscustomobject]@{Identity='10:20'}} -Attach {throw 'Wrong profile'} -Delay {throw 'unexpected retry'}} | Should -Throw '*Wrong profile*'
        {Invoke-OPAARCH8e6ReadyAttach -Ready {throw 'ARCH8c5 unsafe session or group; exit code 41'} -Attach {throw 'unexpected attach'} -Delay {throw 'unexpected retry'}} | Should -Throw '*unsafe session or group*'
    }
    It 'captures the first wait reason and HRESULT with no raw provider details' {
        $script:e6Probes=0;$script:e6WaitData=$null
        $r=Wait-OPAARCH8c5Outlook -Probe {
            $script:e6Probes++
            if($script:e6Probes -eq 1){[pscustomobject]@{Status='OutlookNotReady';ExitCode=40;MayInvokeAuto=$false;ReadinessReason='OutlookRotUnavailable';HResult=-2147221021}}
            else{[pscustomobject]@{ExitCode=0;MayInvokeAuto=$true;ProcessId=10;ProcessStartUtcTicks=20}}
        } -Delay {} -OnWait {param($decision) $script:e6WaitData=Get-OPAARCH8e6WaitDiagnostic -Decision $decision}
        $r.Waited | Should -BeTrue
        $script:e6WaitData.ReadinessReason | Should -BeExactly OutlookRotUnavailable
        $script:e6WaitData.HResult | Should -Be -2147221021
    }
}

Describe 'ARCH8e8 acceptance diagnostics without a writer' {
    BeforeAll {
        . (Join-Path $script:root 'Core/Diagnostics/ARCH8e8Acceptance.ps1')
        function New-ARCH8e8Folder {
            $items=[pscustomobject]@{Count=2;Ids=@('A','B')}
            $items | Add-Member ScriptMethod Item {param($i) [pscustomobject]@{EntryID=$this.Ids[$i-1]}}
            [pscustomobject]@{Items=$items}
        }
        function New-ARCH8e8Trace {
            $id='20261207-123456-abcdef01'
            $r=[pscustomobject]@{Schema='2.6.5-ARCH4.Completed.1';Status='LiveInterruptedBatchRecovered';TransactionId=$id;Planned=3;Verified=2;Reconciled=2;Indexed=2;Deferred=0;DeferredRecorded=0;Unprocessed=1;MoveInvocations=0;PendingCleared=$true;OutlookRestartRequired=$false;MoveWorkerId=100;VerifyWorkerId=200;NaturalOutlookRestart=$true}
            @([pscustomobject]@{Phase='ResumeWorker';Data=[pscustomobject]@{Exited=$true;ExitCode=0;WorkerId=200;Result=$r}},[pscustomobject]@{Phase='SupervisorCompleted';Data=[pscustomobject]@{Schema='2.6.5-ARCH7d.Supervisor.1';Status='RecoveredPendingBatch';ArchiveWorkers=0;ResumeWorkers=1;LastRecovery=$r}})
        }
    }
    It 'observes exact EntryID parity using original Table reader' {
        Mock Get-OPAARCH8e2SourceTable {
            [pscustomobject]@{Count=2;Ids=$ExpectedSourceIds}
        }
        (Get-OPAARCH8e8FolderParity -Folder (New-ARCH8e8Folder)).Status | Should -BeExactly EqualObservedEntryIds
    }
    It 'distinguishes equal counts from different IDs' {
        Mock Get-OPAARCH8e2SourceTable {
            $set=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            [void]$set.Add('A')
            [pscustomobject]@{Count=2;Ids=$set}
        }
        (Get-OPAARCH8e8FolderParity -Folder (New-ARCH8e8Folder)).Status | Should -BeExactly DifferentEntryIds
    }
    It 'reports failed Table read as incomplete not equal' {
        Mock Get-OPAARCH8e2SourceTable {throw 'provider failure'}
        (Get-OPAARCH8e8FolderParity -Folder (New-ARCH8e8Folder)).Status | Should -BeExactly TableReadIncomplete
    }
    It 'accepts matching verification-only recovery trace including unprocessed count' {
        $rows=@(New-ARCH8e8Trace)
        $r=Get-OPAARCH8e8RecoveryEvidence -Records $rows -TransactionId '20261207-123456-abcdef01'
        $r.Status | Should -BeExactly RecoveryTraceConsistent
        $r.ArchiveWorkers | Should -Be 0
        $r.Unprocessed | Should -Be 1
        $r.JournalOnly | Should -BeTrue
    }
    It 'rejects repeated Move or unequal reconciled count' {
        $rows=@(New-ARCH8e8Trace)
        $rows[0].Data.Result.MoveInvocations=1
        (Get-OPAARCH8e8RecoveryEvidence -Records $rows -TransactionId '20261207-123456-abcdef01').Status | Should -BeExactly RecoveryEvidenceMismatch
        $rows[0].Data.Result.MoveInvocations=0
        $rows[0].Data.Result.Reconciled=1
        (Get-OPAARCH8e8RecoveryEvidence -Records $rows -TransactionId '20261207-123456-abcdef01').Status | Should -BeExactly RecoveryEvidenceMismatch
    }
    It 'does not certify an incomplete or wrong transaction trace' {
        $rows=@(New-ARCH8e8Trace)
        (Get-OPAARCH8e8RecoveryEvidence -Records @($rows[0]) -TransactionId '20261207-123456-abcdef01').Status | Should -BeExactly RecoveryEvidenceIncomplete
        (Get-OPAARCH8e8RecoveryEvidence -Records $rows -TransactionId '20261207-123456-abcdef02').Status | Should -BeExactly RecoveryEvidenceIncomplete
    }
}
