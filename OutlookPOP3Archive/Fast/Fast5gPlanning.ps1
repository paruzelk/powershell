#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast5eVisibility.ps1')
function Assert-Fast5gPlanMatch($HostPlan,$IndependentPlan,[object[]]$TailItems){
    Assert-Fast3aObservation $HostPlan.Tail $TailItems
    Assert-Fast3aObservation $IndependentPlan.Tail $TailItems
    if((Get-Fast5cPlanDigest $HostPlan) -cne (Get-Fast5cPlanDigest $IndependentPlan)){throw 'Fast5gPlanMismatch'}
    if((Get-Fast5cTailDigest $HostPlan.Tail) -cne (Get-Fast5cTailDigest $IndependentPlan.Tail)){throw 'Fast5gTailMismatch'}
}
