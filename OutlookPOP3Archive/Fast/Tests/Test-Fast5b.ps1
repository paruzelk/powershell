#requires -Version 5.1
[CmdletBinding()]param([Parameter(Mandatory=$true)][string]$WriterHelper,[Parameter(Mandatory=$true)][string]$ObserverHelper)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast5bPerformance.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast5bPerformance.ps1','Invoke-OPAFast5bContinuation.ps1','Tests/Test-Fast5b.ps1')){
    $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$r=Invoke-Fast5bNative $ObserverHelper '--selftest-fast5b' '' 15
Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq 'OPA-FAST5B SelfTest 3') 'native shared snapshot plan, changed tail and empty plan'
Check ($r.TransportMs -ge $r.LaunchMs -and $r.WaitExitMs -ge 0) 'transport timing'
$r=Invoke-Fast5bNative $ObserverHelper '--move' '' 15
Check ($r.ExitCode -eq 2) 'observer cannot Move'
$r=Invoke-Fast5bNative $WriterHelper '--plan-tail' '' 15
Check ($r.ExitCode -eq 2) 'writer does not plan'
$nonce='a'*32;$profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
$ctx=[pscustomobject]@{Pid=123;Start=456;Store='01';Root='02';ProfileHex=$profile;SourceFolder='03';DestinationStore='04';DestinationRoot='05';DestinationFolder='06'}
$tail=@(for($i=0;$i -lt 500;$i++){[pscustomobject]@{EntryId=('AA{0:X4}' -f $i);SearchKey=('BB{0:X4}' -f $i);DateFileTime=200+$i}})
$ledger=[pscustomobject]@{Prior=@{}}
foreach($item in $tail){$ledger.Prior[$item.SearchKey]=[pscustomobject]@{EntryId=$item.EntryId;SearchKey=$item.SearchKey;DateFileTime=$item.DateFileTime;Disposition='MovedObserved';ReturnKnown=$true;Attempts=1;RunId=('b'*32)}}
$empty=[pscustomobject]@{LowerFileTime=100;UpperFileTime=1000;Items=@()}
$req=New-Fast5bTailRequest $empty $ctx 1 $nonce $ledger ('c'*32) $tail
$r=Invoke-Fast5bNative $ObserverHelper '--validate-tail' $req 15
Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq "OPA-FAST2C/1 $nonce TailValid 500 Prior 500") 'tail 500 independent of next group limit 1'
$next=[pscustomobject]@{EntryId='EEEE';SearchKey='FFFF';DateFileTime=800}
$head="OPA-FAST2C/1 $nonce Plan 1"
$lines=@($head,"$($next.EntryId) $($next.SearchKey) $($next.DateFileTime)",'Skips 0 3 0 0 0 0 1','Tail 500 0 0 558 670')+@(for($i=0;$i -lt 500;$i++){'M CC{0:X4}' -f $i})+@('Timing 1000 2000 0 3000 2','Lifecycle 4000 0 10000 0 1000 500')
$parsed=ConvertFrom-Fast5bLifecycle ($lines -join [string][char]10)
Check ($parsed.Lifecycle.NativeParseMs -eq 4 -and $parsed.Lifecycle.OuterCleanupMs -eq 1 -and $parsed.Timing.TableScans -eq 2) 'native lifecycle correlated framing'
$plan=ConvertFrom-Fast5bTailPlan $parsed.Output $nonce 1 100 1000 $tail
Check ($plan.Items.Count -eq 1 -and $plan.Tail.MovedObserved -eq 500 -and $plan.Tail.DestinationRowsAfter -eq 670) 'combined 500 tail and next plan'
$expected=ConvertFrom-Fast5Observation ((@("OPA-FAST2C/1 $nonce Observed 500 0 0 558 670")+@(for($i=0;$i -lt 500;$i++){'M CC{0:X4}' -f $i})) -join [string][char]10) $nonce $tail
Assert-Fast5bTail $plan.Tail $expected $tail
Check $true 'exact prior tail accepted'
$plan.Tail.Rows[0].ArchiveEntryId='DDDD'
Reject {Assert-Fast5bTail $plan.Tail $expected $tail} 'changed archive identity blocked before claim'
$plan.Tail.Rows[0].ArchiveEntryId=$expected.Rows[0].ArchiveEntryId;$plan.Tail.DestinationRowsAfter++
Reject {Assert-Fast5bTail $plan.Tail $expected $tail} 'changed destination count blocked before claim'
$emptyLines=@("OPA-FAST2C/1 $nonce Plan 0",'Skips 0 3 0 0 0 0 0','Tail 500 0 0 558 670')+@(for($i=0;$i -lt 500;$i++){'M CC{0:X4}' -f $i})
$emptyPlan=ConvertFrom-Fast5bTailPlan ($emptyLines -join [string][char]10) $nonce 1 100 1000 $tail
Assert-Fast5bTail $emptyPlan.Tail $expected $tail
Check ($emptyPlan.Items.Count -eq 0 -and $emptyPlan.Tail.MovedObserved -eq 500) 'empty plan still validates tail'
Reject {ConvertFrom-Fast5bTailPlan ($emptyLines[0..($emptyLines.Count-2)] -join [string][char]10) $nonce 1 100 1000 $tail} 'truncated tail rejected'
Reject {ConvertFrom-Fast5bLifecycle (($lines[0..($lines.Count-2)]+@('Lifecycle 1 0 100 0 5000 1')) -join [string][char]10)} 'impossible cleanup timing rejected'
Write-Host "FAST5b PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
