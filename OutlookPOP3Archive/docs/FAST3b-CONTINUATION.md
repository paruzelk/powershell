# FAST3b — bounded isolated continuation

FAST3b — 10.12.2026, parent c6091a005e27fedf979a02ec34c56d47626f6da3. Prior FAST3a2 acceptance retained: CI 48571631489 success 235/arch, two real read-only observations including normal Outlook restart, 10/10 and zero new Move. New isolated continuation target OPAFast3bWriter.exe with nonempty destination support (exact source unique key, destination key absent), original FAST2c and FAST3a behavior retained via compile definitions. New Fast3bLedger.ps1 / Invoke-OPAFast3bContinuation.ps1. Reuse existing completed FAST2c root and same exact folder/date window (no new cutoff or route), standalone profile, existing exclusive pilot lease and original five evidence handles. Default offline audit creates nothing. Explicit Execute/ConfirmIsolatedProfile/AcceptReducedVerification required. Seed binds all original evidence digests and independent reobservation. Per-group create-new intent, native one-shot .started marker via CreateFileW CREATE_NEW with exclusive handle and FlushFileBuffers, held until helper exits; recovery opens/creates same marker exclusively before reading original claims, blocks active native helper and fences delayed launch. This is cooperative operational protection, not authenticated authorization. Create-new return and receipt link exact nonce, intent hash, previous receipt hash, exact request digest; ledger replay once per invocation, update in-memory after each group. No fabricated Return/HRESULT on recovery. Independently observe exact claimed items with existing read-only observer. Validate destination row count increment and prior keys; stop on any ambiguous/partial group rather than blind retry (FAST4 to implement skip/defer). Seed/tail reobserved at run start, not full history live scan; no repeated backup SHA, only backup path/length checked. No parallel group or source-wide history rescans each group; native still scans both contents tables multiple times per group. Max group size 10, MaxGroups default2 max5 per invocation, cumulative max1000; fixed original test route and dates. -InterruptAfterMove simulates controller loss after native call returns but BEFORE durable Return/Receipt, leaves genuine pending group (not a kill during CopyMessages). Next Execute recovers exact prior claim without another Move then processes bounded new groups; count recovered separately. Missing/invalid evidence, guard contention, changed context, prior key or count discrepancy block. Do not delete markers or original journal. Synthetic tests include native no-MAPI guard/selection, ledger replay and corruption, gap, partial, missing Return, duplicate receipt. CI pending, no real multi-group run yet. Next after green: offline audit then Execute GroupSize 10 MaxGroups 2, then controlled -InterruptAfterMove MaxGroups 1 followed by normal restart and Execute MaxGroups 1. Exact commands in FAST3b-CONTINUATION.md. Actual crash during provider call and provider-side asynchronous completion not proven; do not treat recovery observation as transactional MAPI guarantee. No Safe/RDS/GPO changes, ProductionReady=False.

## Operator commands after green CI

Reuse original completed pilot, not original working PST. Outlook profile OPA-FAST2C; source and destination attached, backup not attached. No manual changes to the test folders during the experiment.

~~~powershell
.\Invoke-OPAFast3bContinuation.ps1 -PilotRoot $pilotRoot | Format-List

$opts = @{
    PilotRoot = $pilotRoot
    GroupSize = 10
    MaxGroups = 2
    Execute = $true
    ConfirmIsolatedProfile = $true
    AcceptReducedVerification = $true
}
.\Invoke-OPAFast3bContinuation.ps1 @opts | Format-List
~~~

Expected first run SeedWritten=True, GroupsCompletedThisRun=2, MovedObservedThisRun=20, MoveInvocations=2, PendingGroup empty, OriginalSnapshotUnchanged=True, if sufficient eligible messages. NoEligibleContinuationMessages or ContinuationHeld may occur; do not delete evidence or force another claim.

After first successful run, controlled interruption:
~~~powershell
$opts.MaxGroups = 1
.\Invoke-OPAFast3bContinuation.ps1 @opts -InterruptAfterMove | Format-List
~~~

Expected SimulatedControllerInterruption and PendingGroup. Native has exited normally; no actual Outlook kill. Keep files unchanged. Close/reopen Outlook normally in same profile, then:
~~~powershell
.\Invoke-OPAFast3bContinuation.ps1 @opts | Format-List
~~~

Expected GroupsRecoveredThisRun=1, RecoveredMovedObserved=10, then up to one new group. Historical provider result stays null in recovery receipt because Return was never durable. MoveInvocations counts current invocation only. No claim of arbitrary crash safety; if provider may still be processing an interrupted native call, a readback cannot prove finality. Do not use outside isolated test. Existing terminal partial or unknown receipt stops future group authorization; do not clear it.



## Real acceptance — 10.12.2026

FAST3b real isolated continuation acceptance, 10.12.2026. Tested runtime 3b47f5a2d0191643fbd0b3aa85ab6795ea299f44; [CI 48573905165](https://github.com/paruzelk/powershell/actions/runs/48573905165) completed/success, 139 FAST1/FAST2b +38 FAST2a +21 FAST2c +37 FAST3a +22 FAST3b =257 counted synthetic checks per architecture, 514 total, no failures. x64 artifact 16417907530, x86 16419090796. Operator first Execute GroupSize=10 MaxGroups=2: GroupLimitReached / BoundedContinuation, Stage=Completed, SeedWritten=True, GroupsCompletedThisRun=2, MovedObservedThisRun=20, GroupsCompletedTotal=2, MovedObservedTotal=20, PendingGroup=null, MoveInvocations=KnownMoveInvocations=2, TotalSeconds=29.0199083 (end-to-end including seed/preflight; no precise attribution of time). Second Execute MaxGroups=1 InterruptAfterMove: SimulatedControllerInterruption / AfterNativeReturnBeforeDurableReturn, SeedWritten=False, GroupsCompletedThisRun=0, GroupsCompletedTotal=2, MovedObservedTotal=20, PendingGroup=3, MoveInvocations=KnownMoveInvocations=1, SimulatedInterruption=True. Third Execute after instructed normal Outlook restart, MaxGroups=1: GroupLimitReached / BoundedContinuation, Stage=Completed, SeedWritten=False, GroupsCompletedThisRun=1, MovedObservedThisRun=10, GroupsRecoveredThisRun=1, RecoveredMovedObserved=10, GroupsCompletedTotal=4, MovedObservedTotal=40, PendingGroup=null, MoveInvocations=KnownMoveInvocations=1, SimulatedInterruption=False, TotalSeconds=7.4260801. All three results OriginalSnapshotUnchanged=True, BackupHashRecomputed=False, AutomaticRetryAllowed=False, SafeVerified=False, PersistentLegacyWriterFenceProven=False, ProductionReady=False. Accepted four new ten-message groups plus original ten-message pilot, 50 observed moved in total, one current Move for the new group after recovery, no replay of group 3. No journal files independently inspected in this chat, restart is operator test sequence (not a separate reported process ID in FAST3b output); evidence is aggregate result. Interrupted case is deliberately after native return, NOT mid-provider-call crash or true asynchronous completion proof. All planned FAST3b real tests accepted; no repeated tests absent regression. Preserve original pilot and Fast3b records. Next FAST4: implement per-message/group preclaim skip and deferral, continue independent eligible work after determinate NotMoved and quarantined ambiguous claims without repeating them; ensure exact prior claims are excluded during native selection rather than repeatedly blocking at controller validation; append-only dispositions/retry policy, explicit reason counts and bounded retry across later runs for determinate eligible items only, no blind postclaim replay, no artificial success on missing evidence. Keep corrupted ledger/scope, active helper, or unresolved provider execution as infrastructure blockers. Consider splitting FAST4a synthetic policy/ledger compatibility, FAST4b isolated real continuation test if needed. Reuse FAST3b ledger without rewriting original receipts, avoid unneeded scans/hashes. FAST5 then larger groups (100/500), actual timing breakdown and native table optimization. SAFE-STABLE/RDS/GPO unchanged; not production certified. Documentation-only acceptance; tested executable remains 3b47f5a2.
