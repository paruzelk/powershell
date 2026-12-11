#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
$p=Join-Path (Split-Path $PSScriptRoot -Parent) 'Invoke-OPAFast5fVisibility.ps1'
$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
[void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) 'controller BOM'
Check (@($err).Count -eq 0) 'controller AST'
$c=[IO.File]::ReadAllText($p)
Check ($c.Contains('[ValidateRange(2,3)][int]$MaxGroups=3') -and $c.Contains('[ValidateRange(1,10)][int]$GroupSize=10')) 'bounded groups and size'
Check ($c.Contains('if($null -eq $channel){') -and ([regex]::Matches($c,'Open-Fast5dChannel').Count -eq 1)) 'single host startup'
Check ($c.Contains('$hostPre=$null;$hostPost=$null;$independentObservation=$null;$visibilityMatched=$false')) 'per-group observation reset'
Check ($c.Contains('New-Fast3bReceipt $intent $returned $observation') -and $c.Contains('HostAuthorizedReceipt=$false')) 'independent receipt retained'
Check ($c.IndexOf('Add-Fast4Completed $ledger $intent $receipt') -lt $c.IndexOf("if("+'$visibilityFailure -or -not $visibilityMatched'+")")) 'diagnostic stop after independent receipt'
Check ($c.Contains("if("+'$visibilityFailure -or -not $visibilityMatched'+"){"+'$status='+"'VisibilityCheckStopped'")) 'stop before subsequent Move on mismatch'
Check ($c.Contains('$hostShutdown.Requests -eq (2*$newGroups)') -and $c.Contains('$newGroups -ge 2')) 'multi-group request proof'
Check ($c.Contains('$hostGroups.Count -eq $newGroups') -and $c.Contains('Where-Object { -not $_.Matched }')) 'all completed groups must match'
Check ($c.Contains('Fast5fSettledLedgerRequired') -and $c.Contains('$null -ne $ledger.Pending')) 'pending requires old recovery'
Write-Host "FAST5f PASS: $passed synthetic checks; static controller checks, no live Outlook/MAPI logon or Move"
