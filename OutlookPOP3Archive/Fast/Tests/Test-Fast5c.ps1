#requires -Version 5.1
[CmdletBinding()]param([Parameter(Mandatory=$true)][string]$ObserverHelper)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast5cDiagnostics.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast5cDiagnostics.ps1','Invoke-OPAFast5cDiagnostics.ps1','Tests/Test-Fast5c.ps1')){
    $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$r=Invoke-Fast5bNative $ObserverHelper '--selftest-fast5c' '' 15
Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq 'OPA-FAST5C SelfTest 2') 'native reverse cleanup and inactive markers'
$r=Invoke-Fast5bNative $ObserverHelper '--selftest-fast5b' '' 15
Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq 'OPA-FAST5B SelfTest 3') 'combined read-only regression'
$r=Invoke-Fast5bNative $ObserverHelper '--move' '' 15
Check ($r.ExitCode -eq 2) 'diagnostic executable refuses Move'
Reject {Invoke-Fast5cSample $ObserverHelper '--move' '' 15 1 'Invalid'} 'transport refuses writer mode'
$nonce='a'*32
$lines=@("OPA-FAST2C/1 $nonce Plan 1",'AA BB 120','Skips 0 3 0 0 0 0 1','Timing 1000 2000 0 3000 2','Lifecycle 1000 0 26000 0 20000 10','Cleanup 100 200 300 400 18000 900')
$p=ConvertFrom-Fast5cCleanup ($lines -join [string][char]10)
Check ($p.Cleanup.MapiUninitializeMs -eq 18 -and $p.Cleanup.CleanupResidualMs -eq 0.1 -and $p.Timing.TableScans -eq 2) ('cleanup microseconds and residual (actual '+$p.Cleanup.CleanupResidualMs+')')
$fraction=@($lines);$fraction[-1]='Cleanup 100 200 300 400 18000 999'
$f=ConvertFrom-Fast5cCleanup ($fraction -join [string][char]10)
Check ($f.Cleanup.CleanupResidualMs -eq 0.001) 'one microsecond residual retained'
$rounding=@($lines);$rounding[-1]='Cleanup 100 200 300 400 18000 1001'
$f=ConvertFrom-Fast5cCleanup ($rounding -join [string][char]10)
Check ($f.Cleanup.CleanupResidualMs -eq 0) 'small negative residual clamped'
Reject {ConvertFrom-Fast5cCleanup (($lines[0..($lines.Count-2)]+@('Cleanup 100 200 300 400 30000 900')) -join [string][char]10)} 'impossible cleanup total rejected'
Reject {ConvertFrom-Fast5cCleanup ($lines[0..($lines.Count-2)] -join [string][char]10)} 'missing cleanup rejected'
$bad=@($lines);$bad[-2]='Lifecycle 1000 1 26000 0 20000 10'
Reject {ConvertFrom-Fast5cCleanup ($bad -join [string][char]10)} 'unexpected writer guard rejected'
$plan=ConvertFrom-Fast5FilteredPlan $p.Output $nonce 500 100 200
$digest=Get-Fast5cPlanDigest $plan
Check ($digest -ceq (Get-Fast5cPlanDigest $plan)) 'stable plan fingerprint'
$plan.Items[0].DateFileTime=121
Check ($digest -cne (Get-Fast5cPlanDigest $plan)) 'changed plan fingerprint'
$obs=ConvertFrom-Fast5Observation ("OPA-FAST2C/1 $nonce Observed 1 0 0 20 10"+[char]10+'M CC') $nonce @($plan.Items)
$digest=Get-Fast5cTailDigest $obs
$obs.SourceRowsAfter++
Check ($digest -cne (Get-Fast5cTailDigest $obs)) 'changed source row count detected'
$metricNames=@('ProcessMs','OuterCleanupMs','InventoryCleanupMs','FolderReleaseMs','StoreReleaseMs','SessionReleaseMs','MapiUninitializeMs','LibraryUnloadMs','CleanupResidualMs')
$rows=@(foreach($n in @(3,1,2)){ $m=[ordered]@{Phase='Combined'};foreach($name in $metricNames){$m[$name]=$n};[pscustomobject]$m })
$summary=@(Get-Fast5cSummary $rows)
Check ($summary.Count -eq 1 -and $summary[0].Samples -eq 3 -and $summary[0].ProcessMsMin -eq 1 -and $summary[0].ProcessMsMedian -eq 2 -and $summary[0].ProcessMsMax -eq 3) 'odd sample median'
$summary=@(Get-Fast5cSummary @($rows[0],$rows[2]))
Check ($summary[0].ProcessMsMedian -eq 2.5) 'even sample median'
Write-Host "FAST5c PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
