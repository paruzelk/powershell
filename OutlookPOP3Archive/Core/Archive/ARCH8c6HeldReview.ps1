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

# Read-only disposition for an exact recorded archive identity/route.
# The caller must have completed original journal and source absence checks.
# This never authorizes Move, rewrites a sealed Held disposition or adds an index row.
function Get-OPAARCH8e6HeldObservation {
    [CmdletBinding()]
    param([object]$ReviewRow,[object]$Original,[object]$Observed)
    $status='StillHeld'
    $issues=@()
    $eligible=($ReviewRow.Status -ceq 'StillHeld' -and
        @($ReviewRow.Reasons | Where-Object {$_ -and $_ -cne 'ARCHIVE_ITEM_NOT_VERIFIED'}).Count -eq 0)
    if($eligible -and (Test-OPA265ARCH2bWitnessSchema -Witness $Original) -and (Test-OPA265ARCH2bWitnessSchema -Witness $Observed)){
        $comparison=Compare-OPA265ARCH2bMailSemanticWitness -Source $Original -Destination $Observed
        $issues=@($comparison.IssueCodes)
        $suspect=(Test-OPAARCH8c6SuspectWitness -Witness $Original)
        $observedSuspect=(Test-OPAARCH8c6SuspectWitness -Witness $Observed)
        if($suspect -and -not $observedSuspect){$status='ArchivePresentOriginalWitnessSuspect'}
        elseif(-not $suspect -and -not $observedSuspect){
            if($comparison.CriticalContentMatches){$status='Reverified'}
            elseif($issues.Count -gt 0 -and @($issues | Where-Object {$_ -cnotin @('DifferentUnRead','DifferentCategoriesSha256')}).Count -eq 0){
                # These differences may be normal user actions; attribution is
                # not proven. Keep Held and do not relax the original verifier.
                $status='ArchivePresentMetadataDrift'
            }
            else{$status='ArchivePresentContentMismatch'}
        }
    }
    [pscustomobject]@{Status=$status;IssueCodes=$issues;MoveInvocations=0;OriginalEvidenceChanged=$false;IndexChanged=$false}
}
