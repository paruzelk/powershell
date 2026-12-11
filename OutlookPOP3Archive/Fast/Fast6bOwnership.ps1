#requires -Version 5.1
. (Join-Path $PSScriptRoot 'Fast6aIntegration.ps1')
. (Join-Path $PSScriptRoot 'Fast6bSafeGuard.ps1')
# DEV fixture only. This module does not acquire authorization for a real PST,
# invoke Safe or Fast, clear original pending, or enforce an old binary fence.
function Open-Fast6bFixtureLease([string]$Directory){
    $dir=Get-Fast2cLocalPath $Directory $true
    if([IO.Path]::GetFileName($dir) -cnotmatch '^OPA-FAST6B-[a-f0-9]{32}$'){throw 'Fast6bFixtureOnly'}
    $streams=[Collections.Generic.List[object]]::new()
    try{
        foreach($name in @('ARCH7d.supervisor.lease','ARCH7d.worker.lease','ARCH4.lease')){
            $path=Join-Path $dir $name
            if(Test-Path -LiteralPath $path){[void](Get-Fast2cLocalPath $path)}
            $streams.Add([IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None))
        }
        [pscustomobject]@{Directory=$dir;Streams=$streams.ToArray();Closed=$false}
    }catch{foreach($stream in $streams){$stream.Dispose()};throw}
}
function Close-Fast6bFixtureLease($Lease){
    if($null -eq $Lease -or $Lease.Closed){return}
    for($i=$Lease.Streams.Count-1;$i -ge 0;$i--){$Lease.Streams[$i].Dispose()}
    $Lease.Closed=$true
}
function Assert-Fast6bLease($Lease){
    if($null -eq $Lease -or $Lease.Closed -or $Lease.Streams.Count -ne 3){throw 'Fast6bLeaseRequired'}
    foreach($stream in $Lease.Streams){if(-not $stream.CanWrite){throw 'Fast6bLeaseRequired'}}
    if([IO.Path]::GetFileName($Lease.Directory) -cnotmatch '^OPA-FAST6B-[a-f0-9]{32}$'){throw 'Fast6bFixtureOnly'}
}
function Get-Fast6bFixtureState($Lease){
    Assert-Fast6bLease $Lease
    $dir=$Lease.Directory
    $op=Join-Path $dir 'Fast6b.owner.json';$ip=Join-Path $dir 'Fast6b.intent.json';$rp=Join-Path $dir 'Fast6b.receipt.json'
    $hasOwner=Test-Path -LiteralPath $op;$hasIntent=Test-Path -LiteralPath $ip;$hasReceipt=Test-Path -LiteralPath $rp
    $safe=Test-Path -LiteralPath (Join-Path $dir 'ARCH4.pending')
    if($safe -and ($hasOwner -or $hasIntent -or $hasReceipt)){throw 'Fast6bConflictingOwners'}
    if(-not $hasOwner){
        if($hasIntent -or $hasReceipt){throw 'Fast6bOrphanEvidence'}
        return [pscustomobject]@{State=$(if($safe){'SafePending'}else{'Unowned'});Owner=$null;Intent=$null;Receipt=$null}
    }
    $owner=Read-Fast5Record $op;$o=$owner.Record
    if($o.Schema -cne 'OPA.Fast6b.FixtureOwner.1' -or $o.Mode -cne 'Fast' -or $o.Scope -cne [IO.Path]::GetFileName($dir) -or $o.OwnerId -cnotmatch '^[a-f0-9]{32}$'){throw 'Fast6bOwnerScope'}
    if(-not $hasIntent){
        if($hasReceipt){throw 'Fast6bOrphanReceipt'}
        return [pscustomobject]@{State='FastIdle';Owner=$owner;Intent=$null;Receipt=$null}
    }
    $intent=Read-Fast5Record $ip;$i=$intent.Record
    if($i.Schema -cne 'OPA.Fast6b.FixtureIntent.1' -or $i.OwnerHash -cne $owner.Hash -or $i.ClaimId -cnotmatch '^[a-f0-9]{32}$'){throw 'Fast6bIntentScope'}
    if(-not $hasReceipt){return [pscustomobject]@{State='FastPending';Owner=$owner;Intent=$intent;Receipt=$null}}
    $receipt=Read-Fast5Record $rp;$r=$receipt.Record
    if($r.Schema -cne 'OPA.Fast6b.FixtureReceipt.1' -or $r.OwnerHash -cne $owner.Hash -or $r.IntentHash -cne $intent.Hash -or $r.ClaimId -cne $i.ClaimId -or $r.Outcome -cne 'SyntheticReconciled'){throw 'Fast6bReceiptScope'}
    [pscustomobject]@{State='FastSettled';Owner=$owner;Intent=$intent;Receipt=$receipt}
}
function New-Fast6bFixtureOwner($Lease){
    $state=Get-Fast6bFixtureState $Lease
    if($state.State -cne 'Unowned'){throw 'Fast6bOwnerAlreadyPresent'}
    Assert-OPAIntegratedSafeAdmission -Directory $Lease.Directory
    Write-Fast5Record (Join-Path $Lease.Directory 'Fast6b.owner.json') ([ordered]@{Schema='OPA.Fast6b.FixtureOwner.1';Mode='Fast';Scope=[IO.Path]::GetFileName($Lease.Directory);OwnerId=[guid]::NewGuid().ToString('N')})
}
function New-Fast6bFixtureIntent($Lease){
    $state=Get-Fast6bFixtureState $Lease
    if($state.State -cne 'FastIdle'){throw 'Fast6bIntentNotPermitted'}
    Write-Fast5Record (Join-Path $Lease.Directory 'Fast6b.intent.json') ([ordered]@{Schema='OPA.Fast6b.FixtureIntent.1';OwnerHash=$state.Owner.Hash;ClaimId=[guid]::NewGuid().ToString('N')})
}
function Complete-Fast6bSyntheticRecovery($Lease,[string]$ObservedIntentHash){
    $state=Get-Fast6bFixtureState $Lease
    if($state.State -cne 'FastPending' -or $state.Intent.Hash -cne $ObservedIntentHash){throw 'Fast6bRecoveryCorrelation'}
    # This is deliberately a synthetic witness, not real MAPI observation.
    Write-Fast5Record (Join-Path $Lease.Directory 'Fast6b.receipt.json') ([ordered]@{Schema='OPA.Fast6b.FixtureReceipt.1';OwnerHash=$state.Owner.Hash;IntentHash=$state.Intent.Hash;ClaimId=$state.Intent.Record.ClaimId;Outcome='SyntheticReconciled'})
}
function New-Fast6bSafeCandidateSource([string]$Original,[string]$GuardSource){
    # One exact insertion inside the original ARCH4.lease try block.
    $body=$Original.Replace([string][char]13,'')
    $needle="    try {"+[char]10+'        $proc=Get-OPAARCH4OutlookProcess'
    if(([regex]::Matches($body,[regex]::Escape($needle))).Count -ne 1){throw 'Fast6bSafeAnchorChanged'}
    $anchor='$lease=[IO.FileStream]::new((Join-Path $dir ''ARCH4.lease''),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)'
    if($body.IndexOf($anchor) -lt 0 -or $body.IndexOf($anchor) -gt $body.IndexOf($needle)){throw 'Fast6bSafeLeaseAnchorChanged'}
    # Only reference source for isolated integration review, not executable distribution.
    $insert="    try {"+[char]10+'        Assert-OPAIntegratedSafeAdmission -Directory $dir'+[char]10+'        $proc=Get-OPAARCH4OutlookProcess'
    $body.Replace($needle,$insert)
}
