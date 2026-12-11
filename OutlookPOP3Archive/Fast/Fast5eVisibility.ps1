#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast5dHost.ps1')
function Read-Fast5eHostObservation($Channel,$Intent,$Context,[int]$Limit){
    $nonce=[guid]::NewGuid().ToString('N')
    $request=New-Fast5Request -Intent $Intent -Context $Context -Limit $Limit -Nonce $nonce
    $sample=Invoke-Fast5dSample $Channel $nonce ObserveOnly $request 1
    $obs=ConvertFrom-Fast5Observation $sample.Output $nonce @($Intent.Items)
    Assert-Fast3aObservation $obs @($Intent.Items)
    [pscustomobject]@{Observation=$obs;Metric=$sample.Metric}
}
function Assert-Fast5ePreMove($Observation,[object[]]$Items){
    Assert-Fast3aObservation $Observation $Items
    if($Items.Count -lt 1 -or $Items.Count -gt 10 -or $Observation.NotMovedObserved -ne $Items.Count){throw 'Fast5ePreMoveNotExact'}
}
function Assert-Fast5ePostMatch($HostObservation,$IndependentObservation,[object[]]$Items){
    Assert-Fast3aObservation $HostObservation $Items
    Assert-Fast3aObservation $IndependentObservation $Items
    if($Items.Count -lt 1 -or $Items.Count -gt 10 -or $IndependentObservation.MovedObserved -ne $Items.Count){throw 'Fast5ePostMoveNotComplete'}
    if((Get-Fast5cTailDigest $HostObservation) -cne (Get-Fast5cTailDigest $IndependentObservation)){throw 'Fast5eObservationMismatch'}
}
