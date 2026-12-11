#requires -Version 5.1
# This function is embedded into a separate generated ARCH4Batch candidate.
# It executes after the original ARCH4.lease acquisition, not before it.
function Assert-OPAFast6eSafeAdmission {
    param([Parameter(Mandatory=$true)][string]$Directory)
    foreach($entry in @(Get-ChildItem -LiteralPath $Directory -Force -ErrorAction Stop)){
        if($entry.Name -iin @('Fast6e.owner.json','Fast6b.owner.json','Fast6b.intent.json','Fast6b.receipt.json','Fast.pending','FastHistory')){
            throw 'IntegratedSafeFastOwnershipPresent'
        }
    }
}
