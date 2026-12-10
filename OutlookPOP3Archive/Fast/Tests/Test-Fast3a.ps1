#requires -Version 5.1
[CmdletBinding()]param([Parameter(Mandatory=$true)][string]$ObserverHelper)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Fast3aRecovery.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
$base=Join-Path $env:TEMP ('OPA-Fast3a-Test-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($base)
$root=Join-Path $base ('OPA-FAST2C-'+('b'*32));[void][IO.Directory]::CreateDirectory($root)
$root=Get-Fast2cLocalPath $root $true
try{
    foreach($name in @('Fast3aRecovery.ps1','Invoke-OPAFast3aRecovery.ps1','Tests/Test-Fast3a.ps1')){
        $path=Join-Path (Split-Path $PSScriptRoot -Parent) $name;$b=[IO.File]::ReadAllBytes($path);$tok=$null;$err=$null
        [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tok,[ref]$err)
        Check ($b.Length -ge 3 -and $b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
        Check (@($err).Count -eq 0) ('AST '+$name)
    }
    $nonce='a'*32;$profile=[BitConverter]::ToString([Text.Encoding]::Unicode.GetBytes('OPA-FAST2C')).Replace('-','')
    $ctx=[pscustomobject][ordered]@{Pid=123;Start=456;Store='01';Root='02';ProfileHex=$profile;SourceFolder='03';DestinationStore='04';DestinationRoot='05';DestinationFolder='06'}
    $backup=[pscustomobject]@{Schema='OPA.Fast2c.Backup.1';SourceName='Fast2c-source.pst';BackupName='Fast2c-source.backup.pst';OriginalSha256=('a'*64);Length=5}
    $owner=[pscustomobject]@{Schema='OPA.Fast2c.Owner.1';Nonce=$nonce;Profile='OPA-FAST2C';SourcePst=(Join-Path $root 'Fast2c-source.pst');DestinationPst=(Join-Path $root 'Fast2c-destination.pst');BackupSha256=$backup.OriginalSha256;Context=$ctx;ReducedVerificationAccepted=$true}
    $items=@([pscustomobject]@{EntryId='AA';SearchKey='11';DateFileTime=110},[pscustomobject]@{EntryId='BB';SearchKey='22';DateFileTime=120})
    $intent=[pscustomobject]@{Schema='OPA.Fast2c.Intent.1';Nonce=$nonce;Year=2026;Quarter=3;SourceFolderName='Inbox';LowerFileTime=100;UpperFileTime=200;Context=$ctx;Items=$items;RequestSha256=''}
    # Independent fixed protocol text, not produced by the recovery builder.
    $request=(@('OPA-FAST2C/1',$nonce,'123','456','01','02',$profile,'03','04','05','06','100','200','10','2','AA','11','110','BB','22','120') -join [string][char]10)+[char]10
    $intent.RequestSha256=Get-Fast2cHash ([Text.Encoding]::ASCII.GetBytes($request))
    $ret=[pscustomobject]@{Schema='OPA.Fast2c.Return.1';Nonce=$nonce;ProviderHResult=0;MoveInvocations=1}
    $obsText=(@("OPA-FAST2C/1 $nonce Observed 2 0 0 0 2",'M CC','M DD') -join [string][char]10)
    $obs=ConvertFrom-Fast2cObservation $obsText $nonce $items
    $out=[pscustomobject]@{Schema='OPA.Fast2c.Outcome.1';Nonce=$nonce;ProviderHResult=0;Observation=$obs}
    $records=@{backup=$backup;owner=$owner;intent=$intent;return=$ret;outcome=$out}
    foreach($name in $records.Keys){Write-Fast2cEvidence (Join-Path $root ('Fast2c.'+$name+'.json')) $records[$name]}
    [IO.File]::WriteAllBytes((Join-Path $root 'Fast2c-source.backup.pst'),[byte[]]@(49,50,51,52,53))
    Check ((Get-Item -LiteralPath (Join-Path $root 'Fast2c-source.backup.pst')).Length -eq 5) 'fixture backup exact byte length'
    [IO.File]::WriteAllBytes((Join-Path $root 'Fast2c.pilot.lease'),[byte[]]@())
    # The evidence path must resolve to this exact existing directory and
    # fixed filename, including when the source/destination are not attached.
    Assert-Fast3aRecordedPath (Join-Path $root 'Fast2c-source.pst') $root 'Fast2c-source.pst'
    Check $true 'canonical owner path accepted without opening PST'
    Assert-Fast3aRecordedPath ([IO.Path]::Combine($root,'.','Fast2c-source.pst')) $root 'Fast2c-source.pst'
    Check $true 'equivalent normalized owner parent accepted'
    Reject {Assert-Fast3aRecordedPath (Join-Path $base 'Fast2c-source.pst') $root 'Fast2c-source.pst'} 'different owner parent rejected'
    Reject {Assert-Fast3aRecordedPath (Join-Path $root 'Fast2c-destination.pst') $root 'Fast2c-source.pst'} 'different owner filename rejected'
    $snapshot=Read-Fast3aSnapshot $root
    try{
        $state=Get-Fast3aJournalState $snapshot.Records $root
        Check ($state.JournalStatus -ceq 'RecordedComplete' -and $state.RequestHashMatched -and $state.OriginalLimit -eq 10 -and $state.Planned -eq 2) 'original request hash reconstructed including omitted limit'
        Check ($state.HistoricalMoveInvocations -eq 1 -and $state.RecordedObservation.MovedObserved -eq 2) 'sealed historical return and outcome correlated'
        Check (Test-Fast3aSnapshotUnchanged $snapshot $root) 'read-only snapshot unchanged'
        $r=Compare-Fast3aRecovery $state $obs
        Check ($r.Status -ceq 'RecordedOutcomeReobserved' -and $r.HistoricalOutcomeMatched -and $r.RecordedOutcomeMismatches -eq 0) 'completed historical observation matches'
        $changed=ConvertFrom-Fast2cObservation ($obsText.Replace('M DD','M EE')) $nonce $items
        $r=Compare-Fast3aRecovery $state $changed
        Check ($r.Status -ceq 'RecordedOutcomeChanged' -and -not $r.HistoricalOutcomeMatched -and $r.RecordedOutcomeMismatches -eq 1) 'changed destination identity not silently accepted'
    }finally{Close-Fast3aSnapshot $snapshot}
    $cli=Join-Path (Split-Path $PSScriptRoot -Parent) 'Invoke-OPAFast3aRecovery.ps1'
    $r=& $cli -PilotRoot $root
    # Only synthetic fixture aggregate diagnostics; never real identifiers.
    Write-Host ('FAST3a offline controller result: '+(ConvertTo-Json -InputObject $r -Compress -Depth 4))
    Check ($r.Status -ceq 'RecordedComplete' -and $r.SnapshotUnchanged -and $r.RequestHashMatched -and -not $r.LiveObservationPerformed -and -not $r.BackupHashVerifiedThisRun -and $r.MoveInvocations -eq 0 -and -not $r.NextGroupAuthorized) 'offline controller no Outlook and no backup rehash'
    $r=& $cli -PilotRoot $root -VerifyBackup
    Write-Host ('FAST3a backup fixture result: '+(ConvertTo-Json -InputObject $r -Compress -Depth 4))
    Check ($r.Status -ceq 'Blocked' -and $r.Reason -ceq 'RecoveryBackupHash') 'optional backup verification rejects changed backup'
    $without=$records.Clone();$without.Remove('return');$without.Remove('outcome')
    $state=Get-Fast3aJournalState $without $root
    Check ($state.JournalStatus -ceq 'IntentWithoutReturn' -and $null -eq $state.HistoricalMoveInvocations) 'missing return and outcome preserves unknown invocation'
    $r=Compare-Fast3aRecovery $state $obs
    Check ($r.Status -ceq 'RecoveryObservedNoOutcome' -and $r.MovedObserved -eq 2 -and -not $r.HistoricalOutcomeMatched) 'missing outcome can be observed without a fabricated receipt'
    $partial=ConvertFrom-Fast2cObservation (@("OPA-FAST2C/1 $nonce Observed 1 1 0 1 1",'M CC','N') -join [string][char]10) $nonce $items
    $r=Compare-Fast3aRecovery $state $partial
    Check ($r.Status -ceq 'RecoveryObservedNoOutcome' -and $r.MovedObserved -eq 1 -and $r.NotMovedObserved -eq 1) 'partial group distinguished'
    $ambiguous=ConvertFrom-Fast2cObservation (@("OPA-FAST2C/1 $nonce Observed 1 0 1 1 1",'M CC','U') -join [string][char]10) $nonce $items
    $r=Compare-Fast3aRecovery $state $ambiguous
    Check ($r.Status -ceq 'RecoveryRequired' -and $r.Unknown -eq 1) 'unknown group remains unresolved'
    $without['return']=$ret
    Check ((Get-Fast3aJournalState $without $root).JournalStatus -ceq 'ReturnWithoutOutcome') 'return without outcome replay'
    $without.Remove('return');$without.Remove('intent')
    Check ((Get-Fast3aJournalState $without $root).JournalStatus -ceq 'OwnerOnly') 'owner without intent no observation'
    $without['outcome']=$out
    Reject {Get-Fast3aJournalState $without $root} 'outcome without intent blocked'
    $without=$records.Clone();$without.Remove('owner')
    Reject {Get-Fast3aJournalState $without $root} 'intent without owner blocked'
    $without=$records.Clone();$without.Remove('return')
    Reject {Get-Fast3aJournalState $without $root} 'outcome without return blocked'
    $saved=$intent.RequestSha256;$intent.RequestSha256='0'*64
    Reject {Get-Fast3aJournalState $records $root} 'request hash mismatch blocked'
    $intent.RequestSha256=$saved
    $out.Nonce='f'*32
    Reject {Get-Fast3aJournalState $records $root} 'outcome nonce mismatch blocked'
    $out.Nonce=$nonce
    $obs.Rows[1].ArchiveEntryId='CC'
    Reject {Get-Fast3aJournalState $records $root} 'duplicate archive receipt blocked'
    $obs.Rows[1].ArchiveEntryId='DD'
    $newCtx=[pscustomobject]@{};foreach($p in $ctx.PSObject.Properties){$newCtx | Add-Member NoteProperty $p.Name $p.Value}
    $newCtx.Pid=999;$newCtx.Start=888
    Assert-Fast3aContextEqual $ctx $newCtx -AllowNewProcess
    Check $true 'new process allowed with exact persisted folder identities'
    Reject {Assert-Fast3aContextEqual $ctx $newCtx} 'in-flight process drift blocked'
    $newCtx.DestinationFolder='FF'
    Reject {Assert-Fast3aContextEqual $ctx $newCtx -AllowNewProcess} 'changed folder after restart blocked'
    $path=Join-Path $root 'Fast2c.outcome.json';[IO.File]::WriteAllText($path,'{')
    Reject {Read-Fast3aSnapshot $root} 'torn evidence blocked'
    $r=Invoke-Fast2cNative $ObserverHelper '--validate-move' $request 15
    Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq "OPA-FAST2C/1 $nonce Valid 2") 'observer accepts exact original claim protocol'
    $r=Invoke-Fast2cNative $ObserverHelper '--move' '' 15
    Check ($r.ExitCode -eq 2 -and $r.Output.Trim() -cmatch '^OPA-FAST2C/1 - Blocked Arguments [0-9]+$') 'observer rejects move before logon'
    $r=Invoke-Fast2cNative $ObserverHelper '--selftest' '' 15
    Check ($r.ExitCode -eq 0 -and $r.Output.Trim() -ceq 'OPA-FAST2C/1 SelfTest 6') 'observer native correlation fixtures'
    Write-Host "FAST3a PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
}finally{Remove-Item -LiteralPath $base -Recurse -Force}
