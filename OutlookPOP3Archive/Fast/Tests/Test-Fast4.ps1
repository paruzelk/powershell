#requires -Version 5.1
[CmdletBinding()]param([Parameter(Mandatory=$true)][string]$WriterHelper,[Parameter(Mandatory=$true)][string]$ObserverHelper)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast4Policy.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
$base=Join-Path $env:TEMP ('OPA-Fast4-Test-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($base)
try{
    foreach($name in @('Fast4Policy.ps1','Invoke-OPAFast4Continuation.ps1','Tests/Test-Fast4.ps1')){
        $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
        [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
        Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
        Check (@($err).Count -eq 0) ('AST '+$name)
    }
    $r=Invoke-Fast2cNative $WriterHelper '--selftest-fast4' '' 15
    Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq 'OPA-FAST4 SelfTest 3') 'native prior exclusion, exact retry and collision selection'
    $r=Invoke-Fast2cNative $ObserverHelper '--move' '' 15
    Check ($r.ExitCode -ne 0) 'FAST4 observer rejects Move'
    $nonce='a'*32;$runA='b'*32;$runB='c'*32;$profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
    $ctx=[pscustomobject][ordered]@{Pid=123;Start=456;Store='01';Root='02';ProfileHex=$profile;SourceFolder='03';DestinationStore='04';DestinationRoot='05';DestinationFolder='06'}
    $initial=@([pscustomobject]@{EntryId='AA';SearchKey='11';DateFileTime=110})
    $obs=ConvertFrom-Fast2cObservation ("OPA-FAST2C/1 $nonce Observed 1 0 0 5 1"+[char]10+'M CC') $nonce $initial
    $state=[pscustomobject]@{Intent=[pscustomobject]@{Nonce=$nonce;Context=$ctx;LowerFileTime=100;UpperFileTime=200;Items=$initial};Planned=1;OutcomePresent=$true;RecordedObservation=$obs}
    $hashes=@{};foreach($n in @('backup','owner','intent','return','outcome')){$hashes[$n]='A'*64}
    $snapshot=[pscustomobject]@{Hashes=$hashes}
    $dir=Join-Path $base 'Fast3b';[void][IO.Directory]::CreateDirectory($dir);$dir=Get-Fast2cLocalPath $dir $true
    $seed=Write-Fast3bRecord (Join-Path $dir 'Seed.json') ([ordered]@{Schema='OPA.Fast3b.Seed.1';OriginalNonce=$nonce;OriginalHashes=$hashes;Observation=$obs})
    $ledger=Get-Fast4Ledger $dir $snapshot $state
    Check ($ledger.Prior.Count -eq 1 -and -not $ledger.PolicyPresent) 'old seed compatible'
    Enable-Fast4Policy $dir $ledger
    Reject {Get-Fast3bLedger $dir $snapshot $state} 'old controller blocked after policy upgrade'
    $stats=[pscustomobject]@{MissingSearchKey=1;UnsupportedClass=2;MissingDate=0;DuplicateSourceKey=1;DestinationCollision=1;HistoryExcluded=1;Eligible=2}
    $items=@([pscustomobject]@{EntryId='BB';SearchKey='22';DateFileTime=120},[pscustomobject]@{EntryId='DD';SearchKey='33';DateFileTime=130})
    function MakeClaim([int]$Seq,[string]$Run,[object[]]$Items,$Ledger){
        $claim=[pscustomobject]@{Schema='OPA.Fast3b.Intent.1';Sequence=$Seq;PreviousHash=$Ledger.PreviousHash;Nonce=[guid]::NewGuid().ToString('N');Context=$ctx;LowerFileTime=100;UpperFileTime=200;Limit=10;Items=$Items;RequestSha256='';Policy='FAST4';RunId=$Run;SkipStats=$stats}
        $claim.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes((New-Fast3aRequest -Intent $claim -Context $ctx -Limit 10 -Nonce $claim.Nonce)))
        return $claim
    }
    $claim=MakeClaim 1 $runA $items $ledger
    [void](Assert-Fast4Intent $claim $state 1 $ledger.PreviousHash $ledger)
    $intent=Write-Fast3bRecord (Get-Fast3bPath $dir 1 'intent') $claim
    $h=Open-Fast3bRecoveryGuard (Get-Fast3bPath $dir 1 'started');$h.Dispose()
    $ret=Write-Fast3bRecord (Get-Fast3bPath $dir 1 'return') ([ordered]@{Schema='OPA.Fast3b.Return.1';Sequence=1;Nonce=$claim.Nonce;IntentHash=$intent.Hash;ProviderHResult=2147500037;MoveInvocations=1})
    $partial=ConvertFrom-Fast2cObservation ("OPA-FAST2C/1 "+$claim.Nonce+" Observed 0 1 1 5 2"+[char]10+'N'+[char]10+'U') $claim.Nonce $items
    $receipt=Write-Fast3bRecord (Get-Fast3bPath $dir 1 'receipt') (New-Fast3bReceipt $intent $ret $partial 'Normal')
    $ledger=Get-Fast4Ledger $dir $snapshot $state
    $counts=Get-Fast4Counts $ledger
    Check (-not $ledger.Terminal -and $counts.Deferred -eq 1 -and $counts.Held -eq 1 -and $ledger.DestinationRows -eq 2) 'returned partial unknown group permits independent work'
    Check (-not (Get-Fast4RetryAllowed $ledger.Prior['22'] $runA) -and (Get-Fast4RetryAllowed $ledger.Prior['22'] $runB)) 'one determinate retry only later invocation'
    Check (-not (Get-Fast4RetryAllowed $ledger.Prior['33'] $runB)) 'unknown never automatically retried'
    $next=MakeClaim 2 $runA @($items[0]) $ledger
    Reject {Assert-Fast4Intent $next $state 2 $ledger.PreviousHash $ledger} 'same invocation retry blocked'
    $next=MakeClaim 2 $runB @($items[1]) $ledger
    Reject {Assert-Fast4Intent $next $state 2 $ledger.PreviousHash $ledger} 'unknown claim blocked'
    $changed=[pscustomobject]@{EntryId='BB';SearchKey='44';DateFileTime=120}
    $next=MakeClaim 2 $runB @($changed) $ledger
    Reject {Assert-Fast4Intent $next $state 2 $ledger.PreviousHash $ledger} 'changed key with prior EntryID blocked'
    $next=MakeClaim 2 $runB @($items[0]) $ledger
    [void](Assert-Fast4Intent $next $state 2 $ledger.PreviousHash $ledger)
    Check $true 'exact later retry allowed'
    $empty=[pscustomobject]@{LowerFileTime=100;UpperFileTime=200;Items=@()}
    $request=New-Fast4FilteredRequest $empty $ctx 10 $nonce $ledger $runB
    $r=Invoke-Fast2cNative $WriterHelper '--validate-filtered' $request 15
    Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq "OPA-FAST2C/1 $nonce Prior 3") 'native filtered framing'
    $plan=ConvertFrom-Fast4Plan ("OPA-FAST2C/1 $nonce Plan 1"+[char]10+'BB 22 120'+[char]10+'Skips 1 2 0 1 1 1 1') $nonce 10 100 200
    Check ($plan.Items.Count -eq 1 -and $plan.Stats.HistoryExcluded -eq 1) 'filtered plan skip counts'
    Reject {ConvertFrom-Fast4Plan ("OPA-FAST2C/1 $nonce Plan 0"+[char]10+'Skips 1 2 0 1 1 1 1') $nonce 10 100 200} 'invalid filtered count rejected'
    $i2=Write-Fast3bRecord (Get-Fast3bPath $dir 2 'intent') $next
    $h=Open-Fast3bRecoveryGuard (Get-Fast3bPath $dir 2 'started');$h.Dispose()
    $r2=Write-Fast3bRecord (Get-Fast3bPath $dir 2 'return') ([ordered]@{Schema='OPA.Fast3b.Return.1';Sequence=2;Nonce=$next.Nonce;IntentHash=$i2.Hash;ProviderHResult=0;MoveInvocations=1})
    $notMoved=ConvertFrom-Fast2cObservation ("OPA-FAST2C/1 "+$next.Nonce+" Observed 0 1 0 5 2"+[char]10+'N') $next.Nonce @($items[0])
    [void](Write-Fast3bRecord (Get-Fast3bPath $dir 2 'receipt') (New-Fast3bReceipt $i2 $r2 $notMoved 'Normal'))
    $ledger=Get-Fast4Ledger $dir $snapshot $state;$counts=Get-Fast4Counts $ledger
    Check ($counts.RetryExhausted -eq 1 -and $counts.Held -eq 1 -and -not $ledger.Terminal) 'retry exhausted without stopping unrelated work'
    $fresh=[pscustomobject]@{EntryId='EE';SearchKey='55';DateFileTime=140}
    $next=MakeClaim 3 $runB @($fresh) $ledger
    $i3=Write-Fast3bRecord (Get-Fast3bPath $dir 3 'intent') $next
    $h=Open-Fast3bRecoveryGuard (Get-Fast3bPath $dir 3 'started');$h.Dispose()
    $unknown=ConvertFrom-Fast2cObservation ("OPA-FAST2C/1 "+$next.Nonce+" Observed 0 0 1 5 2"+[char]10+'U') $next.Nonce @($fresh)
    [void](Write-Fast3bRecord (Get-Fast3bPath $dir 3 'receipt') (New-Fast3bReceipt $i3 $null $unknown 'Recovery'))
    $ledger=Get-Fast4Ledger $dir $snapshot $state
    Check ($ledger.Terminal -and (Get-Fast4Counts $ledger).Held -eq 2) 'unknown provider completion remains global blocker'
    Write-Host "FAST4 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
}finally{Remove-Item -LiteralPath $base -Recurse -Force}
