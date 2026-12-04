#requires -Version 5.1
. (Join-Path $PSScriptRoot 'ARCH6Antivirus.ps1')
function Get-OPAARCH6DeferredReason {
    param([string]$Message)
    $av=ConvertFrom-OPAARCH6AntivirusMessage -Message $Message
    if($null -ne $av){return [string]$av.Reason}
    $local=ConvertFrom-OPAARCH6LocalExportMessage -Message $Message
    if($null -ne $local){return [string]$local.Reason}
    if($Message -ceq 'ARCH8c6a SemanticReadUnavailable: sender, recipients, body and HTML all empty before Move.'){return 'SemanticReadUnavailable'}
    if($Message -cin @('ARCH4 selected mail no longer matches source identity/folder.','ARCH4 selected mail date/cutoff changed before claim.')){return 'SourcePlanChanged'}
    if($Message -cmatch '^ARCH8c6 FolderRouteUnavailable: (original folder ancestry unavailable\.|original folder ancestry differs\.|destination folder hierarchy differs before Move\.)$'){return 'FolderRouteUnavailable'}
    if($Message -cmatch '^ARCH8a3 item read failed: [A-Za-z0-9_.+]+; HResult=-?\d+$'){return 'UnknownItemPreMove'}
    if($Message -match '^ARCH5 Attachment(Type|Size)Unsupported:'){return ('Attachment'+$Matches[1]+'Unsupported')}
    if($Message -ceq 'ARCH2b attachment count exceeds bounded witness limit; no Move authorized.'){return 'AttachmentCountUnsupported'}
    if($Message -ceq 'ARCH2b recipient count exceeds witness bound.'){return 'RecipientCountUnsupported'}
    if($Message -ceq 'ARCH2b attachment name exceeds bound.'){return 'AttachmentNameUnsupported'}
    return $null
}
function Get-OPAARCH6DeferredProof {
    param([object]$Transaction,[string]$SourceStoreId)
    if($Transaction.State.Status -cne 'Completed'){throw 'ARCH6f3a deferred proof requires completed checkpoint.'}
    $state=Get-OPAARCH4ReturnedFromDisk -Transaction $Transaction -SourceStoreId $SourceStoreId -AllowIndeterminateItem -IncludeSteps
    $steps=@($state.DiskSteps)
    if(@($steps | Where-Object {$_.Step -ceq 'ARCH7c Recovery Verified'}).Count -gt 0){
        # Completed proof readback is not permission to Move or Resume. Use the
        # persisted batch limit for validation, retaining the hard 500 ceiling
        # and every original prefix, reconciliation and marker invariant.
        $review=Get-OPAARCH7cInterruptedReview -Transaction $Transaction -State $state -Steps $steps -ConfirmDevLongArchive:([int]$Transaction.State.Limit -gt 10 -or @(Get-OPAARCH8a3StateHeldRows -State $state).Count -gt 0 -or @(Get-OPAARCH8c3UnknownRows -State $state).Count -gt 0)
        if(-not $review.RecoveryMarkerPresent -or $state.Reconciled -ne ($state.Returned-$review.VerificationHeld) -or [int]$Transaction.State.Verified -ne ($state.Returned-$review.VerificationHeld) -or [int]$Transaction.State.Executed -ne $state.Returned -or [int]$Transaction.State.Skipped -ne $review.Deferred){throw 'ARCH7c incomplete deferred recovery proof.'}
        return $review.DeferredRows
    }
    if(-not $state.AwaitingRestart -or $state.Reconciled -ne $state.Returned -or $state.OperationEventCount -ne (2*$state.Returned) -or [int]$Transaction.State.Verified -ne $state.Returned -or [int]$Transaction.State.Executed -ne $state.Returned){throw 'ARCH6f3a incomplete reconciliation evidence.'}
    if(@($steps | Where-Object {$_.Step -ceq 'ARCH4 Batch Verified'}).Count -lt 1){throw 'ARCH6f3a missing completed step.'}
    $rows=@(Get-OPAARCH6DeferredRows -Transaction $Transaction -State $state -Steps $steps)
    if($rows.Count -ne ($state.Planned-$state.Returned) -or $rows.Count -ne [int]$Transaction.State.Skipped){throw 'ARCH6f3a incomplete skip coverage.'}
    foreach($id in @($Transaction.State.SkippedEntryIds)){if(@($rows | Where-Object {$_.EntryId -ieq $id}).Count -ne 1){throw 'ARCH6f3a checkpoint skip identity mismatch.'}}
    $rows
}
function Get-OPAARCH6DeferredRows {
    param([object]$Transaction,[object]$State,[object[]]$Steps)
    $moved=@{};foreach($r in @($state.Rows)){$moved[[string]$r.SourceEntryId]=$true}
    $plan=@{};foreach($p in @($Transaction.State.PlannedItems)){$plan[[string]$p.EntryId]=$p}
    $seen=@{}
    foreach($s in @($steps | Where-Object {$_.Step -ceq 'Skipped'})){
        $id=[string]$s.EntryId
        if(-not $plan.ContainsKey($id) -or $moved.ContainsKey($id) -or $seen.ContainsKey($id)){throw 'ARCH6f3a conflicting deferred identity.'}
        $p=$plan[$id];$reason=$null
        if([string]$s.Message -cmatch '^ARCH6f3a deferred ([A-Za-z]+): (.*)$'){
            $reason=$Matches[1];$detail=$Matches[2]
            if($reason -cne 'ExceedsArchiveCapacity' -and $reason -cne (Get-OPAARCH6DeferredReason -Message $detail)){throw 'ARCH6f3a invalid deferred reason.'}
            if($reason -cin @('AttachmentBlockedByAntivirus','AttachmentQuarantined') -and $null -eq (ConvertFrom-OPAARCH6AntivirusMessage -Message $detail -ExpectedEntryId $id)){throw 'ARCH6f3c2 antivirus skip identity mismatch.'}
            if($reason -cin @('AttachmentExportFailed','AttachmentPayloadUnavailable') -and $null -eq (ConvertFrom-OPAARCH6LocalExportMessage -Message $detail -ExpectedEntryId $id)){throw 'ARCH6f3c3 local export skip identity mismatch.'}
            if([string]$s.SourceFolderPath -ine [string]$p.SourceFolderPath){throw 'ARCH6f3a deferred folder mismatch.'}
        }elseif([string]$s.Message -match '^Item skipped after unexpected error: .* \| (ARCH5 AttachmentTypeUnsupported:.*)$'){
            $detail=$Matches[1];$reason=Get-OPAARCH6DeferredReason -Message $detail
            $old=@($Transaction.State.SkippedItems | Where-Object {$_.EntryId -ieq $id})
            if($old.Count -ne 1 -or $old[0].Reason -cne $reason -or $old[0].Message -cne $detail -or $old[0].SourceFolderPath -ine $p.SourceFolderPath){throw 'ARCH6f3a historical skip evidence mismatch.'}
        }else{throw 'ARCH6f3a unknown or unsafe skipped item.'}
        $seen[$id]=[pscustomobject][ordered]@{EntryId=$id;SourceFolderPath=[string]$p.SourceFolderPath;Reason=$reason;Message=$detail;Subject=[string]$p.Subject;Sender=[string]$p.Sender;ArchiveDate=[string]$p.ArchiveDate;Size=$p.Size;Time=[string]$s.Time}
    }
    foreach($c in @(Get-OPAARCH8c3UnknownRows -State $State)){
        $id=[string]$c.EntryId
        if(-not $plan.ContainsKey($id) -or $moved.ContainsKey($id) -or $seen.ContainsKey($id)){throw 'ARCH8c3 conflicting indeterminate identity.'}
        $p=$plan[$id]
        if($c.SourceFolderPath -ine $p.SourceFolderPath){throw 'ARCH8c3 deferred claim route mismatch.'}
        $seen[$id]=[pscustomobject][ordered]@{EntryId=$id;SourceFolderPath=[string]$p.SourceFolderPath;Reason='MoveOutcomeUnknown';Message='ARCH8c3 durable Intent without provider return; outcome unknown; never retry in this journal epoch.';Subject=[string]$p.Subject;Sender=[string]$p.Sender;ArchiveDate=[string]$p.ArchiveDate;Size=$p.Size;Time=[string]$c.Time}
    }
    foreach($id in @($seen.Keys | Sort-Object)){ $seen[$id] }
}
function Save-OPAARCH6DeferredEvidence {
    param([object]$Transaction,[string]$SourceStoreId,[string]$ProfileName)
    $rows=@(Get-OPAARCH6DeferredProof -Transaction $Transaction -SourceStoreId $SourceStoreId)
    if($rows.Count -eq 0){return 0}
    $path=Join-Path ([IO.Path]::GetDirectoryName($Transaction.Path)) ('ARCH6-deferred-'+$Transaction.TransactionId+'.jsonl')
    $data=[ordered]@{Schema='2.6.5-ARCH6f3a.Deferred.1';SourcePst=[string]$Transaction.State.SourcePst;StoreId=$SourceStoreId;Profile=$ProfileName;TransactionId=[string]$Transaction.TransactionId;Rows=$rows}
    $json=ConvertTo-Json -InputObject $data -Depth 8 -Compress
    if(-not [IO.File]::Exists($path)){
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes($json+[char]10)
        $stream=[IO.FileStream]::new($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
        try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    }
    if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or [IO.File]::ReadAllText($path,[Text.Encoding]::UTF8) -cne ($json+[char]10)){throw 'ARCH6f3a deferred durable readback mismatch.'}
    return $rows.Count
}

# ARCH8e6a: keep the ARCH8c7 narrow pre-claim allowlist; remove the lifetime cap.
# The cooldown and full chronological proof still apply to every retry.
# Never infer that an attachment export failure was not antivirus-related.
function Test-OPAARCH8c7RetryableReason {
    param([object]$Row)
    if([string]$Row.Reason -cin @('FolderRouteUnavailable','SemanticReadUnavailable')){return $true}
    if([string]$Row.Reason -ceq 'SourcePlanChanged'){
        return ((Get-OPAARCH6DeferredReason -Message ([string]$Row.Message)) -ceq 'SourcePlanChanged')
    }
    # Only the old exact type-5 policy refusal (pre-Move), not OLE,
    # export failures, antivirus evidence or an uncertain provider outcome.
    if([string]$Row.Reason -ceq 'AttachmentTypeUnsupported'){
        return ([string]$Row.Message -cmatch '^ARCH5 AttachmentTypeUnsupported: index=[1-9][0-9]* type=5 bytes=[0-9]+
    return ([string]$Row.Reason -ceq 'UnknownItemPreMove' -and [string]$Row.Message -cmatch '^ARCH8a3 item read failed: System\.Runtime\.InteropServices\.(COMException|InvalidComObjectException); HResult=-?\d+$')
}
function Get-OPAARCH8c7RetryDecision {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object[]]$Rows,[datetimeoffset]$NowUtc=[datetimeoffset]::UtcNow)
    if($Rows.Count -lt 1){throw 'ARCH8c7 invalid deferred retry history length.'}
    if($Rows.Count -eq 1 -and -not (Test-OPAARCH8c7RetryableReason -Row $Rows[0])){
        return [pscustomobject]@{Eligible=$false;MayHaveLaterTerminalDisposition=$false;Attempts=1}
    }
    $timed=@(foreach($row in $Rows){
        $stamp=[datetimeoffset]::MinValue
        if(-not [datetimeoffset]::TryParse([string]$row.Time,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$stamp)){throw 'ARCH8c7 invalid deferred retry time.'}
        [pscustomobject]@{Row=$row;Time=$stamp}
    })
    $ordered=@($timed | Sort-Object Time)
    for($i=1;$i -lt $ordered.Count;$i++){
        if(-not (Test-OPAARCH8c7RetryableReason -Row $ordered[$i-1].Row) -or
           ($ordered[$i].Time-$ordered[$i-1].Time).TotalMinutes -lt 30){throw 'ARCH8c7 conflicting or premature repeated deferred identity.'}
    }
    $last=$ordered[-1]
    $mayRetry=(Test-OPAARCH8c7RetryableReason -Row $last.Row)
    $due=$last.Time.AddMinutes(30)
    return [pscustomobject]@{Eligible=($mayRetry -and $NowUtc -ge $due);MayHaveLaterTerminalDisposition=$mayRetry;Attempts=$Rows.Count;NextEligibleUtc=$due}
}

# ARCH8e3: disposable proof memo, never a Move receipt or a recovery journal.
# Only explicit long fresh Archive under the existing directory lease uses it.
# The local directory is trusted to the same extent as the original journals.
# A memo is accepted only for exact scope and bytes of previously validated
# evidence; it is NOT an authentication mechanism against a malicious writer
# with access to both the journals and the memo. Bump the domain on changes to
# proof validation. No timestamps/length-only shortcut, no proof deletion.
function Get-OPAARCH8e3ProofFingerprint {
    [CmdletBinding()]
    param([string]$Directory,[string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,
          [string]$TransactionId,[ValidateSet('Deferred','Held')][string]$Kind,[string]$LedgerText)
    if($TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$'){return}
    $sha=$null
    try{
        $dir=[IO.Path]::GetFullPath($Directory)
        $source=[IO.Path]::GetFullPath($SourcePst)
        if($dir -ine (Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions') -or
           ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -ne 0){return}
        $ledgerName=if($Kind -ceq 'Deferred'){'ARCH6-deferred-'+$TransactionId+'.jsonl'}else{'ARCH8a3-held-'+$TransactionId+'.json'}
        $heldName='ARCH8a3-held-'+$TransactionId+'.json'
        $names=@(($TransactionId+'.json'),($TransactionId+'.steps.jsonl'),($TransactionId+'.arch4.operations.jsonl'),$ledgerName)
        if($Kind -ceq 'Deferred'){$names+=@($heldName)}
        $sha=[Security.Cryptography.SHA256]::Create()
        $proof=[ordered]@{Domain='OPA-ARCH8e3-Proof-1';Directory=$dir;Source=$source;Store=$SourceStoreId;Profile=$ProfileName;Transaction=$TransactionId;Kind=$Kind;Files=[ordered]@{}}
        foreach($name in $names){
            $path=Join-Path $dir $name
            if(-not [IO.File]::Exists($path)){
                # Zero-Move batches without operation files use the original
                # proof path. Only the optional Deferred hold ledger may be absent.
                if($Kind -ceq 'Deferred' -and $name -ceq $heldName){$proof.Files[$name]='ABSENT';continue}
                return
            }
            if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){return}
            $fs=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
            try{$digest=[BitConverter]::ToString($sha.ComputeHash($fs)).Replace('-','').ToLowerInvariant()}
            finally{$fs.Dispose()}
            $proof.Files[$name]=$digest
        }
        # Bind the caller's already parsed ledger to the actual file. A
        # mismatch cannot populate or use a memo, even during a manual edit.
        if([IO.File]::ReadAllText((Join-Path $dir $ledgerName),[Text.Encoding]::UTF8) -cne $LedgerText){return}
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $proof -Depth 5 -Compress))
        return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    }catch{
        # Optional optimization; caller still executes the ORIGINAL proof.
        return
    }finally{if($null -ne $sha){$sha.Dispose()}}
}

function Test-OPAARCH8e3ProofMemo {
    param([string]$Path,[string]$Fingerprint)
    if($Fingerprint -cnotmatch '^[a-f0-9]{64}$'){return $false}
    try{
        if(-not [IO.File]::Exists($Path) -or
           ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
           ([IO.FileInfo]::new($Path)).Length -gt 128){return $false}
        return ([IO.File]::ReadAllText($Path,[Text.Encoding]::UTF8) -ceq ('OPA-ARCH8e3-Proof-1:'+$Fingerprint+[char]10))
    }catch{return $false}
}

function Save-OPAARCH8e3ProofMemo {
    param([string]$Path,[string]$Fingerprint)
    if($Fingerprint -cnotmatch '^[a-f0-9]{64}$'){return $false}
    $tmp=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    $backup=$tmp+'.bak'
    try{
        if([IO.File]::Exists($Path) -and ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}
        [IO.File]::WriteAllText($tmp,('OPA-ARCH8e3-Proof-1:'+$Fingerprint+[char]10),[Text.UTF8Encoding]::new($false))
        if([IO.File]::Exists($Path)){[IO.File]::Replace($tmp,$Path,$backup)}
        else{[IO.File]::Move($tmp,$Path)}
        return (Test-OPAARCH8e3ProofMemo -Path $Path -Fingerprint $Fingerprint)
    }catch{return $false}
    finally{
        # Memo loss on interruption is harmless; never remove any original.
        foreach($p in @($tmp,$backup)){try{if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}catch{}}
    }
}

function Get-OPAARCH8e3ProofMemoState {
    param([string]$Directory,[string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,
          [string]$TransactionId,[ValidateSet('Deferred','Held')][string]$Kind,[string]$LedgerText,
          [System.Collections.IDictionary]$Metrics)
    $tick=[Diagnostics.Stopwatch]::GetTimestamp()
    $fingerprint=Get-OPAARCH8e3ProofFingerprint -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $TransactionId -Kind $Kind -LedgerText $LedgerText
    $path=Join-Path $Directory ('ARCH8e3-proof-'+$Kind+'-'+$TransactionId+'.cache')
    $hit=Test-OPAARCH8e3ProofMemo -Path $path -Fingerprint $fingerprint
    if($null -ne $Metrics){
        $Metrics.DeferredProofFingerprintTicks += [Diagnostics.Stopwatch]::GetTimestamp()-$tick
        if($hit){$Metrics.DeferredProofCacheHits++}else{$Metrics.DeferredProofCacheMisses++}
    }
    [pscustomobject]@{Path=$path;Fingerprint=$fingerprint;Hit=$hit}
}

function Save-OPAARCH8e3ValidatedProofMemo {
    param([object]$Memo,[string]$Directory,[string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,
          [string]$TransactionId,[ValidateSet('Deferred','Held')][string]$Kind,[string]$LedgerText,
          [System.Collections.IDictionary]$Metrics)
    if($null -eq $Memo -or -not $Memo.Fingerprint){return}
    $tick=[Diagnostics.Stopwatch]::GetTimestamp()
    # Rehash after successful original replay. A changed input is not cached.
    $after=Get-OPAARCH8e3ProofFingerprint -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $TransactionId -Kind $Kind -LedgerText $LedgerText
    if($null -ne $Metrics){$Metrics.DeferredProofFingerprintTicks += [Diagnostics.Stopwatch]::GetTimestamp()-$tick}
    if($after -ceq $Memo.Fingerprint){
        $saved=Save-OPAARCH8e3ProofMemo -Path $Memo.Path -Fingerprint $after
        if($saved -and $null -ne $Metrics){$Metrics.DeferredProofCacheWrites++}
    }
}

function Get-OPAARCH6DeferredIds {
    param([string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,[string]$Directory,[switch]$IncludeRetryPlan,
          [switch]$UseARCH8e3ProofCache,[System.Collections.IDictionary]$ARCH8eMetrics)
    $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $history=@{};$decisions=@{}
    $retry=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach($file in @(Get-ChildItem -LiteralPath $Directory -Filter 'ARCH6-deferred-*.jsonl' -File)){
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH6f3a redirected deferred ledger.'}
        $raw=[IO.File]::ReadAllText($file.FullName,[Text.UTF8Encoding]::new($false,$true))
        if(-not $raw.EndsWith([string][char]10)){throw 'ARCH6f3a incomplete deferred ledger.'}
        $d=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        if($d.Schema -cne '2.6.5-ARCH6f3a.Deferred.1' -or [string]$d.TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or $file.Name -cne ('ARCH6-deferred-'+$d.TransactionId+'.jsonl')){throw 'ARCH6f3a invalid deferred ledger.'}
        if([string]$d.SourcePst -ine $SourcePst){continue}
        if([string]$d.StoreId -ine $SourceStoreId -or [string]$d.Profile -ine $ProfileName){throw 'ARCH6f3a deferred source/profile/store mismatch.'}
        $memo=$null
        if($UseARCH8e3ProofCache){
            $memo=Get-OPAARCH8e3ProofMemoState -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $d.TransactionId -Kind Deferred -LedgerText $raw -Metrics $ARCH8eMetrics
        }
        if($null -ne $memo -and $memo.Hit){
            # Identical original evidence, including the exact already-proven
            # ledger. Cross-transaction exclusions/retry decisions still run.
            $proof=@($d.Rows)
        }else{
            $tx=Get-OPAArchiveTransaction -SourcePst $SourcePst -TransactionId $d.TransactionId
            if([string]$tx.State.SourcePst -ine $SourcePst){throw 'ARCH6f3a checkpoint source mismatch.'}
            $proof=@(Get-OPAARCH6DeferredProof -Transaction $tx -SourceStoreId $SourceStoreId)
            if($proof.Count -eq 0 -or (ConvertTo-Json -InputObject $proof -Depth 8 -Compress) -cne (ConvertTo-Json -InputObject @($d.Rows) -Depth 8 -Compress)){throw 'ARCH6f3a deferred proof differs from original journals.'}
            if($UseARCH8e3ProofCache){
                Save-OPAARCH8e3ValidatedProofMemo -Memo $memo -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $d.TransactionId -Kind Deferred -LedgerText $raw -Metrics $ARCH8eMetrics
            }
        }
        foreach($r in $proof){
            $id=[string]$r.EntryId
            if(-not $id){throw 'ARCH8c7 empty deferred identity.'}
            [void]$seen.Add($id)
            if(-not $history.ContainsKey($id)){$history[$id]=@()}
            $history[$id]=@($history[$id]+$r)
        }
    }
    $now=[datetimeoffset]::UtcNow
    foreach($id in $history.Keys){
        $decision=Get-OPAARCH8c7RetryDecision -Rows @($history[$id]) -NowUtc $now
        $decisions[$id]=$decision
        if($decision.Eligible){[void]$retry.Add($id)}
    }
    $heldSeen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach($file in @(Get-ChildItem -LiteralPath $Directory -Filter 'ARCH8a3-held-*.json' -File)){
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8a3 redirected hold ledger.'}
        $heldRaw=[IO.File]::ReadAllText($file.FullName,[Text.Encoding]::UTF8)
        $data=ConvertFrom-Json -InputObject $heldRaw -ErrorAction Stop
        if($data.Schema -cne '2.6.5-ARCH8a3.Held.1' -or $data.TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or $file.Name -cne ('ARCH8a3-held-'+$data.TransactionId+'.json')){throw 'ARCH8a3 invalid hold ledger.'}
        if($data.SourcePst -ine $SourcePst){continue}
        if($data.StoreId -ine $SourceStoreId){throw 'ARCH8a3 hold store mismatch.'}
        $memo=$null;$tx=$null
        if($UseARCH8e3ProofCache){
            $memo=Get-OPAARCH8e3ProofMemoState -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $data.TransactionId -Kind Held -LedgerText $heldRaw -Metrics $ARCH8eMetrics
        }
        if($null -ne $memo -and $memo.Hit){
            $heldRows=@($data.Rows)
        }else{
            $tx=Get-OPAArchiveTransaction -SourcePst $SourcePst -TransactionId $data.TransactionId
            if($tx.State.Status -cne 'Completed'){throw 'ARCH8a3 unfinished hold; Resume required.'}
            $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId $SourceStoreId -AllowIndeterminateItem
            $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx))
            $review=Get-OPAARCH7cInterruptedReview -Transaction $tx -State $state -Steps $steps -ConfirmDevLongArchive
            if(-not $review.RecoveryMarkerPresent -or $review.VerificationHeld -lt 1 -or $state.Reconciled -ne ($state.Returned-$review.VerificationHeld)){throw 'ARCH8a3 hold completion proof invalid.'}
            $heldRows=@(Get-OPAARCH8a3StateHeldRows -State $state)
            if($UseARCH8e3ProofCache){
                Save-OPAARCH8e3ValidatedProofMemo -Memo $memo -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $data.TransactionId -Kind Held -LedgerText $heldRaw -Metrics $ARCH8eMetrics
            }
        }
        foreach($h in $heldRows){
            $id=[string]$h.SourceEntryId
            if(-not $heldSeen.Add($id)){throw 'ARCH8a3 duplicate held identity.'}
            if($seen.Contains($id)){
                if(-not $decisions.ContainsKey($id) -or -not $decisions[$id].MayHaveLaterTerminalDisposition){throw 'ARCH8a3 duplicate held identity.'}
                # A rare cross-history retry/Held overlap still needs the
                # original checkpoint start time. Do not cache the retry decision.
                if($null -eq $tx){$tx=Get-OPAArchiveTransaction -SourcePst $SourcePst -TransactionId $data.TransactionId}
                $started=[datetimeoffset]::MinValue
                if(-not [datetimeoffset]::TryParse([string]$tx.State.Started,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$started) -or $started -lt $decisions[$id].NextEligibleUtc){throw 'ARCH8c7 Held precedes eligible retry.'}
            }
            [void]$seen.Add($id);[void]$retry.Remove($id)
        }
    }
    foreach($id in @(Get-OPAARCH6HistoricalThreatIds -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -Directory $Directory)){
        if(-not $seen.Add($id) -and (-not $decisions.ContainsKey($id) -or -not $decisions[$id].MayHaveLaterTerminalDisposition -or $heldSeen.Contains($id))){throw 'ARCH6f3c2 repeated historical hold identity.'}
        [void]$retry.Remove($id)
    }
    if($IncludeRetryPlan){return [pscustomobject]@{ExcludedIds=@($seen);RetryIds=@($retry)}}
    return @($seen)
}

# Historical operator-confirmed hold, separate from completed-batch skip evidence.
function Get-OPAARCH6HistoricalThreatCandidate {
    param([object]$Transaction,[string]$SourceStoreId,[string]$EntryId)
    $state=Get-OPAARCH4ReturnedFromDisk -Transaction $Transaction -SourceStoreId $SourceStoreId
    $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $Transaction))
    $review=Assert-OPAARCH6InterruptedState -Transaction $Transaction -State $state -Steps $steps -ExpectedPlanned $state.Planned -ExpectedReturned $state.Returned
    if(-not $review.RecoveryMarkerPresent -or $Transaction.State.Status -cne 'Completed' -or $state.Reconciled -ne $state.Returned){throw 'ARCH6f3c2 historical hold requires completed interrupted recovery.'}
    $p=@($Transaction.State.PlannedItems)[$state.Returned]
    if([string]$p.EntryId -ine $EntryId){throw 'ARCH6f3c2 historical hold requires exact first unprocessed identity.'}
    $last=[datetime]$steps[(1+2*$state.Returned)].Time
    [pscustomobject]@{Candidate=$p;LastReturn=$last}
}
function Save-OPAARCH6HistoricalThreat {
    [CmdletBinding()]
    param([object]$Transaction,[string]$SourceStoreId,[string]$ProfileName,[object]$Namespace,
          [object[]]$Folders,[string]$EntryId,[string]$DetectionId,[string]$AttachmentName)
    $review=Get-OPAARCH6HistoricalThreatCandidate -Transaction $Transaction -SourceStoreId $SourceStoreId -EntryId $EntryId
    $p=$review.Candidate
    $folder=@($Folders | Where-Object {[string]$_.FolderPath -ieq [string]$p.SourceFolderPath})
    if($folder.Count -ne 1){throw 'ARCH6f3c2 historical source folder not unique.'}
    $item=$null;$attachments=$null
    try{
        $item=$Namespace.GetItemFromID($EntryId,$SourceStoreId)
        Assert-OPAARCH4Candidate -Item $item -SourceFolder $folder[0] -Candidate $p
        $attachments=$item.Attachments
        $indices=@(for($i=1;$i -le [int]$attachments.Count;$i++){
            $a=$null
            try{$a=$attachments.Item($i);if([int]$a.Type -eq 1 -and [string]$a.FileName -ceq $AttachmentName){$i}}
            finally{Release-OPAComObject -Object $a}
        })
        if($indices.Count -ne 1){throw 'ARCH6f3c2 historical attachment metadata not unique; no export attempted.'}
        $matches=@(Get-OPAARCH6DefenderMatches -AttachmentName $AttachmentName -From $review.LastReturn.AddSeconds(-1) -To $review.LastReturn.AddSeconds(10) -DetectionId $DetectionId)
        if($matches.Count -ne 1){throw 'ARCH6f3c2 historical Defender evidence unavailable or ambiguous.'}
        $e=[pscustomobject][ordered]@{EntryId=$EntryId;AttachmentName=$AttachmentName;AttachmentIndex=[int]$indices[0];HResult=$null;ObservedHResult='';Reason='AttachmentBlockedByAntivirus';Defender=$matches[0];MoveAttempted=$false}
        $message=ConvertTo-OPAARCH6AntivirusMessage -Evidence $e
        $row=[ordered]@{EntryId=$EntryId;SourceFolderPath=[string]$p.SourceFolderPath;Reason=$e.Reason;Message=$message;Subject=[string]$p.Subject;Sender=[string]$p.Sender;ArchiveDate=[string]$p.ReceivedTime;Size=$p.Size;Time=[string]$e.Defender.DetectionTime}
        $data=[ordered]@{Schema='2.6.5-ARCH6f3c2.HistoricalThreat.1';SourcePst=[string]$Transaction.State.SourcePst;StoreId=$SourceStoreId;Profile=$ProfileName;TransactionId=[string]$Transaction.TransactionId;Rows=@($row)}
        $json=(ConvertTo-Json -InputObject $data -Depth 8 -Compress)+[char]10
        $path=Join-Path ([IO.Path]::GetDirectoryName($Transaction.Path)) ('ARCH6-threat-'+$Transaction.TransactionId+'.jsonl')
        if(-not [IO.File]::Exists($path)){
            $bytes=[Text.UTF8Encoding]::new($false).GetBytes($json)
            $stream=[IO.FileStream]::new($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
            try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        }
        if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or [IO.File]::ReadAllText($path,[Text.Encoding]::UTF8) -cne $json){throw 'ARCH6f3c2 historical hold readback mismatch.'}
        [pscustomobject]@{Status='HistoricalThreatDeferred';TransactionId=$Transaction.TransactionId;EntryId=$EntryId;Deferred=1;AttachmentName=$AttachmentName;ThreatName=$e.Defender.ThreatName;DetectionId=$e.Defender.DetectionId;MoveInvocations=0;AttachmentExports=0;ProductionReady=$false}
    }finally{Release-OPAComObject -Object $attachments;Release-OPAComObject -Object $item}
}
function Get-OPAARCH6HistoricalThreatIds {
    param([string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,[string]$Directory)
    foreach($file in @(Get-ChildItem -LiteralPath $Directory -Filter 'ARCH6-threat-*.jsonl' -File)){
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH6f3c2 redirected historical hold.'}
        $raw=[IO.File]::ReadAllText($file.FullName,[Text.UTF8Encoding]::new($false,$true))
        if(-not $raw.EndsWith([string][char]10)){throw 'ARCH6f3c2 incomplete historical hold.'}
        $d=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        if($d.Schema -cne '2.6.5-ARCH6f3c2.HistoricalThreat.1' -or [string]$d.TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or $file.Name -cne ('ARCH6-threat-'+$d.TransactionId+'.jsonl') -or @($d.Rows).Count -ne 1){throw 'ARCH6f3c2 invalid historical hold.'}
        if($d.SourcePst -ine $SourcePst){continue}
        if($d.StoreId -ine $SourceStoreId -or $d.Profile -ine $ProfileName){throw 'ARCH6f3c2 historical hold source mismatch.'}
        $tx=Get-OPAArchiveTransaction -SourcePst $SourcePst -TransactionId $d.TransactionId
        if($tx.State.SourcePst -ine $SourcePst){throw 'ARCH6f3c2 historical checkpoint source mismatch.'}
        $r=$d.Rows[0]
        $review=Get-OPAARCH6HistoricalThreatCandidate -Transaction $tx -SourceStoreId $SourceStoreId -EntryId $r.EntryId
        $e=ConvertFrom-OPAARCH6AntivirusMessage -Message $r.Message -ExpectedEntryId $r.EntryId
        if($null -eq $e -or $null -eq $e.Defender -or $e.HResult -or $e.Reason -cne $r.Reason -or $r.SourceFolderPath -ine $review.Candidate.SourceFolderPath -or
           [datetime]$e.Defender.DetectionTime -lt $review.LastReturn.AddSeconds(-1) -or [datetime]$e.Defender.DetectionTime -gt $review.LastReturn.AddSeconds(10)){throw 'ARCH6f3c2 historical hold proof mismatch.'}
        [string]$r.EntryId
    }
}


# ARCH8c2: matching PST filenames permit reuse without historical accounting.
# Surviving transaction history must still prove completed dispositions.
# Never fabricate historical index rows or promote Held to Verified.
function Assert-OPAARCH8c1MissingIndexProof {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][string]$SourceStoreId,
          [Parameter(Mandatory=$true)][object[]]$ExistingArchiveParts,
          [Parameter(Mandatory=$true)][AllowEmptyCollection()][string[]]$DeferredEntryIds)
    $source=[IO.Path]::GetFullPath([string]$Transaction.State.SourcePst)
    $dir=[IO.Path]::GetDirectoryName([string]$Transaction.Path)
    if([int]$Transaction.State.Planned -ne 0 -or [int]$Transaction.State.Executed -ne 0 -or [int]$Transaction.State.Verified -ne 0 -or
       -not $dir -or $dir -ine (Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions') -or
       ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or $ExistingArchiveParts.Count -eq 0){
        throw 'ARCH8c1 missing index proof requires fresh same-directory transaction.'
    }
    $wanted=@{};$covered=@{};$heldIds=@{};$historical=@{}
    $base=[regex]::Escape([IO.Path]::GetFileNameWithoutExtension($source))
    $partPattern='^'+$base+'\.Archive-\d{4}(?:-\d{2,})?\.pst$'
    foreach($part in $ExistingArchiveParts){
        $path=[IO.Path]::GetFullPath([string]$part.Path)
        if($wanted.ContainsKey($path) -or -not [IO.File]::Exists($path) -or
           ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
           [IO.Path]::GetDirectoryName($path) -ine [IO.Path]::GetDirectoryName($source) -or
           [IO.Path]::GetFileName($path) -inotmatch $partPattern){
            throw 'ARCH8c1 invalid existing archive part.'
        }
        $wanted[$path]=$true
    }
    $current=Get-OPAARCH4ReturnedFromDisk -Transaction $Transaction -SourceStoreId $SourceStoreId
    if($current.Planned -ne 0 -or $current.Claimed -ne 0 -or $current.Returned -ne 0 -or $current.OperationEventCount -ne 0){throw 'ARCH8c1 current transaction is not empty.'}
    foreach($file in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction Stop | Where-Object {$_.BaseName -cmatch '^\d{8}-\d{6}-[a-f0-9]{8}$'})){
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8c1 redirected checkpoint.'}
        $id=$file.BaseName
        if($id -ceq [string]$Transaction.TransactionId){continue}
        $old=Get-OPAArchiveTransaction -SourcePst $source -TransactionId $id
        if([string]$old.State.TransactionId -cne $id -or $old.State.Status -cne 'Completed' -or [int]$old.State.Verified -ne 0){
            throw 'ARCH8c1 absent shared index with incomplete or verified history; manual recovery required.'
        }
        if([IO.Path]::GetFullPath([string]$old.State.SourcePst) -ine $source){
            # Shared index is per directory. A different source with recorded
            # moves cannot be proven here using this source's store identity.
            if([int]$old.State.Executed -ne 0 -or @($old.State.ArchivePsts | Where-Object {$_}).Count -gt 0){
                throw 'ARCH8c1 absent shared index with another source move history.'
            }
        }
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $old -SourceStoreId $SourceStoreId -AllowIndeterminateItem
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $old))
        $review=Get-OPAARCH7cInterruptedReview -Transaction $old -State $state -Steps $steps -ConfirmDevLongArchive
        if($state.Reconciled -ne 0 -or $review.VerificationHeld -ne $state.Returned -or [int]$old.State.Executed -ne $state.Returned){
            throw 'ARCH8c1 absent index with unaccounted or reconciled receipts.'
        }
        foreach($c in @(Get-OPAARCH8c3UnknownRows -State $state)){
            if(-not $review.RecoveryMarkerPresent -or [IO.Path]::GetFullPath([string]$old.State.SourcePst) -ine $source -or $DeferredEntryIds -inotcontains [string]$c.EntryId){throw 'ARCH8c3 indeterminate identity not excluded.'}
        }
        if($state.Returned -gt 0){
            if(-not $review.RecoveryMarkerPresent -or [IO.Path]::GetFullPath([string]$old.State.SourcePst) -ine $source){
                throw 'ARCH8c1 missing completed Held proof.'
            }
            $historical[$id]=$true
            foreach($h in @(Get-OPAARCH8a3StateHeldRows -State $state)){
                $sid=[string]$h.SourceEntryId;$path=[IO.Path]::GetFullPath([string]$h.ArchivePst)
                if($heldIds.ContainsKey($sid) -or [string]::IsNullOrWhiteSpace($sid) -or $DeferredEntryIds -inotcontains $sid){
                    throw 'ARCH8c1 Held identity not uniquely excluded from selection.'
                }
                if(-not $wanted.ContainsKey($path)){throw 'ARCH8c1 recorded archive missing or outside existing part scope.'}
                $heldIds[$sid]=$true;$covered[$path]=$true
            }
        }
    }
    # Reject orphan operation/step/hold journals even if the checkpoint vanished.
    foreach($file in @(Get-ChildItem -LiteralPath $dir -File -ErrorAction Stop)){
        $id=''
        if($file.Name -cmatch '^(\d{8}-\d{6}-[a-f0-9]{8})\.(?:steps|arch4\.operations)\.jsonl$'){$id=$Matches[1]}
        elseif($file.Name -cmatch '^ARCH8a3-held-(\d{8}-\d{6}-[a-f0-9]{8})\.json$'){$id=$Matches[1]}
        elseif($file.Name -cmatch '^ARCH6-(?:deferred|threat)-(\d{8}-\d{6}-[a-f0-9]{8})\.jsonl$'){$id=$Matches[1]}
        if($id -and ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8c2 redirected historical journal.'}
        if($id -and -not [IO.File]::Exists((Join-Path $dir ($id+'.json')))){throw 'ARCH8c1 orphan journal; preserve missing-index fence.'}
    }
    $status=if($heldIds.Count -gt 0){'MissingIndexProvenAllHeld'}else{'MissingIndexNewHistory'}
    [pscustomobject]@{Status=$status;Held=$heldIds.Count;ArchiveParts=$wanted.Count;PartsCoveredByHeld=$covered.Count;ExistingPartsWithoutHeldHistory=($wanted.Count-$covered.Count);Transactions=$historical.Count;Verified=0;IndexCreated=$false;HistoricalIndexReconstructed=$false}
}
)
    }
    return ([string]$Row.Reason -ceq 'UnknownItemPreMove' -and [string]$Row.Message -cmatch '^ARCH8a3 item read failed: System\.Runtime\.InteropServices\.(COMException|InvalidComObjectException); HResult=-?\d+$')
}
function Get-OPAARCH8c7RetryDecision {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object[]]$Rows,[datetimeoffset]$NowUtc=[datetimeoffset]::UtcNow)
    if($Rows.Count -lt 1){throw 'ARCH8c7 invalid deferred retry history length.'}
    if($Rows.Count -eq 1 -and -not (Test-OPAARCH8c7RetryableReason -Row $Rows[0])){
        return [pscustomobject]@{Eligible=$false;MayHaveLaterTerminalDisposition=$false;Attempts=1}
    }
    $timed=@(foreach($row in $Rows){
        $stamp=[datetimeoffset]::MinValue
        if(-not [datetimeoffset]::TryParse([string]$row.Time,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$stamp)){throw 'ARCH8c7 invalid deferred retry time.'}
        [pscustomobject]@{Row=$row;Time=$stamp}
    })
    $ordered=@($timed | Sort-Object Time)
    for($i=1;$i -lt $ordered.Count;$i++){
        if(-not (Test-OPAARCH8c7RetryableReason -Row $ordered[$i-1].Row) -or
           ($ordered[$i].Time-$ordered[$i-1].Time).TotalMinutes -lt 30){throw 'ARCH8c7 conflicting or premature repeated deferred identity.'}
    }
    $last=$ordered[-1]
    $mayRetry=(Test-OPAARCH8c7RetryableReason -Row $last.Row)
    $due=$last.Time.AddMinutes(30)
    return [pscustomobject]@{Eligible=($mayRetry -and $NowUtc -ge $due);MayHaveLaterTerminalDisposition=$mayRetry;Attempts=$Rows.Count;NextEligibleUtc=$due}
}

# ARCH8e3: disposable proof memo, never a Move receipt or a recovery journal.
# Only explicit long fresh Archive under the existing directory lease uses it.
# The local directory is trusted to the same extent as the original journals.
# A memo is accepted only for exact scope and bytes of previously validated
# evidence; it is NOT an authentication mechanism against a malicious writer
# with access to both the journals and the memo. Bump the domain on changes to
# proof validation. No timestamps/length-only shortcut, no proof deletion.
function Get-OPAARCH8e3ProofFingerprint {
    [CmdletBinding()]
    param([string]$Directory,[string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,
          [string]$TransactionId,[ValidateSet('Deferred','Held')][string]$Kind,[string]$LedgerText)
    if($TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$'){return}
    $sha=$null
    try{
        $dir=[IO.Path]::GetFullPath($Directory)
        $source=[IO.Path]::GetFullPath($SourcePst)
        if($dir -ine (Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions') -or
           ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -ne 0){return}
        $ledgerName=if($Kind -ceq 'Deferred'){'ARCH6-deferred-'+$TransactionId+'.jsonl'}else{'ARCH8a3-held-'+$TransactionId+'.json'}
        $heldName='ARCH8a3-held-'+$TransactionId+'.json'
        $names=@(($TransactionId+'.json'),($TransactionId+'.steps.jsonl'),($TransactionId+'.arch4.operations.jsonl'),$ledgerName)
        if($Kind -ceq 'Deferred'){$names+=@($heldName)}
        $sha=[Security.Cryptography.SHA256]::Create()
        $proof=[ordered]@{Domain='OPA-ARCH8e3-Proof-1';Directory=$dir;Source=$source;Store=$SourceStoreId;Profile=$ProfileName;Transaction=$TransactionId;Kind=$Kind;Files=[ordered]@{}}
        foreach($name in $names){
            $path=Join-Path $dir $name
            if(-not [IO.File]::Exists($path)){
                # Zero-Move batches without operation files use the original
                # proof path. Only the optional Deferred hold ledger may be absent.
                if($Kind -ceq 'Deferred' -and $name -ceq $heldName){$proof.Files[$name]='ABSENT';continue}
                return
            }
            if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){return}
            $fs=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
            try{$digest=[BitConverter]::ToString($sha.ComputeHash($fs)).Replace('-','').ToLowerInvariant()}
            finally{$fs.Dispose()}
            $proof.Files[$name]=$digest
        }
        # Bind the caller's already parsed ledger to the actual file. A
        # mismatch cannot populate or use a memo, even during a manual edit.
        if([IO.File]::ReadAllText((Join-Path $dir $ledgerName),[Text.Encoding]::UTF8) -cne $LedgerText){return}
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $proof -Depth 5 -Compress))
        return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    }catch{
        # Optional optimization; caller still executes the ORIGINAL proof.
        return
    }finally{if($null -ne $sha){$sha.Dispose()}}
}

function Test-OPAARCH8e3ProofMemo {
    param([string]$Path,[string]$Fingerprint)
    if($Fingerprint -cnotmatch '^[a-f0-9]{64}$'){return $false}
    try{
        if(-not [IO.File]::Exists($Path) -or
           ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
           ([IO.FileInfo]::new($Path)).Length -gt 128){return $false}
        return ([IO.File]::ReadAllText($Path,[Text.Encoding]::UTF8) -ceq ('OPA-ARCH8e3-Proof-1:'+$Fingerprint+[char]10))
    }catch{return $false}
}

function Save-OPAARCH8e3ProofMemo {
    param([string]$Path,[string]$Fingerprint)
    if($Fingerprint -cnotmatch '^[a-f0-9]{64}$'){return $false}
    $tmp=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    $backup=$tmp+'.bak'
    try{
        if([IO.File]::Exists($Path) -and ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){return $false}
        [IO.File]::WriteAllText($tmp,('OPA-ARCH8e3-Proof-1:'+$Fingerprint+[char]10),[Text.UTF8Encoding]::new($false))
        if([IO.File]::Exists($Path)){[IO.File]::Replace($tmp,$Path,$backup)}
        else{[IO.File]::Move($tmp,$Path)}
        return (Test-OPAARCH8e3ProofMemo -Path $Path -Fingerprint $Fingerprint)
    }catch{return $false}
    finally{
        # Memo loss on interruption is harmless; never remove any original.
        foreach($p in @($tmp,$backup)){try{if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}catch{}}
    }
}

function Get-OPAARCH8e3ProofMemoState {
    param([string]$Directory,[string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,
          [string]$TransactionId,[ValidateSet('Deferred','Held')][string]$Kind,[string]$LedgerText,
          [System.Collections.IDictionary]$Metrics)
    $tick=[Diagnostics.Stopwatch]::GetTimestamp()
    $fingerprint=Get-OPAARCH8e3ProofFingerprint -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $TransactionId -Kind $Kind -LedgerText $LedgerText
    $path=Join-Path $Directory ('ARCH8e3-proof-'+$Kind+'-'+$TransactionId+'.cache')
    $hit=Test-OPAARCH8e3ProofMemo -Path $path -Fingerprint $fingerprint
    if($null -ne $Metrics){
        $Metrics.DeferredProofFingerprintTicks += [Diagnostics.Stopwatch]::GetTimestamp()-$tick
        if($hit){$Metrics.DeferredProofCacheHits++}else{$Metrics.DeferredProofCacheMisses++}
    }
    [pscustomobject]@{Path=$path;Fingerprint=$fingerprint;Hit=$hit}
}

function Save-OPAARCH8e3ValidatedProofMemo {
    param([object]$Memo,[string]$Directory,[string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,
          [string]$TransactionId,[ValidateSet('Deferred','Held')][string]$Kind,[string]$LedgerText,
          [System.Collections.IDictionary]$Metrics)
    if($null -eq $Memo -or -not $Memo.Fingerprint){return}
    $tick=[Diagnostics.Stopwatch]::GetTimestamp()
    # Rehash after successful original replay. A changed input is not cached.
    $after=Get-OPAARCH8e3ProofFingerprint -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $TransactionId -Kind $Kind -LedgerText $LedgerText
    if($null -ne $Metrics){$Metrics.DeferredProofFingerprintTicks += [Diagnostics.Stopwatch]::GetTimestamp()-$tick}
    if($after -ceq $Memo.Fingerprint){
        $saved=Save-OPAARCH8e3ProofMemo -Path $Memo.Path -Fingerprint $after
        if($saved -and $null -ne $Metrics){$Metrics.DeferredProofCacheWrites++}
    }
}

function Get-OPAARCH6DeferredIds {
    param([string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,[string]$Directory,[switch]$IncludeRetryPlan,
          [switch]$UseARCH8e3ProofCache,[System.Collections.IDictionary]$ARCH8eMetrics)
    $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $history=@{};$decisions=@{}
    $retry=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach($file in @(Get-ChildItem -LiteralPath $Directory -Filter 'ARCH6-deferred-*.jsonl' -File)){
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH6f3a redirected deferred ledger.'}
        $raw=[IO.File]::ReadAllText($file.FullName,[Text.UTF8Encoding]::new($false,$true))
        if(-not $raw.EndsWith([string][char]10)){throw 'ARCH6f3a incomplete deferred ledger.'}
        $d=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        if($d.Schema -cne '2.6.5-ARCH6f3a.Deferred.1' -or [string]$d.TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or $file.Name -cne ('ARCH6-deferred-'+$d.TransactionId+'.jsonl')){throw 'ARCH6f3a invalid deferred ledger.'}
        if([string]$d.SourcePst -ine $SourcePst){continue}
        if([string]$d.StoreId -ine $SourceStoreId -or [string]$d.Profile -ine $ProfileName){throw 'ARCH6f3a deferred source/profile/store mismatch.'}
        $memo=$null
        if($UseARCH8e3ProofCache){
            $memo=Get-OPAARCH8e3ProofMemoState -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $d.TransactionId -Kind Deferred -LedgerText $raw -Metrics $ARCH8eMetrics
        }
        if($null -ne $memo -and $memo.Hit){
            # Identical original evidence, including the exact already-proven
            # ledger. Cross-transaction exclusions/retry decisions still run.
            $proof=@($d.Rows)
        }else{
            $tx=Get-OPAArchiveTransaction -SourcePst $SourcePst -TransactionId $d.TransactionId
            if([string]$tx.State.SourcePst -ine $SourcePst){throw 'ARCH6f3a checkpoint source mismatch.'}
            $proof=@(Get-OPAARCH6DeferredProof -Transaction $tx -SourceStoreId $SourceStoreId)
            if($proof.Count -eq 0 -or (ConvertTo-Json -InputObject $proof -Depth 8 -Compress) -cne (ConvertTo-Json -InputObject @($d.Rows) -Depth 8 -Compress)){throw 'ARCH6f3a deferred proof differs from original journals.'}
            if($UseARCH8e3ProofCache){
                Save-OPAARCH8e3ValidatedProofMemo -Memo $memo -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $d.TransactionId -Kind Deferred -LedgerText $raw -Metrics $ARCH8eMetrics
            }
        }
        foreach($r in $proof){
            $id=[string]$r.EntryId
            if(-not $id){throw 'ARCH8c7 empty deferred identity.'}
            [void]$seen.Add($id)
            if(-not $history.ContainsKey($id)){$history[$id]=@()}
            $history[$id]=@($history[$id]+$r)
        }
    }
    $now=[datetimeoffset]::UtcNow
    foreach($id in $history.Keys){
        $decision=Get-OPAARCH8c7RetryDecision -Rows @($history[$id]) -NowUtc $now
        $decisions[$id]=$decision
        if($decision.Eligible){[void]$retry.Add($id)}
    }
    $heldSeen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach($file in @(Get-ChildItem -LiteralPath $Directory -Filter 'ARCH8a3-held-*.json' -File)){
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8a3 redirected hold ledger.'}
        $heldRaw=[IO.File]::ReadAllText($file.FullName,[Text.Encoding]::UTF8)
        $data=ConvertFrom-Json -InputObject $heldRaw -ErrorAction Stop
        if($data.Schema -cne '2.6.5-ARCH8a3.Held.1' -or $data.TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or $file.Name -cne ('ARCH8a3-held-'+$data.TransactionId+'.json')){throw 'ARCH8a3 invalid hold ledger.'}
        if($data.SourcePst -ine $SourcePst){continue}
        if($data.StoreId -ine $SourceStoreId){throw 'ARCH8a3 hold store mismatch.'}
        $memo=$null;$tx=$null
        if($UseARCH8e3ProofCache){
            $memo=Get-OPAARCH8e3ProofMemoState -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $data.TransactionId -Kind Held -LedgerText $heldRaw -Metrics $ARCH8eMetrics
        }
        if($null -ne $memo -and $memo.Hit){
            $heldRows=@($data.Rows)
        }else{
            $tx=Get-OPAArchiveTransaction -SourcePst $SourcePst -TransactionId $data.TransactionId
            if($tx.State.Status -cne 'Completed'){throw 'ARCH8a3 unfinished hold; Resume required.'}
            $state=Get-OPAARCH4ReturnedFromDisk -Transaction $tx -SourceStoreId $SourceStoreId -AllowIndeterminateItem
            $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $tx))
            $review=Get-OPAARCH7cInterruptedReview -Transaction $tx -State $state -Steps $steps -ConfirmDevLongArchive
            if(-not $review.RecoveryMarkerPresent -or $review.VerificationHeld -lt 1 -or $state.Reconciled -ne ($state.Returned-$review.VerificationHeld)){throw 'ARCH8a3 hold completion proof invalid.'}
            $heldRows=@(Get-OPAARCH8a3StateHeldRows -State $state)
            if($UseARCH8e3ProofCache){
                Save-OPAARCH8e3ValidatedProofMemo -Memo $memo -Directory $Directory -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -TransactionId $data.TransactionId -Kind Held -LedgerText $heldRaw -Metrics $ARCH8eMetrics
            }
        }
        foreach($h in $heldRows){
            $id=[string]$h.SourceEntryId
            if(-not $heldSeen.Add($id)){throw 'ARCH8a3 duplicate held identity.'}
            if($seen.Contains($id)){
                if(-not $decisions.ContainsKey($id) -or -not $decisions[$id].MayHaveLaterTerminalDisposition){throw 'ARCH8a3 duplicate held identity.'}
                # A rare cross-history retry/Held overlap still needs the
                # original checkpoint start time. Do not cache the retry decision.
                if($null -eq $tx){$tx=Get-OPAArchiveTransaction -SourcePst $SourcePst -TransactionId $data.TransactionId}
                $started=[datetimeoffset]::MinValue
                if(-not [datetimeoffset]::TryParse([string]$tx.State.Started,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$started) -or $started -lt $decisions[$id].NextEligibleUtc){throw 'ARCH8c7 Held precedes eligible retry.'}
            }
            [void]$seen.Add($id);[void]$retry.Remove($id)
        }
    }
    foreach($id in @(Get-OPAARCH6HistoricalThreatIds -SourcePst $SourcePst -SourceStoreId $SourceStoreId -ProfileName $ProfileName -Directory $Directory)){
        if(-not $seen.Add($id) -and (-not $decisions.ContainsKey($id) -or -not $decisions[$id].MayHaveLaterTerminalDisposition -or $heldSeen.Contains($id))){throw 'ARCH6f3c2 repeated historical hold identity.'}
        [void]$retry.Remove($id)
    }
    if($IncludeRetryPlan){return [pscustomobject]@{ExcludedIds=@($seen);RetryIds=@($retry)}}
    return @($seen)
}

# Historical operator-confirmed hold, separate from completed-batch skip evidence.
function Get-OPAARCH6HistoricalThreatCandidate {
    param([object]$Transaction,[string]$SourceStoreId,[string]$EntryId)
    $state=Get-OPAARCH4ReturnedFromDisk -Transaction $Transaction -SourceStoreId $SourceStoreId
    $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $Transaction))
    $review=Assert-OPAARCH6InterruptedState -Transaction $Transaction -State $state -Steps $steps -ExpectedPlanned $state.Planned -ExpectedReturned $state.Returned
    if(-not $review.RecoveryMarkerPresent -or $Transaction.State.Status -cne 'Completed' -or $state.Reconciled -ne $state.Returned){throw 'ARCH6f3c2 historical hold requires completed interrupted recovery.'}
    $p=@($Transaction.State.PlannedItems)[$state.Returned]
    if([string]$p.EntryId -ine $EntryId){throw 'ARCH6f3c2 historical hold requires exact first unprocessed identity.'}
    $last=[datetime]$steps[(1+2*$state.Returned)].Time
    [pscustomobject]@{Candidate=$p;LastReturn=$last}
}
function Save-OPAARCH6HistoricalThreat {
    [CmdletBinding()]
    param([object]$Transaction,[string]$SourceStoreId,[string]$ProfileName,[object]$Namespace,
          [object[]]$Folders,[string]$EntryId,[string]$DetectionId,[string]$AttachmentName)
    $review=Get-OPAARCH6HistoricalThreatCandidate -Transaction $Transaction -SourceStoreId $SourceStoreId -EntryId $EntryId
    $p=$review.Candidate
    $folder=@($Folders | Where-Object {[string]$_.FolderPath -ieq [string]$p.SourceFolderPath})
    if($folder.Count -ne 1){throw 'ARCH6f3c2 historical source folder not unique.'}
    $item=$null;$attachments=$null
    try{
        $item=$Namespace.GetItemFromID($EntryId,$SourceStoreId)
        Assert-OPAARCH4Candidate -Item $item -SourceFolder $folder[0] -Candidate $p
        $attachments=$item.Attachments
        $indices=@(for($i=1;$i -le [int]$attachments.Count;$i++){
            $a=$null
            try{$a=$attachments.Item($i);if([int]$a.Type -eq 1 -and [string]$a.FileName -ceq $AttachmentName){$i}}
            finally{Release-OPAComObject -Object $a}
        })
        if($indices.Count -ne 1){throw 'ARCH6f3c2 historical attachment metadata not unique; no export attempted.'}
        $matches=@(Get-OPAARCH6DefenderMatches -AttachmentName $AttachmentName -From $review.LastReturn.AddSeconds(-1) -To $review.LastReturn.AddSeconds(10) -DetectionId $DetectionId)
        if($matches.Count -ne 1){throw 'ARCH6f3c2 historical Defender evidence unavailable or ambiguous.'}
        $e=[pscustomobject][ordered]@{EntryId=$EntryId;AttachmentName=$AttachmentName;AttachmentIndex=[int]$indices[0];HResult=$null;ObservedHResult='';Reason='AttachmentBlockedByAntivirus';Defender=$matches[0];MoveAttempted=$false}
        $message=ConvertTo-OPAARCH6AntivirusMessage -Evidence $e
        $row=[ordered]@{EntryId=$EntryId;SourceFolderPath=[string]$p.SourceFolderPath;Reason=$e.Reason;Message=$message;Subject=[string]$p.Subject;Sender=[string]$p.Sender;ArchiveDate=[string]$p.ReceivedTime;Size=$p.Size;Time=[string]$e.Defender.DetectionTime}
        $data=[ordered]@{Schema='2.6.5-ARCH6f3c2.HistoricalThreat.1';SourcePst=[string]$Transaction.State.SourcePst;StoreId=$SourceStoreId;Profile=$ProfileName;TransactionId=[string]$Transaction.TransactionId;Rows=@($row)}
        $json=(ConvertTo-Json -InputObject $data -Depth 8 -Compress)+[char]10
        $path=Join-Path ([IO.Path]::GetDirectoryName($Transaction.Path)) ('ARCH6-threat-'+$Transaction.TransactionId+'.jsonl')
        if(-not [IO.File]::Exists($path)){
            $bytes=[Text.UTF8Encoding]::new($false).GetBytes($json)
            $stream=[IO.FileStream]::new($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
            try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        }
        if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or [IO.File]::ReadAllText($path,[Text.Encoding]::UTF8) -cne $json){throw 'ARCH6f3c2 historical hold readback mismatch.'}
        [pscustomobject]@{Status='HistoricalThreatDeferred';TransactionId=$Transaction.TransactionId;EntryId=$EntryId;Deferred=1;AttachmentName=$AttachmentName;ThreatName=$e.Defender.ThreatName;DetectionId=$e.Defender.DetectionId;MoveInvocations=0;AttachmentExports=0;ProductionReady=$false}
    }finally{Release-OPAComObject -Object $attachments;Release-OPAComObject -Object $item}
}
function Get-OPAARCH6HistoricalThreatIds {
    param([string]$SourcePst,[string]$SourceStoreId,[string]$ProfileName,[string]$Directory)
    foreach($file in @(Get-ChildItem -LiteralPath $Directory -Filter 'ARCH6-threat-*.jsonl' -File)){
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH6f3c2 redirected historical hold.'}
        $raw=[IO.File]::ReadAllText($file.FullName,[Text.UTF8Encoding]::new($false,$true))
        if(-not $raw.EndsWith([string][char]10)){throw 'ARCH6f3c2 incomplete historical hold.'}
        $d=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        if($d.Schema -cne '2.6.5-ARCH6f3c2.HistoricalThreat.1' -or [string]$d.TransactionId -cnotmatch '^\d{8}-\d{6}-[a-f0-9]{8}$' -or $file.Name -cne ('ARCH6-threat-'+$d.TransactionId+'.jsonl') -or @($d.Rows).Count -ne 1){throw 'ARCH6f3c2 invalid historical hold.'}
        if($d.SourcePst -ine $SourcePst){continue}
        if($d.StoreId -ine $SourceStoreId -or $d.Profile -ine $ProfileName){throw 'ARCH6f3c2 historical hold source mismatch.'}
        $tx=Get-OPAArchiveTransaction -SourcePst $SourcePst -TransactionId $d.TransactionId
        if($tx.State.SourcePst -ine $SourcePst){throw 'ARCH6f3c2 historical checkpoint source mismatch.'}
        $r=$d.Rows[0]
        $review=Get-OPAARCH6HistoricalThreatCandidate -Transaction $tx -SourceStoreId $SourceStoreId -EntryId $r.EntryId
        $e=ConvertFrom-OPAARCH6AntivirusMessage -Message $r.Message -ExpectedEntryId $r.EntryId
        if($null -eq $e -or $null -eq $e.Defender -or $e.HResult -or $e.Reason -cne $r.Reason -or $r.SourceFolderPath -ine $review.Candidate.SourceFolderPath -or
           [datetime]$e.Defender.DetectionTime -lt $review.LastReturn.AddSeconds(-1) -or [datetime]$e.Defender.DetectionTime -gt $review.LastReturn.AddSeconds(10)){throw 'ARCH6f3c2 historical hold proof mismatch.'}
        [string]$r.EntryId
    }
}


# ARCH8c2: matching PST filenames permit reuse without historical accounting.
# Surviving transaction history must still prove completed dispositions.
# Never fabricate historical index rows or promote Held to Verified.
function Assert-OPAARCH8c1MissingIndexProof {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][string]$SourceStoreId,
          [Parameter(Mandatory=$true)][object[]]$ExistingArchiveParts,
          [Parameter(Mandatory=$true)][AllowEmptyCollection()][string[]]$DeferredEntryIds)
    $source=[IO.Path]::GetFullPath([string]$Transaction.State.SourcePst)
    $dir=[IO.Path]::GetDirectoryName([string]$Transaction.Path)
    if([int]$Transaction.State.Planned -ne 0 -or [int]$Transaction.State.Executed -ne 0 -or [int]$Transaction.State.Verified -ne 0 -or
       -not $dir -or $dir -ine (Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions') -or
       ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or $ExistingArchiveParts.Count -eq 0){
        throw 'ARCH8c1 missing index proof requires fresh same-directory transaction.'
    }
    $wanted=@{};$covered=@{};$heldIds=@{};$historical=@{}
    $base=[regex]::Escape([IO.Path]::GetFileNameWithoutExtension($source))
    $partPattern='^'+$base+'\.Archive-\d{4}(?:-\d{2,})?\.pst$'
    foreach($part in $ExistingArchiveParts){
        $path=[IO.Path]::GetFullPath([string]$part.Path)
        if($wanted.ContainsKey($path) -or -not [IO.File]::Exists($path) -or
           ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
           [IO.Path]::GetDirectoryName($path) -ine [IO.Path]::GetDirectoryName($source) -or
           [IO.Path]::GetFileName($path) -inotmatch $partPattern){
            throw 'ARCH8c1 invalid existing archive part.'
        }
        $wanted[$path]=$true
    }
    $current=Get-OPAARCH4ReturnedFromDisk -Transaction $Transaction -SourceStoreId $SourceStoreId
    if($current.Planned -ne 0 -or $current.Claimed -ne 0 -or $current.Returned -ne 0 -or $current.OperationEventCount -ne 0){throw 'ARCH8c1 current transaction is not empty.'}
    foreach($file in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction Stop | Where-Object {$_.BaseName -cmatch '^\d{8}-\d{6}-[a-f0-9]{8}$'})){
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8c1 redirected checkpoint.'}
        $id=$file.BaseName
        if($id -ceq [string]$Transaction.TransactionId){continue}
        $old=Get-OPAArchiveTransaction -SourcePst $source -TransactionId $id
        if([string]$old.State.TransactionId -cne $id -or $old.State.Status -cne 'Completed' -or [int]$old.State.Verified -ne 0){
            throw 'ARCH8c1 absent shared index with incomplete or verified history; manual recovery required.'
        }
        if([IO.Path]::GetFullPath([string]$old.State.SourcePst) -ine $source){
            # Shared index is per directory. A different source with recorded
            # moves cannot be proven here using this source's store identity.
            if([int]$old.State.Executed -ne 0 -or @($old.State.ArchivePsts | Where-Object {$_}).Count -gt 0){
                throw 'ARCH8c1 absent shared index with another source move history.'
            }
        }
        $state=Get-OPAARCH4ReturnedFromDisk -Transaction $old -SourceStoreId $SourceStoreId -AllowIndeterminateItem
        $steps=@(Read-OPAARCH4StepRecords -Path (Get-OPAStepJournalPath -Transaction $old))
        $review=Get-OPAARCH7cInterruptedReview -Transaction $old -State $state -Steps $steps -ConfirmDevLongArchive
        if($state.Reconciled -ne 0 -or $review.VerificationHeld -ne $state.Returned -or [int]$old.State.Executed -ne $state.Returned){
            throw 'ARCH8c1 absent index with unaccounted or reconciled receipts.'
        }
        foreach($c in @(Get-OPAARCH8c3UnknownRows -State $state)){
            if(-not $review.RecoveryMarkerPresent -or [IO.Path]::GetFullPath([string]$old.State.SourcePst) -ine $source -or $DeferredEntryIds -inotcontains [string]$c.EntryId){throw 'ARCH8c3 indeterminate identity not excluded.'}
        }
        if($state.Returned -gt 0){
            if(-not $review.RecoveryMarkerPresent -or [IO.Path]::GetFullPath([string]$old.State.SourcePst) -ine $source){
                throw 'ARCH8c1 missing completed Held proof.'
            }
            $historical[$id]=$true
            foreach($h in @(Get-OPAARCH8a3StateHeldRows -State $state)){
                $sid=[string]$h.SourceEntryId;$path=[IO.Path]::GetFullPath([string]$h.ArchivePst)
                if($heldIds.ContainsKey($sid) -or [string]::IsNullOrWhiteSpace($sid) -or $DeferredEntryIds -inotcontains $sid){
                    throw 'ARCH8c1 Held identity not uniquely excluded from selection.'
                }
                if(-not $wanted.ContainsKey($path)){throw 'ARCH8c1 recorded archive missing or outside existing part scope.'}
                $heldIds[$sid]=$true;$covered[$path]=$true
            }
        }
    }
    # Reject orphan operation/step/hold journals even if the checkpoint vanished.
    foreach($file in @(Get-ChildItem -LiteralPath $dir -File -ErrorAction Stop)){
        $id=''
        if($file.Name -cmatch '^(\d{8}-\d{6}-[a-f0-9]{8})\.(?:steps|arch4\.operations)\.jsonl$'){$id=$Matches[1]}
        elseif($file.Name -cmatch '^ARCH8a3-held-(\d{8}-\d{6}-[a-f0-9]{8})\.json$'){$id=$Matches[1]}
        elseif($file.Name -cmatch '^ARCH6-(?:deferred|threat)-(\d{8}-\d{6}-[a-f0-9]{8})\.jsonl$'){$id=$Matches[1]}
        if($id -and ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8c2 redirected historical journal.'}
        if($id -and -not [IO.File]::Exists((Join-Path $dir ($id+'.json')))){throw 'ARCH8c1 orphan journal; preserve missing-index fence.'}
    }
    $status=if($heldIds.Count -gt 0){'MissingIndexProvenAllHeld'}else{'MissingIndexNewHistory'}
    [pscustomobject]@{Status=$status;Held=$heldIds.Count;ArchiveParts=$wanted.Count;PartsCoveredByHeld=$covered.Count;ExistingPartsWithoutHeldHistory=($wanted.Count-$covered.Count);Transactions=$historical.Count;Verified=0;IndexCreated=$false;HistoricalIndexReconstructed=$false}
}
