#requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$Writer,[Parameter(Mandatory=$true)][string]$Observer)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6d2Transport.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast6d2Transport.ps1','Test-OPAFast6d2Synthetic.ps1')){
    $path=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($path);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
$context=[pscustomobject]@{Pid=123;Start=[long]123456;Store='0101';Root='0102';ProfileHex=$profile;SourceFolder='0103';DestinationStore='0201';DestinationRoot='0202';DestinationFolder='0203'}
$binding=[pscustomobject]@{State='FolderBound';StoreId='0201';RootId='0202';FolderId='0203';WriterPermit=$false}
$date=[datetime]'2026-05-01';$cutoff=[datetime]'2026-10-01'
$items=@(for($i=1;$i -le 500;$i++){[pscustomobject]@{EntryID=('AA{0:X4}' -f $i);SearchKey=('BB{0:X4}' -f $i);DateFileTime=$date.ToFileTimeUtc();ArchiveDate=$date;FolderId='0103';DateMode='R'}})
$group=[pscustomobject]@{Year=2026;Quarter='Q2';SourceFolderId='0103';Items=$items}
$nonce='0123456789abcdef0123456789abcdef'
$r=New-Fast6d2GroupRequest $group $context $binding $cutoff $nonce
Check ($r.Count -eq 500 -and -not $r.WriterPermit -and $r.DateMode -ceq 'R') '500 exact received items'
foreach($exe in @($Writer,$Observer)){
    $out=@(& $exe --selftest-fast6d2)
    Check ($LASTEXITCODE -eq 0 -and $out.Count -eq 1 -and $out[0] -ceq 'OPA-FAST6D2 DateModesAndExactGroup PASS') ('native date tags and observation '+[IO.Path]::GetFileName($exe))
    $v=Invoke-Fast2cNative $exe '--validate-move' $r.Request 30
    Check ($v.ExitCode -eq 0 -and $v.Output.Trim() -ceq "OPA-FAST6D2/1 $nonce Valid R 500") ('native received protocol '+[IO.Path]::GetFileName($exe))
}
foreach($item in $items){$item.DateMode='S'}
$s=New-Fast6d2GroupRequest $group $context $binding $cutoff $nonce
$v=Invoke-Fast2cNative $Writer '--validate-move' $s.Request 30
Check ($v.ExitCode -eq 0 -and $v.Output.Trim() -ceq "OPA-FAST6D2/1 $nonce Valid S 500" -and $r.RequestSha256 -cne $s.RequestSha256) 'sent protocol and distinct durable hash'
$v=Invoke-Fast2cNative $Observer '--validate-move' $s.Request 30
Check ($v.ExitCode -eq 0 -and $v.Output.Trim() -ceq "OPA-FAST6D2/1 $nonce Valid S 500") 'observer uses same sent mode'
# Negative parser cases send only the exact prefix consumed by the parser.
# Sending a full 500-item payload to a process that rejects its first line
# races pipe closure; this is not a test of the native rejection itself.
$v=Invoke-Fast2cNative $Writer '--validate-move' ("OPA-FAST2C/1"+[char]10) 30
Check ($v.ExitCode -eq 2 -and $v.Output.Trim() -ceq 'OPA-FAST2C/1 - Blocked PilotProtocol 2147942487') 'old protocol rejected'
$lines=$s.Request.Split([char]10);$lines[11]='X'
$v=Invoke-Fast2cNative $Writer '--validate-move' ((@($lines[0..11]) -join [string][char]10)+[char]10) 30
Check ($v.ExitCode -eq 2 -and $v.Output.Trim() -ceq 'OPA-FAST2C/1 - Blocked Fast6d2DateMode 2147942487') 'invalid native date mode rejected'
$lines=$s.Request.Split([char]10);$lines[6]=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('Outlook')).Replace('-','')
$v=Invoke-Fast2cNative $Writer '--validate-move' ((@($lines[0..10]) -join [string][char]10)+[char]10) 30
Check ($v.ExitCode -eq 2 -and $v.Output.Trim() -ceq 'OPA-FAST2C/1 - Blocked PilotProfile 2147942405') 'ordinary profile refused'
# Observer rejects --move before reading stdin; do not write to a closed pipe.
$out=@(& $Observer --move)
Check ($LASTEXITCODE -eq 2 -and $out.Count -eq 1 -and $out[0] -ceq 'OPA-FAST2C/1 - Blocked Arguments 2147942405') 'observer cannot write'
$items[0].DateMode='R'
Reject {New-Fast6d2GroupRequest $group $context $binding $cutoff $nonce} 'mixed date mode rejected'
$items[0].DateMode='S';$old=$items[0].SearchKey;$items[0].SearchKey=$items[1].SearchKey
Reject {New-Fast6d2GroupRequest $group $context $binding $cutoff $nonce} 'duplicate key rejected'
$items[0].SearchKey=$old
Reject {New-Fast6d2GroupRequest $group $context $binding ([datetime]'2026-04-01') $nonce} 'cutoff enforced'
$binding.FolderId='0204'
Reject {New-Fast6d2GroupRequest $group $context $binding $cutoff $nonce} 'wrong destination binding rejected'
$binding.FolderId='0203';$context.SourceFolder='0104'
Reject {New-Fast6d2GroupRequest $group $context $binding $cutoff $nonce} 'wrong source folder rejected'
$out=@(& $Observer --selftest-fast6d2)
Check ($LASTEXITCODE -eq 0 -and $out[0] -ceq 'OPA-FAST6D2 DateModesAndExactGroup PASS') 'final native success'
Write-Host "FAST6d2 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
