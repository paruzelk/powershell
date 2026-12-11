#requires -Version 5.1
[CmdletBinding()]param([Parameter(Mandatory=$true)][string]$WriterHelper,[Parameter(Mandatory=$true)][string]$ObserverHelper)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast5Policy.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
$base=Join-Path $env:TEMP ('OPA-Fast5-Test-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($base)
try{
    foreach($name in @('Fast5Policy.ps1','Invoke-OPAFast5Continuation.ps1','Tests/Test-Fast5.ps1')){
        $p=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
        [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
        Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
        Check (@($err).Count -eq 0) ('AST '+$name)
    }
    $r=Invoke-Fast2cNative $WriterHelper '--selftest-fast5' '' 15
    Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq 'OPA-FAST5 SelfTest 3') 'native 500 selection and indexed mixed observation'
    $r=Invoke-Fast2cNative $ObserverHelper '--move' '' 15
    Check ($r.ExitCode -ne 0) 'FAST5 observer rejects Move'
    $nonce='a'*32;$profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
    $ctx=[pscustomobject][ordered]@{Pid=123;Start=456;Store='01';Root='02';ProfileHex=$profile;SourceFolder='03';DestinationStore='04';DestinationRoot='05';DestinationFolder='06'}
    $initial=@([pscustomobject]@{EntryId='AA';SearchKey='11';DateFileTime=110})
    $obs=ConvertFrom-Fast2cObservation ("OPA-FAST2C/1 $nonce Observed 1 0 0 1000 1"+[char]10+'M CC') $nonce $initial
    $state=[pscustomobject]@{Intent=[pscustomobject]@{Nonce=$nonce;Context=$ctx;LowerFileTime=100;UpperFileTime=1000;Items=$initial};Planned=1;OutcomePresent=$true;RecordedObservation=$obs}
    $hashes=@{};foreach($n in @('backup','owner','intent','return','outcome')){$hashes[$n]='A'*64}
    $snapshot=[pscustomobject]@{Hashes=$hashes}
    $dir=Join-Path $base 'Fast3b';[void][IO.Directory]::CreateDirectory($dir);$dir=Get-Fast2cLocalPath $dir $true
    $seed=Write-Fast3bRecord (Join-Path $dir 'Seed.json') ([ordered]@{Schema='OPA.Fast3b.Seed.1';OriginalNonce=$nonce;OriginalHashes=$hashes;Observation=$obs})
    $ledger=Get-Fast4Ledger $dir $snapshot $state;Enable-Fast4Policy $dir $ledger
    $stats=[pscustomobject]@{MissingSearchKey=0;UnsupportedClass=3;MissingDate=0;DuplicateSourceKey=0;DestinationCollision=0;HistoryExcluded=0;Eligible=501}
    $legacy=[pscustomobject]@{Schema='OPA.Fast3b.Intent.1';Sequence=1;PreviousHash=$seed.Hash;Nonce=('b'*32);Context=$ctx;LowerFileTime=100;UpperFileTime=1000;Limit=10;Items=@([pscustomobject]@{EntryId='BB';SearchKey='22';DateFileTime=120});RequestSha256='';Policy='FAST4';RunId=('c'*32);SkipStats=$stats}
    $req=New-Fast3aRequest -Intent $legacy -Context $ctx -Limit 10 -Nonce $legacy.Nonce
    Check ($req -ceq (New-Fast5Request -Intent $legacy -Context $ctx -Limit 10 -Nonce $legacy.Nonce)) 'old request byte parity'
    $legacy.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($req))
    $old=Write-Fast3bRecord (Get-Fast3bPath $dir 1 'intent') $legacy
    $h=Open-Fast3bRecoveryGuard (Get-Fast3bPath $dir 1 'started');$h.Dispose()
    $ret=Write-Fast3bRecord (Get-Fast3bPath $dir 1 'return') ([ordered]@{Schema='OPA.Fast3b.Return.1';Sequence=1;Nonce=$legacy.Nonce;IntentHash=$old.Hash;ProviderHResult=0;MoveInvocations=1})
    $oldObs=ConvertFrom-Fast2cObservation ("OPA-FAST2C/1 "+$legacy.Nonce+" Observed 1 0 0 999 2"+[char]10+'M DD') $legacy.Nonce @($legacy.Items)
    [void](Write-Fast3bRecord (Get-Fast3bPath $dir 1 'receipt') (New-Fast3bReceipt $old $ret $oldObs 'Normal'))
    $ledger=Get-Fast5Ledger $dir $snapshot $state
    Check ($ledger.Completed -eq 1 -and $ledger.Moved -eq 1 -and -not $ledger.Fast5Present) 'real-format FAST4 ledger replay'
    Enable-Fast5Policy $dir $ledger
    Reject {Get-Fast4Ledger $dir $snapshot $state} 'old FAST4 controller blocked by upgrade marker'
    $ledger=Get-Fast5Ledger $dir $snapshot $state
    Check ($ledger.Fast5Present -and $ledger.Fast5Start -eq 2 -and $ledger.Fast5Anchor -ceq $ledger.PreviousHash) 'upgrade marker tail binding'
    $items=@(for($i=0;$i -lt 500;$i++){[pscustomobject]@{EntryId=('AA{0:X4}' -f $i);SearchKey=('BB{0:X4}' -f $i);DateFileTime=(200+$i)}})
    $claim=[pscustomobject]@{Schema='OPA.Fast3b.Intent.1';Sequence=2;PreviousHash=$ledger.PreviousHash;Nonce=('d'*32);Context=$ctx;LowerFileTime=100;UpperFileTime=1000;Limit=500;Items=$items;RequestSha256='';Policy='FAST5';PolicyHash=$ledger.Fast5PolicyHash;RunId=('e'*32);SkipStats=$stats}
    $req=New-Fast5Request -Intent $claim -Context $ctx -Limit 500 -Nonce $claim.Nonce
    $claim.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($req))
    Check ((Assert-Fast5Intent $claim $state 2 $ledger.PreviousHash $ledger) -ceq $req) '500 claim exact request hash'
    # Invalid limit is rejected before the parser consumes count/items.
    # Supply only the small complete prefix necessary for that decision.
    # A large unused body can race native exit and break the stdin pipe.
    $parts=$req -split [string][char]10
    Check ($parts[13] -ceq '500' -and $parts[14] -ceq '500') 'limit and count field positions'
    $bad=@($parts[0..13]);$bad[13]='501'
    $badRequest=($bad -join [string][char]10)+[char]10
    $badCount=@($parts[0..14]);$badCount[14]='501'
    $badCountRequest=($badCount -join [string][char]10)+[char]10
    foreach($helper in @($WriterHelper,$ObserverHelper)){
        $r=Invoke-Fast2cNative $helper '--validate-move' $req 15
        Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq ("OPA-FAST2C/1 "+$claim.Nonce+" Valid 500")) ('native 500 protocol '+[IO.Path]::GetFileName($helper))
        $r=Invoke-Fast2cNative $helper '--validate-move' $badRequest 15
        Check ($r.ExitCode -eq 2 -and $r.Output.Trim() -ceq 'OPA-FAST2C/1 - Blocked PilotBounds 2147942487') ('501 limit rejected '+[IO.Path]::GetFileName($helper))
        $r=Invoke-Fast2cNative $helper '--validate-move' $badCountRequest 15
        Check ($r.ExitCode -eq 2 -and $r.Output.Trim() -ceq 'OPA-FAST2C/1 - Blocked PilotBounds 2147942487') ('501 item count rejected '+[IO.Path]::GetFileName($helper))
    }
    $empty=[pscustomobject]@{LowerFileTime=100;UpperFileTime=1000;Items=@()}
    $filtered=New-Fast5FilteredRequest $empty $ctx 500 $nonce $ledger $claim.RunId
    $r=Invoke-Fast2cNative $WriterHelper '--validate-filtered' $filtered 15
    Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq "OPA-FAST2C/1 $nonce Prior 2") '500 filtered request'
    $planLines=@("OPA-FAST2C/1 $nonce Plan 500")+@($items|ForEach-Object {"$($_.EntryId) $($_.SearchKey) $($_.DateFileTime)"})+@('Skips 0 3 0 0 0 0 501','Timing 12000 34000 0 500 2')
    $parsed=ConvertFrom-Fast5Timing ($planLines -join [string][char]10)
    $plan=ConvertFrom-Fast5FilteredPlan $parsed.Output $nonce 500 100 1000
    Check ($plan.Items.Count -eq 500 -and $plan.Stats.Eligible -eq 501 -and $parsed.Timing.TablesMs -eq 34 -and $parsed.Timing.TableScans -eq 2) '500 plan and timings'
    Reject {ConvertFrom-Fast5Timing ("header"+[char]10+'Timing 1 2 3 4 4')} 'duplicate table scan count rejected'
    $i2=Write-Fast5Record (Get-Fast3bPath $dir 2 'intent') $claim
    $ledger=Get-Fast5Ledger $dir $snapshot $state
    Check ($ledger.Pending.Record.Items.Count -eq 500 -and $ledger.Completed -eq 1) '500 pending replay'
    $h=Open-Fast3bRecoveryGuard (Get-Fast3bPath $dir 2 'started');$h.Dispose()
    $r2=Write-Fast5Record (Get-Fast3bPath $dir 2 'return') ([ordered]@{Schema='OPA.Fast3b.Return.1';Sequence=2;Nonce=$claim.Nonce;IntentHash=$i2.Hash;ProviderHResult=0;MoveInvocations=1})
    $rows=@("OPA-FAST2C/1 "+$claim.Nonce+" Observed 500 0 0 499 502")+@(for($i=0;$i -lt 500;$i++){'M CC{0:X4}' -f $i})
    $live=ConvertFrom-Fast5Observation ($rows -join [string][char]10) $claim.Nonce $items
    Assert-Fast4Receipt ([pscustomobject](New-Fast3bReceipt $i2 $r2 $live 'Normal')) $claim $i2.Hash $r2 2
    [void](Write-Fast5Record (Get-Fast3bPath $dir 2 'receipt') (New-Fast3bReceipt $i2 $r2 $live 'Normal'))
    $ledger=Get-Fast5Ledger $dir $snapshot $state
    Check ($ledger.Completed -eq 2 -and $ledger.Moved -eq 501 -and $ledger.Prior.Count -eq 502 -and $null -eq $ledger.Pending) '500 receipt replay and old chain retained'
    $claim.Sequence=3;$claim.PreviousHash=$ledger.PreviousHash;$claim.Nonce='f'*32
    $claim.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes((New-Fast5Request -Intent $claim -Context $ctx -Limit 500 -Nonce $claim.Nonce)))
    Reject {Assert-Fast5Intent $claim $state 3 $ledger.PreviousHash $ledger} '500 prior claim replay blocked'
    Write-Host "FAST5 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
}finally{Remove-Item -LiteralPath $base -Recurse -Force}
