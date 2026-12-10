#requires -Version 5.1
[CmdletBinding()]param(
    [Parameter(Mandatory=$true)][string]$PilotRoot,
    [Parameter(Mandatory=$true)][ValidateRange(2000,2099)][int]$Year,
    [Parameter(Mandatory=$true)][ValidateRange(1,4)][int]$Quarter,
    [Parameter(Mandatory=$true)][string]$SourceFolderName,
    [ValidateRange(1,10)][int]$Limit=10,
    [ValidateRange(1,120)][int]$OlderThanMonths=12,
    [ValidateRange(10,300)][int]$TimeoutSeconds=120,
    [switch]$Execute,
    [switch]$ConfirmIsolatedProfile,
    [switch]$AcceptReducedVerification
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast2cCommon.ps1')
function Release-Com($obj){if($null -ne $obj -and [Runtime.InteropServices.Marshal]::IsComObject($obj)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($obj)}}
function Get-PilotChild($Parent,[string]$Name){
    $children=$Parent.Folders;$selected=$null;$count=0
    try{
        for($i=1;$i -le $children.Count;$i++){
            $child=$children.Item($i)
            if([string]$child.Name -ceq $Name){$count++;if($count -eq 1){$selected=$child}else{Release-Com $child}}else{Release-Com $child}
        }
        if($count -ne 1){Release-Com $selected;throw 'PilotExactFolderRequired'}
        return $selected
    }finally{Release-Com $children}
}
function Get-PilotContext([string]$Source,[string]$Destination){
    if([Threading.Thread]::CurrentThread.GetApartmentState().ToString() -ne 'STA' -or -not [Environment]::UserInteractive){throw 'PilotInteractiveSTA'}
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $processes=@(Get-Process OUTLOOK -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session)
    if($processes.Count -ne 1 -or $session -eq 0){throw 'PilotExistingOutlook'}
    $p=$processes[0];$app=$null;$ns=$null;$stores=$null;$sourceStore=$null;$destStore=$null;$sr=$null;$dr=$null;$sf=$null;$dy=$null;$dq=$null;$df=$null
    try{
        $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application');$ns=$app.Session
        if([string]$ns.CurrentProfileName -cne 'OPA-FAST2C'){throw 'PilotSeparateProfileRequired'}
        $stores=$ns.Stores;$sc=0;$dc=0
        for($i=1;$i -le $stores.Count;$i++){
            $st=$stores.Item($i);$path=[string]$st.FilePath
            if($path -ieq $Source){$sc++;if($sc -eq 1){$sourceStore=$st}else{Release-Com $st}}
            elseif($path -ieq $Destination){$dc++;if($dc -eq 1){$destStore=$st}else{Release-Com $st}}
            else{Release-Com $st}
        }
        if($sc -ne 1 -or $dc -ne 1 -or [string]$sourceStore.StoreID -ieq [string]$destStore.StoreID){throw 'PilotDistinctAttachedStores'}
        $accounts=$ns.Accounts
        try{
            # Neither experimental PST may be a delivery store. In particular,
            # legacy Safe cannot select the standalone source as its POP3 store.
            for($i=1;$i -le $accounts.Count;$i++){
                $acc=$null;$delivery=$null
                try{$acc=$accounts.Item($i);$delivery=$acc.DeliveryStore
                    if($null -ne $delivery -and [string]$delivery.StoreID -in @([string]$sourceStore.StoreID,[string]$destStore.StoreID)){throw 'PilotDeliveryStoreForbidden'}
                }finally{Release-Com $delivery;Release-Com $acc}
            }
        }finally{Release-Com $accounts}
        $sr=$sourceStore.GetRootFolder();$dr=$destStore.GetRootFolder()
        $sf=Get-PilotChild $sr $SourceFolderName
        $dy=Get-PilotChild $dr ('{0:D4}' -f $Year)
        $dq=Get-PilotChild $dy ('Q'+$Quarter)
        $df=Get-PilotChild $dq $SourceFolderName
        if([int]$sf.DefaultItemType -ne 0 -or [int]$df.DefaultItemType -ne 0 -or [string]$sf.StoreID -ine [string]$sourceStore.StoreID -or [string]$df.StoreID -ine [string]$destStore.StoreID){throw 'PilotFolderIdentity'}
        $profileHex=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
        $r=[pscustomobject][ordered]@{Pid=$p.Id;Start=$p.StartTime.ToUniversalTime().ToFileTimeUtc();Store=[string]$sourceStore.StoreID;Root=[string]$sr.EntryID;ProfileHex=$profileHex;SourceFolder=[string]$sf.EntryID;DestinationStore=[string]$destStore.StoreID;DestinationRoot=[string]$dr.EntryID;DestinationFolder=[string]$df.EntryID}
        foreach($key in @('Store','Root','ProfileHex','SourceFolder','DestinationStore','DestinationRoot','DestinationFolder')){Assert-Fast2cHex $r.$key}
        return $r
    }finally{foreach($obj in @($df,$dq,$dy,$sf,$dr,$sr,$destStore,$sourceStore,$stores,$ns,$app)){Release-Com $obj}}
}
function Assert-SamePilot($Before,$After){
    foreach($prop in $Before.PSObject.Properties){if([string]$prop.Value -ine [string]$After.($prop.Name)){throw 'PilotContextChanged'}}
}
if($SourceFolderName -cnotin @('Inbox','Входящие')){throw 'PilotInboxOnly'}
if($Execute -and (-not $ConfirmIsolatedProfile -or -not $AcceptReducedVerification)){throw 'PilotExplicitConsentRequired'}
$root=Get-Fast2cLocalPath $PilotRoot $true
if([IO.Path]::GetFileName($root) -cnotmatch '^OPA-FAST2C-[a-f0-9]{32}$'){throw 'PilotRootName'}
Assert-Fast2cFresh $root
$source=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.pst')
$backup=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-source.backup.pst')
$destination=Get-Fast2cLocalPath (Join-Path $root 'Fast2c-destination.pst')
$manifestPath=Get-Fast2cLocalPath (Join-Path $root 'Fast2c.backup.json')
$manifest=ConvertFrom-Json ([IO.File]::ReadAllText($manifestPath))
if($manifest.Schema -cne 'OPA.Fast2c.Backup.1' -or $manifest.SourceName -cne 'Fast2c-source.pst' -or $manifest.BackupName -cne 'Fast2c-source.backup.pst' -or $manifest.OriginalSha256 -notmatch '^[0-9A-Fa-f]{64}$' -or (Get-Item -LiteralPath $backup).Length -ne [long]$manifest.Length){throw 'PilotBackupManifest'}
$binary=Get-Fast2cLocalPath (Join-Path $PSScriptRoot 'OPAFast2cPilot.exe')
$hashLines=@(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SHA256SUMS.txt') | Where-Object {$_ -match '^[a-fA-F0-9]{64}  OPAFast2cPilot\.exe$'})
if($hashLines.Count -ne 1){throw 'PilotHelperManifest'}
$expectedHash=($hashLines[0] -split ' ')[0]
$binaryLease=$null;$backupLease=$null;$locks=[Collections.Generic.List[IDisposable]]::new()
$ownerWritten=$false;$intentWritten=$false;$attempted=$false;$items=@();$hr=$null;$observation=$null;$status='Blocked';$reason='PilotPreflight'
try{
    $binaryLease=[IO.FileStream]::new($binary,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $backupLease=[IO.FileStream]::new($backup,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{
        $actual=([BitConverter]::ToString($sha.ComputeHash($binaryLease))).Replace('-','')
        if($actual -ine $expectedHash){throw 'PilotHelperHash'}
        $actualBackup=([BitConverter]::ToString($sha.ComputeHash($backupLease))).Replace('-','')
        if($actualBackup -ine $manifest.OriginalSha256){throw 'PilotBackupHash'}
    }finally{$sha.Dispose()}
    $ctx=Get-PilotContext $source $destination
    $lower=[datetime]::new($Year,1+3*($Quarter-1),1,0,0,0,[DateTimeKind]::Local)
    $upper=$lower.AddMonths(3);$cutoff=(Get-Date).AddMonths(-$OlderThanMonths)
    if($cutoff -lt $upper){$upper=$cutoff}
    if($upper -le $lower){throw 'PilotQuarterOutsideCutoff'}
    $lo=$lower.ToFileTimeUtc();$hi=$upper.ToFileTimeUtc()
    $nonce=[guid]::NewGuid().ToString('N')
    $request=(@('OPA-FAST2C/1',$nonce,[string]$ctx.Pid,[string]$ctx.Start,$ctx.Store,$ctx.Root,$ctx.ProfileHex,$ctx.SourceFolder,$ctx.DestinationStore,$ctx.DestinationRoot,$ctx.DestinationFolder,[string]$lo,[string]$hi,[string]$Limit) -join [string][char]10)+[char]10
    $plan=Invoke-Fast2cNative $binary '--plan' $request $TimeoutSeconds
    if($plan.ExitCode -ne 0){if($plan.Output.Trim() -cmatch ('^OPA-FAST2C/1 '+$nonce+' Blocked ([A-Za-z][A-Za-z0-9]{0,31}) ([0-9]{1,10})$')){throw $Matches[1]};throw 'PilotNativePlanBlocked'}
    $items=@(ConvertFrom-Fast2cPlan $plan.Output $nonce $Limit $lo $hi)
    Assert-SamePilot $ctx (Get-PilotContext $source $destination)
    if($items.Count -eq 0){$status='NoEligiblePilotMessages';$reason='EmptyPlan'}
    elseif(-not $Execute){$status='PilotPlanReady';$reason='ReadOnlyPlan'}
    else{
        # Source is standalone and root has no Safe transaction history.
        # Locks here serialize this one-shot pilot; legacy Safe isolation also
        # relies on distinct profile/non-delivery stores and operator consent.
        $leasePath=Join-Path $root 'Fast2c.pilot.lease'
        if(Test-Path -LiteralPath $leasePath){[void](Get-Fast2cLocalPath $leasePath)}
        [void]$locks.Add([IO.FileStream]::new($leasePath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None))
        Assert-Fast2cFresh $root
        Assert-SamePilot $ctx (Get-PilotContext $source $destination)
        Write-Fast2cEvidence (Join-Path $root 'Fast2c.owner.json') ([ordered]@{Schema='OPA.Fast2c.Owner.1';Nonce=$nonce;Profile='OPA-FAST2C';SourcePst=$source;DestinationPst=$destination;BackupSha256=$manifest.OriginalSha256;Context=$ctx;ReducedVerificationAccepted=$true;Utc=[datetime]::UtcNow.ToString('o')})
        $ownerWritten=$true
        $plannedRequest=$request+([string]$items.Count)+[char]10
        foreach($item in $items){$plannedRequest+=(@($item.EntryId,$item.SearchKey,[string]$item.DateFileTime) -join [string][char]10)+[char]10}
        Write-Fast2cEvidence (Join-Path $root 'Fast2c.intent.json') ([ordered]@{Schema='OPA.Fast2c.Intent.1';Nonce=$nonce;Year=$Year;Quarter=$Quarter;SourceFolderName=$SourceFolderName;LowerFileTime=$lo;UpperFileTime=$hi;Context=$ctx;Items=$items;RequestSha256=(Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($plannedRequest)));Utc=[datetime]::UtcNow.ToString('o')})
        $intentWritten=$true;$attempted=$true
        $returned=Invoke-Fast2cNative $binary '--move' $plannedRequest $TimeoutSeconds
        if($returned.ExitCode -ne 0 -or $returned.Output.Trim() -cnotmatch ('^OPA-FAST2C/1 '+$nonce+' Returned ([0-9]{1,10}) 1$')){throw 'PilotNativeOutcomeUnknown'}
        $hr=[uint32]$Matches[1]
        Write-Fast2cEvidence (Join-Path $root 'Fast2c.return.json') ([ordered]@{Schema='OPA.Fast2c.Return.1';Nonce=$nonce;ProviderHResult=$hr;MoveInvocations=1;Utc=[datetime]::UtcNow.ToString('o')})
        # Fresh native process and MAPI session; no provider success inference.
        $read=Invoke-Fast2cNative $binary '--observe' $plannedRequest $TimeoutSeconds
        if($read.ExitCode -ne 0){throw 'PilotObservationUnavailable'}
        $observation=ConvertFrom-Fast2cObservation $read.Output $nonce $items
        Assert-SamePilot $ctx (Get-PilotContext $source $destination)
        Write-Fast2cEvidence (Join-Path $root 'Fast2c.outcome.json') ([ordered]@{Schema='OPA.Fast2c.Outcome.1';Nonce=$nonce;ProviderHResult=$hr;Observation=$observation;Utc=[datetime]::UtcNow.ToString('o')})
        $status=if($observation.Unknown -gt 0){'RecoveryRequired'}elseif($observation.MovedObserved -eq $items.Count){'PilotMoveObserved'}else{'PilotPartialObserved'}
        $reason='IndependentNativeReadback'
    }
}catch{
    $status=if($ownerWritten -or $intentWritten -or $attempted -or (Test-Path -LiteralPath (Join-Path $root 'Fast2c.owner.json'))){'RecoveryRequired'}else{'Blocked'}
    $reason='PilotFailure'
    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
}finally{
    for($i=$locks.Count-1;$i -ge 0;$i--){$locks[$i].Dispose()}
    if($backupLease){$backupLease.Dispose()};if($binaryLease){$binaryLease.Dispose()}
}
[pscustomobject]@{Schema='OPA.Fast2c.Pilot.1';Status=$status;Reason=$reason;Planned=$items.Count;IntentWritten=$intentWritten;MoveAttempted=$attempted;MoveInvocations=$(if($null -ne $hr){1}elseif($attempted){$null}else{0});ProviderHResult=$(if($null -ne $hr){'0x{0:X8}' -f $hr}else{$null});MovedObserved=$(if($null -ne $observation -and $status -ne 'RecoveryRequired'){$observation.MovedObserved}else{$null});NotMovedObserved=$(if($null -ne $observation -and $status -ne 'RecoveryRequired'){$observation.NotMovedObserved}else{$null});Unknown=$(if($null -ne $observation){$observation.Unknown}elseif($attempted){$items.Count}else{0});AutomaticRetryAllowed=$false;SafeVerified=$false;PersistentLegacyWriterFenceProven=$false;ProductionReady=$false}
