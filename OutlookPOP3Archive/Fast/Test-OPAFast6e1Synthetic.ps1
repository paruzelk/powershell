#requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$Observer)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6e1Pop3.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$bad=$false;try{[void](& $Action)}catch{$bad=$true};Check $bad $Name}
foreach($name in @('Fast6e1Transport.ps1','Fast6e1Pop3.ps1','Test-OPAFast6e1LiveHistory.ps1','Fast6e1Parity.ps1','Invoke-OPAFast6e1Preflight.ps1','Test-OPAFast6e1Synthetic.ps1')){
    $path=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($path);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('Outlook Test')).Replace('-','')
$ctx=[pscustomobject]@{Pid=123;Start=[long]123456;Store='0101';Root='0102';ProfileHex=$profile;SourceFolder='0103';DestinationStore='0201';DestinationRoot='0202';DestinationFolder='0203'}
$binding=[pscustomobject]@{State='FolderBound';StoreId='0201';RootId='0202';FolderId='0203';WriterPermit=$false}
$date=[datetime]'2026-05-01';$cutoff=[datetime]'2026-10-01';$nonce=[guid]::NewGuid().ToString('N')
$item=[pscustomobject]@{EntryID='AA01';SearchKey='BB01';DateFileTime=$date.ToFileTimeUtc();ArchiveDate=$date;FolderId='0103';DateMode='R'}
$g=[pscustomobject]@{Year=2026;Quarter='Q2';SourceFolderId='0103';Items=@($item)}
$r=New-Fast6e1GroupRequest $g $ctx $binding $cutoff $nonce
Check ($r.Count -eq 1 -and $r.Request.StartsWith('OPA-FAST6E1/1') -and -not $r.WriterPermit) 'real profile exact read-only request'
$v=Invoke-Fast2cNative $Observer '--validate-move' $r.Request 30
Check ($v.ExitCode -eq 0 -and $v.Output.Trim() -ceq ('OPA-FAST6E1/1 '+$nonce+' Valid R 1')) 'native actual profile received request'
$item.DateMode='S';$r=New-Fast6e1GroupRequest $g $ctx $binding $cutoff $nonce
$v=Invoke-Fast2cNative $Observer '--validate-move' $r.Request 30
Check ($v.ExitCode -eq 0 -and $v.Output.Trim() -ceq ('OPA-FAST6E1/1 '+$nonce+' Valid S 1')) 'native actual profile sent request'
$v=Invoke-Fast2cNative $Observer '--validate-move' ("OPA-FAST6D2/1"+[char]10) 30
Check ($v.ExitCode -eq 2 -and $v.Output.Trim() -ceq 'OPA-FAST2C/1 - Blocked PilotProtocol 2147942487') 'old transport refused'
$pilotHex=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
$ctx.ProfileHex=$pilotHex
Reject {New-Fast6e1GroupRequest $g $ctx $binding $cutoff $nonce} 'isolated profile rejected by real-profile transport'
$lines=$r.Request.Split([char]10);$lines[6]=$pilotHex
$v=Invoke-Fast2cNative $Observer '--validate-move' ((@($lines[0..10]) -join [string][char]10)+[char]10) 30
Check ($v.ExitCode -eq 2 -and $v.Output.Trim() -ceq 'OPA-FAST2C/1 - Blocked Fast6e1Profile 2147942405') 'native isolated profile denied'
$ctx.ProfileHex='0000'
Reject {New-Fast6e1GroupRequest $g $ctx $binding $cutoff $nonce} 'invalid profile encoding'
$ctx.ProfileHex=$profile;$binding.RootId='0204'
Reject {New-Fast6e1GroupRequest $g $ctx $binding $cutoff $nonce} 'wrong target root denied'
$binding.RootId='0202'
$out=@(& $Observer --move)
Check ($LASTEXITCODE -eq 2 -and $out.Count -eq 1 -and $out[0] -ceq 'OPA-FAST2C/1 - Blocked Arguments 2147942405') 'real profile native observer cannot move'
$root=Join-Path ([IO.Path]::GetTempPath()) ('OPA-FAST6E1-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$lease=$null
try{
    $source=Join-Path $root 'test.pst';[IO.File]::WriteAllBytes($source,[byte[]]@(1,2,3))
    $dir=Join-Path $root 'OutlookPOP3Archive-Transactions';[void][IO.Directory]::CreateDirectory($dir)
    Reject {Open-Fast6e1LiveLease $source} 'missing original lease never created'
    Check (@(Get-ChildItem -LiteralPath $dir -Force).Count -eq 0) 'no writes on missing lease'
    foreach($name in @(Get-Fast6e1LeaseNames)){[IO.File]::WriteAllText((Join-Path $dir $name),'fixture')}
    [IO.File]::WriteAllText((Join-Path $dir 'DuplicateIndex.json'),'fixture')
    $lease=Open-Fast6e1LiveLease $source
    Reject {Open-Fast6e1LiveLease $source} 'exclusive actual lease names'
    $a=Get-Fast6e1HistorySnapshot $lease $source $dir
    Check ($a.Count -eq 4 -and $a['ARCH4.lease'] -ceq 'HeldLease') 'snapshot skips only held lease bytes'
    $b=Get-Fast6e1HistorySnapshot $lease $source $dir
    Check ((Test-Fast6e1SnapshotEqual $a $b) -and (Get-Fast6e1SnapshotHash $a) -ceq (Get-Fast6e1SnapshotHash $b)) 'unchanged snapshot hash'
    Reject {Get-Fast6e1HistorySnapshot $lease (Join-Path $root 'other.pst') $dir} 'foreign source rejected'
    [IO.File]::WriteAllText((Join-Path $dir 'DuplicateIndex.json'),'changed')
    $b=Get-Fast6e1HistorySnapshot $lease $source $dir
    Check (-not (Test-Fast6e1SnapshotEqual $a $b) -and (Get-Fast6e1SnapshotHash $a) -cne (Get-Fast6e1SnapshotHash $b)) 'changed authoritative history detected'
    $part=Join-Path $root 'test.Archive-2026.pst'
    $index=@{a=[pscustomobject]@{SourcePst=$source;ArchivePst=$part;ArchiveEntryId='AA01'};b=[pscustomobject]@{SourcePst='other';ArchivePst=$part;ArchiveEntryId='AA02'}}
    $map=Get-Fast6e1ArchiveProofMap $index $source
    Check ($map.Count -eq 1 -and $map[$part].Count -eq 1 -and $map[$part].Samples.Count -eq 1) 'archive proof only same source'
    Close-Fast6e1LiveLease $lease
    Reject {Get-Fast6e1HistorySnapshot $lease $source $dir} 'closed lease not accepted'
}finally{Close-Fast6e1LiveLease $lease;Remove-Item -LiteralPath $root -Recurse -Force}
$out=@(& $Observer --selftest-fast6d2)
Check ($LASTEXITCODE -eq 0 -and $out.Count -eq 1 -and $out[0] -ceq 'OPA-FAST6D2 DateModesAndExactGroup PASS') 'final native success'
Write-Host "FAST6e1 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
