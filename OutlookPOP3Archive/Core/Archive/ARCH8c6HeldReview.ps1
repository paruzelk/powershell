#requires -Version 5.1
function Get-OPAARCH8c6HeldReviewRows {
    [CmdletBinding()]
    param([object[]]$Rows,[object]$Verification)
    $globalFailure=$false
    $ids=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach($row in $Rows){if(-not $row.SourceEntryId -or -not $ids.Add([string]$row.SourceEntryId)){throw 'ARCH8c6 duplicate or empty Held identity.'}}
    if(-not $Verification.SemanticWitnessRequired -or -not $Verification.AllRequiredOriginalSemanticWitnessesPresent -or
       [int]$Verification.ExpectedMoved -ne $Rows.Count -or [int]$Verification.ExpectedEntryIdsChecked -ne $Rows.Count){$globalFailure=$true}
    $failures=@{}
    foreach($issue in @($Verification.MissingEntryIds)+@($Verification.WarningEntryIds)){
        if([string]$issue -cnotmatch '^(ARCHIVE_ITEM_NOT_VERIFIED|STALE_ARCHIVE_ENTRYID_VERIFIED_BY_FINGERPRINT|STILL_IN_SOURCE):(.+)$' -or -not $ids.Contains($Matches[2])){
            $globalFailure=$true;continue
        }
        $id=$Matches[2];$reason=$Matches[1]
        if(-not $failures.ContainsKey($id)){$failures[$id]=@()}
        $failures[$id]=@($failures[$id]+$reason)
    }
    if($failures.Count -eq 0 -and (-not $Verification.Verified -or -not $Verification.EntryIdsVerified)){$globalFailure=$true}
    foreach($row in $Rows){
        $id=[string]$row.SourceEntryId
        $status=if($globalFailure){'ReviewIncomplete'}elseif($failures.ContainsKey($id)){'StillHeld'}else{'Reverified'}
        $suspect=($row.PSObject.Properties.Name -contains 'SourceSemanticWitness' -and (Test-OPAARCH8c6SuspectWitness -Witness $row.SourceSemanticWitness))
        # An all-empty historical baseline cannot independently prove intact
        # content even if a fresh read happens to match the same empty values.
        if($status -ceq 'Reverified' -and $suspect){$status='StillHeld'}
        [pscustomobject]@{SourceEntryId=$id;ArchiveEntryId=[string]$row.ArchiveEntryId;ArchivePst=[string]$row.ArchivePst;Status=$status;Reasons=@($failures[$id]);OriginalWitnessSuspect=$suspect}
    }
}
