#requires -Version 5.1
[CmdletBinding()]param([Parameter(Mandatory=$true)][string]$HostHelper)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast5dHost.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast5dHost.ps1','Invoke-OPAFast5dDiagnostics.ps1','Tests/Test-Fast5d.ps1')){
    $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
$ctx=[pscustomobject]@{Pid=123;Start=456;Store='01';Root='02';ProfileHex=$profile;SourceFolder='03';DestinationStore='04';DestinationRoot='05';DestinationFolder='06'}
$tail=@(for($i=0;$i -lt 500;$i++){[pscustomobject]@{EntryId=('AA{0:X4}' -f $i);SearchKey=('BB{0:X4}' -f $i);DateFileTime=200+$i}})
$ledger=[pscustomobject]@{Prior=@{}}
foreach($item in $tail){$ledger.Prior[$item.SearchKey]=[pscustomobject]@{EntryId=$item.EntryId;SearchKey=$item.SearchKey;DateFileTime=$item.DateFileTime;Disposition='MovedObserved';ReturnKnown=$true;Attempts=1;RunId=('b'*32)}}
$empty=[pscustomobject]@{LowerFileTime=100;UpperFileTime=1000;Items=@()}
$intent=[pscustomobject]@{LowerFileTime=100;UpperFileTime=1000;Items=$tail}
$channel=Open-Fast5dChannel $HostHelper 15 -Fixture
try{
    Check ($channel.Count -eq 0 -and $channel.InitMs -eq 0) 'fixture startup no MAPI'
    $pidBefore=$channel.Process.Id
    $nonce='a'*32;$request=New-Fast5bTailRequest $empty $ctx 500 $nonce $ledger ('c'*32) $tail
    $r=Invoke-Fast5dRequest $channel $nonce Combined $request
    Check ($r.Output -ceq ('Fixture 500 500'+[char]10)) 'combined framed 500/500'
    $nonce='d'*32;$request=New-Fast5FilteredRequest $empty $ctx 500 $nonce $ledger ('c'*32)
    $r=Invoke-Fast5dRequest $channel $nonce PlanOnly $request
    Check ($r.Output -ceq ('Fixture 0 500'+[char]10)) 'second frame same host'
    $nonce='e'*32;$request=New-Fast5Request $intent $ctx 500 $nonce
    $r=Invoke-Fast5dRequest $channel $nonce ObserveOnly $request
    Check ($r.Output -ceq ('Fixture 500 0'+[char]10) -and $channel.Process.Id -eq $pidBefore) 'third frame same process'
    Reject {Invoke-Fast5dRequest $channel $nonce ObserveOnly $request} 'duplicate nonce rejected'
    Reject {Invoke-Fast5dRequest $channel ('f'*32) Move $request} 'controller disallows Move'
    $shutdown=Stop-Fast5dChannel $channel
    Check ($shutdown.Requests -eq 3 -and $shutdown.SessionOpens -eq 0 -and $shutdown.MapiInitializations -eq 0 -and $shutdown.MapiUninitializations -eq 0 -and $channel.Closed) 'correlated normal fixture shutdown'
}finally{Close-Fast5dChannel $channel}
$channel=Open-Fast5dChannel $HostHelper 15 -Fixture
try{
    $nonce='a'*32;$request=New-Fast5Request $intent $ctx 500 $nonce
    [void](Invoke-Fast5dRequest $channel $nonce ObserveOnly $request)
    $ctx.Pid=124
    $nonce='b'*32;$request=New-Fast5Request $intent $ctx 500 $nonce
    Reject {Invoke-Fast5dRequest $channel $nonce ObserveOnly $request} 'changed native scope rejected'
    Check $channel.Poisoned 'failed response poisons channel'
}finally{Close-Fast5dChannel $channel}
$ctx.Pid=123
$channel=Open-Fast5dChannel $HostHelper 15 -Fixture
try{
    $request=New-Fast5Request $intent $ctx 500 ('a'*32)
    Reject {Invoke-Fast5dRequest $channel ('b'*32) ObserveOnly $request} 'native embedded nonce mismatch'
}finally{Close-Fast5dChannel $channel}
$channel=Open-Fast5dChannel $HostHelper 15 -Fixture
try{
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $bad='OPA-FAST5D/1 '+('a'*32)+' Move 0'+[char]10
    $bytes=[Text.Encoding]::ASCII.GetBytes($bad)
    # Deliberately bypass the mode guard, but use the same bounded pipe transport.
    $task=$channel.Process.StandardInput.BaseStream.WriteAsync($bytes,0,$bytes.Length)
    Wait-Fast5dTask $task $watch $channel.TimeoutSeconds
    $task=$channel.Process.StandardInput.BaseStream.FlushAsync()
    Wait-Fast5dTask $task $watch $channel.TimeoutSeconds
    $header=Read-Fast5dHeader $channel $watch
    Check ($header -cmatch ('^OPA-FAST5D/1 '+$channel.Token+' Blocked HostModeOrLength ')) 'native disallows writer frame'
}finally{Close-Fast5dChannel $channel}
$channel=Open-Fast5dChannel $HostHelper 15 -Fixture
try{
    for($i=1;$i -le 15;$i++){
        $nonce=('{0:x32}' -f $i);$request=New-Fast5Request $intent $ctx 500 $nonce
        [void](Invoke-Fast5dRequest $channel $nonce ObserveOnly $request)
    }
    Reject {Invoke-Fast5dRequest $channel ('f'*32) ObserveOnly $request} 'controller cap fifteen'
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $nonce='f'*32;$short=[pscustomobject]@{LowerFileTime=100;UpperFileTime=1000;Items=@($tail[0])}
    $request=New-Fast5Request $short $ctx 1 $nonce
    Send-Fast5dFrame $channel $nonce ObserveOnly $request $watch
    $header=Read-Fast5dHeader $channel $watch
    Check ($header -cmatch ('^OPA-FAST5D/1 '+$channel.Token+' Blocked HostRequestLimitOrNonce ')) 'native cap fifteen'
}finally{Close-Fast5dChannel $channel}
Write-Host "FAST5d PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
