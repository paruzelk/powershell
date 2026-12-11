#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6cRouting.ps1')
. (Join-Path $PSScriptRoot 'SafeReference/ArchiveGrouping.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast6cRouting.ps1','Fast6cParity.ps1','Invoke-OPAFast6cDiscovery.ps1','Test-OPAFast6cSynthetic.ps1')){
    $p=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$dir=Join-Path ([IO.Path]::GetTempPath()) ('OPA-FAST6C-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
try{
    $source=Join-Path $dir 'test[1].pst'
    foreach($name in @('test[1].pst','test[1].Archive-2020.pst','test[1].Archive-2020-02.pst','other.Archive-2020.pst')){[IO.File]::WriteAllText((Join-Path $dir $name),'synthetic')}
    $parts=@(Get-Fast6cArchiveInventory $source)
    Check ($parts.Count -eq 2) 'literal source base and own archives'
    $folders=@(
        [pscustomobject]@{Id='R';Name='Store';Path='\\Store';Folder=$null},
        [pscustomobject]@{Id='I';Name='Inbox';Path='\\Store\Inbox';Folder=$null},
        [pscustomobject]@{Id='S';Name='Sent Items';Path='\\Store\Sent Items';Folder=$null},
        [pscustomobject]@{Id='N';Name='Проекты';Path='\\Store\Inbox\Проекты';Folder=$null}
    )
    function Row($id,$folder,$date){[pscustomobject]@{EntryID=$id;FolderId=$folder;ArchiveDate=[datetime]$date}}
    $rows=@((Row 'a' 'R' '2020-01-01'),(Row 'b' 'I' '2020-03-31'),(Row 'c' 'I' '2020-04-01'),(Row 'd' 'S' '2021-07-01'),(Row 'e' 'N' '2021-10-01'),(Row 'f' 'N' '2025-01-01'))
    $args6=@{SourcePst=$source;Folders=$folders;Candidates=$rows;ArchiveParts=$parts;Cutoff=[datetime]'2025-01-01';BatchSize=500}
    $plan=New-Fast6cRoutePlan @args6
    Check ($plan.Eligible -eq 5 -and $plan.AgeExcluded -eq 1) 'strict cutoff'
    Check ($plan.Groups.Count -eq 5 -and $plan.ReuseGroups -eq 3 -and $plan.NewArchiveGroups -eq 2) 'year quarter folder grouping'
    Check (@($plan.Groups | Where-Object {$_.Year -eq 2020 -and $_.Part -eq 2}).Count -eq 3) 'reuse highest existing part'
    Check ($plan.Groups[0].TargetSegments[-1] -ceq '__OPA_ROOT_MAIL__') 'root route'
    Check ($plan.Groups[1].Quarter -ceq 'Q1' -and $plan.Groups[2].Quarter -ceq 'Q2') 'quarter boundary'
    Check ($plan.Groups[3].TargetSegments[-1] -ceq 'Sent Items') 'sent folder preserved'
    Check (($plan.Groups[4].TargetSegments -join '|') -ceq '2021|Q4|Inbox|Проекты') 'nested unicode preserved'
    $args6.BatchSize=2;$limited=New-Fast6cRoutePlan @args6 -ExcludedIds @('a')
    Check ($limited.Selected -eq 2 -and $limited.Excluded -eq 1 -and $limited.Groups[0].Items[0].EntryID -ceq 'b') 'global batch and exclusions'
    $args6.Candidates=@($rows)+@($rows[0]);Reject {New-Fast6cRoutePlan @args6} 'duplicate candidate rejected'
    $args6.Candidates=@(Row 'z' 'foreign' '2020-01-01');Reject {New-Fast6cRoutePlan @args6} 'foreign folder rejected'
    [IO.File]::WriteAllText((Join-Path $dir 'test[1].Archive-2020-01.pst'),'ambiguous')
    Reject {Get-Fast6cArchiveInventory $source} 'duplicate part aliases rejected'
    Check (-not $plan.WriterPermit -and @(Get-ChildItem -LiteralPath $dir -File).Count -eq 5) 'no allocation'
}finally{Remove-Item -LiteralPath $dir -Recurse -Force}
Write-Host "FAST6c PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
[pscustomobject]@{Schema='OPA.Fast6c.Synthetic.1';Status='SyntheticTestsPassed';Checks=$passed;MoveInvocations=0;WriterPermit=$false;ProductionReady=$false}
