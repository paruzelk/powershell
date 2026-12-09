#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SourcePst,
    [Parameter(Mandatory=$true)][string]$ProfileName,
    [Parameter(Mandatory=$true)][string]$HelperPath,
    [Parameter(Mandatory=$true)][ValidatePattern('^[a-fA-F0-9]{64}$')][string]$HelperSha256,
    [Parameter(Mandatory=$true)][switch]$ConfirmTestDiscovery,
    [ValidateRange(5,120)][int]$TimeoutSeconds=45
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Only fixed protocol metadata can leave the controller. Never echo helper streams,
# nonce, account, path, store/folder IDs or provider exception messages.
function ConvertFrom-OPAFast1NativeFailure {
    param([int]$ExitCode,[string]$Output,[string]$ExpectedNonce,[bool]$HasStderr)
    $r=[pscustomobject]@{Reason='NativeProbeBlocked';Stage=$null;HResult=$null;Correlated=$false}
    if($HasStderr -or $Output.Length -gt 256 -or $ExpectedNonce -cnotmatch '^[0-9a-f]{32}[string]$Path,[string]$Extension) {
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
        if([string]$ns.CurrentProfileName -ine $ProfileName){throw 'ProfileMismatch'}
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
        if($same.Count -ne 1 -or $same[0].Id -ne $pidValue -or $same[0].StartTime.ToUniversalTime().ToFileTimeUtc() -ne $start -or [string]$ns.CurrentProfileName -ine $ProfileName){throw 'ContextChanged'}
        [pscustomobject]@{Pid=$pidValue;Start=$start;Store=$sid;Root=$rid}
    }finally{Release-Com $accounts;Release-Com $ns;Release-Com $app}
}
$status='Blocked';$reason='Input';$folders=0;$bits=0;$proc=$null;$outTask=$null;$errTask=$null
$nativeExit=$null;$nativeStage=$null;$nativeHr=$null;$nativeCorrelated=$false
try{
    if(-not $ConfirmTestDiscovery -or -not $ProfileName.Trim()){throw 'ExplicitTestDiscoveryRequired'}
    $source=Assert-LocalFile $SourcePst '.pst'
    $exe=Assert-LocalFile $HelperPath '.exe'
    # Hold the exact executable read-only without write/delete sharing through launch and completion.
    $binary=[IO.FileStream]::new($exe,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($binary)).Replace('-','')}finally{$sha.Dispose()}
        if($digest -ine $HelperSha256){throw 'HelperHashMismatch'}
        $ctx=Get-Context
        $nonce=[guid]::NewGuid().ToString('N')
        $request=(@('OPA-FAST1/1',$nonce,[string]$ctx.Pid,[string]$ctx.Start,$ctx.Store,$ctx.Root) -join [string][char]10)+[char]10
        $psi=[Diagnostics.ProcessStartInfo]::new()
        $psi.FileName=$exe;$psi.Arguments='--probe';$psi.WorkingDirectory=[IO.Path]::GetDirectoryName($exe)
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
        $nativeExit=[int]$proc.ExitCode
        $rawOutput=$outTask.Result
        if($nativeExit -ne 0){
            $failure=ConvertFrom-OPAFast1NativeFailure -ExitCode $nativeExit -Output $rawOutput -ExpectedNonce $nonce -HasStderr ($errTask.Result.Length -gt 0)
            $nativeStage=$failure.Stage;$nativeHr=$failure.HResult;$nativeCorrelated=$failure.Correlated
            throw $failure.Reason
        }
        if($rawOutput.Length -gt 256 -or $errTask.Result.Length -gt 0){throw 'InvalidHelperOutput'}
        $output=$rawOutput.TrimEnd([char]13,[char]10)
        if($output -cnotmatch ('^OPA-FAST1/1 '+$nonce+' MatchedStoreRoot (32|64) ([0-9]{1,6})$')){throw 'InvalidHelperResponse'}
        $bits=[int]$Matches[1];$folders=[int]$Matches[2];$nativeCorrelated=$true
        if($folders -gt 100000){throw 'FolderLimit'}
        $after=Get-Context
        if($after.Pid -ne $ctx.Pid -or $after.Start -ne $ctx.Start -or $after.Store -ine $ctx.Store -or $after.Root -ine $ctx.Root){throw 'ContextChanged'}
        $status='MatchedStoreRoot';$reason='ReadOnlyHierarchyObserved'
    }finally{$binary.Dispose()}
}catch{
    $reason='DiscoveryFailed'
    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
}finally{
    if($null -ne $proc){
        # Only this read-only helper, never Outlook or a Safe worker.
        try{if(-not $proc.HasExited){$proc.Kill();[void]$proc.WaitForExit(2000)}}catch{}
        $proc.Dispose()
    }
}
[pscustomobject]@{Schema='OPA.Fast1.Discovery.1';Status=$status;Reason=$reason;NativeExitCode=$nativeExit;NativeStage=$nativeStage;NativeHResult=$nativeHr;NativeResponseCorrelated=$nativeCorrelated;NativeBits=$bits;HierarchyRows=$folders;SharedSessionIdentityProven=$false;SelectionParityProven=$false;WriterPermit=$false;MoveInvocations=0;ProductionReady=$false}
){
        $r.Reason='InvalidHelperOutput';return $r
    }
    $line=$Output.TrimEnd([char]13,[char]10)
    if($ExitCode -eq 3 -and $line -ceq 'OPA-FAST1/1 - Blocked Unexpected 0'){
        $r.Stage='Unexpected';return $r
    }
    if($ExitCode -ne 2){$r.Reason='NativeExitWithoutProtocol';return $r}
    if($line -cnotmatch '^OPA-FAST1/1 ([0-9a-f]{32}|-) Blocked ([A-Za-z][A-Za-z0-9]{0,31}) ([0-9]{1,10})[string]$Path,[string]$Extension) {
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
        if([string]$ns.CurrentProfileName -ine $ProfileName){throw 'ProfileMismatch'}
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
        if($same.Count -ne 1 -or $same[0].Id -ne $pidValue -or $same[0].StartTime.ToUniversalTime().ToFileTimeUtc() -ne $start -or [string]$ns.CurrentProfileName -ine $ProfileName){throw 'ContextChanged'}
        [pscustomobject]@{Pid=$pidValue;Start=$start;Store=$sid;Root=$rid}
    }finally{Release-Com $accounts;Release-Com $ns;Release-Com $app}
}
$status='Blocked';$reason='Input';$folders=0;$bits=0;$proc=$null;$outTask=$null;$errTask=$null
try{
    if(-not $ConfirmTestDiscovery -or -not $ProfileName.Trim()){throw 'ExplicitTestDiscoveryRequired'}
    $source=Assert-LocalFile $SourcePst '.pst'
    $exe=Assert-LocalFile $HelperPath '.exe'
    # Hold the exact executable read-only without write/delete sharing through launch and completion.
    $binary=[IO.FileStream]::new($exe,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($binary)).Replace('-','')}finally{$sha.Dispose()}
        if($digest -ine $HelperSha256){throw 'HelperHashMismatch'}
        $ctx=Get-Context
        $nonce=[guid]::NewGuid().ToString('N')
        $request=(@('OPA-FAST1/1',$nonce,[string]$ctx.Pid,[string]$ctx.Start,$ctx.Store,$ctx.Root) -join [string][char]10)+[char]10
        $psi=[Diagnostics.ProcessStartInfo]::new()
        $psi.FileName=$exe;$psi.Arguments='--probe';$psi.WorkingDirectory=[IO.Path]::GetDirectoryName($exe)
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
        $output=$outTask.Result.TrimEnd([char]13,[char]10)
        if($output.Length -gt 256 -or $errTask.Result.Length -gt 0){throw 'InvalidHelperOutput'}
        if($proc.ExitCode -ne 0){throw 'NativeProbeBlocked'}
        if($output -cnotmatch ('^OPA-FAST1/1 '+$nonce+' MatchedStoreRoot (32|64) ([0-9]{1,6})$')){throw 'InvalidHelperResponse'}
        $bits=[int]$Matches[1];$folders=[int]$Matches[2]
        if($folders -gt 100000){throw 'FolderLimit'}
        $after=Get-Context
        if($after.Pid -ne $ctx.Pid -or $after.Start -ne $ctx.Start -or $after.Store -ine $ctx.Store -or $after.Root -ine $ctx.Root){throw 'ContextChanged'}
        $status='MatchedStoreRoot';$reason='ReadOnlyHierarchyObserved'
    }finally{$binary.Dispose()}
}catch{
    $reason='DiscoveryFailed'
    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
}finally{
    if($null -ne $proc){
        # Only this read-only helper, never Outlook or a Safe worker.
        try{if(-not $proc.HasExited){$proc.Kill();[void]$proc.WaitForExit(2000)}}catch{}
        $proc.Dispose()
    }
}
[pscustomobject]@{Schema='OPA.Fast1.Discovery.1';Status=$status;Reason=$reason;NativeBits=$bits;HierarchyRows=$folders;SharedSessionIdentityProven=$false;SelectionParityProven=$false;WriterPermit=$false;MoveInvocations=0;ProductionReady=$false}
){
        $r.Reason='InvalidHelperFailureResponse';return $r
    }
    $responseNonce=$Matches[1];$stage=$Matches[2];$hrText=$Matches[3]
    $early=@('Arguments','InputMode','Protocol','Version','Nonce','Number','Process','Hex','TrailingInput')
    $late=@('ProcessIdentity','ProcessImage','ProcessOwner','Token','ProcessSession','ProcessStartMismatch','ProcessQuery','BitnessMismatch','Initialize','SharedLogon','Session','StoresTable','StoreColumns','StoreRows','StoreLimit','StoreRow','EntryId','CompareStore','StoreNotUnique','OpenStore','RootProperty','RootId','CompareRoot','RootMismatch','OpenRoot','RootType','Hierarchy','FolderColumns','FolderRows','FolderLimit','FolderRow')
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
        if([string]$ns.CurrentProfileName -ine $ProfileName){throw 'ProfileMismatch'}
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
        if($same.Count -ne 1 -or $same[0].Id -ne $pidValue -or $same[0].StartTime.ToUniversalTime().ToFileTimeUtc() -ne $start -or [string]$ns.CurrentProfileName -ine $ProfileName){throw 'ContextChanged'}
        [pscustomobject]@{Pid=$pidValue;Start=$start;Store=$sid;Root=$rid}
    }finally{Release-Com $accounts;Release-Com $ns;Release-Com $app}
}
$status='Blocked';$reason='Input';$folders=0;$bits=0;$proc=$null;$outTask=$null;$errTask=$null
try{
    if(-not $ConfirmTestDiscovery -or -not $ProfileName.Trim()){throw 'ExplicitTestDiscoveryRequired'}
    $source=Assert-LocalFile $SourcePst '.pst'
    $exe=Assert-LocalFile $HelperPath '.exe'
    # Hold the exact executable read-only without write/delete sharing through launch and completion.
    $binary=[IO.FileStream]::new($exe,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($binary)).Replace('-','')}finally{$sha.Dispose()}
        if($digest -ine $HelperSha256){throw 'HelperHashMismatch'}
        $ctx=Get-Context
        $nonce=[guid]::NewGuid().ToString('N')
        $request=(@('OPA-FAST1/1',$nonce,[string]$ctx.Pid,[string]$ctx.Start,$ctx.Store,$ctx.Root) -join [string][char]10)+[char]10
        $psi=[Diagnostics.ProcessStartInfo]::new()
        $psi.FileName=$exe;$psi.Arguments='--probe';$psi.WorkingDirectory=[IO.Path]::GetDirectoryName($exe)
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
        $output=$outTask.Result.TrimEnd([char]13,[char]10)
        if($output.Length -gt 256 -or $errTask.Result.Length -gt 0){throw 'InvalidHelperOutput'}
        if($proc.ExitCode -ne 0){throw 'NativeProbeBlocked'}
        if($output -cnotmatch ('^OPA-FAST1/1 '+$nonce+' MatchedStoreRoot (32|64) ([0-9]{1,6})$')){throw 'InvalidHelperResponse'}
        $bits=[int]$Matches[1];$folders=[int]$Matches[2]
        if($folders -gt 100000){throw 'FolderLimit'}
        $after=Get-Context
        if($after.Pid -ne $ctx.Pid -or $after.Start -ne $ctx.Start -or $after.Store -ine $ctx.Store -or $after.Root -ine $ctx.Root){throw 'ContextChanged'}
        $status='MatchedStoreRoot';$reason='ReadOnlyHierarchyObserved'
    }finally{$binary.Dispose()}
}catch{
    $reason='DiscoveryFailed'
    if($_.Exception.Message -cmatch '^[A-Za-z][A-Za-z0-9]{0,63}$'){$reason=$_.Exception.Message}
}finally{
    if($null -ne $proc){
        # Only this read-only helper, never Outlook or a Safe worker.
        try{if(-not $proc.HasExited){$proc.Kill();[void]$proc.WaitForExit(2000)}}catch{}
        $proc.Dispose()
    }
}
[pscustomobject]@{Schema='OPA.Fast1.Discovery.1';Status=$status;Reason=$reason;NativeBits=$bits;HierarchyRows=$folders;SharedSessionIdentityProven=$false;SelectionParityProven=$false;WriterPermit=$false;MoveInvocations=0;ProductionReady=$false}
