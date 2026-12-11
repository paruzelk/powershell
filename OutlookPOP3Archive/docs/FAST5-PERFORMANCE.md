# FAST5 — large groups and performance profiling

FAST5 — 11.12.2026, parent 3db256368ec0fdd1a654537b65930a76fa2784ed. FAST4 real acceptance retained (CI 558 checks and 20/20 live, 70 total, 10.7113975s; approx 1158 remaining). Distinct OPAFast5Writer/Observer compile targets preserve historical binaries' protocol limits/behavior. New Fast5Policy.ps1 and Invoke-OPAFast5Continuation.ps1, GroupSize default100 max500, MaxGroups unchanged default2 max5, timeout unchanged. Existing completed FAST4 ledger required, no pending or terminal group at upgrade; create-new Fast5.policy.json binds original Seed, exact Fast4 policy digest, prior chain tail and next sequence. Old FAST4 refuses added file; new intents bind marker digest. Legacy <=10 claim requests replay exact original serializer, new 1..500 requests use same wire framing expanded count bounds. Existing receipts not rewritten; 16MiB new group evidence cap (prior 4MiB), 9MiB plan /5MiB observation /10MiB framed response caps; old seed and original FAST2c evidence still use original bounds. New write verifies bytes with one readback/parse instead of separate hash read then parse. All per-item observation, original guard, known Return, retry/held policy retained. Native prior limit 250010 entries, 64MiB decoded identity bytes; still sends prior list per plan, one replay/run, capped 1000 groups and 250000 table rows. Native move skips preliminary read-only full-table pair (identity/ancestry checks remain); one fresh scan pair on actual writable objects immediately before CopyMessages. Plan, Move, independent observation each two table scans (six per ordinary group instead of eight, plus initial tail observation pair per run). Indexed exact match maps replace repeated linear searches by claim ID during validation/observation. Independent process/session per plan/move/observe intentionally retained, no persistent worker/pipeline yet. Native Timing suffix for successful calls context (including MAPI setup/identity), table scans, writable setup/validation, action (selection/observation or CopyMessages), scan count; PS result Performance aggregates total, replay, live preflight, journal writes, filtered request build, successful native process wall times, context/table/writable/action breakdown; NativeTimings per call. Timings are wall durations, nested not additive across layers, failed native calls not represented in successful timing list, residual overhead not attributed. No performance claim until measurement. New synthetic tests include 500 exact claim, mixed indexed observation, 501 refusal, old request byte parity, migration/downgrade marker and 500 receipt replay. CI pending; 279 previous checks/arch retained. Real test after green: existing same OPA-FAST2C pilot, first GroupSize=100 MaxGroups=1 then GroupSize=500 MaxGroups=1, Measure-Command and Performance/NativeTimings. Keep approximately 558 eligible for subsequent tests; do not exhaust entire pilot or create a fresh backup. No actual interrupted large group, provider error/retry or production integration certified. Safe/RDS/GPO untouched.

## Test after successful CI

~~~powershell
.\Invoke-OPAFast5Continuation.ps1 -PilotRoot $pilotRoot | Format-List

$opts = @{
    PilotRoot = $pilotRoot
    GroupSize = 100
    MaxGroups = 1
    Execute = $true
    ConfirmIsolatedProfile = $true
    AcceptReducedVerification = $true
}
Measure-Command {$result = .\Invoke-OPAFast5Continuation.ps1 @opts} | Select-Object TotalSeconds
$result | Format-List
$result.Performance | Format-List
$result.NativeTimings | Format-Table -AutoSize
~~~

If first run completed, pending group empty, expected 100 moved and one CopyMessages, repeat with $opts.GroupSize=500. Do not use -InterruptAfterMove during timing comparison. Preserve all evidence. Expected totals 160 then 660 continuation moves (+10 original); availability may change. FAST5 requires settled FAST4 ledger on first upgrade. Never delete Fast5.policy.json or downgrade. NativeMoveMs measures CopyMessages itself; NativeProcessMs includes native sub-phases, do not add them twice. Native table count includes initial reobservation when performed. TotalMs includes preflight and controller work; external Measure-Command additionally includes invocation overhead. No live throughput estimate before measurements.


## FAST5a CI checkpoint

FAST5a — 11.12.2026, parent 9d8bcb491a46b50c5cecd779c9435870592f5553. FAST5 CI [48746893740](https://github.com/paruzelk/powershell/actions/runs/48746893740) failed on both architectures after successful native compilation, 279 historical checks and 14 FAST5 checks per arch, through native 500 writer protocol. First invalid-limit test failed with MethodInvocationException / AggregateException at asynchronous Wait; no native rejection output was captured, no artifact published. Likely cause: native rejects invalid 501 limit immediately after header, while PowerShell still writes the remaining 500-row body to the closed stdin pipe. FAST5a changes only synthetic test and build label/docs, not writer, observer, controller or ledger. Send minimal complete prefix through invalid limit; separate test sends prefix through invalid item count=501 with limit500. Require exact exit code 2 and Blocked PilotBounds / E_INVALIDARG (2147942487), not just any failure. Check header positions explicitly. Retain complete valid 500-item request tests for both native binaries, all remaining replay/profiling tests and all historical checks. No acceptance until successful CI. Live run commands unchanged in FAST5-PERFORMANCE.md; do not run failed FAST5. Generic production pipe handling is unchanged and failures after durable claim remain conservative pending recovery.
