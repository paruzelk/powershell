#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast5iAudit.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast5iAudit.ps1','Invoke-OPAFast5iAudit.ps1','Tests/Test-Fast5i.ps1')){
    $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$items=@([pscustomobject]@{EntryId='AA01';SearchKey='BB01';DateFileTime=200})
$nonce='a'*32
function Obs([string]$row,[string]$counts){ConvertFrom-Fast5Observation ("OPA-FAST2C/1 "+$nonce+" Observed "+$counts+[char]10+$row) $nonce $items}
$pre=Obs 'N' '0 1 0 20 10';$post=Obs 'M CC01' '1 0 0 19 11'
$ih='A'*64;$rh='B'*64;$ph='C'*64
$i=[pscustomobject]@{Hash=$ih;Record=[pscustomobject]@{Sequence=2;Nonce=$nonce;PreviousHash=$ph;Items=$items;Policy='FAST5'}}
$ret=[pscustomobject]@{Hash=$rh;Record=[pscustomobject]@{Schema='OPA.Fast3b.Return.1';Sequence=2;Nonce=$nonce;IntentHash=$ih;ProviderHResult=0;MoveInvocations=1;Utc='2026-12-11T10:00:00Z'}}
$prev=[pscustomobject]@{Hash=$ph;Record=[pscustomobject]@{Kind='Normal';ObservationSource='IndependentProcess';Sequence=1;Observation=[pscustomobject]@{DestinationRowsAfter=10}}}
$r=New-Fast3bReceipt $i $ret $post 'Normal'
$r['ObservationSource']='ReusableHost';$r['HostReceiptStage']='FAST5h';$r['HostReceiptConsent']=$true;$r['HostPreObservation']=$pre
$r['HostShutdown']=[pscustomobject]@{Requests=6;SessionOpens=6;MapiInitializations=1;MapiUninitializations=1}
$receipt=[pscustomobject]@{Record=[pscustomobject]$r}
Assert-Fast5iReceipt $i $ret $receipt $prev;Check $true 'persisted provenance accepted'
$receipt.Record.HostReceiptConsent=$false;Reject {Assert-Fast5iReceipt $i $ret $receipt $prev} 'missing consent rejected';$receipt.Record.HostReceiptConsent=$true
$prev.Record.ObservationSource='ReusableHost';Reject {Assert-Fast5iReceipt $i $ret $receipt $prev} 'missing independent calibration rejected';$prev.Record.ObservationSource='IndependentProcess'
$i.Record.PreviousHash='D'*64;Reject {Assert-Fast5iReceipt $i $ret $receipt $prev} 'wrong previous hash rejected';$i.Record.PreviousHash=$ph
$receipt.Record.HostShutdown.SessionOpens=5;Reject {Assert-Fast5iReceipt $i $ret $receipt $prev} 'bad shutdown rejected';$receipt.Record.HostShutdown.SessionOpens=6
Assert-Fast5ePostMatch $post $post $items;Check $true 'independent exact observation'
Reject {Assert-Fast5ePostMatch $post (Obs 'M CC02' '1 0 0 19 11') $items} 'different archive rejected'
$dir=Join-Path ([IO.Path]::GetTempPath()) ('OPA-Fast5i-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
try{
    $file=Join-Path $dir 'record';[IO.File]::WriteAllText($file,'abc');$before=Get-Fast5iLedgerDigest $dir
    Check ((Get-Fast5iLedgerDigest $dir) -ceq $before) 'stable content digest'
    [IO.File]::WriteAllText($file,'abd');Check ((Get-Fast5iLedgerDigest $dir) -cne $before) 'same length mutation detected'
}finally{Remove-Item -LiteralPath $dir -Recurse -Force}
$c=[IO.File]::ReadAllText((Join-Path (Split-Path $PSScriptRoot -Parent) 'Invoke-OPAFast5iAudit.ps1'))
Check ($c.Contains("'OPAFast5bObserver.exe'") -and -not $c.Contains('Writer.exe') -and -not $c.Contains('Write-Fast5Record')) 'read-only independent executable'
Check ($c.Contains('MoveInvocations=0;WriterPermit=$false;JournalWrites=0')) 'no writer or journal writes'
Check ($c.Contains('LedgerContentUnchanged=$ledgerUnchanged') -and $c.Contains('LedgerMetadataUnchanged=$metadataUnchanged')) 'both unchanged checks'
Write-Host "FAST5i PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
