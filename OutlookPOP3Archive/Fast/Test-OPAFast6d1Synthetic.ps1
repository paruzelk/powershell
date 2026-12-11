#requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$Reader)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Fast6d1Metadata.ps1')
$passed=0
function Check([bool]$Ok,[string]$Name){if(-not $Ok){throw "FAIL $Name"};Write-Host "PASS $Name";$script:passed++}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{[void](& $Action)}catch{$failed=$true};Check $failed $Name}
foreach($name in @('Fast6d1Metadata.ps1','Fast6d1Parity.ps1','Test-OPAFast6d1History.ps1','Invoke-OPAFast6d1Discovery.ps1','Test-OPAFast6d1Synthetic.ps1')){
    $p=Join-Path $PSScriptRoot $name;$b=[IO.File]::ReadAllBytes($p);$tok=$null;$err=$null
    [void][Management.Automation.Language.Parser]::ParseFile($p,[ref]$tok,[ref]$err)
    Check ($b[0] -eq 239 -and $b[1] -eq 187 -and $b[2] -eq 191) ('BOM '+$name)
    Check (@($err).Count -eq 0) ('AST '+$name)
}
$out=@(& $Reader --selftest-fast6d1)
Check ($LASTEXITCODE -eq 0 -and $out.Count -eq 1 -and $out[0] -ceq 'OPA-FAST6D1 SelfTest 6') 'native metadata selftest'
$out=@(& $Reader --move)
Check ($LASTEXITCODE -eq 2 -and $out.Count -eq 1 -and $out[0] -ceq 'OPA-FAST1/3 - Blocked Arguments 2147942405') 'reader rejects writer command'
# Consume the intentional failure only after checking the exact rejection.
# A successful self-test resets the native exit status naturally; do not hide real errors.
$out=@(& $Reader --selftest-fast6d1)
Check ($LASTEXITCODE -eq 0 -and $out.Count -eq 1 -and $out[0] -ceq 'OPA-FAST6D1 SelfTest 6') 'native success after expected rejection'
$m=ConvertFrom-Fast6d1MetadataRow 'R AA01 100 BB01 1024'
Check ($m.Ordinary -and $m.EntryID -ceq 'AA01' -and $m.SearchKey -ceq 'BB01' -and $m.SizeBytes -eq 1024 -and $m.DateFileTime -eq 100) 'ordinary row metadata'
$m=ConvertFrom-Fast6d1MetadataRow 'E AA01 - 0'
Check (-not $m.Ordinary -and $null -eq $m.SearchKey -and $m.SizeBytes -eq 0) 'exceptional missing fields'
Reject {ConvertFrom-Fast6d1MetadataRow 'R AA01 100 BB01 2147483648'} 'oversized signed size rejected'
Reject {ConvertFrom-Fast6d1MetadataRow 'R AA01 0 BB01 10'} 'zero date rejected'
Reject {ConvertFrom-Fast6d1MetadataRow 'R AA01 100'} 'legacy protocol row rejected'
$date=[datetime]'2026-04-01';$ticks=$date.ToFileTimeUtc()
$rows=@(for($i=1;$i -le 6;$i++){[pscustomobject]@{EntryID=('AA{0:X2}' -f $i);ArchiveDate=$date;FolderId='F1'}})
$metadata=@{};$keys=@{}
foreach($item in $rows){
    $id=$item.EntryID;$key=$id.Replace('AA','BB')
    $m=ConvertFrom-Fast6d1MetadataRow "R $id $ticks $key 100"
    $m | Add-Member NoteProperty FolderId 'F1';$m | Add-Member NoteProperty DateMode 'S'
    $metadata[$id]=$m;$keys[$key]=1
}
$metadata['AA02'].SearchKey=$null
$keys['BB03']=2
$metadata['AA04'].SizeBytes=0
$metadata['AA05'].Ordinary=$false
$metadata['AA06'].FolderId='F2'
$plan=[pscustomobject]@{Selected=6;Groups=@([pscustomobject]@{Year=2026;Quarter='Q2';SourceFolderId='F1';TargetSegments=@('2026','Q2','Sent');Items=$rows})}
$source=Join-Path ([IO.Path]::GetTempPath()) 'fixture.pst'
$r=New-Fast6d1MetadataAllocation -SourcePst $source -RoutePlan $plan -ArchiveParts @() -Metadata $metadata -KeyCounts $keys -FreeBytes 10GB
$s=Get-Fast6d1MetadataSummary $r
Check ($s.Selected -eq 6 -and $s.Allocated -eq 1 -and $s.MetadataSkipped -eq 5) 'skip isolated metadata errors and allocate other items'
Check ($s.MissingSearchKey -eq 1 -and $s.DuplicateSourceKey -eq 1 -and $s.UnknownSize -eq 1 -and $s.ExceptionalClassOrDate -eq 1 -and $s.SourceIdentityChanged -eq 1) 'exact skip accounting'
Check ($s.Groups[0].DateModes -ceq 'S' -and $s.Groups[0].EstimatedGrowthBytes -eq 150) 'sent date mode and provisional growth'
Check ($r.Allocation.Groups[0].Items[0].SearchKey -ceq 'BB01' -and $r.Allocation.Groups[0].Items[0].DateFileTime -eq $ticks) 'exact identity retained internally'
$r=New-Fast6d1MetadataAllocation -SourcePst $source -RoutePlan $plan -ArchiveParts @() -Metadata $metadata -KeyCounts $keys -FreeBytes 1GB
Check ($r.Allocation.Allocated -eq 0 -and $r.Allocation.Deferred.Count -eq 1) 'free space guard'
Check (-not $s.WriterPermit -and $null -eq $s.PSObject.Properties['SearchKey'] -and $null -eq $s.Groups[0].PSObject.Properties['ItemsIds']) 'aggregate no writer'
Write-Host "FAST6d1 PASS: $passed synthetic checks; no live Outlook/MAPI logon or Move"
