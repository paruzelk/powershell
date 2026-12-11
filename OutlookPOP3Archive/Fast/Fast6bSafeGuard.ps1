#requires -Version 5.1
# Called inside the original ARCH4.lease critical section in the integrated
# Safe candidate. Fail closed on any Fast ownership/evidence, even malformed.
function Assert-OPAIntegratedSafeAdmission {
    param([Parameter(Mandatory=$true)][string]$Directory)
    foreach($entry in @(Get-ChildItem -LiteralPath $Directory -Force -ErrorAction Stop)){
        if($entry.Name -in @('Fast6b.owner.json','Fast6b.intent.json','Fast6b.receipt.json','Fast.pending','FastHistory')){
            throw 'IntegratedSafeFastOwnershipPresent'
        }
    }
}
