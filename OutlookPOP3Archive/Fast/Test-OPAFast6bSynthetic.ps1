#requires -Version 5.1
[CmdletBinding()]param([string]$SafeSourcePath)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6bOwnership.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast6bOwnership.ps1','Fast6bSafeGuard.ps1','Test-OPAFast6bSynthetic.ps1')){
    $p=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$dir=Join-Path ([IO.Path]::GetTempPath()) ('OPA-FAST6B-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
$lease=$null
try{
    $lease=Open-Fast6bFixtureLease $dir
    Check ((Get-Fast6bFixtureState $lease).State -ceq 'Unowned') 'unowned fixture'
    Assert-OPAIntegratedSafeAdmission -Directory $dir;Check $true 'integrated Safe unowned allowed'
    Reject {Open-Fast6bFixtureLease $dir} 'concurrent shared lease denied'
    $safe=Join-Path $dir 'ARCH4.pending'
    [IO.File]::WriteAllText($safe,'synthetic')
    Check ((Get-Fast6bFixtureState $lease).State -ceq 'SafePending') 'Safe pending takes ownership'
    Reject {New-Fast6bFixtureOwner $lease} 'Fast cannot claim Safe pending'
    [IO.File]::Delete($safe)
    $owner=New-Fast6bFixtureOwner $lease
    Check ((Get-Fast6bFixtureState $lease).State -ceq 'FastIdle') 'durable Fast owner'
    Reject {Assert-OPAIntegratedSafeAdmission -Directory $dir} 'integrated Safe denied even idle'
    Close-Fast6bFixtureLease $lease
    Reject {Get-Fast6bFixtureState $lease} 'closed lease denied'
    $lease=Open-Fast6bFixtureLease $dir
    Check ((Get-Fast6bFixtureState $lease).Owner.Hash -ceq $owner.Hash) 'owner survives lease release'
    $intent=New-Fast6bFixtureIntent $lease
    Check ((Get-Fast6bFixtureState $lease).State -ceq 'FastPending') 'durable intent'
    Close-Fast6bFixtureLease $lease
    # A new independent Windows PowerShell process reacquires the same lock files
    # and must see the original unresolved owner, not a new work opportunity.
    $child=Join-Path $PSScriptRoot 'Fast6bOwnership.ps1'
    $qchild=$child.Replace("'","''");$qdir=$dir.Replace("'","''")
    $command=". '$qchild'; "+'$ErrorActionPreference=''Stop''; $l=Open-Fast6bFixtureLease '+ "'$qdir'; "+'try{(Get-Fast6bFixtureState $l).State}finally{Close-Fast6bFixtureLease $l}'
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    $out=@(& (Join-Path $PSHOME 'powershell.exe') -NoProfile -NonInteractive -EncodedCommand $encoded)
    Check ($LASTEXITCODE -eq 0 -and $out.Count -eq 1 -and [string]$out[0] -ceq 'FastPending') 'fresh process sees pending'
    $lease=Open-Fast6bFixtureLease $dir
    Reject {New-Fast6bFixtureIntent $lease} 'blind repeat denied'
    Reject {Complete-Fast6bSyntheticRecovery $lease ('A'*64)} 'wrong recovery correlation denied'
    [IO.File]::WriteAllText($safe,'synthetic')
    Reject {Get-Fast6bFixtureState $lease} 'dual owners blocked'
    [IO.File]::Delete($safe)
    $receipt=Complete-Fast6bSyntheticRecovery $lease $intent.Hash
    Check ((Get-Fast6bFixtureState $lease).State -ceq 'FastSettled') 'correlated settlement'
    Reject {Assert-OPAIntegratedSafeAdmission -Directory $dir} 'Safe still denied after settlement'
    Reject {New-Fast6bFixtureIntent $lease} 'fixture does not authorize new intent'
    Close-Fast6bFixtureLease $lease;$lease=Open-Fast6bFixtureLease $dir
    Check ((Get-Fast6bFixtureState $lease).Receipt.Hash -ceq $receipt.Hash) 'settlement survives restart'
    $rp=Join-Path $dir 'Fast6b.receipt.json'
    [IO.File]::WriteAllText($rp,'{}')
    Reject {Get-Fast6bFixtureState $lease} 'malformed evidence blocked'
    Reject {Assert-OPAIntegratedSafeAdmission -Directory $dir} 'malformed evidence still fences Safe'
}finally{Close-Fast6bFixtureLease $lease;Remove-Item -LiteralPath $dir -Recurse -Force}
if($SafeSourcePath){
    $original=[IO.File]::ReadAllText($SafeSourcePath)
    $candidate=New-Fast6bSafeCandidateSource $original ''
    $tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseInput($candidate,[ref]$tok,[ref]$err)
    Check (@($err).Count -eq 0) 'integrated candidate AST'
    $line='        Assert-OPAIntegratedSafeAdmission -Directory $dir'+[char]10
    Check ($candidate.Replace($line,'') -ceq $original.Replace([string][char]13,'')) 'only guard insertion'
    Check ($candidate.IndexOf('$lease=[IO.FileStream]::new((Join-Path $dir ''ARCH4.lease'')') -lt $candidate.IndexOf($line) -and $candidate.IndexOf($line) -lt $candidate.IndexOf('$proc=Get-OPAARCH4OutlookProcess',$candidate.IndexOf($line))) 'guard inside original lease before work'
    Reject {New-Fast6bSafeCandidateSource 'changed' ''} 'changed original anchor blocked'
}
Write-Host "FAST6b PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
[pscustomobject]@{Schema='OPA.Fast6b.Synthetic.1';Status='SyntheticTestsPassed';Checks=$passed;PersistentFixtureOwnerProven=$true;IntegratedSafeGuardFixtureProven=$true;PersistentLegacyWriterFenceProven=$false;MoveInvocations=0;WriterPermit=$false;ProductionReady=$false}
