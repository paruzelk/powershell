# Exact read-only policy functions from frozen Safe baseline f2236661ac7d08698e5cefe0c15b3a7cbddeeb46.
# No original writer entrypoints or top-level module initialization included.

function ConvertFrom-OPAARCH6AntivirusMessage {
    param([string]$Message,[string]$ExpectedEntryId)
    if($Message -cnotmatch '^ARCH6f3c2 (AttachmentBlockedByAntivirus|AttachmentQuarantined): ([A-Za-z0-9+/=]+)$'){return}
    $reason=$Matches[1];$encoded=$Matches[2]
    try{
        $e=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString([Convert]::FromBase64String($encoded))) -ErrorAction Stop
        if($e.EntryId -notmatch '^[0-9a-fA-F]{16,2048}$' -or ($ExpectedEntryId -and $e.EntryId -ine $ExpectedEntryId) -or
           [string]$e.Reason -cne $reason -or $e.MoveAttempted -ne $false -or -not $e.AttachmentName -or
           ([string]$e.AttachmentName).Length -gt 1024 -or [int]$e.AttachmentIndex -lt 1 -or [int]$e.AttachmentIndex -gt 256){return}
        if($e.HResult -cnotin @('800700E1','800700E2')){
            if($null -eq $e.Defender -or $e.Defender.ActionSuccess -ne $true -or [long]$e.Defender.ThreatId -le 0 -or
               [string]$e.Defender.DetectionId -notmatch '^[0-9a-fA-F-]{36}$'){return}
        }
        if(($reason -ceq 'AttachmentQuarantined') -ne ($e.HResult -ceq '800700E2')){return}
        return $e
    }catch{return}
}

function ConvertFrom-OPAARCH6LocalExportMessage {
    param([string]$Message,[string]$ExpectedEntryId)
    if($Message -cnotmatch '^ARCH6f3c3 (AttachmentExportFailed|AttachmentPayloadUnavailable): ([A-Za-z0-9+/=]{1,32768})$'){return}
    $reason=$Matches[1];$encoded=$Matches[2]
    try{
        $e=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString([Convert]::FromBase64String($encoded))) -ErrorAction Stop
        if($e.EntryId -notmatch '^[0-9a-fA-F]{16,2048}$' -or ($ExpectedEntryId -and $e.EntryId -ine $ExpectedEntryId) -or
           $e.Reason -cne $reason -or $e.MoveAttempted -isnot [bool] -or $e.MoveAttempted -or
           $e.WorkspaceHealthy -isnot [bool] -or -not $e.WorkspaceHealthy -or $e.MetadataMatched -isnot [bool] -or -not $e.MetadataMatched -or
           -not $e.AttachmentName -or ([string]$e.AttachmentName).Length -gt 1024 -or [int]$e.AttachmentIndex -lt 1 -or [int]$e.AttachmentIndex -gt 256 -or
           $e.HResult -or $null -ne $e.Defender -or [string]$e.ObservedHResult -cnotmatch '^[0-9A-F]{8}$' -or ([string]$e.ErrorDetail).Length -gt 2048){return}
        return $e
    }catch{return}
}

function Get-OPAARCH6DeferredReason {
    param([string]$Message)
    $av=ConvertFrom-OPAARCH6AntivirusMessage -Message $Message
    if($null -ne $av){return [string]$av.Reason}
    $local=ConvertFrom-OPAARCH6LocalExportMessage -Message $Message
    if($null -ne $local){return [string]$local.Reason}
    if($Message -ceq 'ARCH8c6a SemanticReadUnavailable: sender, recipients, body and HTML all empty before Move.'){return 'SemanticReadUnavailable'}
    if($Message -cin @('ARCH4 selected mail no longer matches source identity/folder.','ARCH4 selected mail date/cutoff changed before claim.',
        'ARCH4 source item disappeared before claim.','ARCH6f3a selected item class changed.',
        'ARCH8e6 source item could not be reopened before claim.','ARCH8e6 source folder unavailable before claim.')){return 'SourcePlanChanged'}
    if($Message -cmatch '^ARCH8c6 FolderRouteUnavailable: (original folder ancestry unavailable\.|original folder ancestry differs\.|destination folder hierarchy differs before Move\.)$'){return 'FolderRouteUnavailable'}
    if($Message -cmatch '^ARCH8a3 item read failed: [A-Za-z0-9_.+]+; HResult=-?\d+$'){return 'UnknownItemPreMove'}
    if($Message -match '^ARCH5 Attachment(Type|Size)Unsupported:'){return ('Attachment'+$Matches[1]+'Unsupported')}
    if($Message -ceq 'ARCH2b attachment count exceeds bounded witness limit; no Move authorized.'){return 'AttachmentCountUnsupported'}
    if($Message -ceq 'ARCH2b recipient count exceeds witness bound.'){return 'RecipientCountUnsupported'}
    if($Message -ceq 'ARCH2b attachment name exceeds bound.'){return 'AttachmentNameUnsupported'}
    return $null
}

function Test-OPAARCH8c7RetryableReason {
    param([object]$Row)
    if([string]$Row.Reason -cin @('FolderRouteUnavailable','SemanticReadUnavailable')){return $true}
    if([string]$Row.Reason -ceq 'SourcePlanChanged'){
        return ((Get-OPAARCH6DeferredReason -Message ([string]$Row.Message)) -ceq 'SourcePlanChanged')
    }
    # Only the old exact type-5 policy refusal (pre-Move), not OLE,
    # export failures, antivirus evidence or an uncertain provider outcome.
    if([string]$Row.Reason -ceq 'AttachmentTypeUnsupported'){
        return ([string]$Row.Message -cmatch '^ARCH5 AttachmentTypeUnsupported: index=[1-9][0-9]* type=5 bytes=[0-9]+$')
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

function Get-OPAARCH8e3SourceIndexIds {
    [CmdletBinding()]
    param([AllowNull()][object]$Index,[string]$SourcePst)
    if($null -eq $Index){return}
    $source=[IO.Path]::GetFullPath($SourcePst)
    $scope=[System.Collections.Generic.Dictionary[string,bool]]::new([StringComparer]::OrdinalIgnoreCase)
    $ids=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($entry in @($Index.Entries)){
        if($null -eq $entry){continue}
        $raw=[string]$entry.SourcePst
        if(-not $scope.ContainsKey($raw)){
            $matchesSource=$false
            try{$matchesSource=([IO.Path]::GetFullPath($raw) -ieq $source)}catch{}
            $scope.Add($raw,$matchesSource)
        }
        if(-not $scope[$raw]){continue}
        $id=[string]$entry.SourceEntryId
        if($id -and $ids.Add($id)){$id}
    }
}
