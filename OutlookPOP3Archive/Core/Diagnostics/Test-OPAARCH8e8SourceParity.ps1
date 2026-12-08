#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$SourcePst,[Parameter(Mandatory=$true)][string]$ProfileName)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or [Threading.Thread]::CurrentThread.GetApartmentState().ToString() -ne 'STA'){throw 'ARCH8e8 Windows PowerShell 5.1 STA required.'}
$root=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
foreach($module in @('Core/Version.ps1','Core/Runtime/JsonSupport.ps1','Core/Runtime/ComManager.ps1','Core/Archive/ArchiveVerifier.ps1','Core/Archive/ARCH7eAuto.ps1','Core/Diagnostics/ARCH8e8Acceptance.ps1')){. (Join-Path $root $module)}
$source=[IO.Path]::GetFullPath($SourcePst)
$dir=Join-Path ([IO.Path]::GetDirectoryName($source)) 'OutlookPOP3Archive-Transactions'
if(-not [IO.Directory]::Exists($dir) -or ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8e8 existing nonredirected transaction directory required.'}
$locks=New-Object 'System.Collections.Generic.List[object]'
$session=$null
$queue=New-Object 'System.Collections.Generic.Queue[object]'
try{
    # Open existing leases only; do not create or change transaction files.
    foreach($name in @('ARCH7d.supervisor.lease','ARCH7d.worker.lease','ARCH4.lease')){
        $path=Join-Path $dir $name
        if(([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'ARCH8e8 redirected lease.'}
        $locks.Add([IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None))
    }
    if([IO.File]::Exists((Join-Path $dir 'ARCH4.pending'))){throw 'ARCH8e8 recover pending before parity.'}
    $sid=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $before=@(Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue | Where-Object SessionId -eq $sid)
    if($before.Count -ne 1){throw 'ARCH8e8 exactly one existing Outlook required.'}
    $processId=$before[0].Id;$startTicks=$before[0].StartTime.ToUniversalTime().Ticks
    $session=New-OPAComSession -ProfileName $ProfileName -AttachOnly
    $rows=@(Get-OPAARCH7eSourceRows -Namespace $session.Namespace -ProfileName $ProfileName | Where-Object SourcePst -ieq $source)
    if($rows.Count -ne 1){throw 'ARCH8e8 exact POP3 delivery store unavailable.'}
    $storeId=[string]$rows[0].StoreId
    $stores=@($session.Namespace.Stores | Where-Object StoreID -ieq $storeId)
    if($stores.Count -ne 1){throw 'ARCH8e8 exact store unavailable.'}
    $queue.Enqueue($stores[0].GetRootFolder())
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $report=New-Object 'System.Collections.Generic.List[object]'
    while($queue.Count -gt 0){
        $folder=$queue.Dequeue()
        try{
            if([string]$folder.StoreID -ine $storeId -or [string]::IsNullOrWhiteSpace([string]$folder.EntryID) -or -not $seen.Add([string]$folder.EntryID)){throw 'ARCH8e8 foreign or duplicate folder.'}
            $r=Get-OPAARCH8e8FolderParity -Folder $folder
            $report.Add($r)
            foreach($child in @($folder.Folders)){$queue.Enqueue($child)}
        }finally{Release-OPAComObject -Object $folder}
    }
    $after=@(Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue | Where-Object SessionId -eq $sid)
    if($after.Count -ne 1 -or $after[0].Id -ne $processId -or $after[0].StartTime.ToUniversalTime().Ticks -ne $startTicks){throw 'ARCH8e8 Outlook identity changed during parity.'}
    $bad=@($report.ToArray() | Where-Object Status -cne 'EqualObservedEntryIds')
    [pscustomobject]@{Schema='2.6.5-ARCH8e8.SourceParity.1';Status=if($bad.Count -eq 0){'ObservedEntryIdParity'}else{'ParityNotEstablished'};Folders=$report.Count;EqualFolders=$report.Count-$bad.Count;OtherFolders=$bad.Count;LegacyItems=($report.ToArray() | Measure-Object LegacyCount -Sum).Sum;TableRows=($report.ToArray() | Measure-Object TableCount -Sum).Sum;FolderResults=$report.ToArray();AtomicSnapshot=$false;SelectionDateParityVerified=$false;MoveInvocations=0;ProductionReady=$false}
}finally{
    while($queue.Count -gt 0){Release-OPAComObject -Object ($queue.Dequeue())}
    if($session){Close-OPAComSession -Session $session}
    for($i=$locks.Count-1;$i -ge 0;$i--){$locks[$i].Dispose()}
}
