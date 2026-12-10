#requires -Version 5.1
[CmdletBinding()]param([Parameter(Mandatory=$true)][string]$WriterHelper)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast3bLedger.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
$base=Join-Path $env:TEMP ('OPA-Fast3b-Test-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($base)
try{
    foreach($name in @('Fast3bLedger.ps1','Invoke-OPAFast3bContinuation.ps1','Tests/Test-Fast3b.ps1')){
        $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
        [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
        Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
        Check (@($err).Count -eq 0) ('AST '+$name)
    }
    $r=Invoke-Fast2cNative $WriterHelper '--selftest' '' 15
    Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq 'OPA-FAST2C/1 SelfTest 6') 'nonempty destination selection and collision rejection'
    $nativeGuard=Join-Path $base 'native.started'
    $arg=Get-Fast3bGuardArgument $nativeGuard
    $r=Invoke-Fast2cNative $WriterHelper ("--test-guard "+$arg) '' 15
    Check ($r.ExitCode -eq 0 -and (Test-Path -LiteralPath $nativeGuard)) 'native exclusive durable claim'
    $r=Invoke-Fast2cNative $WriterHelper ("--test-guard "+$arg) '' 15
    Check ($r.ExitCode -ne 0) 'native duplicate claim rejected'
    $late=Join-Path $base 'late.started'
    $h=Open-Fast3bRecoveryGuard $late
    try{
        $r=Invoke-Fast2cNative $WriterHelper ("--test-guard "+(Get-Fast3bGuardArgument $late)) '' 15
        Check ($r.ExitCode -ne 0) 'recovery fences delayed native claim'
        Reject {$x=Open-Fast3bRecoveryGuard $late;$x.Dispose()} 'active guard cannot be opened by recovery'
    }finally{$h.Dispose()}
    $r=Invoke-Fast2cNative $WriterHelper ("--test-guard "+(Get-Fast3bGuardArgument $late)) '' 15
    Check ($r.ExitCode -ne 0) 'released recovery guard remains durable fence'
    $dir=Join-Path $base 'Fast3b';[void][IO.Directory]::CreateDirectory($dir)
    $dir=Get-Fast2cLocalPath $dir $true
    $nonce='a'*32;$profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
    $ctx=[pscustomobject][ordered]@{Pid=123;Start=456;Store='01';Root='02';ProfileHex=$profile;SourceFolder='03';DestinationStore='04';DestinationRoot='05';DestinationFolder='06'}
    $initial=@([pscustomobject]@{EntryId='AA';SearchKey='11';DateFileTime=110})
    $obs=ConvertFrom-Fast2cObservation ("OPA-FAST2C/1 $nonce Observed 1 0 0 5 1"+[char]10+'M CC') $nonce $initial
    $state=[pscustomobject]@{Intent=[pscustomobject]@{Nonce=$nonce;Context=$ctx;LowerFileTime=100;UpperFileTime=200;Items=$initial};Planned=1;OutcomePresent=$true;RecordedObservation=$obs}
    $hashes=@{};foreach($n in @('backup','owner','intent','return','outcome')){$hashes[$n]='A'*64}
    $snapshot=[pscustomobject]@{Hashes=$hashes}
    $seed=Write-Fast3bRecord (Join-Path $dir 'Seed.json') ([ordered]@{Schema='OPA.Fast3b.Seed.1';OriginalNonce=$nonce;OriginalHashes=$hashes;Observation=$obs})
    $ledger=Get-Fast3bLedger $dir $snapshot $state
    Check ($ledger.Completed -eq 0 -and $ledger.DestinationRows -eq 1 -and $ledger.Keys.ContainsKey('11')) 'seed binds original accepted claim'
    $items=@([pscustomobject]@{EntryId='BB';SearchKey='22';DateFileTime=120})
    $claim=[pscustomobject]@{Schema='OPA.Fast3b.Intent.1';Sequence=1;PreviousHash=$seed.Hash;Nonce=('b'*32);Context=$ctx;LowerFileTime=100;UpperFileTime=200;Limit=10;Items=$items;RequestSha256=''}
    $req=New-Fast3aRequest -Intent $claim -Context $ctx -Limit 10 -Nonce $claim.Nonce
    $claim.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($req))
    $intent=Write-Fast3bRecord (Get-Fast3bPath $dir 1 'intent') $claim
    $ledger=Get-Fast3bLedger $dir $snapshot $state
    Check ($null -ne $ledger.Pending -and $null -eq $ledger.Returned -and $ledger.Completed -eq 0) 'intent-only replay'
    $h=Open-Fast3bRecoveryGuard (Get-Fast3bPath $dir 1 'started');$h.Dispose()
    $live=ConvertFrom-Fast2cObservation ("OPA-FAST2C/1 "+$claim.Nonce+" Observed 1 0 0 4 2"+[char]10+'M DD') $claim.Nonce $items
    $receipt=Write-Fast3bRecord (Get-Fast3bPath $dir 1 'receipt') (New-Fast3bReceipt $intent $null $live 'Recovery')
    $ledger=Get-Fast3bLedger $dir $snapshot $state
    Check ($ledger.Completed -eq 1 -and $ledger.Moved -eq 1 -and $null -eq $ledger.Pending -and $ledger.PreviousHash -ceq $receipt.Hash -and $ledger.Keys.ContainsKey('22')) 'recovered claim advances hash chain'
    Check ($null -eq $receipt.Record.ProviderHResult -and $null -eq $receipt.Record.HistoricalMoveInvocations) 'no invented native return'
    Reject {Write-Fast3bRecord (Get-Fast3bPath $dir 1 'receipt') @{Invalid=$true}} 'receipt cannot overwrite'
    $claim.Sequence=2;$claim.PreviousHash=$receipt.Hash;$claim.Nonce='c'*32
    $claim.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes((New-Fast3aRequest -Intent $claim -Context $ctx -Limit 10 -Nonce $claim.Nonce)))
    Reject {Assert-Fast3bGroupIntent $claim $state 2 $receipt.Hash $ledger.Keys} 'replayed prior search key rejected'
    $claim.Items=@([pscustomobject]@{EntryId='EE';SearchKey='33';DateFileTime=130})
    $claim.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes((New-Fast3aRequest -Intent $claim -Context $ctx -Limit 10 -Nonce $claim.Nonce)))
    $intent2=Write-Fast3bRecord (Get-Fast3bPath $dir 2 'intent') $claim
    $h=Open-Fast3bRecoveryGuard (Get-Fast3bPath $dir 2 'started');$h.Dispose()
    $ret=Write-Fast3bRecord (Get-Fast3bPath $dir 2 'return') ([ordered]@{Schema='OPA.Fast3b.Return.1';Sequence=2;Nonce=$claim.Nonce;IntentHash=$intent2.Hash;ProviderHResult=0;MoveInvocations=1})
    $ledger=Get-Fast3bLedger $dir $snapshot $state
    Check ($ledger.Completed -eq 1 -and $ledger.Pending.Record.Sequence -eq 2 -and $ledger.Returned.Record.MoveInvocations -eq 1) 'return without receipt replay'
    $partial=ConvertFrom-Fast2cObservation ("OPA-FAST2C/1 "+$claim.Nonce+" Observed 0 1 0 4 2"+[char]10+'N') $claim.Nonce @($claim.Items)
    [void](Write-Fast3bRecord (Get-Fast3bPath $dir 2 'receipt') (New-Fast3bReceipt $intent2 $ret $partial 'Normal'))
    $ledger=Get-Fast3bLedger $dir $snapshot $state
    Check ($ledger.Terminal -and $ledger.Completed -eq 2 -and $ledger.Moved -eq 1) 'partial receipt stops further group authorization'
    $hashes['backup']='B'*64
    Reject {Get-Fast3bLedger $dir $snapshot $state} 'original evidence digest mismatch rejected'
    $hashes['backup']='A'*64
    [IO.File]::WriteAllText((Get-Fast3bPath $dir 4 'intent'),'{')
    Reject {Get-Fast3bLedger $dir $snapshot $state} 'gap or orphan rejected'
    Write-Host "FAST3b PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
}finally{Remove-Item -LiteralPath $base -Recurse -Force}
