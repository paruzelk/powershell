#requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$Writer)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6e2Live.ps1')
$passed=0
function Confirm-OPAFixture([bool]$Ok,[string]$Name){
    if(-not $Ok){throw "FAIL $Name"}
    Write-Host "PASS $Name"
    $script:passed++
}
function Assert-OPARejection([scriptblock]$Operation,[string]$Name){
    $rejected=$false
    try{[void](& $Operation)}catch{$rejected=$true}
    Confirm-OPAFixture $rejected $Name
}
foreach($file in @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*6e2*.ps1' -File)){
    $b=[IO.File]::ReadAllBytes($file.FullName)
    $tokens=$null;$errors=$null
    [void][Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    Confirm-OPAFixture ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$file.Name)
    Confirm-OPAFixture (@($errors).Count -eq 0) ('AST '+$file.Name)
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('OPA6e2-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$lease=$null;$guard=$null
try{
    $source=Join-Path $root 'demo.pst'
    [IO.File]::WriteAllText($source,'fixture')
    $dir=Join-Path $root 'OutlookPOP3Archive-Transactions'
    [void][IO.Directory]::CreateDirectory($dir)
    foreach($name in @(Get-Fast6e1LeaseNames)){[IO.File]::WriteAllText((Join-Path $dir $name),'original')}
    $lock=Join-Path $dir 'ARCH4.lease'
    $journal=Join-Path $dir 'FastHistory'
    $profileHex=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('Test POP3')).Replace('-','')
    $ctx=[pscustomobject]@{Pid=123;Start=[long]123456;Store='0101';Root='0102';ProfileHex=$profileHex;SourceFolder='0103';DestinationStore='0201';DestinationRoot='0202';DestinationFolder='0203'}
    $lease=Open-Fast6e1LiveLease $source
    $hash=Get-Fast6e1SnapshotHash (Get-Fast6e1HistorySnapshot $lease $source $dir)
    Assert-OPARejection {Enable-Fast6e2Fence $lease $ctx ('A'*64)} 'changed history cannot enroll'
    Confirm-OPAFixture (-not (Test-Path $journal)) 'no premature journal'
    $owner=Enable-Fast6e2Fence $lease $ctx $hash
    Confirm-OPAFixture ($owner.Record.HistoryDigest -ceq $hash) 'owner bound to Safe history'
    Confirm-OPAFixture ((Get-Fast6e1SnapshotHash (Get-Fast6e1HistorySnapshot $lease $source $dir)) -ceq $hash) 'Safe snapshot unchanged after transition'
    Close-Fast6e1LiveLease $lease
    Confirm-OPAFixture ([IO.File]::ReadAllText($lock) -ceq 'original') 'legacy lease bytes preserved'
    Assert-OPARejection {Open-Fast6e1LiveLease $source} 'legacy read-write admission denied after release'
    $lease=Open-Fast6e1LiveLease $source -Enrolled
    $again=Get-Fast6e2EnrolledOwner $lease $ctx
    Confirm-OPAFixture ($again.Hash -ceq $owner.Hash) 'reopen fenced owner'
    $foreign=$ctx.PSObject.Copy()
    $foreign.Root='FAFA'
    Assert-OPARejection {Assert-Fast6e2Owner $owner $lease $foreign} 'foreign root'
    $ledger=Read-Fast6e2Ledger $journal $owner
    Confirm-OPAFixture ($ledger.Sequence -eq 0 -and $null -eq $ledger.Pending) 'new ledger'
    $date=[datetime]'2026-05-03'
    $cut=[datetime]'2026-09-01'
    $item=[pscustomobject]@{EntryID='AA';SearchKey='BB';FolderId='0103';ArchiveDate=$date;DateFileTime=$date.ToFileTimeUtc();DateMode='R'}
    $group=[pscustomobject]@{Year=2026;Quarter='Q2';Part=1;SourceFolderId='0103';ArchivePst=(Join-Path $root 'demo.Archive-2026.pst');TargetSegments=@('2026','Q2','Inbox');Items=@($item)}
    $binding=[pscustomobject]@{State='FolderBound';StoreId='0201';RootId='0202';FolderId='0203';WriterPermit=$false}
    $record=New-Fast6e2Claim $group $ctx $binding $cut $owner $ledger
    $req=Convert-Fast6e2ClaimRequest $record $ctx
    $wire=Get-Fast6e2Wire $req
    $reply=Invoke-Fast5bNative $Writer '--validate-move' $wire 30
    Confirm-OPAFixture ($reply.ExitCode -eq 0 -and $reply.Output.Trim() -ceq ('OPA-FAST6E2/1 '+$record.Nonce+' Valid R 1')) 'native exact writer protocol'
    $reply=Invoke-Fast5bNative $Writer '--validate-move' $req.Request 30
    Confirm-OPAFixture ($reply.ExitCode -eq 2) 'observer wire refused'
    $bad=$record.PSObject.Copy()
    $bad.ArchivePst=$source
    Assert-OPARejection {Assert-Fast6e2Claim $bad $owner $owner.Hash 1} 'foreign archive path'
    $bad=$record.PSObject.Copy()
    $bad.WriterSha256='0'*64
    Assert-OPARejection {Assert-Fast6e2Claim $bad $owner $owner.Hash 1} 'wire digest mismatch'
    $paths=Get-Fast6d3GroupPaths $journal 1
    $arg=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes($paths.Guard)).Replace('-','')
    $mode='--validate-admission '+$arg
    $reply=Invoke-Fast5bNative $Writer $mode $wire 30
    Confirm-OPAFixture ($reply.ExitCode -eq 2) 'intent required by native'
    $claim=Write-Fast5Record $paths.Intent $record
    $reply=Invoke-Fast5bNative $Writer $mode $wire 30
    Confirm-OPAFixture ($reply.ExitCode -eq 0 -and $reply.Output.Trim() -ceq ('OPA-FAST6E2/1 '+$record.Nonce+' AdmissionChecked')) 'native tests owner intent and three exclusive leases'
    Confirm-OPAFixture (-not (Test-Path $paths.Guard)) 'admission validation cannot claim'
    $other=$wire.Replace($record.Nonce,('1'*32))
    $reply=Invoke-Fast5bNative $Writer $mode $other 30
    Confirm-OPAFixture ($reply.ExitCode -eq 2 -and $reply.Output -match 'Fast6e2Intent') 'unapproved request refused'
    $pending=Read-Fast6e2Ledger $journal $owner
    Confirm-OPAFixture ($pending.Pending.Claim.Hash -ceq $claim.Hash) 'recover after durable intent'
    $guard=Open-Fast6d3RecoveryGuard $paths.Guard
    Assert-OPARejection {Open-Fast6d3RecoveryGuard $paths.Guard} 'active writer excludes recovery'
    $guard.Dispose()
    $reply=Invoke-Fast5bNative $Writer ('--move '+$arg) $wire 30
    Confirm-OPAFixture ($reply.ExitCode -eq 2 -and $reply.Output -match 'GroupGuardClaim') 'late helper cannot replay a recovered group'
    $obs=ConvertFrom-Fast5Observation (('OPA-FAST2C/1 '+$record.Nonce+' Observed 0 0 1 1 0')+[char]10+'U') $record.Nonce @($item)
    Assert-OPARejection {Write-Fast6d3Receipt $paths $claim $null $obs} 'unknown must remain pending'
    $ret=Write-Fast5Record $paths.Return ([ordered]@{Schema='OPA.Fast6d3.Return.1';IntentHash=$claim.Hash;ProviderHResult=0;MoveInvocations=1})
    $pending=Read-Fast6e2Ledger $journal $owner
    Confirm-OPAFixture ($pending.Pending.Return.Hash -ceq $ret.Hash -and $pending.Moved -eq 0) 'return alone is not confirmation'
    $obs=ConvertFrom-Fast5Observation (('OPA-FAST2C/1 '+$record.Nonce+' Observed 1 0 0 0 1')+[char]10+'M CC') $record.Nonce @($item)
    $saved=Write-Fast6d3Receipt $paths $claim $ret $obs
    $ledger=Read-Fast6e2Ledger $journal $owner
    Confirm-OPAFixture ($ledger.PreviousHash -ceq $saved.Hash -and $ledger.Moved -eq 1 -and $null -eq $ledger.Pending) 'independent receipt settles intent'
    Assert-OPARejection {New-Fast6e2Claim $group $ctx $binding $cut $owner $ledger} 'duplicate claim blocked'
    $reply=Invoke-Fast5bNative $Writer $mode $wire 30
    Confirm-OPAFixture ($reply.ExitCode -eq 2 -and $reply.Output -match 'Fast6e2Settled') 'completed group denied by native'
    [IO.File]::WriteAllText((Join-Path $journal 'unknown'),'fixture')
    Assert-OPARejection {Read-Fast6e2Ledger $journal $owner} 'foreign ledger evidence'
    Close-Fast6e1LiveLease $lease
    $reply=Invoke-Fast5bNative $Writer $mode $wire 30
    Confirm-OPAFixture ($reply.ExitCode -eq 2 -and $reply.Output -match 'Fast6e2Unheld') 'native refuses unheld leases'
}finally{
    if($null -ne $guard){$guard.Dispose()}
    Close-Fast6e1LiveLease $lease
    Remove-Item -LiteralPath $root -Recurse -Force
}
Write-Host "FAST6e2 PASS: $passed synthetic checks, no Outlook or MAPI logon"
