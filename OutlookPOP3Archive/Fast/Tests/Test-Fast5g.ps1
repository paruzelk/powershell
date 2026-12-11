#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast5gPlanning.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast5gPlanning.ps1','Invoke-OPAFast5gPlanning.ps1','Tests/Test-Fast5g.ps1')){
    $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$nonce='a'*32
$tailItems=@([pscustomobject]@{EntryId='AA01';SearchKey='BB01';DateFileTime=200})
function Plan([string]$id='AA02',[int]$eligible=1,[string]$archive='CC01',[int]$sourceRows=20){
    $text=@("OPA-FAST2C/1 $nonce Plan 1","$id BB02 201","Skips 0 0 0 0 0 0 $eligible","Tail 1 0 0 $sourceRows 11","M $archive") -join [string][char]10
    ConvertFrom-Fast5bTailPlan $text $nonce 1 100 1000 $tailItems
}
$a=Plan;$b=Plan
Assert-Fast5gPlanMatch $a $b $tailItems;Check $true 'exact plan and tail parity'
Reject {Assert-Fast5gPlanMatch $a (Plan -id 'AA03') $tailItems} 'changed selected identity rejected'
Reject {Assert-Fast5gPlanMatch $a (Plan -eligible 2) $tailItems} 'changed eligible count rejected'
Reject {Assert-Fast5gPlanMatch $a (Plan -archive 'CC02') $tailItems} 'changed tail archive rejected'
Reject {Assert-Fast5gPlanMatch $a (Plan -sourceRows 21) $tailItems} 'changed source row count rejected'
$c=[IO.File]::ReadAllText((Join-Path (Split-Path $PSScriptRoot -Parent) 'Invoke-OPAFast5gPlanning.ps1'))
Check ($c.Contains('$needTail=$true') -and $c.Contains('Assert-Fast5bTail $selection.Tail $expected $tailItems')) 'previous receipt tail checked every group'
Check ($c.IndexOf('$plan=Invoke-Fast5dSample') -lt $c.IndexOf('$check=Invoke-Fast5bMeasuredNative') -and $c.IndexOf('Assert-Fast5gPlanMatch $selection $reference') -lt $c.IndexOf('$intent=Write-Fast5TimedRecord')) 'host plan and first calibration before intent'
Check ($c.Contains('if($index -eq 0){') -and ([regex]::Matches($c,'IndependentPlanCalibration').Count -eq 1)) 'one independent calibration'
Check ($c.Contains('New-Fast3bReceipt $intent $returned $observation') -and $c.Contains('HostAuthorizedReceipt=$false')) 'independent receipt remains authoritative'
Check ($c.Contains('$hostShutdown.Requests -eq (3*$newGroups)') -and $c.Contains('$independentPlanMatches -eq 1')) 'exact host request accounting'
Check (([regex]::Matches($c,'Open-Fast5dChannel').Count -eq 1) -and $c.Contains('[ValidateRange(2,3)][int]$MaxGroups=2')) 'bounded reusable host'
Write-Host "FAST5g PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
