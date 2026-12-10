#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$HelperPath,[Parameter(Mandatory=$true)][ValidateSet(32,64)][int]$ExpectedBits)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$passed=0
function Assert-True([bool]$Condition,[string]$Name){if(-not $Condition){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Write-Text([string]$Path,[string]$Text){[IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))}
function Json($Object){ConvertTo-Json -InputObject $Object -Compress -Depth 12}
$root=Join-Path $env:TEMP ('OPA-Fast1Fixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
# The persisted fixture models canonical history identities. Keep the original
# runner-derived spelling for the probe input so the test exercises normalization.
$inputSource=Join-Path $root 'Original\mail.pst'
$src=[IO.Path]::GetFullPath($inputSource)
$other=[IO.Path]::GetFullPath((Join-Path $root 'Original\other.pst'))
$archive=[IO.Path]::GetFullPath((Join-Path $root 'Original\mail.Archive-2025.pst'))
$id='20261209-101010-abcd1234'
$nonce='00112233445566778899aabbccddeeff'
$probe=Join-Path $PSScriptRoot '..\Test-OPAFastHistory.ps1'
$opts=@{OriginalSourcePst=$inputSource;SourceStoreId='STORE1';ProfileName='TestProfile';ExistingArchiveParts=0;ConfirmOfflineCopy=$true}
function New-Fixture([string]$Name){$d=Join-Path $root $Name;[void][IO.Directory]::CreateDirectory($d);$d}
function Run-History([string]$Directory,[string]$Expected,[string]$Name,[int]$Archives=0){
    $params=$opts.Clone();$params.ExistingArchiveParts=$Archives
    $before=@(Get-ChildItem -LiteralPath $Directory -File -Force | Sort-Object Name | ForEach-Object {$_.Name+':'+(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash})
    $r=& $probe -HistoryDirectory $Directory @params
    $after=@(Get-ChildItem -LiteralPath $Directory -File -Force | Sort-Object Name | ForEach-Object {$_.Name+':'+(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash})
    Assert-True ($r.Status -ceq $Expected -and $r.SnapshotUnchanged -and -not $r.WriterPermit -and -not $r.ProductionReady -and $r.MoveInvocations -eq 0 -and -not $r.FullProofValidated -and ($before -join '|') -ceq ($after -join '|')) $Name
    return $r
}
function New-Completed([string]$Directory,[string]$Path=$src,[int]$Verified=1){
    $tx=[ordered]@{TransactionId=$id;SourcePst=$Path;SchemaVersion='2.5.4';Status='Completed';Verified=$Verified}
    Write-Text (Join-Path $Directory ($id+'.json')) (Json $tx)
    if($Verified -gt 0){
        Write-Text (Join-Path $Directory ($id+'.steps.jsonl')) ('{"Step":"synthetic-only"}'+[char]10)
        Write-Text (Join-Path $Directory ($id+'.arch4.operations.jsonl')) ('{"Fixture":"not-proof"}'+[char]10)
    }
}
function New-Row([string]$ArchiveId='B1',[string]$Source=$src){
    [ordered]@{SourceEntryId='A1';SourcePst=$Source;TransactionId=$id;ArchiveEntryId=$ArchiveId;ArchivePst=$archive;TargetFolderPath='\Archive\2025';SourceFolderPath='\Inbox';ArchiveGrouping='YearQuarter'}
}
function Index([string]$Directory,$Rows){
    $lines=@(foreach($row in $Rows){Json $row})
    Write-Text (Join-Path $Directory 'DuplicateIndex.jsonl') (($lines -join [string][char]10)+[char]10)
}
function Native([string]$Command,[string]$Request,[int]$Code,[string]$Pattern,[string]$Name,[switch]$ExtraBom){
    $si=[Diagnostics.ProcessStartInfo]::new();$si.FileName=$HelperPath;$si.Arguments=$Command;$si.UseShellExecute=$false;$si.CreateNoWindow=$true
    $si.RedirectStandardInput=$true;$si.RedirectStandardOutput=$true;$si.RedirectStandardError=$true
    $p=[Diagnostics.Process]::Start($si)
    try{
        [void]$p.Handle
        $out=$p.StandardOutput.ReadToEndAsync();$err=$p.StandardError.ReadToEndAsync()
        $pre=$p.StandardInput.Encoding.GetPreamble().Length
        $b=[Text.Encoding]::ASCII.GetBytes($Request)
        if($ExtraBom){
            $preamble=[byte[]]@(239,187,191)
            if($pre -eq 0){$preamble += $preamble}
            $b=[byte[]]($preamble+$b)
        }
        $p.StandardInput.BaseStream.Write($b,0,$b.Length);$p.StandardInput.Close()
        if(-not $p.WaitForExit(10000)){throw 'Native protocol test timed out'}
        if(-not $out.Wait(2000) -or -not $err.Wait(2000)){throw 'Native protocol stream timeout'}
        if($p.ExitCode -ne $Code -or $out.Result.Trim() -cnotmatch $Pattern -or $err.Result){
            $reply = [regex]::Replace($out.Result.Trim(), '[^ -~]', '?')
            if($reply.Length -gt 160){$reply=$reply.Substring(0,160)}
            Write-Host ('FAST1 native fixture {0}: exit={1}, reply={2}, stderrChars={3}, stdinPreambleBytes={4}' -f $Name,$p.ExitCode,$reply,$err.Result.Length,$pre)
        }
        Assert-True ($p.ExitCode -eq $Code -and $out.Result.Trim() -cmatch $Pattern -and -not $err.Result) $Name
    }finally{if(-not $p.HasExited){$p.Kill()};$p.Dispose()}
}
try{
    foreach($name in @('Test-OPAFastHistory.ps1','Invoke-OPAFastDiscovery.ps1','Fast1HistoryProjection.ps1','Fast1SafeHistoryPolicy.ps1','Fast1CandidateComparison.ps1','Fast1OriginalProofReaders.ps1','Fast1ProofReplay.ps1','Tests/Fast1gLeaseFixture.ps1','Fast2bPair.ps1')){
        $path=Join-Path (Split-Path $PSScriptRoot -Parent) $name
        $b=[IO.File]::ReadAllBytes($path);$tokens=$null;$errors=$null
        [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
        $bomOk=$b.Length -ge 3 -and $b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191
        Assert-True $bomOk ('UTF-8 BOM '+$name)
        if(@($errors).Count -ne 0){
            foreach($parseError in @($errors)){
                Write-Host ('FAST1 AST {0}:{1}:{2}: {3} ({4})' -f $name,$parseError.Extent.StartLineNumber,$parseError.Extent.StartColumnNumber,$parseError.Message,$parseError.ErrorId)
            }
        }
        Assert-True (@($errors).Count -eq 0) ('AST '+$name)
    }
    $d=New-Fixture 'empty';[void](Run-History $d 'ReadOnlyCompatible' 'empty copy')
    [void](Run-History $d 'NeedsReview' 'existing archive without index' 1)
    $d=New-Fixture 'completed';New-Completed $d;Index $d @((New-Row))
    $r=Run-History $d 'NeedsProofReview' 'completed shape never proof'
    $fixturePathMatches = $inputSource -ieq $src
    Write-Host ('FAST1 history fixture: counts source={0} exclusions={1} checkpoints={2}; fixture path matches GetFullPath={3}' -f $r.SourceIndexCount,$r.ExclusionCount,$r.CheckpointCount,$fixturePathMatches)
    Assert-True ($r.SourceIndexCount -eq 1 -and $r.ExclusionCount -eq 1) 'source index exclusion count'
    $d=New-Fixture 'enrichment';New-Completed $d
    Write-Text (Join-Path $d 'DuplicateIndex.json') (Json ([ordered]@{SchemaVersion='1.2';Entries=@((New-Row ''))}))
    Index $d @((New-Row));[void](Run-History $d 'NeedsProofReview' 'legacy empty archive identity enrichment')
    $d=New-Fixture 'foreign';New-Completed $d $other;Index $d @((New-Row 'B1' $other))
    $r=Run-History $d 'NeedsProofReview' 'foreign history scope';Assert-True ($r.SourceIndexCount -eq 0 -and $r.ExclusionCount -eq 0) 'foreign index not excluded from selected scope'
    $d=New-Fixture 'conflict';New-Completed $d;Index $d @((New-Row 'B1'),(New-Row 'B2'));[void](Run-History $d 'Blocked' 'conflicting duplicate index')
    $d=New-Fixture 'torn';Write-Text (Join-Path $d 'DuplicateIndex.jsonl') '{"SourceEntryId":"A1"}';[void](Run-History $d 'Blocked' 'torn JSONL')
    $d=New-Fixture 'badjson';Write-Text (Join-Path $d 'DuplicateIndex.jsonl') ('{bad}'+[char]10);[void](Run-History $d 'Blocked' 'malformed JSONL')
    $d=New-Fixture 'missingproof';New-Completed $d;Remove-Item -LiteralPath (Join-Path $d ($id+'.arch4.operations.jsonl'));Index $d @((New-Row));[void](Run-History $d 'Blocked' 'missing original proof')
    $d=New-Fixture 'count';New-Completed $d;[void](Run-History $d 'Blocked' 'index count mismatch')
    $d=New-Fixture 'pending';New-Completed $d
    $pending=[ordered]@{Schema='2.6.5-ARCH4.Pending.1';SourcePst=$src;SourceStoreId='STORE1';Profile='TestProfile';TransactionId=$id}
    Write-Text (Join-Path $d 'ARCH4.pending') (Json $pending);[void](Run-History $d 'NeedsSafeRecovery' 'matching Safe pending')
    $pending.SourceStoreId='FOREIGN';Write-Text (Join-Path $d 'ARCH4.pending') (Json $pending);[void](Run-History $d 'Blocked' 'foreign Safe pending')
    Write-Text (Join-Path $d 'Fast.pending') '{}';[void](Run-History $d 'Blocked' 'dual pending')
    $d=New-Fixture 'unknownfast';Write-Text (Join-Path $d 'Fast.pending') '{}';[void](Run-History $d 'Blocked' 'unknown Fast pending schema')
    $d=New-Fixture 'ledger';New-Completed $d
    Index $d @((New-Row))
    $ledger=[ordered]@{Schema='2.6.5-ARCH6f3a.Deferred.1';TransactionId=$id;SourcePst=$src;StoreId='STORE1';Profile='TestProfile';Rows=@([ordered]@{EntryId='D1'})}
    Write-Text (Join-Path $d ('ARCH6-deferred-'+$id+'.jsonl')) ((Json $ledger)+[char]10)
    $ledger.Schema='2.6.5-ARCH8a3.Held.1';$ledger.Rows=@([ordered]@{SourceEntryId='H1'})
    Write-Text (Join-Path $d ('ARCH8a3-held-'+$id+'.json')) (Json $ledger)
    $ledger.Schema='2.6.5-ARCH6f3c2.HistoricalThreat.1';$ledger.Rows=@([ordered]@{EntryId='T1'})
    Write-Text (Join-Path $d ('ARCH6-threat-'+$id+'.jsonl')) ((Json $ledger)+[char]10)
    $r=Run-History $d 'NeedsProofReview' 'ledger structural exclusions';Assert-True ($r.HeldCount -eq 1 -and $r.DeferredCount -eq 1 -and $r.ThreatCount -eq 1 -and $r.ExclusionCount -eq 4) 'all ledger dispositions excluded'
    $ledger.StoreId='FOREIGN';Write-Text (Join-Path $d ('ARCH6-threat-'+$id+'.jsonl')) ((Json $ledger)+[char]10);[void](Run-History $d 'Blocked' 'ledger store mismatch')
    $d=New-Fixture ('Unicode-'+[char]0x0422+[char]0x0435+[char]0x0441+[char]0x0442);[void](Run-History $d 'ReadOnlyCompatible' 'Unicode copy path')
    $req=(@('OPA-FAST1/3',$nonce,'1','1','AABB','CCDD','4F00750074006C006F006F006B00') -join [string][char]10)+[char]10
    Native '--validate-request' $req 0 ('^OPA-FAST1/3 '+$nonce+' ValidRequest '+$ExpectedBits+' 0$') 'native protocol and architecture'
    Native '--validate-request' $req 2 '^OPA-FAST1/3 - Blocked Protocol ' 'native duplicate UTF-8 preamble rejected' -ExtraBom
    Native '--validate-request' ($req.Replace('OPA-FAST1/3','OPA-FAST1/4')) 2 '^OPA-FAST1/3 - Blocked Version ' 'native unknown protocol'
    Native '--validate-request' ($req.Replace('AABB','AAB')) 2 '^OPA-FAST1/3 - Blocked Hex ' 'native odd hex'
    Native '--validate-request' ($req+'extra') 2 '^OPA-FAST1/3 - Blocked TrailingInput ' 'native trailing input'
    Native '--validate-request' ($req.Replace('AABB',('A'*8194))) 2 '^OPA-FAST1/3 - Blocked Protocol ' 'native oversized input'
    $profileHex='4F00750074006C006F006F006B00'
    Native '--validate-request' ($req.Replace($profileHex,'2204350441044204')) 0 ('^OPA-FAST1/3 '+$nonce+' ValidRequest '+$ExpectedBits+' 0$') 'native Unicode profile'
    Native '--validate-request' ($req.Replace($profileHex,'3DD800DE')) 0 ('^OPA-FAST1/3 '+$nonce+' ValidRequest '+$ExpectedBits+' 0$') 'native valid surrogate pair profile'
    Native '--validate-request' ($req.Replace($profileHex,'410000004200')) 2 '^OPA-FAST1/3 - Blocked ProfileEncoding ' 'native embedded NUL profile rejected'
    Native '--validate-request' ($req.Replace($profileHex,'00D8')) 2 '^OPA-FAST1/3 - Blocked ProfileEncoding ' 'native unpaired surrogate rejected'
    Native '--validate-request' ($req.Replace($profileHex,'41')) 2 '^OPA-FAST1/3 - Blocked ProfileEncoding ' 'native incomplete UTF16 profile rejected'
    Native '--validate-request' ($req.Replace($profileHex,('4100'*65))) 2 '^OPA-FAST1/3 - Blocked Protocol ' 'native overlong profile rejected'
    Native '--validate-request' ($req.Replace($profileHex,'')) 2 '^OPA-FAST1/3 - Blocked Hex ' 'native empty profile rejected'
    Native '--validate-request' ($req.Replace('OPA-FAST1/3','OPA-FAST1/1')) 2 '^OPA-FAST1/3 - Blocked Version ' 'native old profile-less protocol rejected'
    Native '--move' '' 2 '^OPA-FAST1/3 - Blocked Arguments ' 'native no writer command'
    Native '--probe' ($req.Replace(([string][char]10+'1'+[char]10+'1'+[char]10),([string][char]10+'4294967295'+[char]10+'1'+[char]10))) 2 ('^OPA-FAST1/3 '+$nonce+' Blocked ProcessIdentity ') 'native invalid Outlook process rejected before MAPI'
    $discovery=Join-Path $PSScriptRoot '..\Invoke-OPAFastDiscovery.ps1'
    $fake=& $discovery -SourcePst $src -ProfileName TestProfile -HelperPath $HelperPath -HelperSha256 ('0'*64) -ConfirmTestDiscovery
    Assert-True ($fake.Status -eq 'Blocked' -and -not $fake.WriterPermit -and $fake.MoveInvocations -eq 0) 'controller invalid source rejected before Outlook'
    # Execute the exact parser from the controller AST, without executing its
    # mandatory discovery parameters or attaching to a real Outlook instance.
    $tok=$null;$parseErrors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Resolve-Path -LiteralPath $discovery).Path,[ref]$tok,[ref]$parseErrors)
    $parser=$ast.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'ConvertFrom-OPAFast1NativeFailure'},$true)
    if(@($parseErrors).Count -ne 0 -or $null -eq $parser){throw 'Controller failure parser missing'}
    $functions=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst]},$true))
    $names=@($functions | ForEach-Object {$_.Name} | Sort-Object)
    Assert-True (($names -join '|') -ceq 'Assert-LocalFile|ConvertFrom-OPAFast1NativeFailure|Get-Context|Release-Com') 'controller functions present exactly once'
    . ([scriptblock]::Create($parser.Extent.Text))
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked IndependentLogon 2147746069") $nonce $false
    Assert-True ($failure.Reason -ceq 'NativeProbeBlocked' -and $failure.Stage -ceq 'IndependentLogon' -and $failure.HResult -ceq '0x80040115' -and $failure.Correlated) 'controller correlated MAPI HRESULT'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked ProcessIdentity 2147942405") $nonce $false
    Assert-True ($failure.Stage -ceq 'ProcessIdentity' -and $failure.HResult -ceq '0x80070005' -and $failure.Correlated) 'controller correlated identity refusal'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 'OPA-FAST1/3 - Blocked Protocol 2147942487' $nonce $false
    Assert-True ($failure.Stage -ceq 'Protocol' -and $failure.HResult -ceq '0x80070057' -and -not $failure.Correlated) 'controller uncorrelated early protocol failure'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $('f'*32) Blocked IndependentLogon 2147746069") $nonce $false
    Assert-True ($failure.Reason -ceq 'InvalidHelperFailureResponse' -and $null -eq $failure.Stage -and $null -eq $failure.HResult) 'controller wrong nonce discarded'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 'OPA-FAST1/3 - Blocked IndependentLogon 2147746069' $nonce $false
    Assert-True ($failure.Reason -ceq 'InvalidHelperFailureResponse' -and $null -eq $failure.Stage) 'controller uncorrelated late failure discarded'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked ArbitraryText 2147746069") $nonce $false
    Assert-True ($failure.Reason -ceq 'InvalidHelperFailureResponse' -and $null -eq $failure.Stage) 'controller unknown stage discarded'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked IndependentLogon 4294967296") $nonce $false
    Assert-True ($failure.Reason -ceq 'InvalidHelperFailureResponse' -and $null -eq $failure.HResult) 'controller uint32 overflow discarded'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked IndependentLogon 2147746069") $nonce $true
    Assert-True ($failure.Reason -ceq 'InvalidHelperOutput' -and $null -eq $failure.Stage) 'controller stderr discarded'
    $failure=ConvertFrom-OPAFast1NativeFailure (-1073741819) '' $nonce $false
    Assert-True ($failure.Reason -ceq 'NativeExitWithoutProtocol' -and $null -eq $failure.HResult) 'controller native crash no fabricated HRESULT'
    $failure=ConvertFrom-OPAFast1NativeFailure 3 'OPA-FAST1/3 - Blocked Unexpected 0' $nonce $false
    Assert-True ($failure.Stage -ceq 'Unexpected' -and $null -eq $failure.HResult -and -not $failure.Correlated) 'controller unexpected no fabricated HRESULT'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ('x'*257) $nonce $false
    Assert-True ($failure.Reason -ceq 'InvalidHelperOutput' -and $null -eq $failure.Stage) 'controller oversized failure discarded'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked ProfileMismatch 2147500037") $nonce $false
    Assert-True ($failure.Stage -ceq 'ProfileMismatch' -and $failure.HResult -ceq '0x80004005' -and $failure.Correlated) 'controller native profile mismatch reported'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 'OPA-FAST1/3 - Blocked ProfileEncoding 2147942487' $nonce $false
    Assert-True ($failure.Stage -ceq 'ProfileEncoding' -and -not $failure.Correlated) 'controller invalid profile encoding reported'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked LogonExport 2147942527") $nonce $false
    Assert-True ($failure.Stage -ceq 'LogonExport' -and $failure.HResult -ceq '0x8007007F' -and $failure.Correlated) 'controller missing MAPI export reported'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked IndependentLogon 2147500037") $nonce $false
    Assert-True ($failure.Stage -ceq 'IndependentLogon' -and $failure.HResult -ceq '0x80004005' -and $failure.Correlated) 'controller independent logon failure reported'
    Assert-True ($fake.NativeLogonMode -ceq 'ExplicitNonMessagingNewSession' -and -not $fake.NativeProfileMatched -and -not $fake.SharedSessionIdentityProven) 'controller configured mode is not successful session proof'
    Native '--validate-request' ($req.Replace('OPA-FAST1/3','OPA-FAST1/2')) 2 '^OPA-FAST1/3 - Blocked Version ' 'native previous loader protocol rejected'
    foreach($stage in @('SystemMapiPath','SystemMapiLoad','SystemMapiExport')){
        $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked $stage 2147942527") $nonce $false
        Assert-True ($failure.Stage -ceq $stage -and $failure.HResult -ceq '0x8007007F' -and $failure.Correlated) ('controller system loader failure '+$stage)
    }
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/2 $nonce Blocked IndependentLogon 2147500037") $nonce $false
    Assert-True ($failure.Reason -ceq 'InvalidHelperFailureResponse' -and $null -eq $failure.Stage) 'controller previous loader response rejected'
    Assert-True ($fake.NativeLoaderMode -ceq 'SystemMapi32Only' -and -not $fake.NativeProfileMatched -and -not $fake.WriterPermit) 'controller configured loader mode not proof of successful load'
    Native '--selftest-profile-status' $req 0 ('^OPA-FAST1/3 '+$nonce+' ProfileStatusTests '+$ExpectedBits+' 10$') 'native ANSI status name decoding and comparison (10 fixed cases)'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked ProfileNameEncoding 2147942487") $nonce $false
    Assert-True ($failure.Stage -ceq 'ProfileNameEncoding' -and $failure.HResult -ceq '0x80070057' -and $failure.Correlated) 'controller invalid status name encoding reported'
    $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked ProfileTable 2147746051") $nonce $false
    Assert-True ($failure.Stage -ceq 'ProfileTable' -and $failure.HResult -ceq '0x80040103' -and $failure.Correlated) 'controller MAPI bad charwidth reported'
    $parityReq=$req+"2`nAABB`nR`nCCDD`nS`n"
    Native '--validate-parity-request' $parityReq 0 ('^OPA-FAST1/3 '+$nonce+' ValidParityRequest '+$ExpectedBits+' 2$') 'native parity folder request'
    Native '--validate-parity-request' ($parityReq.Replace('CCDD','AABB')) 2 '^OPA-FAST1/3 - Blocked FolderRequest ' 'native duplicate parity folder rejected'
    Native '--validate-parity-request' ($parityReq.Replace([string][char]10+'S'+[char]10,[string][char]10+'X'+[char]10)) 2 '^OPA-FAST1/3 - Blocked FolderRequest ' 'native invalid parity date mode'
    $parityFile=Join-Path $PSScriptRoot '../Fast1Parity.ps1'
    $pt=$null;$pe=$null;$pa=[Management.Automation.Language.Parser]::ParseFile((Resolve-Path -LiteralPath $parityFile).Path,[ref]$pt,[ref]$pe)
    Assert-True (@($pe).Count -eq 0) 'parity PowerShell AST'
    . (Join-Path $PSScriptRoot '../Fast1CandidateComparison.ps1')
    $row=[pscustomobject]@{EntryID='AA';FolderId='BB';ArchiveDate=[datetime]'2020-01-01';Route='2020/Q1'}
    $cmp=Compare-Fast1CandidateSets -Safe @($row) -Native @($row) -BatchSize 500
    Assert-True ($cmp.Equal -and $cmp.RankMismatch -eq 0) 'parity exact candidate match'
    $cmp=Compare-Fast1CandidateSets -Safe @($row) -Native @() -BatchSize 500
    Assert-True (-not $cmp.Equal -and $cmp.SafeOnly -eq 1 -and $cmp.RankMismatch -eq 1) 'parity missing candidate'
    $other=[pscustomobject]@{EntryID='AA';FolderId='BB';ArchiveDate=[datetime]'2020-01-02';Route='2020/Q2'}
    $cmp=Compare-Fast1CandidateSets -Safe @($row) -Native @($other) -BatchSize 500
    Assert-True (-not $cmp.Equal -and $cmp.DateMismatch -eq 1 -and $cmp.RouteMismatch -eq 1) 'parity date and route mismatch'
    Native '--selftest-parity-folders' $req 0 ('^OPA-FAST1/3 '+$nonce+' ParityFolderTests '+$ExpectedBits+' 7$') 'native direct folder ancestry and uniqueness (7 fixed cases)'
    foreach($stage in @('ParityHierarchyId','ParityHierarchyDuplicate','ParityFolderCompare','ParityFolderMissing','ParityFolderAmbiguous','ParityFolderReuse','ParityCompareLimit')){
        $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked $stage 2147500037") $nonce $false
        Assert-True ($failure.Stage -ceq $stage -and $failure.HResult -ceq '0x80004005' -and $failure.Correlated) ('controller folder resolution failure '+$stage)
    }
    foreach($stage in @('ParityRequestedOpen','ParityParentOpen','ParityFolderType','ParityFolderProps','ParityCanonicalId','ParityRecordKey','ParityFolderStore','ParityCanonicalMismatch','ParityParentId','ParityParentCycle','ParityParentLimit')){
        $failure=ConvertFrom-OPAFast1NativeFailure 2 ("OPA-FAST1/3 $nonce Blocked $stage 2147500037") $nonce $false
        Assert-True ($failure.Stage -ceq $stage -and $failure.HResult -ceq '0x80004005' -and $failure.Correlated) ('controller direct folder failure '+$stage)
    }
    # Structural-only fixtures: deliberately not original proof.
    $d=New-Fixture 'historyProjection';New-Completed $d;Index $d @((New-Row))
    $ledger=[ordered]@{Schema='2.6.5-ARCH6f3a.Deferred.1';TransactionId=$id;SourcePst=$src;StoreId='STORE1';Profile='TestProfile';Rows=@(
        [ordered]@{EntryId='D1';Reason='FolderRouteUnavailable';Message='fixture';Time='2000-01-01T00:00:00Z'},
        [ordered]@{EntryId='D2';Reason='AttachmentSizeUnsupported';Message='fixture';Time='2000-01-01T00:00:00Z'},
        [ordered]@{EntryId='D3';Reason='SemanticReadUnavailable';Message='fixture';Time='2099-01-01T00:00:00Z'}
    )}
    Write-Text (Join-Path $d ('ARCH6-deferred-'+$id+'.jsonl')) ((Json $ledger)+[char]10)
    $candidates=@(foreach($key in @('A1','D1','D2','D3','F1')){[pscustomobject]@{EntryID=$key;FolderId='BB';ArchiveDate=[datetime]'2020-01-01';Route='2020/Q1'}})
    $before=@(Get-ChildItem -LiteralPath $d -File | Sort-Object Name | ForEach-Object {(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash})
    $r=& $probe -HistoryDirectory $d @opts -CompareCandidates -SafeCandidates $candidates -NativeCandidates $candidates
    Assert-True ($r.Status -ceq 'NeedsProofReview' -and $r.HistoryProjectionStatus -ceq 'Matched' -and $r.ReferenceIndexMatches -and $r.HistoryIntersectionCount -eq 4 -and $r.SafeProjectedCandidates -eq 1 -and $r.NativeProjectedPhase -ceq 'Ordinary') 'history ordinary candidates before retry'
    Assert-True ($r.RetryEligibleLedgerIds -eq 1 -and $r.RetryCooldownLedgerIds -eq 1 -and $r.TerminalDeferredLedgerIds -eq 1 -and -not $r.FullProofReplayPerformed -and -not $r.WriterPermit) 'history original retry cooldown and terminal distinction'
    $only=@($candidates | Where-Object {$_.EntryID -ne 'F1'})
    $r=& $probe -HistoryDirectory $d @opts -CompareCandidates -SafeCandidates $only -NativeCandidates $only
    Assert-True ($r.HistoryProjectionStatus -ceq 'Matched' -and $r.NativeProjectedPhase -ceq 'Retry' -and $r.NativeProjectedCandidates -eq 1) 'history retry only after ordinary exhaustion'
    $r=& $probe -HistoryDirectory $d @opts -CompareCandidates -SafeCandidates @() -NativeCandidates @()
    Assert-True ($r.HistoryProjectionStatus -ceq 'EmptyMatched' -and $r.NativeProjectedPhase -ceq 'None') 'history empty not positive proof'
    $r=& $probe -HistoryDirectory $d @opts -CompareCandidates -SafeCandidates $candidates -NativeCandidates $only
    Assert-True ($r.HistoryProjectionStatus -ceq 'Mismatch' -and -not $r.ProjectedSetsMatch) 'history projected mismatch'
    $after=@(Get-ChildItem -LiteralPath $d -File | Sort-Object Name | ForEach-Object {(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash})
    Assert-True (($before -join '|') -ceq ($after -join '|')) 'history projection source files unchanged'
    [void][IO.Directory]::CreateDirectory((Join-Path $d 'FastHistory'))
    $r=& $probe -HistoryDirectory $d @opts -CompareCandidates -SafeCandidates $candidates -NativeCandidates $candidates
    Assert-True ($r.Status -ceq 'Blocked' -and $r.HistoryProjectionStatus -ceq 'NotEvaluated') 'history unknown Fast owner blocked'
    $date=[datetime]'2020-01-01T00:00:00'
    $cut=$date.AddYears(1)
    function Candidate([string]$Id,[datetime]$Date,[string]$Route='2020/Q1',[string]$Folder='BB'){
        [pscustomobject]@{EntryID=$Id;FolderId=$Folder;ArchiveDate=$Date;Route=$Route}
    }
    $s=Candidate 'AA' $date
    $n=Candidate 'AA' $date.AddTicks(1)
    $cmp=Compare-Fast1CandidateSets -Safe @($s) -Native @($n) -BatchSize 500 -AllowDateTolerance -Cutoff $cut
    Assert-True ($cmp.Equal -and $cmp.DateToleranceAccepted -eq 1 -and $cmp.NativeUnadjustedDateMismatch -eq 1 -and $cmp.DateDeltaMaxTicks -eq 1 -and $n.ArchiveDate.Ticks -eq $date.AddTicks(1).Ticks) '100ns accepted without mutating dates'
    $n.ArchiveDate=$date.AddSeconds(1)
    $cmp=Compare-Fast1CandidateSets -Safe @($s) -Native @($n) -BatchSize 500 -AllowDateTolerance -Cutoff $cut
    Assert-True ($cmp.Equal -and $cmp.DateToleranceAccepted -eq 1) 'one second inclusive'
    $n.ArchiveDate=$date.AddSeconds(1).AddTicks(1)
    $cmp=Compare-Fast1CandidateSets -Safe @($s) -Native @($n) -BatchSize 500 -AllowDateTolerance -Cutoff $cut
    Assert-True (-not $cmp.Equal -and $cmp.DateMismatch -eq 1) 'over one second remains mismatch'
    $n.ArchiveDate=$date.AddHours(1)
    $cmp=Compare-Fast1CandidateSets -Safe @($s) -Native @($n) -BatchSize 500 -AllowDateTolerance -Cutoff $cut
    Assert-True (-not $cmp.Equal -and $cmp.DateMismatch -eq 1) 'timezone scale discrepancy remains mismatch'
    $n.ArchiveDate=$date.AddMilliseconds(1)
    $cmp=Compare-Fast1CandidateSets -Safe @($s) -Native @($n) -BatchSize 500
    Assert-True (-not $cmp.Equal -and $cmp.DateMismatch -eq 1) 'Safe snapshot drift remains exact'
    $n.Route='2020/Q2'
    $cmp=Compare-Fast1CandidateSets -Safe @($s) -Native @($n) -BatchSize 500 -AllowDateTolerance -Cutoff $cut
    Assert-True (-not $cmp.Equal -and $cmp.RouteMismatch -eq 1 -and $cmp.DateToleranceAccepted -eq 0) 'different destination remains mismatch'
    $n.Route=$s.Route;$n.FolderId='CC'
    $cmp=Compare-Fast1CandidateSets -Safe @($s) -Native @($n) -BatchSize 500 -AllowDateTolerance -Cutoff $cut
    Assert-True (-not $cmp.Equal -and $cmp.RouteMismatch -eq 1) 'different source folder remains mismatch'
    $q=[datetime]'2020-04-01T00:00:00'
    $cmp=Compare-Fast1CandidateSets -Safe @((Candidate 'AA' $q.AddTicks(-1))) -Native @((Candidate 'AA' $q)) -BatchSize 500 -AllowDateTolerance -Cutoff $cut
    Assert-True (-not $cmp.Equal -and $cmp.RouteMismatch -eq 1 -and $cmp.DateToleranceAccepted -eq 0) 'quarter boundary remains strict even with equal route text'
    $cmp=Compare-Fast1CandidateSets -Safe @((Candidate 'AA' $cut.AddMilliseconds(-100))) -Native @((Candidate 'AA' $cut)) -BatchSize 500 -AllowDateTolerance -Cutoff $cut
    Assert-True (-not $cmp.Equal -and $cmp.CutoffMismatch -eq 1) 'age boundary remains strict'
    $left=@((Candidate 'AA' $date),(Candidate 'BB' $date.AddMilliseconds(500)))
    $right=@((Candidate 'AA' $date.AddMilliseconds(600)),(Candidate 'BB' $date.AddMilliseconds(100)))
    $cmp=Compare-Fast1CandidateSets -Safe $left -Native $right -BatchSize 1 -AllowDateTolerance -Cutoff $cut
    Assert-True ($cmp.Equal -and $cmp.UnadjustedRankMismatch -eq 1 -and $cmp.NearTieRankAccepted -eq 1) 'near tie at batch boundary accepted'
    $right[1].ArchiveDate=$date.AddSeconds(-2)
    $cmp=Compare-Fast1CandidateSets -Safe $left -Native $right -BatchSize 1 -AllowDateTolerance -Cutoff $cut
    Assert-True (-not $cmp.Equal -and $cmp.RankMismatch -eq 1) 'distant reorder remains mismatch'
    $cmp=Compare-Fast1CandidateSets -Safe @($s) -Native @((Candidate 'CC' $date)) -BatchSize 1 -AllowDateTolerance -Cutoff $cut
    Assert-True (-not $cmp.Equal -and $cmp.SafeOnly -eq 1 -and $cmp.NativeOnly -eq 1 -and $cmp.NearTieRankAccepted -eq 0) 'different identity never a near tie'
    . (Join-Path $PSScriptRoot '../Fast1HistoryProjection.ps1')
    $r=Compare-Fast1HistoryProjection -SafeCandidates @($s) -NativeCandidates @((Candidate 'AA' $date.AddMilliseconds(500))) -ReferenceIndexIds @() -FastIndexIds @() -DeferredIds @() -HeldIds @() -ThreatIds @() -RetryIds @() -BatchSize 500
    Assert-True ($r.ProjectedSetsMatch -and $r.HistoryDateToleranceAccepted -eq 1 -and $r.HistoryMetadataMismatch -eq 0) 'history projection uses same one second contract'
    # FAST1g original recorded-proof fixture: one reconciled move. No PST.
    $d=New-Fixture 'replay'
    $w=[ordered]@{Schema='2.6.5-ARCH2b.MailSemanticWitness.1';ItemClass=43}
    foreach($key in @('InternetMessageIdSha256','SubjectSha256','SenderSha256','ToSha256','CcSha256','BccSha256','OrderedRecipientDigestSha256','BodySha256','HtmlBodySha256','CategoriesSha256')){$w[$key]='a'*64}
    foreach($key in @('BodyUtf16Length','HtmlBodyUtf16Length','RecipientCount','AttachmentCount','ReceivedUtcTicks','SentUtcTicks','MailItemSizeDiagnosticBytes')){$w[$key]=0}
    $w.UnRead=$false;$w.Attachments=@()
    $plan=[ordered]@{EntryId='A1';SourceFolderPath='\Inbox';InternetMessageId='fixture';Subject='fixture';Sender='fixture';Size=1;ArchiveDate='2020-01-01T00:00:00'}
    $cp=[ordered]@{TransactionId=$id;SourcePst=$src;SchemaVersion='2.5.4';Status='Completed';Verified=1;Executed=1;Planned=1;Limit=500;PlannedItems=@($plan);Skipped=0;SkippedEntryIds=@();SkippedItems=@()}
    Write-Text (Join-Path $d ($id+'.json')) (Json $cp)
    $steps=@(
        [ordered]@{Step='ARCH4 Batch Started';EntryId=''},
        [ordered]@{Step='Candidates';EntryId=''},
        [ordered]@{Step='Move Started';EntryId='A1';SourceFolderPath='\Inbox';ArchivePst=$archive;TargetFolderPath='\Archive\2025';SourceSemanticWitness=$w;ReceivedTime='2020-01-01T00:00:00'},
        [ordered]@{Step='ARCH4 Move Returned';EntryId='A1';SourceFolderPath='\Inbox';ArchivePst=$archive;TargetFolderPath='\Archive\2025';ArchiveEntryId='B1'},
        [ordered]@{Step='ARCH4 Awaiting Restart';EntryId=''},
        [ordered]@{Step='ARCH4 Batch Verified';EntryId=''}
    )
    Write-Text (Join-Path $d ($id+'.steps.jsonl')) ((@($steps | ForEach-Object {Json $_}) -join [string][char]10)+[char]10)
    . (Join-Path $PSScriptRoot '../Fast1OriginalProofReaders.ps1')
    $opLines=@(foreach($seq in 1..2){
        $event=[ordered]@{SchemaVersion='1.0';TransactionId=$id;OperationId='A1';OperationKind='MailMove';Sequence=$seq;Phase=$(if($seq -eq 1){'Intent'}else{'Reconciled'});SourceEntryId='A1';ArchiveEntryId=$(if($seq -eq 1){''}else{'B1'});SourceStoreId='STORE1';ArchivePst=$archive;SourceFolderPath='\Inbox';TargetFolderPath='\Archive\2025'}
        $bytes=[Text.Encoding]::UTF8.GetBytes((Json $event))
        Json ([ordered]@{V=1;Payload=[Convert]::ToBase64String($bytes);Sha256=(Get-OPAOperationJournalSha256 -Bytes $bytes)})
    })
    $opFile=Join-Path $d ($id+'.arch4.operations.jsonl')
    Write-Text $opFile (($opLines -join [string][char]10)+[char]10)
    Index $d @((New-Row))
    Write-Text (Join-Path $d 'DuplicateIndex.ARCH8e4b.cache.bin') 'not authoritative'
    $r=& $probe -HistoryDirectory $d @opts -ReplayProofs
    Assert-True ($r.ProofReplayStatus -ceq 'RecordedProofMatched' -and $r.RecordedProofReplayMatched -and $r.ReplayedVerifiedReceipts -eq 1 -and $r.ReplayedOperationEvents -eq 2 -and $r.OriginalLedgerPolicyReplayed -and $r.OriginalExclusionSetMatches -and $r.SnapshotUnchanged -and -not $r.FullProofValidated -and -not $r.WriterPermit) 'original proof readers replay reconciled fixture'
    Assert-True ($r.UnknownEntryCategories -ceq 'DerivedIndexCache:1' -and $r.UnclassifiedEntries -eq 0) 'known cache classified without trusting it'
    Write-Text (Join-Path $d 'unknown.dat') 'fixture'
    $r=& $probe -HistoryDirectory $d @opts -ReplayProofs
    Assert-True ($r.ProofReplayStatus -ceq 'MatchedWithUnclassifiedEntries' -and $r.UnclassifiedEntries -eq 1) 'unclassified evidence not silently accepted'
    Index $d @((New-Row 'B2'))
    $r=& $probe -HistoryDirectory $d @opts -ReplayProofs
    Assert-True ($r.ProofReplayStatus -ceq 'NeedsReview' -and $r.ReplayFailedCheckpoints -eq 1 -and $r.ProofReplayFailures -ceq 'IndexReceipt:1') 'original replay rejects different destination identity'
    Index $d @((New-Row))
    $bad=ConvertFrom-Json -InputObject $opLines[0];$bad.Sha256='0'*64
    Write-Text $opFile (((Json $bad)+[char]10+$opLines[1])+[char]10)
    $r=& $probe -HistoryDirectory $d @opts -ReplayProofs
    Assert-True ($r.ProofReplayStatus -ceq 'NeedsReview' -and $r.ProofReplayFailures -ceq 'OperationEnvelope:1') 'original envelope hash rejects tampered evidence'
    . (Join-Path $PSScriptRoot 'Fast1gLeaseFixture.ps1')
    $r=Test-Fast1gLeaseFixture -FixtureDirectory (New-Fixture 'lease')
    Assert-True ($r.ConcurrentSafeLeaseDenied -and $r.LeaseReopenAfterRelease -and -not $r.PersistentLegacyWriterFenceProven -and -not $r.WriterPermit) 'shared lease fixture denies concurrent open not persistent fence'
    # FAST2b pair protocol checks; synthetic only, no real store.
    Native '--selftest-pair-keys' $req 0 ('^OPA-FAST1/3 '+$nonce+' PairKeyTests '+$ExpectedBits+' 4$') 'native pair key uniqueness and missing key cases'
    $pairReq=$req+("AA"+[char]10+"BB"+[char]10+"CC"+[char]10+"DD"+[char]10)
    Native '--validate-pair-request' $pairReq 0 ('^OPA-FAST1/3 '+$nonce+' ValidPairRequest '+$ExpectedBits+'$') 'native pair request'
    Native '--validate-pair-request' ($req+"AA"+[char]10) 2 '^OPA-FAST1/3 - Blocked (Protocol|Hex) [0-9]+$' 'native truncated pair request'
    . (Join-Path $PSScriptRoot '../Fast2bPair.ps1')
    $report="OPA-FAST1/3 $nonce PairKeys $ExpectedBits 10 20 1 2 1 2 0 0 0 0 3 1"
    $r=ConvertFrom-Fast2bPairReport -Output $report -Nonce $nonce
    Assert-True ($r.SourceRows -eq 10 -and $r.DestinationRows -eq 20 -and $r.SharedDistinctSearchKeys -eq 3) 'pair report correlated counts'
    $rejected=$false;try{ConvertFrom-Fast2bPairReport -Output ($report -replace ' 3 1$',' 9 1') -Nonce $nonce | Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'pair report impossible intersection rejected'
    $rejected=$false;try{ConvertFrom-Fast2bPairReport -Output $report -Nonce ('f'*32) | Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'pair report wrong nonce rejected'
    Write-Host "FAST1 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
}finally{Remove-Item -LiteralPath $root -Recurse -Force}
