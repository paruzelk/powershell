#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6c2Preparation.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast6c2Preparation.ps1','Test-OPAFast6c2Synthetic.ps1')){
    $p=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$source=Join-Path ([IO.Path]::GetTempPath()) 'synthetic[1].pst'
$dir=[IO.Path]::GetDirectoryName($source)
$parts=@([pscustomobject]@{Year=2026;Part=1;Path=(Join-Path $dir 'synthetic[1].Archive-2026.pst');Length=90})
function Row($id,$date){[pscustomobject]@{EntryID=$id;FolderId='SIM-SRC';ArchiveDate=[datetime]$date}}
$plan=[pscustomobject]@{Selected=4;Groups=@(
    [pscustomobject]@{Year=2026;Quarter='Q2';SourceFolderId='SIM-SRC';TargetSegments=@('2026','Q2','Inbox');Items=@((Row 'A' '2026-04-01'),(Row 'B' '2026-05-01'))},
    [pscustomobject]@{Year=2026;Quarter='Q3';SourceFolderId='SIM-SRC';TargetSegments=@('2026','Q3','Inbox');Items=@((Row 'C' '2026-07-01'),(Row 'D' '2026-08-01'))}
)}
$args6=@{SourcePst=$source;RoutePlan=$plan;ArchiveParts=$parts;GrowthByEntryId=@{A=5;B=20;C=30;D=20};FreeBytes=1000;MinimumFreeBytes=10;NewArchiveReserveBytes=10;MaxArchiveBytes=110;SafetyMarginBytes=10}
$r=New-Fast6c2AllocationPlan @args6
Check ($r.Allocated -eq 4 -and $r.NewArchiveParts -eq 0 -and $r.Groups.Count -eq 2 -and $r.ReservedBytes -eq 75) 'default unlimited reuses existing archive'
$r=New-Fast6c2AllocationPlan @args6 -DisableArchivePstSizeLimit $false
Check ($r.Allocated -eq 4 -and $r.NewArchiveParts -eq 1 -and $r.Groups.Count -eq 3) 'part rollover splits route and shares capacity'
Check ($r.Groups[0].Part -eq 1 -and $r.Groups[1].Part -eq 2 -and $r.Groups[2].Part -eq 2 -and $r.ReservedBytes -eq 85) 'cumulative reservations across quarters'
$args6.FreeBytes=35
$r=New-Fast6c2AllocationPlan @args6
Check ($r.Allocated -eq 2 -and $r.Deferred.Count -eq 2 -and $r.ReservedBytes -eq 25 -and $r.RemainingBudgetBytes -eq 0) 'disk reserve respected even unlimited'
$args6.FreeBytes=1000;$args6.GrowthByEntryId=@{B=20;C=30;D=20}
$r=New-Fast6c2AllocationPlan @args6
Check ($r.Allocated -eq 3 -and $r.Deferred[0].Reason -ceq 'SizeUnknown') 'unknown size deferred without stopping other groups'
$args6.GrowthByEntryId=@{A=200;B=20;C=30;D=20}
$r=New-Fast6c2AllocationPlan @args6 -DisableArchivePstSizeLimit $false
Check ($r.Allocated -eq 3 -and $r.Deferred[0].Reason -ceq 'ItemExceedsPartCapacity' -and $r.NewArchiveParts -eq 1) 'oversized item does not create empty part'
$args6.GrowthByEntryId=@{A=5;B=20;C=30;D=20};$args6.ArchiveParts=@()
$r=New-Fast6c2AllocationPlan @args6
Check ($r.NewArchiveParts -eq 1 -and $r.Groups.Count -eq 2 -and $r.ReservedBytes -eq 85) 'new archive reserved once across routes'
$args6.ArchiveParts=@($parts)+@($parts)
Reject {New-Fast6c2AllocationPlan @args6} 'duplicate archive alias rejected'
$args6.ArchiveParts=$parts
$plan.Groups[1].Items[0].EntryID='A'
Reject {New-Fast6c2AllocationPlan @args6} 'duplicate selected identity rejected'
$plan.Groups[1].Items[0].EntryID='C'
$bad=@{};foreach($k in $args6.Keys){$bad[$k]=$args6[$k]};$bad.MaxArchiveBytes=10;$bad.SafetyMarginBytes=10
Reject {New-Fast6c2AllocationPlan @bad -DisableArchivePstSizeLimit $false} 'invalid capacity rejected'
# Synthetic folder object; no Outlook COM or on-disk PST.
function New-FixtureFolder($Name,$StoreId,$Parent){
    $node=[pscustomobject]@{FixtureMarker='OPA-FAST6C2';Name=$Name;StoreID=$StoreId;EntryID=('SIM-'+[guid]::NewGuid().ToString('N').ToUpperInvariant());Parent=$Parent;DefaultItemType=0;Folders=$null}
    $children=[pscustomobject]@{Owner=$node;Rows=[Collections.ArrayList]::new()}
    $children | Add-Member ScriptProperty Count {$this.Rows.Count}
    $children | Add-Member ScriptMethod Item {param($i) $this.Rows[$i-1]}
    $children | Add-Member ScriptMethod Add {param($n) $x=New-FixtureFolder $n $this.Owner.StoreID $this.Owner;[void]$this.Rows.Add($x);$x}
    $node.Folders=$children
    return $node
}
$root=New-FixtureFolder 'Root' 'SIM-DEST' $null
$first=Resolve-Fast6c2FolderBinding $root @('2026','Q2','Входящие') 'SIM-DEST' -SyntheticCreate
Check ($first.State -ceq 'FolderBound' -and $first.CreatedFolders -eq 3 -and $first.RootId -ceq $root.EntryID) 'create missing hierarchy in fixture'
$again=Resolve-Fast6c2FolderBinding $root @('2026','Q2','Входящие') 'SIM-DEST' -SyntheticCreate
Check ($again.CreatedFolders -eq 0 -and $again.FolderId -ceq $first.FolderId) 'reuse exact hierarchy idempotently'
$second=Resolve-Fast6c2FolderBinding $root @('2026','Q3','Входящие') 'SIM-DEST' -SyntheticCreate
Check ($second.CreatedFolders -eq 2 -and $second.FolderId -cne $first.FolderId) 'reuse year and create next quarter'
$read=Resolve-Fast6c2FolderBinding $root @('2026','Q4','Входящие') 'SIM-DEST'
Check ($read.State -ceq 'FolderMissing' -and $root.Folders.Item(1).Folders.Count -eq 2) 'read-only missing route never created'
Reject {Resolve-Fast6c2FolderBinding $root @('2026') 'SIM-OTHER'} 'wrong store rejected'
$year=$root.Folders.Item(1)
[void]$year.Folders.Add('Q3')
Reject {Resolve-Fast6c2FolderBinding $root @('2026','Q3','Входящие') 'SIM-DEST' -SyntheticCreate} 'ambiguous folder rejected'
$root.FixtureMarker='Other'
Reject {Resolve-Fast6c2FolderBinding $root @('2027') 'SIM-DEST' -SyntheticCreate} 'nonfixture creation rejected'
Check (-not $r.WriterPermit -and -not $first.WriterPermit) 'no writer permission'
Write-Host "FAST6c2 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
[pscustomobject]@{Schema='OPA.Fast6c2.Synthetic.1';Status='SyntheticTestsPassed';Checks=$passed;AllocationFixtureProven=$true;FolderPreparationFixtureProven=$true;LiveFolderCreationProven=$false;PersistentLegacyWriterFenceProven=$false;MoveInvocations=0;WriterPermit=$false;ProductionReady=$false}
