#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$passed=0
function Confirm-Fixture([bool]$Ok,[string]$Name){
    if(-not $Ok){throw "FAIL $Name"}
    Write-Host "PASS $Name"
    $script:passed++
}
foreach($name in @('Fast6e1aSelector.ps1','Fast6e1aStability.ps1','Test-OPAFast6e1aSynthetic.ps1','Fast6e1a.Tests.ps1')){
    $path=Join-Path $PSScriptRoot $name
    $b=[IO.File]::ReadAllBytes($path)
    $tok=$null
    $err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tok,[ref]$err)
    Confirm-Fixture ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Confirm-Fixture (@($err).Count -eq 0) ('AST '+$name)
}
. (Join-Path $PSScriptRoot 'Fast6e1Parity.ps1')
$expected=(Get-Command Get-OPAARCH8e5aRankedFolderRows).Definition.Replace('Rows=$visited;Blocks=','SeenIds=$seen;Rows=$visited;Blocks=')
$actual=(Get-Command Get-Fast6e1aFolderRows).Definition
Confirm-Fixture ($actual.Replace([string][char]13,'') -ceq $expected.Replace([string][char]13,'')) 'identical frozen scan except retained identity set'

function New-FixtureFolder([string]$Id,[string[]]$Ids){
    $set=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($x in $Ids){[void]$set.Add($x)}
    [pscustomobject]@{Id=$Id;Path=$Id;Sent=$false;Count=$set.Count;SeenIds=$set}
}
function New-FixtureCandidate([string]$Id='AA',[datetime]$Date=$old,[string]$Folder='01'){
    [pscustomobject]@{EntryID=$Id;FolderId=$Folder;Route='Q2';ArchiveDate=$Date}
}
function New-FixtureSnapshot([string[]]$Ids,[string[]]$Other=@()){
    [pscustomobject]@{Rows=($Ids.Count+$Other.Count);Candidates=@(New-FixtureCandidate);Folders=@((New-FixtureFolder '01' $Ids),(New-FixtureFolder '02' $Other))}
}
function New-FixtureMetadata([string[]]$Ids){
    $m=@{}
    foreach($x in $Ids){$m[$x]=[pscustomobject]@{FolderId='01'}}
    return $m
}
$old=[datetime]'2026-05-03'
$cut=[datetime]'2026-10-01'
$first=New-FixtureSnapshot @('AA','BB')
$base=New-FixtureMetadata @('AA','BB')
$more=New-FixtureMetadata @('AA','BB','CC')
$end=New-FixtureSnapshot @('AA','BB','CC','DD')
$test=@{First=$first;NativeCandidates=@(New-FixtureCandidate);BatchSize=500;Cutoff=$cut}
$r=Compare-Fast6e1aSnapshots @test -Second $first -Metadata $base
Confirm-Fixture ($r.Match -and $r.Stable -and $r.Details.SnapshotChange -ceq 'Stable') 'stable original'
$r=Compare-Fast6e1aSnapshots @test -Second $end -Metadata $more
Confirm-Fixture ($r.Match -and -not $r.Stable -and $r.Details.OutsideSelectionGrowthAccepted) 'delivery before and after native'
Confirm-Fixture ($r.Details.SafeSecondRows -eq 4 -and $r.Details.NativeRowDelta -eq 1 -and $r.Details.SecondRowDelta -eq 1) 'three counts'
Confirm-Fixture ($r.Details.SafeChangedFolders -eq 1 -and $r.Details.SafeCandidatesStable) 'counts separate from candidate stability'
Confirm-Fixture (-not (Compare-Fast6e1aSnapshots @test -Second $end -Metadata $more -RequireStableRows).Match) 'strict opt out'
Confirm-Fixture ((Compare-Fast6e1aSnapshots @test -Second $end -Metadata $base).Match) 'delivery only after native'
Confirm-Fixture ((Compare-Fast6e1aSnapshots @test -Second (New-FixtureSnapshot @('AA','BB','CC')) -Metadata $more).Match) 'delivery only before native'
$r=Compare-Fast6e1aSnapshots @test -Second (New-FixtureSnapshot @('AA')) -Metadata $base
Confirm-Fixture (-not $r.Match -and $r.Details.FirstMissingAtSecond -eq 1) 'deletion'
$r=Compare-Fast6e1aSnapshots @test -Second (New-FixtureSnapshot @('AA','CC')) -Metadata $base
Confirm-Fixture (-not $r.Match -and -not $r.Stable) 'replacement at equal count'
$r=Compare-Fast6e1aSnapshots @test -Second (New-FixtureSnapshot @('AA','CC','DD')) -Metadata $more
Confirm-Fixture (-not $r.Match -and $r.Details.NativeMissingAtSecond -eq 1) 'deletion masked by growth'
$r=Compare-Fast6e1aSnapshots @test -Second (New-FixtureSnapshot @('AA','CC') @('BB')) -Metadata $base
Confirm-Fixture (-not $r.Match -and $r.Details.FirstMissingAtSecond -eq 1) 'move with concurrent delivery'
$r=Compare-Fast6e1aSnapshots @test -Second $end -Metadata (New-FixtureMetadata @('AA','CC'))
Confirm-Fixture (-not $r.Match -and $r.Details.FirstMissingAtNative -eq 1) 'missing only at native'
$r=Compare-Fast6e1aSnapshots @test -Second $end -Metadata (New-FixtureMetadata @('AA','BB','EE'))
Confirm-Fixture (-not $r.Match -and $r.Details.NativeMissingAtSecond -eq 1) 'transient native-only row'
$bad=New-FixtureSnapshot @('AA','BB','CC')
$bad.Folders[0].Path='renamed'
Confirm-Fixture (-not (Compare-Fast6e1aSnapshots @test -Second $bad -Metadata $more).Match) 'folder renamed'
$bad.Folders[0].Path='01'
$bad.Folders[0].Sent=$true
Confirm-Fixture (-not (Compare-Fast6e1aSnapshots @test -Second $bad -Metadata $more).Match) 'date mode changed'
$bad=New-FixtureSnapshot @('AA','BB','CC')
$bad.Candidates+=New-FixtureCandidate 'CC'
$r=Compare-Fast6e1aSnapshots @test -Second $bad -Metadata $more
Confirm-Fixture (-not $r.Match -and $r.Details.SafeCandidatesAdded -eq 1) 'old mail delivered'
$bad.Candidates=@()
$r=Compare-Fast6e1aSnapshots @test -Second $bad -Metadata $more
Confirm-Fixture (-not $r.Match -and $r.Details.SafeCandidatesRemoved -eq 1) 'candidate lost'
$bad.Candidates=@(New-FixtureCandidate 'AA' $old.AddTicks(1))
Confirm-Fixture (-not (Compare-Fast6e1aSnapshots @test -Second $bad -Metadata $more).Match) 'Safe drift exact to one tick'
$bad.Candidates=@(New-FixtureCandidate)
$bad.Candidates[0].Route='Q3'
Confirm-Fixture (-not (Compare-Fast6e1aSnapshots @test -Second $bad -Metadata $more).Match) 'route changed'
$test.NativeCandidates=@(New-FixtureCandidate 'AA' $old.AddTicks(3798))
$r=Compare-Fast6e1aSnapshots @test -Second $end -Metadata $more
Confirm-Fixture ($r.Match -and $r.Comparison.DateToleranceAccepted -eq 1) 'known native timestamp quantization'
$test.NativeCandidates=@(New-FixtureCandidate 'AA' $old.AddSeconds(2))
Confirm-Fixture (-not (Compare-Fast6e1aSnapshots @test -Second $end -Metadata $more).Match) 'native tolerance exceeded'
$test.NativeCandidates=@(New-FixtureCandidate 'AA' $cut)
Confirm-Fixture (-not (Compare-Fast6e1aSnapshots @test -Second $end -Metadata $more).Match) 'cutoff rejected'
$test.NativeCandidates=@()
Confirm-Fixture (-not (Compare-Fast6e1aSnapshots @test -Second $end -Metadata $more).Match) 'native candidate absent'
# Exercise native protocol parsing and the real decision path without an Outlook session.
function Get-Fast1SafeSnapshot {param($Namespace,$Store,$Root,$Cutoff) return $fixtureSecond}
function Get-Fast1Route {param($Meta,[datetime]$Date) return 'Q2'}
$fixtureSecond=$end
$session=[pscustomobject]@{Snapshot=$first;Namespace=$null;Store=$null;Root=$null}
$nonce='0123456789abcdef0123456789abcdef'
$oldTicks=$old.ToFileTimeUtc()
$newTicks=$cut.AddDays(1).ToFileTimeUtc()
$wire=@("OPA-FAST6D1/1 $nonce ParityRows 64 15",'F 0 3',"R AA $oldTicks 01 10","R BB $newTicks 02 10","R CC $newTicks 03 10",'F 1 0','Z 3') -join [char]10
$parity=@{Snapshot=$session;Output=$wire;Nonce=$nonce;Cutoff=$cut;BatchSize=500}
$probe=Compare-Fast1Parity @parity
Confirm-Fixture ($probe.Status -ceq 'RawSelectionMatched' -and $probe.RawSelectionParityProven -and -not $probe.SafeStable -and $probe.FolderCountMismatch -eq 1) 'native protocol integration accepts growth'
Confirm-Fixture ($probe.Stability.SafeSecondRows -eq 4 -and $probe.Stability.OutsideSelectionGrowthAccepted) 'second scan diagnostics'
$probe=Compare-Fast1Parity @parity -RequireStableRows
Confirm-Fixture ($probe.Status -ceq 'Inconclusive' -and $probe.Reason -ceq 'SafeSnapshotChanged' -and $null -eq $probe.HistoryResult) 'strict stops before history'
$fixtureSecond=New-FixtureSnapshot @('AA','CC','DD')
$probe=Compare-Fast1Parity @parity
Confirm-Fixture ($probe.Status -ceq 'Inconclusive' -and -not $probe.RawSelectionParityProven -and $null -eq $probe.HistoryResult) 'deletion integration rejects'
# Run the real public command through its early failure and cleanup path without Outlook.
$entry=Join-Path $PSScriptRoot 'Invoke-OPAFast6e1Preflight.ps1'
$early=& $entry -SourcePst 'relative.pst' -ProfileName 'fixture' -HelperPath 'relative.exe' -HelperSha256 ('0'*64) -ConfirmTestDiscovery -RetryDelaySeconds 0
Confirm-Fixture ($early.Status -ceq 'Blocked' -and $early.AttemptCount -eq 1 -and -not $early.OriginalSafeHistoryRead -and -not $early.SharedLeasesAcquired) 'early block never claims history read'
Confirm-Fixture (-not $early.WriterPermit -and $early.MoveInvocations -eq 0 -and $early.JournalWrites -eq 0 -and -not $early.ProductionReady) 'read only'
Write-Host "FAST6e1a PASS: $passed synthetic checks, no live Outlook or MAPI"
