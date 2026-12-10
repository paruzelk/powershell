#requires -Version 5.1
[CmdletBinding()]param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast2aSynthetic.ps1')
# In source CI the classifier is alongside this script; in artifacts likewise.
. (Join-Path $PSScriptRoot 'Fast1ProofReplay.ps1')
$passed=0
function Check([bool]$ok,[string]$name){if(-not $ok){throw "FAIL $name"};Write-Host "PASS $name";$script:passed++}
function Reject([scriptblock]$action,[string]$name){$failed=$false;try{[void](& $action)}catch{$failed=$true};Check $failed $name}
$root=Join-Path ([IO.Path]::GetTempPath()) ('OPA-Fast2a-Synthetic-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
function Fixture([string]$name,$plan){
    $d=Join-Path $root $name;[void][IO.Directory]::CreateDirectory($d)
    [void](Write-Fast2aRecord -Path (Join-Path $d 'plan.synthetic.json') -Record $plan)
    return $d
}
function Candidate([int]$i,[string]$src='SIM-INBOX',[string]$dst='SIM-Q1',[datetime]$date=[datetime]'2020-01-01'){
    [pscustomobject]@{EntryId="SIM-MSG-$i";CorrelationId="SIM-KEY-$i";SourceStore='SIM-SOURCE';SourceFolder=$src;DestinationStore='SIM-ARCHIVE';DestinationFolder=$dst;ArchiveDate=$date.AddSeconds($i)}
}
function Observation($g,$item,[bool]$present,[int]$matches=1,[bool]$complete=$true){
    [pscustomobject]@{EntryId=$item.EntryId;SourceStore=$g.SourceStore;SourceFolder=$g.SourceFolder;DestinationStore=$g.DestinationStore;DestinationFolder=$g.DestinationFolder;SourceReadComplete=$complete;DestinationReadComplete=$complete;SourcePresent=$present;DestinationMatches=@(for($j=0;$j -lt $matches;$j++){[pscustomobject]@{CorrelationId=$item.CorrelationId;ArchiveEntryId=('SIM-DEST-'+$item.EntryId+'-'+$j)}})}
}
try{
    foreach($name in @('Fast2aSynthetic.ps1','Test-OPAFast2aSynthetic.ps1')){
        $path=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($path);$tok=$null;$err=$null
        [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$tok,[ref]$err)
        Check ($b.Length -ge 3 -and $b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
        Check (@($err).Count -eq 0) ('AST '+$name)
    }
    $cut=[datetime]'2021-01-01'
    $c=@((Candidate 1),(Candidate 2),(Candidate 3 'SIM-SENT'),(Candidate 4 'SIM-INBOX' 'SIM-Q2'),(Candidate 5),(Candidate 6 'SIM-INBOX' 'SIM-Q1' $cut))
    $plan=New-Fast2aPlan -Candidates $c -ExcludedIds @('SIM-MSG-5') -Cutoff $cut
    Check ($plan.Selected -eq 4 -and $plan.Excluded -eq 1 -and $plan.TooNew -eq 1 -and $plan.Groups.Count -eq 3) 'exact route grouping, cutoff and exclusions'
    Check ($plan.Groups[0].Items.Count -eq 2 -and $plan.Groups[1].SourceFolder -ceq 'SIM-SENT' -and $plan.Groups[2].DestinationFolder -ceq 'SIM-Q2') 'source and destination split'
    $small=New-Fast2aPlan -Candidates $c -Cutoff $cut -BatchSize 2 -GroupSize 1
    Check ($small.Selected -eq 2 -and $small.Groups.Count -eq 2 -and $small.Groups[1].Items[0].EntryId -ceq 'SIM-MSG-2') 'batch and group bounds'
    Reject {New-Fast2aPlan -Candidates @($c[0],$c[0]) -Cutoff $cut} 'duplicate source identity rejected'
    $bad=Candidate 8;$bad.EntryId='real-entry-id'
    Reject {New-Fast2aPlan -Candidates @($bad) -Cutoff $cut} 'non-synthetic identity rejected'
    $bad=Candidate 8;$bad.DestinationStore=$bad.SourceStore;$bad.DestinationFolder=$bad.SourceFolder
    Reject {New-Fast2aPlan -Candidates @($bad) -Cutoff $cut} 'same-folder route rejected'
    $empty=New-Fast2aPlan -Candidates @() -Cutoff $cut
    $d=Fixture 'empty' $empty
    Check ((Get-Fast2aJournalState $d).Status -ceq 'SyntheticPlanComplete') 'empty batch safe'
    $d=Fixture 'normal' $plan;$g=$plan.Groups[0]
    Check ((Get-Fast2aJournalState $d).NextGroup -ceq 'G0001') 'readback of persisted plan'
    Reject {Start-Fast2aSyntheticGroup $d 'G0002'} 'out-of-order claim rejected'
    Reject {Complete-Fast2aSyntheticGroup $d 'G0001' 0 @()} 'outcome without intent rejected'
    [void](Start-Fast2aSyntheticGroup $d 'G0001')
    $s=Get-Fast2aJournalState $d
    Check ($s.Status -ceq 'RecoveryRequired' -and $s.Unknown -eq 2 -and -not $s.NextGroup -and -not $s.AutomaticRetryAllowed) 'interruption after durable intent requires recovery'
    Reject {Start-Fast2aSyntheticGroup $d 'G0001'} 'no blind replay of claim'
    Reject {Start-Fast2aSyntheticGroup $d 'G0002'} 'unresolved group fences next group'
    $obs=@((Observation $g $g.Items[0] $false),(Observation $g $g.Items[1] $true 0))
    $observed=Compare-Fast2aObservations $g $obs
    Check ($observed.MovedObserved -eq 1 -and $observed.NotMovedObserved -eq 1 -and $observed.Rows[0].ArchiveEntryId -ceq $obs[0].DestinationMatches[0].ArchiveEntryId) 'regex validation preserves destination observation identity'
    [void](Complete-Fast2aSyntheticGroup $d 'G0001' 263808 $obs)
    $s=Get-Fast2aJournalState $d
    Check ($s.MovedObserved -eq 1 -and $s.NotMovedObserved -eq 1 -and $s.Unknown -eq 0 -and $s.ClosedGroups -eq 1 -and $s.NextGroup -ceq 'G0002') 'partial success readback allows next unrelated group'
    Reject {Start-Fast2aSyntheticGroup $d 'G0001'} 'closed group cannot be repeated'
    $g=$plan.Groups[1];[void](Start-Fast2aSyntheticGroup $d 'G0002')
    [void](Complete-Fast2aSyntheticGroup $d 'G0002' -2147467259 @((Observation $g $g.Items[0] $false)))
    Check ((Get-Fast2aJournalState $d).MovedObserved -eq 2) 'failed HRESULT does not negate independent moved observation'
    $g=$plan.Groups[2];[void](Start-Fast2aSyntheticGroup $d 'G0003')
    [void](Complete-Fast2aSyntheticGroup $d 'G0003' 0 @((Observation $g $g.Items[0] $false 0)))
    $s=Get-Fast2aJournalState $d
    Check ($s.Status -ceq 'RecoveryRequired' -and $s.Unknown -eq 1 -and $s.MovedObserved -eq 2 -and -not $s.WriterPermit -and $s.MoveInvocations -eq 0) 'success HRESULT without destination evidence is unknown'
    Reject {Complete-Fast2aSyntheticGroup $d 'G0003' 0 @()} 'sealed outcome cannot be overwritten'
    $g=$plan.Groups[0]
    $r=Compare-Fast2aObservations $g @((Observation $g $g.Items[0] $true),(Observation $g $g.Items[1] $false 2))
    Check ($r.Unknown -eq 2 -and $r.MovedObserved -eq 0) 'both-present and ambiguous destination held unknown'
    $o=Observation $g $g.Items[0] $false;$o.DestinationFolder='SIM-WRONG'
    $r=Compare-Fast2aObservations $g @($o,(Observation $g $g.Items[1] $false 1 $false))
    Check ($r.Unknown -eq 2) 'wrong folder and incomplete read not verified'
    $o=Observation $g $g.Items[0] $false;$o.DestinationMatches[0].CorrelationId='SIM-WRONG'
    $r=Compare-Fast2aObservations $g @($o)
    Check ($r.Unknown -eq 2) 'wrong correlation and missing observation unknown'
    $d=Fixture 'torn' $plan
    [IO.File]::WriteAllText((Join-Path $d 'G0001.intent.synthetic.json'),'{')
    Reject {Get-Fast2aJournalState $d} 'torn intent fails closed'
    $d=Fixture 'tamper' $plan
    $p=Join-Path $d 'plan.synthetic.json';$e=ConvertFrom-Json ([IO.File]::ReadAllText($p));$e.Sha256='0'*64
    [IO.File]::WriteAllText($p,((ConvertTo-Json -InputObject $e -Compress)+[char]10))
    Reject {Get-Fast2aJournalState $d} 'tampered envelope fails closed'
    $d=Fixture 'unknown' $plan;[IO.File]::WriteAllText((Join-Path $d 'unknown.json'),'fixture')
    Reject {Get-Fast2aJournalState $d} 'unrecognized journal entry blocks claim'
    $guid='a'*32
    Check ((Get-Fast1gEntryCategory ('ARCH7d-run-'+$guid) $true) -ceq 'AuxiliarySupervisorRun') 'supervisor directory classified'
    Check ((Get-Fast1gEntryCategory ('ARCH7d-run-'+$guid) $false) -ceq 'UnclassifiedFile') 'supervisor type mismatch remains unknown'
    Check ((Get-Fast1gEntryCategory 'ARCH7d.supervisor.lease' $false) -ceq 'SupervisorLease') 'supervisor lease classified'
    Check ((Get-Fast1gEntryCategory ('ARCH8c6-recheck-'+$guid+'.jsonl') $false) -ceq 'AuxiliaryHeldReview') 'held review classified'
    Check ((Get-Fast1gEntryCategory ('ARCH8c6-recheck-'+$guid+'.jsonl') $true) -ceq 'UnclassifiedDirectory') 'held review type mismatch remains unknown'
    # Compatible order: supervisor -> worker -> ARCH4. Only fixture locks.
    $leaseDir=Join-Path $root 'leases';[void][IO.Directory]::CreateDirectory($leaseDir)
    $handles=[Collections.Generic.List[IDisposable]]::new()
    try{
        foreach($name in @('ARCH7d.supervisor.lease','ARCH7d.worker.lease','ARCH4.lease')){
            $path=Join-Path $leaseDir $name
            [void]$handles.Add([IO.FileStream]::new($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None))
            Reject {$h=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None);$h.Dispose()} ('exclusive fixture '+$name)
        }
    }finally{for($i=$handles.Count-1;$i -ge 0;$i--){$handles[$i].Dispose()}}
    Check ($handles.Count -eq 3) 'three shared lease fixtures acquired and released'
    [pscustomobject]@{Schema='OPA.Fast2a.SyntheticTests.1';Status='SyntheticTestsPassed';ChecksPassed=$passed;LiveMapiMoveImplemented=$false;PersistentLegacyWriterFenceProven=$false;WriterPermit=$false;MoveInvocations=0;ProductionReady=$false}
    Write-Host "FAST2a PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
}finally{Remove-Item -LiteralPath $root -Recurse -Force}
