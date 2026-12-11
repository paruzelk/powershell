# FAST5b — combined read-only planning and lifecycle timing

FAST5b — 11.12.2026, parent 8c943a04c37718d6fbcd3d95ae13e6143a9fadec. FAST5a accepted 610 synthetic checks and real 100/500 groups, 670 total, 500 in 9.1557148s (54.61/s), approx 558 candidates left. New OPAFast5bObserver/Writer compile targets preserve older binaries and existing FAST5 durable formats; no upgrade marker required because no journal policy or semantics change, earlier FAST5 controller remains compatible. New observer compiled without writable store/folder/CopyMessages supports --plan-tail, --plan-filtered, --observe, synthetic --validate-tail. Writer only --move/--validate-move (and inherited synthetic commands), same one-shot claim. Combined plan uses original filtered history plus independent tail item count 1..500 even if next group size smaller. One read-only pair of source/dest contents inventories produces both plan and exact tail observation. Controller checks nonce/framing, entire original tail identity/dispositions, previous destination row count and prior MovedObserved archive IDs BEFORE durable intent, even for empty plan; initial seed uses original comparison. Recheck OOM context after native response. Pending recovery remains separate guarded independent observation; next plan after recovery or later group uses ordinary filtered plan as before. No reuse of stale plan after interruption; fresh writable pair scan and distinct independent post-Move observer retained. Ordinary one-group start expected 3 native processes, 6 contents scans vs FAST5a 4/8. No reduced evidence or new retry path. Lifecycle suffix measures request parsing (includes stdin consumption), native guard acquisition, runPilot total including cleanup, writable-scope cleanup, outer function-scope cleanup including release of table containers, COM/MAPI objects, uninitialization and DLL unload, body response flush. No claim of separately measured MAPI logoff alone. PS transport measures Process.Start, request encoding/write/close, wait for exit and drain, total transport; native timings overlap transport, do not sum nested times. Process timings successful calls only, failure stays conservative. No persistent worker or pipeline. New test fixtures combine 500 old tail and 1 next, empty plan still proves tail, altered tail identity/count blocks, truncated framing, lifecycle bounds and native read-only separation. CI retains all 305 prior checks per arch; result pending. Next after green: reuse accepted isolated pilot, GroupSize=500 MaxGroups=1; no new backups or repeated accepted tests. Expected +500 (1160 continuation +10 original), 3 processes/6 scans, CombinedTailValidated=True, no pending. Remaining candidates approx58. Actual timing and error/large-group interruption not yet verified; SAFE-STABLE, RDS/GPO untouched. Next after acceptance design full scope selection/routing and durable Safe/Fast mode interlock before AD/RDS deployment, not immediate production use.

## Local test after green CI

~~~powershell
.\Invoke-OPAFast5bContinuation.ps1 -PilotRoot $pilotRoot | Format-List

$opts = @{
    PilotRoot = $pilotRoot
    GroupSize = 500
    MaxGroups = 1
    Execute = $true
    ConfirmIsolatedProfile = $true
    AcceptReducedVerification = $true
}
Measure-Command {$result = .\Invoke-OPAFast5bContinuation.ps1 @opts} | Select-Object TotalSeconds
$result | Format-List
$result.Performance | Format-List
$result.NativeTimings | Format-List
~~~

Existing isolated profile OPA-FAST2C and same PST pair. Expected ordinary one-group execution: CombinedTailValidated=True, CombinedPlans=1, NativeProcesses=3, NativeTableScans=6, MovedObservedThisRun=500 if enough candidates, PendingGroup empty, OriginalSnapshotUnchanged=True. Timing columns are nested: NativeRunMs contains context, scans, action and cleanup; WaitExitMs overlaps most native work, NativeParseMs overlaps stdin write. OuterCleanupMs includes non-MAPI object cleanup and return overhead. Body flush excludes final lifecycle line. Remaining process teardown outside native measurement may appear in residual. Do not add overlapping times or assume all cleanup is provider logoff.
