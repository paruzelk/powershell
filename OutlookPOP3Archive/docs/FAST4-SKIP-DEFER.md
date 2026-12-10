# FAST4 — skip/defer in isolated continuation

FAST4 — 10.12.2026, parent 3268ad73757fee23e8e82ce6f791706ccc4f13a2. FAST3b accepted 257/arch CI 48573905165 and real 4 groups 40 moved +10 original, controlled recovery after provider returned. New OPAFast4Writer/Observer targets, Fast4Policy.ps1 and Invoke-OPAFast4Continuation.ps1. Reuse existing completed FAST3b ledger in same isolated test route; no seed recreation, original evidence unchanged. First explicit Execute writes Fast4.policy.json binding Seed hash; older FAST3b controller rejects this additional file, preventing accidental downgrade; never delete it. Native filtered-plan suffix includes all prior exact source IDs/keys/dates and one retry flag, max 10010 entries and 64MiB decoded identities; checks both key and ID. Source rows with absent SearchKey skipped with ID retained for observation; unsupported class/missing date counted folder-wide; duplicate key, destination collision and history excluded counted within date window, mutually exclusive categories. Destination missing key, malformed row, duplicate EntryID, table/count failures remain infrastructure blockers. Skip counts stored in each nonempty plan Intent, last plan aggregate returned even if empty, no per-row preclaim skip journal or automatic cleanup in this build. Known returned groups with partial/unknown observed rows can continue unrelated work when destination delta lies between observed moved and moved+unknown, exact per-claim disposition retained, unknown never auto-retried. Determinate NotMoved with known durable Return and unchanged EntryID/SearchKey/date gets max one additional attempt in later invocation (not same RunId); second failure remains excluded, previously moved never selected. Missing durable Return plus any incomplete observation still blocks further work; native pre-Move validation failure after claim may also remain conservative pending/held; do not equate it to ordinary preclaim skip. Preserve old receipts and chain, policy metadata included in new intents; old records accepted, old terminal partial with known Return may be resumed. Tail moved rows still verified, changed other rows not automatically retried unless exact identity/date and native destination absence. No whole-content proof, no universal cross-store identity, no fully automatic retry of uncertain provider execution, no production integration. Same group size 10/max5 per run, no Safe/RDS/GPO change. CI retains 257 previous checks and new synthetic fixtures; actual count pending. First live acceptance after green: run offline audit on existing pilot, then explicit Execute MaxGroups=2 GroupSize=10 in OPA-FAST2C; no artificial damage, expected original snapshot unchanged, policy marker, two groups and reason counts if enough mail. Synthetic tests cover returned partial/unknown with continued eligibility, retry limits and exact ID/key, missing Return hold, original ledger compatibility and old controller block. Real skipped/error-path test remains pending; no artificial changes to existing accepted messages. FAST5 larger groups and performance after FAST4 acceptance.

## Operator commands after successful CI

~~~powershell
.\Invoke-OPAFast4Continuation.ps1 -PilotRoot $pilotRoot | Format-List

$opts = @{
    PilotRoot = $pilotRoot
    GroupSize = 10
    MaxGroups = 2
    Execute = $true
    ConfirmIsolatedProfile = $true
    AcceptReducedVerification = $true
}
$result = .\Invoke-OPAFast4Continuation.ps1 @opts
$result | Format-List
$result.LastPlanSkipStats | Format-List
~~~

Requires existing FAST3b completed isolated ledger, Outlook profile OPA-FAST2C, both test PSTs mounted, backup not mounted. No manual manipulation of test mail. Original group evidence remains intact. Deferred/Held/RetryExhausted are current unique claimed identity counts; LastPlanSkipStats describes the last native scan, not cumulative distinct messages. MissingSearchKey/UnsupportedClass/MissingDate are folder-wide; other counts within original pilot date window. Do not delete Fast4.policy.json or downgrade to FAST3b. No full backup rehash by default. If blocked, report output and preserve all files. This build deliberately keeps infrastructure failures and incomplete provider execution as blockers; not a general production archiver.

