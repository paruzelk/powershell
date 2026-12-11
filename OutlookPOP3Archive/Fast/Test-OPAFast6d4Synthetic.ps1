#requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$HostExe)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6d4Performance.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$bad=$false;try{[void](& $Action)}catch{$bad=$true};Check $bad $Name}
foreach($name in @('Fast6d4Performance.ps1','Invoke-OPAFast6d4Pilot.ps1','Test-OPAFast6d4Synthetic.ps1')){
    $path=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($path);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
function New-Request([string]$Mode,[string]$SourceFolder,[string]$DestStore,[string]$DestRoot,[string]$DestFolder,[int]$Year,[string]$SourceStore='0101'){
    $profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
    $ctx=[pscustomobject]@{Pid=123;Start=[long]123456;Store=$SourceStore;Root='0102';ProfileHex=$profile;SourceFolder=$SourceFolder;DestinationStore=$DestStore;DestinationRoot=$DestRoot;DestinationFolder=$DestFolder}
    $binding=[pscustomobject]@{State='FolderBound';StoreId=$DestStore;RootId=$DestRoot;FolderId=$DestFolder;WriterPermit=$false}
    $date=[datetime]::new($Year,5,1)
    $items=@([pscustomobject]@{EntryID='AA01';SearchKey='BB01';DateFileTime=$date.ToFileTimeUtc();ArchiveDate=$date;FolderId=$SourceFolder;DateMode=$Mode})
    $g=[pscustomobject]@{Year=$Year;Quarter='Q2';SourceFolderId=$SourceFolder;Items=$items}
    $nonce=[guid]::NewGuid().ToString('N')
    $r=New-Fast6d2GroupRequest $g $ctx $binding ([datetime]'2026-10-01') $nonce
    [pscustomobject]@{Nonce=$nonce;Request=$r.Request}
}
$ch=$null
try{
    $ch=Open-Fast5dChannel $HostExe 30 -Fixture
    $r=New-Request R '0103' '0201' '0202' '0203' 2026
    $v=Invoke-Fast5dRequest $ch $r.Nonce ObserveOnly $r.Request
    Check ($v.Output -ceq ("Fixture 1 R"+[char]10)) 'received fixture'
    $r=New-Request S '0104' '0301' '0302' '0303' 2025
    $v=Invoke-Fast5dRequest $ch $r.Nonce ObserveOnly $r.Request
    Check ($v.Output -ceq ("Fixture 1 S"+[char]10)) 'different folder store quarter and sent mode in same host'
    Reject {Invoke-Fast5dRequest $ch $r.Nonce ObserveOnly $r.Request} 'duplicate nonce rejected'
    for($i=0;$i -lt 13;$i++){
        $r=New-Request R '0103' '0201' '0202' '0203' 2026
        $null=Invoke-Fast5dRequest $ch $r.Nonce ObserveOnly $r.Request
    }
    Check ($ch.Count -eq 15) 'bounded host requests'
    $r=New-Request R '0103' '0201' '0202' '0203' 2026
    Reject {Invoke-Fast5dRequest $ch $r.Nonce ObserveOnly $r.Request} 'request limit enforced'
    $stop=Stop-Fast5dChannel $ch
    Check ($stop.Requests -eq 15 -and $stop.SessionOpens -eq 0) 'normal fixture shutdown'
}finally{Close-Fast5dChannel $ch}
$ch=$null
try{
    $ch=Open-Fast5dChannel $HostExe 30 -Fixture
    $r=New-Request R '0103' '0201' '0202' '0203' 2026
    $null=Invoke-Fast5dRequest $ch $r.Nonce ObserveOnly $r.Request
    $r=New-Request R '0103' '0201' '0202' '0203' 2026 '0401'
    Reject {Invoke-Fast5dRequest $ch $r.Nonce ObserveOnly $r.Request} 'source scope change rejected'
    Check $ch.Poisoned 'failed channel poisoned'
}finally{Close-Fast5dChannel $ch}
$ch=$null
try{
    $ch=Open-Fast5dChannel $HostExe 30 -Fixture
    $r=New-Request R '0103' '0201' '0202' '0203' 2026
    Reject {Invoke-Fast5dRequest $ch $r.Nonce Combined $r.Request} 'host only accepts observations'
}finally{Close-Fast5dChannel $ch}
$m=New-Fast6d4Metrics;$m.WriterMs=12.3456;$m.HostRequests=2
$s=Get-Fast6d4TimingSummary $m
Check ($s.WriterMs -eq 12.35 -and $s.HostRequests -eq 2 -and $s.IndependentReceipts -eq 0) 'timing and counters'
$state=New-Fast6d4HostState $HostExe 30 $m
Stop-Fast6d4PreclaimHost $state
Check ($null -eq $state.Channel -and $m.HostProcesses -eq 0) 'empty host shutdown no process'
Write-Host "FAST6d4 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
