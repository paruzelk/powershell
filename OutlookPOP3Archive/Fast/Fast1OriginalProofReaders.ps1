# Original read-only Safe validators, verbatim from frozen SAFE-STABLE f2236661ac7d08698e5cefe0c15b3a7cbddeeb46 (LF only).
# No original module initialization, Move, journal writer, or cache writer.

function Test-OPA265ARCH2bWitnessSchema {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Witness)
    if($null -eq $Witness -or
       [string]$Witness.Schema -cnotin @('2.6.5-ARCH2b.MailSemanticWitness.1','2.6.5-ARCH5.MailSemanticWitness.2','2.6.5-ARCH5a.MailSemanticWitness.3') -or
       [int]$Witness.ItemClass -ne 43){return $false}
    foreach($name in @('InternetMessageIdSha256','SubjectSha256','SenderSha256',
        'ToSha256','CcSha256','BccSha256','OrderedRecipientDigestSha256',
        'BodySha256','HtmlBodySha256','CategoriesSha256')){
        if([string]$Witness.$name -cnotmatch '^[a-f0-9]{64}$'){return $false}
    }
    foreach($name in @('BodyUtf16Length','HtmlBodyUtf16Length','RecipientCount',
        'AttachmentCount','ReceivedUtcTicks','SentUtcTicks','MailItemSizeDiagnosticBytes')){
        if($null -eq $Witness.$name){return $false}
        try{if([int64]$Witness.$name -lt 0){return $false}}catch{return $false}
    }
    if($Witness.UnRead -isnot [bool]){return $false}
    $recursive=[string]$Witness.Schema -ceq '2.6.5-ARCH5a.MailSemanticWitness.3'
    $extended=$recursive -or [string]$Witness.Schema -ceq '2.6.5-ARCH5.MailSemanticWitness.2'
    $att=@($Witness.Attachments)
    if($att.Count -ne [int]$Witness.AttachmentCount){return $false}
    for($i=0;$i -lt $att.Count;$i++){
        $a=$att[$i]
        if($null -eq $a -or [int]$a.Index -ne ($i+1) -or
           ((-not $extended -and [int]$a.Type -ne 1) -or
            ($extended -and [int]$a.Type -notin @(1,5,6))) -or
           [string]$a.NameUtf8Sha256 -cnotmatch '^[a-f0-9]{64}$' -or
           [string]$a.PayloadSha256 -cnotmatch '^[a-f0-9]{64}$' -or
           $null -eq $a.PayloadByteCount){return $false}
        try{
            if([int64]$a.PayloadByteCount -lt 0){return $false}
            if($recursive -and [int]$a.Type -eq 5){
                if([int64]$a.PayloadByteCount -ne 0 -or [string]$a.PayloadKind -cne 'EmbeddedMailSemanticSha256'){return $false}
            }elseif($extended -and ([int64]$a.PayloadByteCount -gt 1073741824 -or
                ([int]$a.Type -in @(5,6) -and [int64]$a.PayloadByteCount -lt 512))){return $false}
        }catch{return $false}
    }
    return $true
}

function Get-OPAOperationJournalSha256 {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant()
    }
    finally { $sha.Dispose() }
}

function Read-OPAOperationJournal {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Path)

    if (-not [IO.File]::Exists($Path)) { throw "Operation journal not found: $Path" }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $events = New-Object 'System.Collections.Generic.List[object]'
    $stream = $null; $reader = $null
    $partial = $false
    try {
        $stream = [IO.FileStream]::new($Path, [IO.FileMode]::Open,
            [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $hasFinalNewline = $true
        if ($stream.Length -gt 0) {
            [void]$stream.Seek(-1, [IO.SeekOrigin]::End)
            $hasFinalNewline = ($stream.ReadByte() -eq 10)
            [void]$stream.Seek(0, [IO.SeekOrigin]::Begin)
        }
        $reader = [IO.StreamReader]::new($stream, $utf8, $true, 4096, $true)
        $lineNo = 0
        while ($null -ne ($line = $reader.ReadLine())) {
            $lineNo++
            if ($reader.EndOfStream -and -not $hasFinalNewline) {
                # Incomplete final write: neither trust nor delete it.
                $partial = $true
                break
            }
            if ([string]::IsNullOrWhiteSpace($line)) {
                throw "Empty operation journal record at line $lineNo."
            }
            try {
                $envelope = ConvertFrom-Json -InputObject $line
                if ([int]$envelope.V -ne 1 -or
                    [string]::IsNullOrWhiteSpace([string]$envelope.Payload) -or
                    [string]::IsNullOrWhiteSpace([string]$envelope.Sha256)) {
                    throw 'Invalid envelope'
                }
                $payloadBytes = [Convert]::FromBase64String([string]$envelope.Payload)
                $actual = Get-OPAOperationJournalSha256 -Bytes $payloadBytes
                if ($actual -cne [string]$envelope.Sha256) { throw 'SHA256 mismatch' }
                $item = ConvertFrom-Json -InputObject ($utf8.GetString($payloadBytes))
                if ([string]$item.SchemaVersion -cne '1.0') { throw 'Unsupported schema' }
                if ([string]::IsNullOrWhiteSpace([string]$item.TransactionId) -or
                    [string]::IsNullOrWhiteSpace([string]$item.OperationId) -or
                    [string]$item.Phase -notin @('Intent','Completed','Reconciled','Indeterminate','WorkerSucceeded','WorkerFailed') -or
                    [long]$item.Sequence -lt 1) {
                    throw 'Invalid event fields'
                }
                $kind = if ($item.PSObject.Properties.Name -contains 'OperationKind') { [string]$item.OperationKind } else { 'MailMove' }
                if ($kind -notin @('MailMove','WorkerDiagnostic')) { throw 'Unknown operation kind' }
                if ($kind -eq 'MailMove' -and [string]$item.Phase -in @('WorkerSucceeded','WorkerFailed')) { throw 'Invalid MailMove worker outcome' }
                if ($kind -eq 'MailMove' -and [string]$item.Phase -eq 'Intent' -and
                    [string]::IsNullOrWhiteSpace([string]$item.SourceEntryId)) { throw 'MailMove Intent missing source EntryId' }
                if ($kind -eq 'MailMove' -and [string]$item.Phase -in @('Completed','Reconciled') -and
                    [string]::IsNullOrWhiteSpace([string]$item.ArchiveEntryId)) { throw 'MailMove completion missing archive EntryId' }
                if ([string]$item.Phase -eq 'WorkerSucceeded' -and [int]$item.WorkerProcessId -le 0) {
                    throw 'WorkerSucceeded missing verified PID'
                }
                [void]$events.Add($item)
            }
            catch {
                throw "Operation journal corrupted at line $lineNo in '$Path': $($_.Exception.Message)"
            }
        }
    }
    finally {
        if ($null -ne $reader) { $reader.Dispose() }
        if ($null -ne $stream) { $stream.Dispose() }
    }
    return [pscustomobject]@{
        Events         = $events.ToArray()
        TrailingPartial= $partial
        Path           = $Path
    }
}

function Read-OPAARCH4StepRecords {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Path)
    if(-not [IO.File]::Exists($Path)){throw 'ARCH4 step journal missing; preserve pending batch.'}
    $bytes=[IO.File]::ReadAllBytes($Path)
    if($bytes.Length -eq 0 -or $bytes[$bytes.Length-1] -ne 10){
        throw 'ARCH4 step journal has an incomplete tail; no automatic recovery.'
    }
    $lines=([Text.UTF8Encoding]::new($false,$true)).GetString($bytes) -split '\r?\n'
    for($i=0;$i -lt ($lines.Count-1);$i++){
        if([string]::IsNullOrWhiteSpace($lines[$i])){throw 'ARCH4 empty step record.'}
        $row=ConvertFrom-Json -InputObject $lines[$i] -ErrorAction Stop
        if($null -eq $row -or $row -is [array] -or -not $row.Step){throw 'ARCH4 invalid step record.'}
        $row
    }
}

function Get-OPAARCH4OperationPath {
    param([Parameter(Mandatory=$true)][object]$Transaction)
    return ([string]$Transaction.Path -replace '\.json$','.arch4.operations.jsonl')
}

function Get-OPAARCH4ReturnedState {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Steps,
          [Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Events,
          [Parameter(Mandatory=$true)][string]$SourceStoreId,[switch]$AllowIndeterminateItem)
    $planned=@{};$claims=@{};$returns=@{};$done=@{};$ordered=New-Object 'System.Collections.Generic.List[object]'
    $claimOrder=New-Object 'System.Collections.Generic.List[object]';$unknown=@{}
    $archiveIds=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach($p in @($Transaction.State.PlannedItems)){
        $id=[string]$p.EntryId
        if(-not $id -or $planned.ContainsKey($id)){throw 'ARCH4 invalid planned identity.'}
        $planned[$id]=$p
    }
    if($planned.Count -ne [int]$Transaction.State.Planned -or $planned.Count -gt [int]$Transaction.State.Limit){
        throw 'ARCH4 invalid durable plan.'
    }
    foreach($s in $Steps){
        $id=[string]$s.EntryId
        switch -CaseSensitive ([string]$s.Step){
            'Move Started' {
                if(-not $planned.ContainsKey($id) -or $claims.ContainsKey($id) -or
                   [string]$s.SourceFolderPath -ine [string]$planned[$id].SourceFolderPath -or
                   -not $s.ArchivePst -or -not $s.TargetFolderPath -or
                   -not (Test-OPA265ARCH2bWitnessSchema -Witness $s.SourceSemanticWitness)){
                    throw 'ARCH4 invalid or repeated pre-Move claim.'
                }
                $claims[$id]=$s;[void]$claimOrder.Add($s)
            }
            'Move Indeterminate' {
                if(-not $AllowIndeterminateItem){throw 'ARCH4 indeterminate COM Move; manual reconciliation required; no retry.'}
                if(-not $claims.ContainsKey($id) -or $returns.ContainsKey($id) -or $unknown.ContainsKey($id) -or $claimOrder[$claimOrder.Count-1].EntryId -ine $id){throw 'ARCH8c3 invalid indeterminate claim.'}
                $c=$claims[$id]
                if($s.ArchivePst -ine $c.ArchivePst -or $s.SourceFolderPath -ine $c.SourceFolderPath -or $s.TargetFolderPath -ine $c.TargetFolderPath){throw 'ARCH8c3 indeterminate route mismatch.'}
                $unknown[$id]=$s
            }
            'ARCH4 Move Returned' {
                if(-not $claims.ContainsKey($id) -or $returns.ContainsKey($id) -or $unknown.ContainsKey($id) -or
                   -not $s.ArchiveEntryId -or -not $archiveIds.Add([string]$s.ArchiveEntryId)){
                    throw 'ARCH4 missing claim or duplicate provider return.'
                }
                $c=$claims[$id];$p=$planned[$id]
                if([string]$s.ArchivePst -ine [string]$c.ArchivePst -or
                   [string]$s.TargetFolderPath -ine [string]$c.TargetFolderPath -or
                   [string]$s.SourceFolderPath -ine [string]$c.SourceFolderPath){
                    throw 'ARCH4 provider receipt differs from original claim route.'
                }
                $r=[pscustomobject]@{
                    SourceEntryId=$id;ArchiveEntryId=[string]$s.ArchiveEntryId
                    ArchivePst=[string]$s.ArchivePst;TargetFolderPath=[string]$s.TargetFolderPath
                    SourceFolderPath=[string]$s.SourceFolderPath
                    InternetMessageId=[string]$p.InternetMessageId;Subject=[string]$p.Subject;Sender=[string]$p.Sender
                    Size=$p.Size;ReceivedTime=$c.ReceivedTime
                    SourceSemanticWitness=$c.SourceSemanticWitness
                }
                $returns[$id]=$r
                [void]$ordered.Add($r)
            }
            'Move Completed' {throw 'ARCH4 unexpected legacy completion; manual review.'}
            'Move Reconciled' {throw 'ARCH4 unexpected legacy reconciliation; manual review.'}
        }
    }
    # Only the terminal claimed item may be abandoned; every Intent must still
    # match its original claim. No return, Reconciled or index row is invented.
    $unreturned=@($claimOrder | Where-Object {-not $returns.ContainsKey([string]$_.EntryId)})
    if($unreturned.Count -gt 0){
        if(-not $AllowIndeterminateItem -or $unreturned.Count -ne 1 -or $claimOrder[$claimOrder.Count-1].EntryId -ine $unreturned[0].EntryId){throw 'ARCH4 unresolved claim; no automatic retry or index mutation.'}
    }
    $count=$claimOrder.Count;$seq=0
    $held=@(Get-OPAARCH8a3HoldRows -Transaction $Transaction -Rows @($ordered.ToArray()) -SourceStoreId $SourceStoreId)
    $heldIds=@($held | ForEach-Object {[string]$_.SourceEntryId})
    $commitRows=@($ordered.ToArray() | Where-Object {$heldIds -inotcontains [string]$_.SourceEntryId})
    foreach($e in $Events){
        $seq++
        if([long]$e.Sequence -ne $seq -or [string]$e.TransactionId -cne [string]$Transaction.TransactionId -or
           [string]$e.OperationKind -cne 'MailMove' -or
           [string]$e.OperationId -cne [string]$e.SourceEntryId -or
           [string]$e.SourceStoreId -ine $SourceStoreId){
            throw 'ARCH4 invalid operation journal sequence/identity.'
        }
        $id=[string]$e.SourceEntryId
        if(-not $claims.ContainsKey($id)){throw 'ARCH4 operation journal lacks an original claim.'}
        $r=$claims[$id]
        if([string]$e.ArchivePst -ine $r.ArchivePst -or [string]$e.TargetFolderPath -ine $r.TargetFolderPath -or
           [string]$e.SourceFolderPath -ine $r.SourceFolderPath){throw 'ARCH4 original operation route mismatch.'}
        if($seq -le $count){
            if($e.Phase -cne 'Intent' -or $id -ine $claimOrder[$seq-1].EntryId){throw 'ARCH4 invalid Intent prefix.'}
        }else{
            $i=$seq-$count-1
            if($i -ge $commitRows.Count -or $e.Phase -cne 'Reconciled' -or $id -ine $commitRows[$i].SourceEntryId -or
               [string]$e.ArchiveEntryId -ine $commitRows[$i].ArchiveEntryId){throw 'ARCH4 invalid Reconciled prefix.'}
            $done[$id]=$true
        }
    }
    if($seq -lt $count){throw 'ARCH4 original OperationJournal Intent missing.'}
    return [pscustomobject]@{Rows=@($ordered.ToArray());HeldRows=$held;IndeterminateRows=$unreturned;Claimed=$count;Returned=$ordered.Count;Reconciled=$done.Count;Planned=$planned.Count;AwaitingRestart=(@($Steps | Where-Object {$_.Step -ceq 'ARCH4 Awaiting Restart'}).Count -eq 1);OperationEventCount=$Events.Count}
}

function Assert-OPAARCH6InterruptedState {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][object]$State,
          [Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Steps,
          [ValidateRange(1,500)][int]$ExpectedPlanned,
          [ValidateRange(1,500)][int]$ExpectedReturned)
    if($ExpectedPlanned -lt 1 -or $ExpectedReturned -lt 1 -or $ExpectedReturned -ge $ExpectedPlanned -or
       $State.Planned -ne $ExpectedPlanned -or $State.Returned -ne $ExpectedReturned -or $State.Claimed -ne $ExpectedReturned -or
       $State.AwaitingRestart -or $State.Reconciled -lt 0 -or $State.Reconciled -gt $ExpectedReturned -or
       $State.OperationEventCount -ne ($ExpectedReturned+$State.Reconciled)){
        throw 'ARCH6f3c1 interrupted counts or termination evidence mismatch.'
    }
    $checkpoint=$Transaction.State
    if($checkpoint.Status -cnotin @('Running','Completed') -or [int]$checkpoint.Skipped -ne 0 -or
       @($checkpoint.SkippedItems | Where-Object {$_}).Count -ne 0 -or
       @($checkpoint.SkippedEntryIds | Where-Object {$_}).Count -ne 0 -or
       [int]$checkpoint.Executed -lt 0 -or [int]$checkpoint.Executed -gt $ExpectedReturned){
        throw 'ARCH6f3c1 requires a skip-free interrupted checkpoint.'
    }
    if($checkpoint.Status -ceq 'Running' -and [int]$checkpoint.Verified -ne 0){throw 'ARCH6f3c1 inconsistent running verification.'}
    if($checkpoint.Status -ceq 'Completed' -and ([int]$checkpoint.Executed -ne $ExpectedReturned -or
       [int]$checkpoint.Verified -ne $ExpectedReturned -or $State.Reconciled -ne $ExpectedReturned)){
        throw 'ARCH6f3c1 inconsistent completed recovery checkpoint.'
    }
    $prefixLength=2+2*$ExpectedReturned
    if($Steps.Count -lt $prefixLength -or $Steps[0].Step -cne 'ARCH4 Batch Started' -or $Steps[1].Step -cne 'Candidates'){
        throw 'ARCH6f3c1 missing exact batch/selection prefix.'
    }
    $plan=@($checkpoint.PlannedItems)
    $rows=@($State.Rows)
    if($plan.Count -ne $ExpectedPlanned -or $rows.Count -ne $ExpectedReturned){throw 'ARCH6f3c1 invalid plan/receipt coverage.'}
    for($i=0;$i -lt $ExpectedReturned;$i++){
        $claim=$Steps[2+2*$i];$receipt=$Steps[3+2*$i]
        $id=[string]$plan[$i].EntryId
        if($claim.Step -cne 'Move Started' -or $receipt.Step -cne 'ARCH4 Move Returned' -or
           [string]$claim.EntryId -ine $id -or [string]$receipt.EntryId -ine $id -or
           [string]$rows[$i].SourceEntryId -ine $id){
            throw 'ARCH6f3c1 returned items are not an exact planned prefix.'
        }
    }
    # A crash during reconciliation can leave a verified terminal marker.
    # Permit only original completion and the explicit recovery marker, never
    # a skipped item, an extra claim, a synthetic Awaiting Restart, or an unknown step.
    $markerCount=0
    for($i=$prefixLength;$i -lt $Steps.Count;$i++){
        if($State.Reconciled -ne $ExpectedReturned -or $Steps[$i].Step -cnotin @('ARCH4 Batch Verified','ARCH6f3c1 Interrupted Batch Verified')){
            throw 'ARCH6f3c1 unexpected interrupted journal suffix.'
        }
        if($Steps[$i].Step -ceq 'ARCH6f3c1 Interrupted Batch Verified'){$markerCount++}
    }
    if($markerCount -gt 1){throw 'ARCH6f3c1 repeated recovery marker.'}
    return [pscustomobject]@{Unprocessed=($ExpectedPlanned-$ExpectedReturned);RecoveryMarkerPresent=($markerCount -eq 1)}
}

function Get-OPAARCH8a3HoldPath {
    param([object]$Transaction)
    if($Transaction.PSObject.Properties.Name -notcontains 'Path' -or -not $Transaction.Path){return $null}
    Join-Path ([IO.Path]::GetDirectoryName([string]$Transaction.Path)) ('ARCH8a3-held-'+$Transaction.TransactionId+'.json')
}

function Get-OPAARCH8a3StateHeldRows {
    param([object]$State)
    if($State.PSObject.Properties.Name -contains 'HeldRows'){$State.HeldRows}
}

function Get-OPAARCH8a3HoldRows {
    param([object]$Transaction,[object[]]$Rows,[string]$SourceStoreId)
    $path=Get-OPAARCH8a3HoldPath -Transaction $Transaction
    if(-not $path -or -not [IO.File]::Exists($path)){return}
    if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8a3 redirected hold ledger.'}
    $raw=[IO.File]::ReadAllText($path,[Text.UTF8Encoding]::new($false,$true))
    if(-not $raw.EndsWith([string][char]10)){throw 'ARCH8a3 incomplete hold ledger.'}
    $data=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
    if($data.Schema -cne '2.6.5-ARCH8a3.Held.1' -or $data.TransactionId -cne [string]$Transaction.TransactionId -or $data.SourcePst -ine [string]$Transaction.State.SourcePst -or $data.StoreId -ine $SourceStoreId -or [int]$Transaction.State.Limit -gt 500 -or [int]$Transaction.State.Limit -lt 1 -or @($data.Rows).Count -lt 1){throw 'ARCH8a3 hold ledger identity mismatch.'}
    $seen=@{}
    foreach($h in @($data.Rows)){
        $id=[string]$h.SourceEntryId
        $r=@($Rows | Where-Object {$_.SourceEntryId -ieq $id})
        if(-not $id -or $seen.ContainsKey($id) -or $r.Count -ne 1 -or $h.ArchiveEntryId -ine $r[0].ArchiveEntryId -or $h.ArchivePst -ine $r[0].ArchivePst -or $h.TargetFolderPath -ine $r[0].TargetFolderPath -or $h.SourceFolderPath -ine $r[0].SourceFolderPath -or @($h.Reasons).Count -lt 1){throw 'ARCH8a3 hold ledger receipt mismatch.'}
        foreach($reason in @($h.Reasons)){
            if($reason -cnotin @('ARCHIVE_ITEM_NOT_VERIFIED','STALE_ARCHIVE_ENTRYID_VERIFIED_BY_FINGERPRINT','STILL_IN_SOURCE')){throw 'ARCH8a3 invalid hold reason.'}
        }
        $seen[$id]=$true
        $h
    }
}

function Get-OPAARCH8c3UnknownRows {
    param([object]$State)
    if($State.PSObject.Properties.Name -contains 'IndeterminateRows'){$State.IndeterminateRows}
}

function Get-OPAARCH7cInterruptedReview {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][object]$Transaction,
          [Parameter(Mandatory=$true)][object]$State,
          [Parameter(Mandatory=$true)][object[]]$Steps,[switch]$ConfirmDevLongArchive)
    $devLiveCap=if($ConfirmDevLongArchive){500}else{10}
    $cp=$Transaction.State;$plan=@($cp.PlannedItems);$rows=@($State.Rows)
    $held=@(Get-OPAARCH8a3StateHeldRows -State $State)
    $unknown=@(Get-OPAARCH8c3UnknownRows -State $State)
    if(($held.Count -gt 0 -or $unknown.Count -gt 0) -and -not $ConfirmDevLongArchive){throw 'ARCH8a3 explicit long recovery required.'}
    $verifiedCount=$State.Returned-$held.Count
    if($State.Planned -lt 0 -or $State.Planned -gt $devLiveCap -or [int]$cp.Limit -lt 1 -or [int]$cp.Limit -gt $devLiveCap -or
       $plan.Count -ne $State.Planned -or $rows.Count -ne $State.Returned -or $State.Claimed -ne ($State.Returned+$unknown.Count) -or $unknown.Count -gt 1 -or
       $State.Reconciled -lt 0 -or $State.Reconciled -gt $verifiedCount -or
       $State.OperationEventCount -ne ($State.Claimed+$State.Reconciled) -or
       ($cp.Status -cnotin @('Running','Planned','Completed') -and -not ($unknown.Count -eq 1 -and $cp.Status -ceq 'Failed')) -or [int]$cp.Executed -lt 0 -or [int]$cp.Executed -gt $State.Returned){
        throw 'ARCH7c invalid bounded checkpoint or receipt counts.'
    }
    if($cp.Status -ceq 'Completed'){
        if([int]$cp.Verified -ne $verifiedCount -or [int]$cp.Executed -ne $State.Returned -or $State.Reconciled -ne $verifiedCount){throw 'ARCH7c inconsistent completed checkpoint.'}
    }elseif([int]$cp.Verified -ne 0){throw 'ARCH7c inconsistent unfinished verification.'}
    if($Steps.Count -lt 1 -or $Steps[0].Step -cne 'ARCH4 Batch Started'){throw 'ARCH7c missing batch start.'}
    $i=1;$selected=$false
    if($i -lt $Steps.Count -and $Steps[$i].Step -ceq 'Candidates'){$selected=$true;$i++}
    if(-not $selected -and ($State.Planned -ne 0 -or $State.Returned -ne 0)){throw 'ARCH7c missing durable selection.'}
    $processed=0;$moved=0;$skipped=0;$unknownSeen=0
    while($i -lt $Steps.Count -and $Steps[$i].Step -cin @('Move Started','Skipped')){
        if(-not $selected -or $processed -ge $plan.Count -or [string]$Steps[$i].EntryId -ine [string]$plan[$processed].EntryId){throw 'ARCH7c processed rows must be exact planned prefix.'}
        $id=[string]$plan[$processed].EntryId
        if($Steps[$i].Step -ceq 'Skipped'){
            $skipped++;$i++
        }elseif($unknown.Count -eq 1 -and $id -ieq [string]$unknown[0].EntryId){
            # Terminal Intent is evidence of an attempt, not evidence of a Move.
            # The source identity is deferred permanently for this journal epoch.
            $unknownSeen++;$skipped++;$i++
            if($i -lt $Steps.Count -and $Steps[$i].Step -ceq 'Move Indeterminate'){
                if($Steps[$i].EntryId -ine $id){throw 'ARCH8c3 indeterminate step identity mismatch.'}
                $i++
            }
            $processed++;break
        }else{
            if($i+1 -ge $Steps.Count -or $Steps[$i+1].Step -cne 'ARCH4 Move Returned' -or
               [string]$Steps[$i+1].EntryId -ine $id -or $moved -ge $rows.Count -or [string]$rows[$moved].SourceEntryId -ine $id){throw 'ARCH7c unresolved or unordered claim; no replay.'}
            $moved++;$i+=2
        }
        $processed++
    }
    if($moved -ne $State.Returned -or $unknownSeen -ne $unknown.Count){throw 'ARCH7c incomplete receipt coverage.'}
    $awaiting=$false
    if($i -lt $Steps.Count -and $Steps[$i].Step -ceq 'ARCH4 Awaiting Restart'){
        if(-not $selected -or $processed -ne $plan.Count -or $unknown.Count -gt 0){throw 'ARCH7c invalid finished selection.'}
        $awaiting=$true;$i++
    }
    if($awaiting -ne [bool]$State.AwaitingRestart){throw 'ARCH7c inconsistent finished selection.'}
    $marker=0;$completion=0
    $unprocessed=$plan.Count-$processed
    $proof='Verified='+$verifiedCount+'; Deferred='+($skipped+$held.Count)+'; Unprocessed='+$unprocessed+'; MoveInvocations=0'
    for(;$i -lt $Steps.Count;$i++){
        if($State.Reconciled -ne $verifiedCount){throw 'ARCH7c completion before reconciliation.'}
        switch -CaseSensitive ($Steps[$i].Step){
            'ARCH4 Batch Verified' {$completion++}
            'ARCH7b Fresh Worker Verified' {if(-not $awaiting -or $completion -lt 1){throw 'ARCH7c unexpected earlier proof.'}}
            'ARCH7c Recovery Verified' {
                if($completion -lt 1 -or $Steps[$i].Message -cne $proof){throw 'ARCH7c recovery marker mismatch.'}
                $marker++
            }
            'ARCH7c Recovery Worker Verified' {if($marker -ne 1){throw 'ARCH7c worker proof without recovery marker.'}}
            default {throw 'ARCH7c unexpected journal step; preserve pending.'}
        }
    }
    if($marker -gt 1 -or ($cp.Status -ceq 'Completed' -and $completion -lt 1)){throw 'ARCH7c invalid completion markers.'}
    $deferred=@(Get-OPAARCH6DeferredRows -Transaction $Transaction -State $State -Steps $Steps)
    if($deferred.Count -ne $skipped){throw 'ARCH7c incomplete skip evidence.'}
    # The checkpoint may lag a durable skip; never invent an identity from it.
    $ids=@($cp.SkippedEntryIds | Where-Object {$_})
    if($ids.Count -ne [int]$cp.Skipped -or @($ids | Sort-Object -Unique).Count -ne $ids.Count){throw 'ARCH7c invalid checkpoint skip count.'}
    foreach($id in $ids){if(@($deferred | Where-Object {$_.EntryId -ieq $id}).Count -ne 1){throw 'ARCH7c checkpoint skip is not proven.'}}
    foreach($item in @($cp.SkippedItems | Where-Object {$_})){if(@($deferred | Where-Object {$_.EntryId -ieq $item.EntryId}).Count -ne 1){throw 'ARCH7c unproven checkpoint skip detail.'}}
    [pscustomobject]@{Planned=$plan.Count;Returned=$moved;Deferred=$skipped;VerificationHeld=$held.Count;Indeterminate=$unknown.Count;TotalDeferred=($skipped+$held.Count);Unprocessed=$unprocessed;DeferredRows=$deferred;RecoveryMarkerPresent=($marker -eq 1);Proof=$proof}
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

function Get-OPAStepJournalPath {
    param([Parameter(Mandatory=$true)][object]$Transaction)
    if ([string]$Transaction.Path -match '\.json$') {
        return ([string]$Transaction.Path -replace '\.json$', '.steps.jsonl')
    }
    return "$($Transaction.Path).steps.jsonl"
}
