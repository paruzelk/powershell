#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$SourcePst,[Parameter(Mandatory=$true)][string]$ProfileName)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
if($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or [Threading.Thread]::CurrentThread.GetApartmentState().ToString() -ne 'STA'){throw 'ARCH8c6 Windows PowerShell 5.1 STA required.'}
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
foreach($module in @('Core/Version.ps1','Core/Runtime/JsonSupport.ps1','Core/Runtime/ComManager.ps1','Core/Archive/SystemFolders.ps1','Core/Archive/ArchiveSelector.ps1','Core/Archive/ArchiveGrouping.ps1','Core/Archive/ArchiveTransaction.ps1','Core/Archive/DuplicateIndex.ps1','Core/Archive/ARCH2bSemanticWitness.ps1','Core/Archive/MailMover.ps1','Core/Archive/ArchiveVerifier.ps1','Core/Archive/ARCH4Batch.ps1','Core/Archive/ARCH7eAuto.ps1','Core/Archive/ARCH8c6HeldReview.ps1')){. (Join-Path $root $module)}
$source=[IO.Path]::GetFullPath($SourcePst)
$dir=Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions'
if(-not [IO.Directory]::Exists($dir)){throw 'ARCH8c6 transaction directory missing.'}
if(([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8c6 redirected transaction directory.'}
$locks=New-Object 'System.Collections.Generic.List[object]'
$session=$null
try{
    foreach($name in @('ARCH7d.supervisor.lease','ARCH7d.worker.lease','ARCH4.lease')){
        $locks.Add([IO.FileStream]::new((Join-Path $dir $name),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None))
    }
    if([IO.File]::Exists((Join-Path $dir 'ARCH4.pending'))){throw 'ARCH8c6 pending must be recovered before Held review.'}
    $session=New-OPAComSession -ProfileName $ProfileName -AttachOnly
    $process=Get-OPAARCH4OutlookProcess
    $sourceRows=@(Get-OPAARCH7eSourceRows -Namespace $session.Namespace -ProfileName $ProfileName | Where-Object {$_.SourcePst -ieq $source})
    if($sourceRows.Count -ne 1){throw 'ARCH8c6 exact POP3 source unavailable.'}
    $storeId=[string]$sourceRows[0].StoreId
    $rows=New-Object 'System.Collections.Generic.List[object]'
    $transactions=@{}
    foreach($file in @(Get-ChildItem -LiteralPath $dir -Filter 'ARCH8a3-held-*.json' -File)){
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8c6 redirected Held ledger.'}
        $ledger=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file.FullName,[Text.UTF8Encoding]::new($false,$true))) -ErrorAction Stop
        if($ledger.SourcePst -ine $source){continue}
        if($ledger.Schema -cne '2.6.5-ARCH8a3.Held.1' -or $ledger.StoreId -ine $storeId -or $ledger.TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or $file.Name -cne ('ARCH8a3-held-'+$ledger.TransactionId+'.json')){throw 'ARCH8c6 Held ledger identity invalid.'}
        $tx=Get-OPAArchiveTransaction -SourcePst $source -TransactionId $ledger.TransactionId
        if($tx.State.Status -cne 'Completed' -or $tx.State.SourcePst -ine $source){throw 'ARCH8c6 Held checkpoint not completed.'}
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId $storeId -AllowIndeterminateItem
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx))
        $proof=Get-OPAARCH7cInterruptedReview -Transaction $tx -State $state -Steps $steps -ConfirmDevLongArchive
        if(-not $proof.RecoveryMarkerPresent -or $proof.VerificationHeld -lt 1 -or $state.Reconciled -ne ($state.Returned-$proof.VerificationHeld)){throw 'ARCH8c6 original Held completion proof invalid.'}
        foreach($h in @(Get-OPAARCH8a3StateHeldRows -State $state)){
            $r=@($state.Rows | Where-Object {$_.SourceEntryId -ieq $h.SourceEntryId})
            if($r.Count -ne 1 -or $transactions.ContainsKey([string]$h.SourceEntryId)){throw 'ARCH8c6 Held receipt ambiguous.'}
            $transactions[[string]$h.SourceEntryId]=[string]$tx.TransactionId
            Assert-OPAARCH5Route -SourcePst $source -ArchiveDate ([datetime]$r[0].ReceivedTime) -SourceFolderPath $r[0].SourceFolderPath -TargetFolderPath $r[0].TargetFolderPath -ArchivePst $r[0].ArchivePst -Grouping ([string]$tx.State.ArchiveGrouping)
            $rows.Add($r[0])
        }
    }
    if($rows.Count -eq 0){return [pscustomobject]@{Status='NoHeldItems';Held=0;Reverified=0;StillHeld=0;Report='';MoveInvocations=0}}
    # Read all source folders, including root and excluded system folders,
    # only for EntryID absence. Never select those folders for archiving.
    $sourceStores=@($session.Namespace.Stores | Where-Object {[string]$_.StoreID -ieq $storeId})
    if($sourceStores.Count -ne 1){throw 'ARCH8c6 source store unavailable.'}
    $folders=New-Object 'System.Collections.Generic.List[object]'
    $queue=New-Object 'System.Collections.Generic.Queue[object]'
    $queue.Enqueue($sourceStores[0].GetRootFolder())
    while($queue.Count -gt 0){
        $folder=$queue.Dequeue()
        if([string]$folder.StoreID -ine $storeId){throw 'ARCH8c6 foreign source folder.'}
        $folders.Add($folder)
        foreach($child in @($folder.Folders)){$queue.Enqueue($child)}
    }
    $stores=@(foreach($path in @($rows.ToArray() | ForEach-Object {$_.ArchivePst} | Sort-Object -Unique)){
        if(-not [IO.File]::Exists($path) -or ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8c6 recorded archive unavailable.'}
        $matches=@($session.Namespace.Stores | Where-Object {[string]$_.FilePath -ieq $path})
        if($matches.Count -ne 1 -or [string]$matches[0].StoreID -ieq $storeId){throw 'ARCH8c6 recorded archive not uniquely mounted.'}
        foreach($account in @($session.Namespace.Accounts)){if([string]$account.DeliveryStore.StoreID -ieq [string]$matches[0].StoreID){throw 'ARCH8c6 archive is delivery store.'}}
        $matches[0]
    })
    $verification=Test-OPAArchiveMoves -Namespace $session.Namespace -SourceFolder @($folders.ToArray()) -ArchiveStores $stores -ExpectedMoved $rows.Count -ExpectedMoves @($rows.ToArray()) -RequireSemanticWitness -RequireSourceAbsentAcrossFolders -BoundedSourceIdMemory -AllowDirectItemHold -UseARCH8e2SourceTable
    Assert-OPAARCH7bOutlookIdentity -Pending ([pscustomobject]@{MoveProcessId=$process.Id;MoveProcessStartUtcTicks=$process.StartUtcTicks}) -Outlook (Get-OPAARCH4OutlookProcess)
    $results=@(Get-OPAARCH8c6HeldReviewRows -Rows @($rows.ToArray()) -Verification $verification)
    $heldById=@{}
    foreach($receipt in $rows){$heldById[[string]$receipt.SourceEntryId]=$receipt}
    foreach($r in $results){
        $r | Add-Member -NotePropertyName TransactionId -NotePropertyValue $transactions[$r.SourceEntryId]
        # Recheck the exact archive identity against the original full witness
        # even if cheap plan metadata was stale. For suspect original reads,
        # describe the present archive; never substitute it for the baseline.
        if($r.Status -cne 'StillHeld' -or
           @($r.Reasons | Where-Object {$_ -and $_ -cne 'ARCHIVE_ITEM_NOT_VERIFIED'}).Count -gt 0){continue}
        $receipt=$heldById[[string]$r.SourceEntryId]
        $dest=@($stores | Where-Object {[string]$_.FilePath -ieq [string]$receipt.ArchivePst})
        $item=$null;$parent=$null
        try{
            if($dest.Count -ne 1){continue}
            $item=$session.Namespace.GetItemFromID([string]$receipt.ArchiveEntryId,[string]$dest[0].StoreID)
            if($null -eq $item -or [string]$item.EntryID -ine [string]$receipt.ArchiveEntryId){continue}
            $parent=$item.Parent
            if($null -eq $parent -or [string]$parent.StoreID -ine [string]$dest[0].StoreID -or [string]$parent.FolderPath -ine [string]$receipt.TargetFolderPath){continue}
            $original=$receipt.SourceSemanticWitness
            $complex=@($original.Attachments | Where-Object {[int]$_.Type -in @(5,6)}).Count -gt 0
            $witnessArgs=@{Mail=$item;SkipEmptyAttachmentWorkspace=$true}
            if([string]$original.Schema -cin @('2.6.5-ARCH5.MailSemanticWitness.2','2.6.5-ARCH5a.MailSemanticWitness.3')){
                $witnessArgs.ExtendedAttachmentWitness=$true
                $witnessArgs.RecursiveEmbeddedWitness=([string]$original.Schema -ceq '2.6.5-ARCH5a.MailSemanticWitness.3')
                $witnessArgs.AllowComplexAttachments=$complex
            }
            $observed=Get-OPA265ARCH2bMailSemanticWitness @witnessArgs
            if(-not (Test-OPA265ARCH2bWitnessSchema -Witness $observed)){continue}
            $comparison=Get-OPAARCH8e6HeldObservation -ReviewRow $r -Original $original -Observed $observed
            $r | Add-Member -NotePropertyName ObservedArchive -NotePropertyValue ([pscustomobject]@{ExactRecordedLocation=$true;SenderPresent=([string]$observed.SenderSha256 -cne (Get-OPA265ARCH2bTextSha256 -Text ''));RecipientCount=$observed.RecipientCount;BodyUtf16Length=$observed.BodyUtf16Length;HtmlBodyUtf16Length=$observed.HtmlBodyUtf16Length;AttachmentCount=$observed.AttachmentCount;IssueCodes=@($comparison.IssueCodes)})
            $r.Status=$comparison.Status
        }catch{$r | Add-Member -NotePropertyName ObservationError -NotePropertyValue ($_.Exception.GetType().FullName+'; HResult='+$_.Exception.HResult)}
        finally{Release-OPAComObject -Object $parent;Release-OPAComObject -Object $item}
    }
    Assert-OPAARCH7bOutlookIdentity -Pending ([pscustomobject]@{MoveProcessId=$process.Id;MoveProcessStartUtcTicks=$process.StartUtcTicks}) -Outlook (Get-OPAARCH4OutlookProcess)
    $report=Join-Path $dir ('ARCH8c6-recheck-'+[guid]::NewGuid().ToString('N')+'.jsonl')
    $data=[ordered]@{Schema='2.6.5-ARCH8c6.HeldReview.1';TimeUtc=[datetime]::UtcNow.ToString('o');SourcePst=$source;Profile=$ProfileName;Held=$rows.Count;Reverified=@($results | Where-Object Status -ceq Reverified).Count;StillHeld=@($results | Where-Object Status -cne Reverified).Count;ArchivePresentOriginalWitnessSuspect=@($results | Where-Object Status -ceq ArchivePresentOriginalWitnessSuspect).Count;ArchivePresentMetadataDrift=@($results | Where-Object Status -ceq ArchivePresentMetadataDrift).Count;ArchivePresentContentMismatch=@($results | Where-Object Status -ceq ArchivePresentContentMismatch).Count;ReviewIncomplete=@($results | Where-Object Status -ceq ReviewIncomplete).Count;MoveInvocations=0;OriginalEvidenceChanged=$false;IndexChanged=$false;MissingEntryIds=@($verification.MissingEntryIds);WarningEntryIds=@($verification.WarningEntryIds);Rows=$results}
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $data -Depth 8 -Compress)+[char]10)
    $fs=[IO.FileStream]::new($report,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
    try{$fs.Write($bytes,0,$bytes.Length);$fs.Flush($true)}finally{$fs.Dispose()}
    [pscustomobject]@{Status='HeldReviewCompleted';Held=$data.Held;Reverified=$data.Reverified;StillHeld=$data.StillHeld;ArchivePresentOriginalWitnessSuspect=$data.ArchivePresentOriginalWitnessSuspect;ArchivePresentMetadataDrift=$data.ArchivePresentMetadataDrift;ArchivePresentContentMismatch=$data.ArchivePresentContentMismatch;ReviewIncomplete=$data.ReviewIncomplete;Report=$report;MoveInvocations=0;OriginalEvidenceChanged=$false;IndexChanged=$false}
}finally{
    if($null -ne $session){Close-OPAComSession -Session $session}
    for($i=$locks.Count-1;$i -ge 0;$i--){$locks[$i].Dispose()}
}
