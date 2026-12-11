#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast5hReceipt.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast5hReceipt.ps1','Invoke-OPAFast5hReceipt.ps1','Tests/Test-Fast5h.ps1')){
    $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$items=@([pscustomobject]@{EntryId='AA01';SearchKey='BB01';DateFileTime=200})
$nonce='a'*32
function Obs([string]$row,[string]$counts){ConvertFrom-Fast5Observation ("OPA-FAST2C/1 "+$nonce+" Observed "+$counts+[char]10+$row) $nonce $items}
$pre=Obs 'N' '0 1 0 20 10';$post=Obs 'M CC01' '1 0 0 19 11'
$ret=[pscustomobject]@{Record=[pscustomobject]@{ProviderHResult=0;MoveInvocations=1}}
Assert-Fast5hTransition $pre $post $items $ret 10;Check $true 'exact transition accepted'
Reject {Assert-Fast5hTransition $pre $pre $items $ret 10} 'not moved refused'
Reject {Assert-Fast5hTransition $pre (Obs 'U' '0 0 1 19 11') $items $ret 10} 'unknown refused'
Reject {Assert-Fast5hTransition $pre (Obs 'M CC01' '1 0 0 20 11') $items $ret 10} 'source delta refused'
Reject {Assert-Fast5hTransition $pre (Obs 'M CC01' '1 0 0 19 12') $items $ret 10} 'destination delta refused'
Reject {Assert-Fast5hTransition $pre $post $items $null 10} 'missing provider return refused'
$ret.Record.ProviderHResult=263808
Reject {Assert-Fast5hTransition $pre $post $items $ret 10} 'nonzero HRESULT refused'
$ret.Record.ProviderHResult=0
Reject {Assert-Fast5hTransition $pre $post $items $ret 9} 'prior destination mismatch refused'
$shutdown=[pscustomobject]@{Requests=6;SessionOpens=6;MapiInitializations=1;MapiUninitializations=1}
Assert-Fast5hShutdown $shutdown;Check $true 'normal shutdown counts'
$shutdown.SessionOpens=5
Reject {Assert-Fast5hShutdown $shutdown} 'missing session refused'
$shutdown.SessionOpens=6;$shutdown.MapiUninitializations=0
Reject {Assert-Fast5hShutdown $shutdown} 'missing uninitialize refused'
$c=[IO.File]::ReadAllText((Join-Path (Split-Path $PSScriptRoot -Parent) 'Invoke-OPAFast5hReceipt.ps1'))
Check ($c.Contains('-not $AcceptHostReceipt') -and $c.Contains('Fast5hExplicitHostReceiptConsent')) 'explicit host receipt consent'
Check ($c.Contains('$index -eq 1 -and -not $visibilityFailure') -and $c.Contains('$MaxGroups=2')) 'only final group eligible'
Check ($c.IndexOf('$hostShutdown=Stop-Fast5dChannel') -lt $c.IndexOf('$receipt=Write-Fast5TimedRecord')) 'shutdown before host receipt'
Check ($c.Contains("if("+'$receiptSource -ceq '+ "'IndependentProcess'){") -and $c.Contains('$observation=Read-Fast3bLive')) 'independent fallback'
Check ($c.Contains("['ObservationSource']") -and $c.Contains("['HostPreObservation']") -and $c.Contains("['HostShutdown']") -and $c.Contains("['HostReceiptConsent']")) 'durable provenance'
Check ($c.Contains('$hostReceiptGroups -eq 1') -and $c.Contains('$independentReceiptGroups -eq 1')) 'exact acceptance counts'
Write-Host "FAST5h PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
