#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast5eVisibility.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast5eVisibility.ps1','Invoke-OPAFast5eVisibility.ps1','Tests/Test-Fast5e.ps1')){
    $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$items=@([pscustomobject]@{EntryId='AA01';SearchKey='BB01';DateFileTime=200})
$nonce='a'*32
function Obs([string]$row,[string]$counts){
    ConvertFrom-Fast5Observation ("OPA-FAST2C/1 "+$nonce+" Observed "+$counts+[char]10+$row) $nonce $items
}
$pre=Obs 'N' '0 1 0 20 10'
$post=Obs 'M CC01' '1 0 0 19 11'
Assert-Fast5ePreMove $pre $items;Check $true 'exact pre-Move observation'
Assert-Fast5ePostMatch $post $post $items;Check $true 'exact independent post-Move agreement'
Reject {Assert-Fast5ePreMove $post $items} 'already moved preflight blocked'
Reject {Assert-Fast5ePostMatch $pre $post $items} 'stale host blocked'
Reject {Assert-Fast5ePostMatch (Obs 'M CC02' '1 0 0 19 11') $post $items} 'different archive identity blocked'
Reject {Assert-Fast5ePostMatch (Obs 'M CC01' '1 0 0 19 12') $post $items} 'different destination count blocked'
Reject {Assert-Fast5ePostMatch $pre $pre $items} 'no completed Move cannot prove freshness'
Reject {Assert-Fast5ePostMatch (Obs 'U' '0 0 1 19 11') $post $items} 'unknown host outcome blocked'
$controller=[IO.File]::ReadAllText((Join-Path (Split-Path $PSScriptRoot -Parent) 'Invoke-OPAFast5eVisibility.ps1'))
$preIndex=$controller.IndexOf('$hostPre=Read-Fast5eHostObservation')
$intentIndex=$controller.IndexOf('$intent=Write-Fast5TimedRecord')
$moveIndex=$controller.IndexOf('$ret=Invoke-Fast5bMeasuredNative')
$returnIndex=$controller.IndexOf('$returned=Write-Fast5TimedRecord')
$postIndex=$controller.IndexOf('$hostPost=Read-Fast5eHostObservation')
$indIndex=$controller.IndexOf('$observation=Read-Fast3bLive')
$receiptIndex=$controller.IndexOf('$receipt=Write-Fast5TimedRecord')
Check ($preIndex -ge 0 -and $preIndex -lt $intentIndex -and $intentIndex -lt $moveIndex -and $moveIndex -lt $returnIndex -and $returnIndex -lt $postIndex -and $postIndex -lt $indIndex -and $indIndex -lt $receiptIndex) 'preflight intent Move return host independent receipt order'
Check ($controller.Contains("New-Fast3bReceipt " + '$intent $returned $observation') -and $controller.Contains('HostAuthorizedReceipt=$false')) 'independent receipt only'
Check ($controller.Contains('[ValidateRange(1,10)]') -and $controller.Contains('$MaxGroups=1')) 'bounded single group'
Write-Host "FAST5e PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
