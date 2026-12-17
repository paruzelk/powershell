#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][string]$HelperPath,
    [Parameter(Mandatory=$true)][ValidatePattern('^[a-fA-F0-9]{64}$')][string]$HelperSha256,
    [Parameter(Mandatory=$true)][switch]$ConfirmTestDiscovery,
    [ValidateRange(5,120)][int]$TimeoutSeconds=45,

    [ValidateRange(1,120)][int]$OlderThanMonths=12,
    [ValidateRange(1,500)][int]$BatchSize=500,
    [ValidateRange(1,5)][int]$MaxAttempts=3,
    [ValidateRange(0,60)][int]$RetryDelaySeconds=5,
    [switch]$RequireStableRows
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6e1aStability.ps1')
$cutoff=(Get-Date).AddMonths(-$OlderThanMonths)

function Invoke-Fast6e1aAttempt {
$CompareSelection=$true;$PlanRoutes=$true;$ProbeTransferPair=$false;$HistoryDirectory='';$liveLease=$null;$sharedHeld=$false
. (Join-Path $PSScriptRoot 'Fast6e1Pop3.ps1')
# Only fixed protocol metadata can leave the controller. Never echo helper streams,
# nonce, account, path, store/folder IDs or provider exception messages.
function ConvertFrom-OPAFast1NativeFailure {
    param([int]$ExitCode,[string]$Output,[string]$ExpectedNonce,[bool]$HasStderr)
    $r=[pscustomobject]@{Reason='NativeProbeBlocked';Stage=$null;HResult=$null;Correlated=$false}
    if($HasStderr -or $Output.Length -gt 256 -or $ExpectedNonce -cnotmatch '^[0-9a-f]{32}$'){
        $r.Reason='InvalidHelperOutput';return $r
    }
    $line=$Output.TrimEnd([char]13,[char]10)
    if($ExitCode -eq 3 -and $line -ceq 'OPA-FAST1/3 - Blocked Unexpected 0'){
        $r.Stage='Unexpected';return $r
    }
    if($ExitCode -ne 2){$r.Reason='NativeExitWithoutProtocol';return $r}
    if($line -cnotmatch '^OPA-FAST1/3 ([0-9a-f]{32}|-) Blocked ([A-Za-z][A-Za-z0-9]{0,31}) ([0-9]{1,10})$'){
        $r.Reason='InvalidHelperFailureResponse';return $r
    }
    $responseNonce=$Matches[1];$stage=$Matches[2];$hrText=$Matches[3]
    $early=@('Arguments','InputMode','Protocol','Version','Nonce','Number','Process','Hex','TrailingInput','ProfileEncoding','FolderRequest','PairRequest')
    $late=@('ProcessIdentity','ProcessImage','ProcessOwner','Token','ProcessSession','ProcessStartMismatch','ProcessQuery','BitnessMismatch','SystemMapiPath','SystemMapiLoad','SystemMapiExport','Initialize','LogonExport','IndependentLogon','Session','ProfileTable','ProfileColumns','ProfileRows','ProfileRow','ProfileNameEncoding','ProfileMismatch','StoresTable','StoreColumns','StoreRows','StoreLimit','StoreRow','EntryId','CompareStore','StoreNotUnique','OpenStore','RootProperty','RootId','CompareRoot','RootMismatch','OpenRoot','RootType','Hierarchy','FolderColumns','FolderRows','FolderLimit','FolderRow','ParityEntryId','ParityOpenFolder','ParityContents','ParityColumns','ParityCount','ParityRows','ParityRow','ParityLimit','ParityFolderIdentity','ParityHierarchyId','ParityHierarchyDuplicate','ParityFolderCompare','ParityFolderMissing','ParityFolderAmbiguous','ParityFolderReuse','ParityCompareLimit','ParityFolderSelfTest','ParityRequestedOpen','ParityParentOpen','ParityFolderType','ParityFolderProps','ParityCanonicalId','ParityRecordKey','ParityFolderStore','ParityCanonicalMismatch','ParityParentId','ParityParentCycle','ParityParentLimit','PairStoreIdentity','PairRowIdentity','PairKeyType','PairContents','PairColumns','PairCount','PairRows','PairLimit','PairSelfTest')
    $correlated=$responseNonce -ceq $ExpectedNonce
    if(($responseNonce -ceq '-' -and $stage -cnotin $early) -or
       ($responseNonce -cne '-' -and (-not $correlated -or $stage -cnotin $late))){
        $r.Reason='InvalidHelperFailureResponse';return $r
    }
    [uint32]$hr=0
    if(-not [uint32]::TryParse($hrText,[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$hr)){
        $r.Reason='InvalidHelperFailureResponse';return $r
    }
    $r.Stage=$stage;$r.HResult=('0x{0:X8}' -f $hr);$r.Correlated=$correlated
    return $r
}
function Assert-LocalFile([string]$Path,[string]$Extension) {
    if($Path -notmatch '^[A-Za-z]:\\'){throw 'LocalAbsoluteFileRequired'}
    $f=[IO.FileInfo]::new([IO.Path]::GetFullPath($Path))
    if(-not $f.Exists -or $f.Extension -ine $Extension -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'MissingOrRedirectedFile'}
    for($d=$f.Directory;$null -ne $d;$d=$d.Parent){if(-not $d.Exists -or ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'RedirectedAncestor'}}
    $f.FullName
}
function Release-Com($Object){
    if($null -ne $Object -and [Runtime.InteropServices.Marshal]::IsComObject($Object)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($Object)}
}
function Get-Context {
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    if($session -eq 0 -or -not [Environment]::UserInteractive -or [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA'){throw 'InteractiveSTARequired'}
    $procs=@(Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue | Where-Object {$_.SessionId -eq $session})
    if($procs.Count -ne 1){throw 'UniqueExistingOutlookRequired'}
    $p=$procs[0];$pidValue=$p.Id;$start=$p.StartTime.ToUniversalTime().ToFileTimeUtc()
    $app=$null;$ns=$null;$accounts=$null;$root=$null;$acc=$null;$store=$null
    $found=0;$sid='';$rid=''
    try{
        $app=[Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
        $ns=$app.GetNamespace('MAPI')
        $observedProfile=[string]$ns.CurrentProfileName
        if($observedProfile -ine $ProfileName){throw 'ProfileMismatch'}
        if($observedProfile.Length -lt 1 -or $observedProfile.Length -gt 64 -or $observedProfile -match '[\x00-\x1F\x7F]'){throw 'ProfileEncoding'}
        # Strict UTF-16LE, no BOM or replacement of invalid surrogate code units.
        $profileBytes=[Text.UnicodeEncoding]::new($false,$false,$true).GetBytes($observedProfile)
        $profileHex=[BitConverter]::ToString($profileBytes).Replace('-','')
        $accounts=$ns.Accounts
        for($i=1;$i -le $accounts.Count;$i++){
            try{
                $acc=$accounts.Item($i)
                if([int]$acc.AccountType -ne 2){continue}
                $store=$acc.DeliveryStore
                if($null -eq $store -or [string]$store.FilePath -ine $source){continue}
                $found++;$sid=[string]$store.StoreID
                $root=$store.GetRootFolder();$rid=[string]$root.EntryID
            }finally{Release-Com $root;$root=$null;Release-Com $store;$store=$null;Release-Com $acc;$acc=$null}
        }
        if($found -ne 1 -or $sid -notmatch '^(?:[0-9A-Fa-f]{2}){1,4096}$' -or $rid -notmatch '^(?:[0-9A-Fa-f]{2}){1,4096}$'){throw 'UniquePop3StoreRootRequired'}
        $same=@(Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue | Where-Object {$_.SessionId -eq $session})
        if($same.Count -ne 1 -or $same[0].Id -ne $pidValue -or $same[0].StartTime.ToUniversalTime().ToFileTimeUtc() -ne $start -or [string]$ns.CurrentProfileName -cne $observedProfile){throw 'ContextChanged'}
        [pscustomobject]@{Pid=$pidValue;Start=$start;Store=$sid;Root=$rid;ProfileHex=$profileHex}
    }finally{Release-Com $accounts;Release-Com $ns;Release-Com $app}
}
$status='Blocked';$reason='Input';$folders=0;$bits=0;$proc=$null;$outTask=$null;$errTask=$null
$nativeExit=$null;$nativeStage=$null;$nativeHr=$null;$nativeCorrelated=$false
$pairResult=$null;$pairContext=$null;$parityResult=$null;$paritySession=$null;$safeMs=0;$nativeMs=0;$history=$null
try{
    if(-not $ConfirmTestDiscovery -or -not $ProfileName.Trim()){throw 'ExplicitTestDiscoveryRequired'}
    $source=Assert-LocalFile $SourcePst '.pst'
    $liveLease=Open-Fast6e1LiveLease $source;$sharedHeld=$true;$HistoryDirectory=$liveLease.Directory
    $exe=Assert-LocalFile $HelperPath '.exe'
    if([IO.Path]::GetFileName($exe) -ine 'OPAFast6d1Reader.exe'){throw 'Fast6d1ReaderRequired'}
    # Hold the exact executable read-only without write/delete sharing through launch and completion.
    $binary=[IO.FileStream]::new($exe,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($binary)).Replace('-','')}finally{$sha.Dispose()}
        if($digest -ine $HelperSha256){throw 'HelperHashMismatch'}
        $ctx=Get-Context
        if($ProbeTransferPair){. (Join-Path $PSScriptRoot 'Fast2bPair.ps1');$pairContext=Get-Fast2bPairContext -Context $ctx -SourcePst $source -DestinationPst $DestinationPst -DestinationFolderSegments $DestinationFolderSegments}
        if($CompareSelection){
            . (Join-Path $PSScriptRoot 'Fast6e1Parity.ps1')
            $paritySession=Get-Fast1ParityContext -Context $ctx -Cutoff $cutoff -SourcePst $source
            Assert-Fast6e1SourceContext $paritySession.Namespace $source $ProfileName $ctx
            $safeMs=$paritySession.ElapsedMs
        }
        $nonce=[guid]::NewGuid().ToString('N')
        $request=(@('OPA-FAST1/3',$nonce,[string]$ctx.Pid,[string]$ctx.Start,$ctx.Store,$ctx.Root,$ctx.ProfileHex) -join [string][char]10)+[char]10
        if($CompareSelection){$request+=(Get-Fast1ParityRequest -Snapshot $paritySession)}
        if($ProbeTransferPair){$request+=(@($pairContext.SourceFolder,$pairContext.DestinationStore,$pairContext.DestinationRoot,$pairContext.DestinationFolder) -join [string][char]10)+[char]10}
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $psi=[Diagnostics.ProcessStartInfo]::new()
        $psi.FileName=$exe;$psi.Arguments=if($ProbeTransferPair){'--pair-keys'}elseif($CompareSelection){'--parity'}else{'--probe'};$psi.WorkingDirectory=[IO.Path]::GetDirectoryName($exe)
        $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardInput=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
        $proc=[Diagnostics.Process]::new();$proc.StartInfo=$psi
        if(-not $proc.Start()){throw 'HelperStartFailed'}
        # Cache process handle before child exit; no shell, no identifiers in command line.
        [void]$proc.Handle
        $outTask=$proc.StandardOutput.ReadToEndAsync();$errTask=$proc.StandardError.ReadToEndAsync()
        $bytes=[Text.Encoding]::ASCII.GetBytes($request)
        $write=$proc.StandardInput.BaseStream.WriteAsync($bytes,0,$bytes.Length)
        if(-not $write.Wait($TimeoutSeconds*1000)){throw 'RequestTimeout'}
        $proc.StandardInput.Close()
        if(-not $proc.WaitForExit($TimeoutSeconds*1000)){throw 'HelperTimeout'}
        if(-not $outTask.Wait(2000) -or -not $errTask.Wait(2000)){throw 'ResponseTimeout'}
        $timer.Stop();$nativeMs=[math]::Round($timer.Elapsed.TotalMilliseconds,1)
        $nativeExit=[int]$proc.ExitCode
        $rawOutput=$outTask.Result
        if($nativeExit -ne 0){
            $failure=ConvertFrom-OPAFast1NativeFailure -ExitCode $nativeExit -Output $rawOutput -ExpectedNonce $nonce -HasStderr ($errTask.Result.Length -gt 0)
            $nativeStage=$failure.Stage;$nativeHr=$failure.HResult;$nativeCorrelated=$failure.Correlated
            throw $failure.Reason
        }
        if($errTask.Result.Length -gt 0){throw 'InvalidHelperOutput'}
        if($ProbeTransferPair){
            $pairResult=ConvertFrom-Fast2bPairReport -Output $rawOutput -Nonce $nonce;$bits=$pairResult.Bits;$nativeCorrelated=$true
        }elseif($CompareSelection){
            $parityResult=Compare-Fast1Parity -Snapshot $paritySession -Output $rawOutput -Nonce $nonce -Cutoff $cutoff -BatchSize $BatchSize -HistoryDirectory $HistoryDirectory -SourcePst $source -ProfileName $ProfileName -LiveLease $liveLease -SourceContext $ctx -TimeoutSeconds $TimeoutSeconds -PlanRoutes:$PlanRoutes -RequireStableRows:$RequireStableRows
            $bits=$parityResult.Bits;$folders=$parityResult.HierarchyRows;$nativeCorrelated=$true
        }else{
            if($rawOutput.Length -gt 256){throw 'InvalidHelperOutput'}
            $output=$rawOutput.TrimEnd([char]13,[char]10)
            if($output -cnotmatch ('^OPA-FAST1/3 '+$nonce+' MatchedStoreRoot (32|64) ([0-9]{1,6})$')){throw 'InvalidHelperResponse'}
            $bits=[int]$Matches[1];$folders=[int]$Matches[2];$nativeCorrelated=$true
        }
        if($folders -gt 100000){throw 'FolderLimit'}
        $after=Get-Context
        if($after.Pid -ne $ctx.Pid -or $after.Start -ne $ctx.Start -or $after.Store -ine $ctx.Store -or $after.Root -ine $ctx.Root -or $after.ProfileHex -cne $ctx.ProfileHex){throw 'ContextChanged'}
        if($ProbeTransferPair){
            $afterPair=Get-Fast2bPairContext -Context $after -SourcePst $source -DestinationPst $DestinationPst -DestinationFolderSegments $DestinationFolderSegments
            foreach($key in @('SourceFolder','DestinationStore','DestinationRoot','DestinationFolder')){if($afterPair.$key -ine $pairContext.$key){throw 'PairContextChanged'}}
            $status='PairKeysObserved';$reason='ReadOnlyPairIdentityAndKeys'
        }elseif($CompareSelection){$status=$parityResult.Status;$reason=$parityResult.Reason}else{$status='MatchedStoreRoot';$reason='ReadOnlyHierarchyObserved'}
    }finally{$binary.Dispose()}
}catch{
    $reason='DiscoveryFailed'
    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
    if($reason -ceq 'SafeSnapshotChanged' -and $null -eq $parityResult){$status='Inconclusive'}
}finally{
    if($null -ne $paritySession){try{Close-Fast1ParityContext $paritySession}catch{}}
    if($null -ne $proc){
        # Only this read-only helper, never Outlook or a Safe worker.
        try{if(-not $proc.HasExited){$proc.Kill();[void]$proc.WaitForExit(2000)}}catch{}
        $proc.Dispose()
    }
    Close-Fast6e1LiveLease $liveLease
}
$result=[pscustomobject]@{Schema='OPA.Fast1.Discovery.1';Status=$status;Reason=$reason;NativeLoaderMode='SystemMapi32Only';NativeLogonMode='ExplicitNonMessagingNewSession';NativeExitCode=$nativeExit;NativeStage=$nativeStage;NativeHResult=$nativeHr;NativeResponseCorrelated=$nativeCorrelated;NativeBits=$bits;HierarchyRows=$folders;NativeProfileMatched=($status -ceq 'MatchedStoreRoot' -or ($CompareSelection -and $status -cin @('RawSelectionMatched','NoRawCandidates','SelectionMismatch','Inconclusive') -and $nativeCorrelated -and $null -ne $parityResult));SharedSessionIdentityProven=$false;SelectionParityProven=$false;WriterPermit=$false;MoveInvocations=0;ProductionReady=$false}

if($CompareSelection){
    $result.Schema='OPA.Fast1.Parity.1'
    $result | Add-Member NoteProperty OlderThanMonths $OlderThanMonths
    $result | Add-Member NoteProperty BatchSize $BatchSize
    $result | Add-Member NoteProperty SafeFirstScanMs $safeMs
    $result | Add-Member NoteProperty NativeProcessMs $nativeMs
    if($null -ne $parityResult){
        foreach($prop in $parityResult.Stability.PSObject.Properties){$result | Add-Member NoteProperty $prop.Name $prop.Value}
        $result | Add-Member NoteProperty SafeSecondScanMs $parityResult.SafeSecondScanMs
        foreach($key in @('SafeFolders','SafeRows','NativeRows','SafeCandidates','NativeCandidates','SafeOnly','NativeOnly','DateMismatch','RouteMismatch','RankMismatch','ExceptionalNativeRows','FolderCountMismatch','SafeStable','RawSelectionParityProven','CutoffMismatch','DateToleranceSeconds','NativeUnadjustedDateMismatch','DateToleranceAccepted','DateDeltaMaxTicks','DateDeltaSubMillisecond','DateDeltaSubSecond','UnresolvedDateDeltaMaxTicks','UnadjustedRankMismatch','NearTieRankAccepted')){
            $result | Add-Member NoteProperty $key $parityResult.$key
        }
    }
    if($status -cne 'RawSelectionMatched' -and $null -ne $result.PSObject.Properties['RawSelectionParityProven']){$result.RawSelectionParityProven=$false}
    $result | Add-Member NoteProperty HistoryFilteredSelectionProven $false
    if($HistoryDirectory){
        $history=$null;if($null -ne $parityResult){$history=$parityResult.HistoryResult}
        $result | Add-Member NoteProperty HistoryStatus $(if($null -eq $history){'NotEvaluated'}else{$history.Status})
        if($null -ne $history){
            $result | Add-Member NoteProperty HistoryReason $history.Reason
            foreach($name in @('SnapshotUnchanged','CheckpointCount','SourceIndexCount','ExclusionCount','HeldCount','DeferredCount','ThreatCount','UnknownEntries','RetryEligibleLedgerIds','RetryCooldownLedgerIds','TerminalDeferredLedgerIds','HistoryProjectionStatus','ReferenceIndexMatches','HistoryIntersectionCount','RetryCandidates','SafeProjectedPhase','NativeProjectedPhase','SafeProjectedCandidates','NativeProjectedCandidates','SafeProjectedBatch','NativeProjectedBatch','HistorySafeOnly','HistoryNativeOnly','HistoryMetadataMismatch','HistoryRankMismatch','HistoryDateToleranceAccepted','HistoryNearTieRankAccepted','ProjectedSetsMatch')){
                $prop=$history.PSObject.Properties[$name];if($null -ne $prop){$result | Add-Member NoteProperty $name $prop.Value}
            }
        }
        $result | Add-Member NoteProperty HistoryProjectedParityProven ($status -ceq 'RawSelectionMatched' -and $null -ne $history -and $history.HistoryProjectionStatus -ceq 'Matched')
        $result | Add-Member NoteProperty FullProofReplayPerformed ($null -ne $history -and $null -ne $history.PSObject.Properties['ProofReplayStatus'] -and $history.ProofReplayStatus -cne 'NotEvaluated')
        $result | Add-Member NoteProperty SafeRetrySelectorReplayed $false
    }
}
if($ProbeTransferPair){
    $result.Schema='OPA.Fast2b.Pair.1'
    $result.NativeProfileMatched=($status -ceq 'PairKeysObserved' -and $nativeCorrelated)
    $result | Add-Member NoteProperty NativeProcessMs $nativeMs
    $result | Add-Member NoteProperty SourceDestinationIdentityObserved ($status -ceq 'PairKeysObserved')
    $result | Add-Member NoteProperty CrossStoreMoveCorrelationProven $false
    $result | Add-Member NoteProperty PlannedRouteVerified $false
    $result | Add-Member NoteProperty PersistentLegacyWriterFenceProven $false
    if($status -ceq 'PairKeysObserved'){foreach($prop in $pairResult.PSObject.Properties){if($prop.Name -cne 'Bits'){$result | Add-Member NoteProperty $prop.Name $prop.Value}}}
}
if($PlanRoutes -and $status -cin @('RawSelectionMatched','NoRawCandidates') -and $null -ne $parityResult -and $null -ne $parityResult.PSObject.Properties['RouteSummary']){
    $result | Add-Member NoteProperty RouteSummary $parityResult.RouteSummary
    $result | Add-Member NoteProperty RouteHistoryFiltered $true
    $result | Add-Member NoteProperty DestinationStates $parityResult.HistoryResult.DestinationStates
    $result | Add-Member NoteProperty AttachedFolderObservedGroups $parityResult.HistoryResult.AttachedFolderObservedGroups
    $result | Add-Member NoteProperty DestinationIdentityProven $false
}

$result.Schema='OPA.Fast6e1a.Pop3Preflight.1'
if($reason -ceq 'SafeSnapshotChanged' -and $null -eq $parityResult){$result | Add-Member NoteProperty SnapshotChange 'TableChangedDuringScan'}
if($null -ne $parityResult -and $null -ne $parityResult.HistoryResult){
    $h=$parityResult.HistoryResult
    foreach($name in @('ProofReplayStatus','RecordedProofReplayMatched','UnclassifiedEntries','ReplayedCheckpoints','ReplayFailedCheckpoints','RoutePlanStatus','RoutePlanReason','MetadataAllocation','HistorySnapshotDigest','SharedLeaseHeld','IndexedArchivePaths','NativePreclaimGroups','NativeReadyObserved')){
        $prop=$h.PSObject.Properties[$name];if($null -ne $prop){$result | Add-Member NoteProperty $name $prop.Value}
    }
}
if($null -eq $result.PSObject.Properties['RouteHistoryFiltered']){$result | Add-Member NoteProperty RouteHistoryFiltered $false}

$result | Add-Member NoteProperty RawSelectionStatus $status
$result | Add-Member NoteProperty SharedLeasesAcquired $sharedHeld
$result | Add-Member NoteProperty OriginalSafeHistoryRead ($null -ne $history -and $history.OriginalSafeHistoryRead)
$result | Add-Member NoteProperty PersistentLegacyWriterFenceProven $false
$result | Add-Member NoteProperty JournalWrites 0
if($result.RouteHistoryFiltered -and $null -ne $result.PSObject.Properties['RecordedProofReplayMatched'] -and $result.RecordedProofReplayMatched -and $result.SnapshotUnchanged){
    $result | Add-Member NoteProperty AllAllocatedRowsReady ($result.MetadataAllocation.Allocated -gt 0 -and $result.MetadataAllocation.Allocated -eq $result.NativeReadyObserved -and @($result.DestinationStates | Where-Object { $_.State -cne 'PreclaimMatched' }).Count -eq 0)
    $result | Add-Member NoteProperty HistoryStructuralStatus $result.HistoryStatus
    $result | Add-Member NoteProperty HistoryStructuralReason $result.HistoryReason
    $result.HistoryStatus=$result.ProofReplayStatus
    $result.HistoryReason=$result.RoutePlanReason
    # Only the ordinary read-only projection is proven. No legacy retry-selector or write guarantee.
    $result.HistoryFilteredSelectionProven=($result.HistoryProjectedParityProven -and $result.ProjectedSetsMatch -and $result.SafeProjectedPhase -ceq 'Ordinary' -and $result.NativeProjectedPhase -ceq 'Ordinary')
    $result.SelectionParityProven=($result.RawSelectionParityProven -and $result.HistoryFilteredSelectionProven)
    $result.Status='Pop3PreflightCompleted';$result.Reason='LiveHistoryAndReadOnlyRoutesValidated'
}elseif($status -cin @('RawSelectionMatched','NoRawCandidates')){
    $result.Status='Blocked';$result.Reason='LiveHistoryOrRouteAdmissionNotProven'
}
return $result
}

Invoke-Fast6e1aAttempts -MaxAttempts $MaxAttempts -DelaySeconds $RetryDelaySeconds -Operation { Invoke-Fast6e1aAttempt }
