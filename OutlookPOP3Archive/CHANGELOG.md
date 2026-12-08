## 2.6.5-ARCH6f2 DEV

## ARCH8b1 DEV — 2026-11-27

ARCH8b1 DEV merges ARCH8b1 + ARCH8b2 at operator request. ARCH8b CI [45996007728](https://github.com/paruzelk/powershell/actions/runs/45996007728) PASS 4969 tests / 168 containers, 0 failed/skipped, UTF-8 BOM PASS. New Install-OPADomain.ps1 supports Install/Update/Repair/Audit/Disable/Uninstall/WhatIf; AD discovery and security group, explicit OU and RDS computer scope, WinRM Kerberos deployment, protected program/launcher ACLs by SID, manifest and hash checks, managed run lease, supported machine GPO Run at user logon (not a generated GPP task), group-token authorization before Outlook, GPO registry settings and Apply permission readback. Existing ARCH8b manual GPP scheduled-task path remains an alternative, not simultaneous. 10 additional planning, payload, lease and static boundary tests; 4979/168 expected, 31 RDS focused. Real domain, GPO, WinRM/ACL, RDS 90GB and logon/maintenance acceptance still pending. No deployment executed by CI; ProductionReady=False.


## ARCH8b DEV — 2026-11-27

ARCH8b DEV: ARCH8a3a CI [45961810890](https://github.com/paruzelk/powershell/actions/runs/45961810890) PASS 4958/168. Operator real recovery of batch 27 verified/reconciled/indexed 498, deferred 2 including 1 held receipt, no repeated Move, pending cleared. Subsequent Auto returned AllSourcesExhausted, 7262 verified and 6 deferred, 16 cycles (including exhaustion probe), exit 0, Outlook PID 13820 unchanged. Aggregate ARCH8 21228 verified, 40 deferred; last six not classified by subtype. No repeat of accepted live trials. ARCH8b adds explicit group SID scoped RDS pilot with quiet 500/unlimited defaults, attach-only readiness wait, all uniquely discovered POP3 delivery PSTs, repeated token/session gates, existing mutex/leases and deferred policy. 11 new tests in existing containers (runtime 21, long Auto 24; total 4969/168 expected). No live domain/GPO registration or 90GB certification; ProductionReady=False.


## ARCH8a3a DEV — 2026-11-27

ARCH8a3a DEV: ARCH8a3 CI [45961408172](https://github.com/paruzelk/powershell/actions/runs/45961408172) failed before executable tests: PowerShell ParseException in ARCH6Deferred.ps1 line 9; source review also identified duplicated fragments in ARCH7cRecovery.ps1 caused by replacement-string expansion at regex end anchors. Restore exact intended functions and literal regex anchors; no duplicate definitions remain. Keep all 4958 expected tests / 168 containers, all gates and exception policy unchanged. No live test authorization before CI PASS.


## ARCH8a3 DEV — 2026-11-27

ARCH8a3 DEV: ARCH8a2 CI [45956180298](https://github.com/paruzelk/powershell/actions/runs/45956180298) PASS 4953/168; real batch 27 `20261126-204323-bc708a42` has 499 returned, one unsupported attachment deferred, one returned item SubjectMismatch (source ID ending 046D2500). Operator explicitly requires per-item exception isolation even when cause unknown, prioritizes reduction of main PST logical load over a perfect byte-for-byte clone. Long test mode now seals a separate ARCH8a3-held-<transaction>.json ledger for item-local verification failures with original receipt and route, never indexes held rows or counts them as Verified, commits only verified receipt subset in original order, excludes held original IDs from future selection with durable completed proof. Pre-claim unknown individual lookup/property/identity failures deferred with safe type/HResult; no blanket catch for destination, workspace safety, journal or ambiguous Move. A newly detected failure outside a previously sealed disposition blocks its recovery rather than silently rewriting committed proof. Existing source-wide/route/journal integrity gates remain. Five new tests in ARCH4Batch container; expected 4958/168, 100 ARCH4 focused, 21 ARCH8a focused. Pending recovery only first; expected Verified=Reconciled=Indexed=498, Deferred=2 (one pre-Move and one VerificationHeld), MoveInvocations=0. Production closed.


## ARCH8a2 DEV — 2026-11-27

ARCH8a2 DEV: ARCH8a1 CI [45848092621](https://github.com/paruzelk/powershell/actions/runs/45848092621) PASS 4951/168; real recovery of `20261126-174835-acf7a0bb` verified/reconciled/indexed 500, MoveInvocations=0, pending cleared. Subsequent autonomous run completed 26 batches (12968 verified, 32 deferred), same Outlook PID 13820. Batch 27 `20261126-204323-bc708a42` Planned=500, Returned=499, NotMoved=1 (unsupported attachment type 5); Archive exit 0; all three Resume workers exit 1 at ARCH4 independent full verification gate before journal/index commit. Supplied diagnostics do not identify the particular failed item or invariant; do not attribute to skipped attachment or relax verification. Add compact failure gate diagnostics (counts, missing/warning IDs) and recorded-ID fingerprint mismatch issue codes; no message bodies or attachment bytes. No change to success criteria, selection, Move, or writer consent. Two synthetic regression tests, 4953/168 expected. Existing pending must be recovered only, no repeat Move. Production closed.


## ARCH8a1 DEV — 2026-11-26

ARCH8a1 DEV: ARCH8a CI [45839594016](https://github.com/paruzelk/powershell/actions/runs/45839594016) PASS 4947/168, ZIP SHA256 `cfa14c45563934078cf0c76b73f81913ebb1c18c54ed74fdaab9b2e869ebd3ee`. Real transaction `20261126-174835-acf7a0bb`, Planned=Returned=500, NotMoved=0, Archive worker PID 3324 exit 0, Outlook PID 13820 unchanged. All three Resume workers exit 1 at `Get-OPAARCH7cInterruptedReview` line 16 via `Get-OPAARCH6DeferredProof` line 21 / Save-OPAARCH6DeferredEvidence / Complete-OPAARCH7cInterruptedBatch. Completed proof readback omitted long scope. Fix readback to select bounded validation using persisted checkpoint Limit (maximum 500), only after Completed and recovery marker checks; retain original prefix, receipt, reconciliation and skip invariants, unchanged explicit live writer consent. Four added synthetic tests (500/500 zero deferred, 499/500 with durable deferred ledger re-read, limit >500, corrupt marker/incomplete reconciliation), 4951/168 expected. Root mail route accepted by operator; 500 messages confirmed. Do not delete pending, PST, or evidence; resume existing transaction only, no new Move. Production closed.


## ARCH8a DEV — 2026-11-26

- ARCH7g2 CI [45832907881](https://github.com/paruzelk/powershell/actions/runs/45832907881) PASS 4932/167, 13/13 focused, ZIP inventory and all entry hashes PASS, commit `51a37609`, ZIP SHA256 `ee22c3f5867d3698d4b3edde983f7432dc5030a5b9997f59769eb60a1bbfa576`. Operator REAL PASS on workstation 26.11.2026: TaskPlan disabled/unregistered, WhatIf 0, wrong SID 30, Quiet run transaction `20261126-172058-1179eba8`, verified 10, deferred/unprocessed 0, exit 10, same Outlook PID 8468 / session 1 / start 17:20:45, summary Start/Batch/Source/Completed 1038 bytes. No-Outlook code 40, real task registration, GPO and concurrent RDS remain untested.
- Operator reports test reset: all test archive PSTs removed after returning all mail to the sole main test delivery PST `info@stios.ru.pst`; transaction journals removed manually. This is a new test baseline, not independently verified restoration or a production recovery procedure. Do not delete evidence/index/archives during ARCH8a; stale residual index or inconsistent archives require review, never automatic reset. Earlier real evidence remains historical; no repeated acceptance of completed stages.
- ARCH8a DEV: separately consented long Auto, exact local pinned single POP3 PST, batch 1..500 (default 500), 0 = no aggregate batch cap, optional 1..100 cap for pilot, original Safe/age-only/YearQuarter/attach-only and fresh-worker recovery, no blind retry, original 10/100 mode and RDS wrapper unchanged. CI expected 4947/168; production closed.


## ARCH7g2 DEV — 2026-11-26

- ARCH7g2: ARCH7g1 CI [45829671352](https://github.com/paruzelk/powershell/actions/runs/45829671352) PASS Pester 4932/167 (0 failed/skipped), package gate correctly blocked omitted historical synthetic `Invoke-ARCH3s.ps1`. Verified all 43 tracked root PS1 against the allowlist; this was the only remaining omission. Restore it; keep complete ZIP inventory and SHA-256 gate. No logic change; production closed. Full CI/ZIP pending.


## ARCH7g1 DEV — 2026-11-26

- ARCH7g1: ARCH7g CI [45827311417](https://github.com/paruzelk/powershell/actions/runs/45827311417) PASS 4932/167, but published ZIP `14fe9542` omitted `New-OPARdsTaskPlan.ps1`, `Invoke-OPARdsAutoDev.ps1`, `Invoke-OPAAutoDev.ps1` due to stale workflow allowlist (operator CommandNotFoundException). Do not use that ZIP. Add all three to allowlist, require every tracked root PowerShell entrypoint staged, verify full staged ZIP inventory and SHA-256 of every entry, preserve existing explicit critical entrypoint checks. No changes to Auto/Move/recovery behavior. 4932/167 expected; real RDS acceptance pending.


## ARCH7g DEV — 2026-11-26

- ARCH7f1 CI [45814245735](https://github.com/paruzelk/powershell/actions/runs/45814245735) PASS 4919/166, 10/10 focused, 0 failed/skipped; commit `3400d5da`, ZIP 2099247 bytes, SHA256 `55363961ff227664daf5fdd4793cd1daa4aaf1d7b7d2d5a8e07350c295ebe1a3` (CI log and release digest match). No repeat of prior live tests.
- ARCH7g DEV: disabled per-user task definition only; SID-pinned interactive limited user, same-session Outlook owner proof, attach-only existing Auto, no forced termination or external retry, optional daily trigger, 40=Outlook absent. CI 4932/167 expected; no task registration or production permit.


## ARCH7f DEV — 2026-11-26

- ARCH7e CI [45638316156](https://github.com/paruzelk/powershell/actions/runs/45638316156) PASS 4909/165; commit `540f5df0`, ZIP SHA256 `fbfca030cdc5f9a364447a1c2c40fce3e364ce67431da94bb5a690c816a4d6ad`. REAL PASS 26.11.2026, transaction `20261126-143718-3dd67c95`, single POP3 `info@stios.ru.pst`, 10 planned/verified/reconciled/indexed, 0 deferred/unprocessed, PendingCleared=True, Outlook PID 7660 unchanged, workers 6460/19172, 13062671 logical bytes, Auto PartialOrBlocked/BatchLimitReached (cap 1). Multi-POP3 real acceptance remains open; no repeat of completed single-source test.
- Quiet diagnostics, summary retention, batch delay, capped recovery backoff, DEV wrapper exit codes. Expected CI 4919/166; production closed.


## ARCH7e DEV

- ARCH7d2 CI 45633319867 PASS 4898/165; operator real accepted mixed recovery 20261125-173959-49d4a7fb: 2 verified/reconciled/indexed, 1 AV deferred, 7 unprocessed, distinct worker 7576/5924, same Outlook 7660, pending cleared, Resume MoveInvocations=0. No repeat.
- Explicit ConfirmDevAutoArchive gate routes Mode Auto to attach-only direct POP3 discovery and accepted per-source supervisor, age-only defaults, root mail, no source-size gate, no utility archive cap, Safe. Bounded 10/100, source-group pending ownership and fail-closed partial statuses; same-directory peers block together if pending unresolved; no migration. 11 new tests, including public main/controller with fake COM discovery and real children. 4909/165 expected, 95 focused. No production permission.

## ARCH7d2 DEV

- ARCH7d1 CI 45628829292 PASS 4895/165. Operator WhatIf PASS, real controller failed before launching Archive: dynamically scoped $Archive callback shadowed $archive Hashtable. Use distinct controller-prefixed capture names; no archive/recovery algorithm changes. Add three public-controller integration tests using unchanged copied controller/supervisor, real STA children and temporary fake main/PST only; normal, controlled interruption, RecoverOnly without pending. 4898/165 expected, 84 focused.

## ARCH7d1 DEV

- ARCH7d CI 45627946366: 78/79 focused PASS, real STA child ExitCode was null. Cache the original process handle before waiting and read CLR Int32 ExitCode; fail closed on unavailable handle/code. Do not continue Archive or retry Resume on unknown code. Add real failed child and unknown-exit sequence regressions, retain original Unicode child test. 4895/165 expected, 81 focused.

## ARCH7d DEV

- ARCH7c1 CI 45624454936 PASS 4881/165. Add bounded separate worker supervisor, UTF-16 encoded command and UTF-8 JSON result, independent leases, recovery-first with bounded Resume attempts, no process kill/Outlook restart. Explicit controlled stop after durable paired receipt for combined real ARCH7c/d acceptance. Twelve new tests (4893/165 expected, 79 focused). Auto remains closed.

## ARCH7c1 DEV

- ARCH7c CI 45623183810 passed 66/67 focused; unresolved-claim/torn-journal test failed on an open fixture stream before assertions. Flush and close the stream, assert baseline disk replay, require exact unresolved-claim and incomplete-tail errors, also exercise malformed complete-line JSON. No runtime recovery algorithm changes. 4881/165 expected, 67 focused.

## ARCH7c DEV

- Accept operator-reported real ARCH7b3 4/4 same Outlook PID 7660, distinct workers 13876/8396, no Move on Resume, pending cleared. Add explicit recovery-only Resume of durable returned/skipped prefix with zero or more receipts; retain exact journal/index/deferred readback. Natural Outlook restart permitted only in explicit recovery mode; no Outlook activation or shutdown. Unresolved claims remain blocked. Nine tests, 4881/165 expected, 67 focused.

## ARCH7b3 DEV

- Restore required base-build identifier in CONFIGURATION.md and README header; ARCH7b2 all 58 focused tests passed, CI 45615916753 stopped at documentation header. No archive algorithm or test changes. 4872/165 expected.

## ARCH7b2 DEV

- Explicit synthetic Pending record with JSON roundtrip, legacy restart rejects tagged pending before Outlook access. One additional regression, 4872/165 expected, 58 focused. Identity checks unchanged.

## ARCH7b1 DEV

- Fix two focused tests failing before verification (missing Get-OPAPop3SourceFolders): load only the original function declaration from the main script AST; no CLI/COM execution. 4871/165 and 57 focused tests unchanged; production gates unchanged.

## ARCH7b DEV

- Explicit fresh-worker same-Outlook verification, attach-only, bounded 1–10, original semantic verification, durable proof; 9 new synthetic tests, 4871/165 expected. Production closed.

## ARCH6f3c3 DEV

- ARCH6f3c2 CI PASS; автоматическая ветвь пропуска не зависит от антивируса. Контроль локальности, проверка TEMP и метаданных, предохранитель по завершённой партии. 8 new synthetic tests, 4862/165 expected.

## ARCH6f3c2 DEV

- ARCH6f3c1 real acceptance: 311 verified/reconciled/indexed, 189 unprocessed, zero Move, pending cleared.
- Narrow pre-Move antivirus classification and metadata-only historical hold; CSV/HTML fields. 8 new synthetic tests, 4854/165 expected.

## ARCH6f3c1 DEV

- Явное восстановление прерванного префикса исходной партии без повторного Move; оригинальные verifier, reconciliation, DuplicateIndex; разделение Unprocessed/Deferred, строгий журнал и readback. 9 новых тестов; 4846/165 expected. Антивирусную политику не меняли.

## ARCH6f3a1 DEV

- CI-only: restore four original SHA-256 literals accidentally changed while updating the expected Pester count. All nine historical SHA-256 occurrences match ARCH6f2. ARCH6f3a's 4837 tests in 165 containers, BOM and PSScriptAnalyzer passed on 57ac6ea8, but the subsequent ARCH3k source gate failed. No PowerShell source changes. Full CI and live acceptance pending.

## ARCH6f3a DEV

- Continue по умолчанию; отдельный долговременный журнал подтверждённых пропусков и исключение повторного отбора; явный импорт завершённой исторической транзакции.

- ARCH6f1 actual 30/30, three automatic restart cycles passed.
- Explicit root MailItem selection, reserved archive folder route, original verification gates retained.
- 11 new tests; 4832/165 expected. Live root validation pending.

## 2.6.5-ARCH6ae DEV

- ARCH6a: empty source folders on Resume; root read-only inventory and absence observation, no root Move.
- ARCH6b/d: bounded automatic controller, explicit graceful restart, exact pending recovery only, stops on skips or incomplete verification, durable controller log.
- ARCH6c: reduce candidate pool, bounded source ID memory while retaining complete scan.
- ARCH6e: explicit application cap disable, early validation, full controller syntax; provider limits remain.
- 25 tests added, 4815/165 expected. ARCH6f real validation pending.

## 2.6.5-ARCH5a DEV — 2026-11-24

## 2.6.5-ARCH5b DEV

- Release private MSG/collection COM wrappers, bounded cleanup retries, preserve original capture and cleanup errors, NoPendingBatch status.
- Four new Pester tests; 4790/164 expected. Real Outlook validation pending.


- Operator confirmed ARCH5 type 5 embedded MSG export bytes unstable; zero moves, zero indexed, Resume completed safely. Replace type 5 binary comparison with bounded recursive MailItem semantic digest from two independent private MSG reads. v3 witness, compatibility with v1/v2, preserve type 1/6 byte comparison.
- Terminal zero-Move completion with original durable replay, no restart or index mutation; uncertain claims remain blocked.
- 13 new executable tests; 4786/164 expected. Actual Outlook MSG validation pending.

## 2.6.5-ARCH5 DEV — 2026-11-24

- ARCH4 real 598 verified/indexed completed. ARCH5 versioned witness supports ordinary by-value attachment exports up to 1 GiB and explicitly opted-in, stable byte-identical compound exports for type 5/6 in bounded test batches 1..10. Real Outlook MSG/OLE support remains experimental; no by-reference or unverified content.
- Exact eligible folder filter, route verification for annual PST and nested year/quarter folder structure before claim and at Resume. SentOn selection unchanged. Russian controlled-batch banner, actual Safe, saved Resume settings, progress, skip diagnostics and details.
- 21 additional executable Pester (4773/164 expected). No actual Outlook in CI. ARCH5 mixed folders and complex attachments live testing pending; production closed.

## 2.6.5-ARCH4 DEV — 2026-11-24

- Explicit main Archive/Resume test-PST route with 1..500 planned items, default eligible POP3 folders and original date/grouping/part planner; no physical source PST size fence, no pinned historical IDs.
- Original MailMover stores durable full semantic witness and original OperationJournal Intent before COM, separate returned receipt and no index/completion prior to independent restart verifier. Pending shared-directory lock prevents new batches before reconciliation. Resume never moves; verifies known returned messages and finishes append-only Reconciled/Index idempotently, stops on unknown COM outcome or malformed journal.
- 20 new executable Pester tests (4752 in 163 containers expected); no real Outlook test in CI. Production Archive/Resume/Auto remain closed except explicit bounded test route.

## ARCH3 real pilot completed — 2026-11-24

- Operator confirmed real ARCH3x2c ten-message Move, ten durable claims/invocations/returns, independent Outlook restart, full original semantic verification of 10 messages and 12 attachments, all original SourceEntryIDs absent, 10 destination messages, Review Seal and final journal/index Commit PASS. Verified=10, Reconciled=10, Indexed=10, CommitComplete=True, Recovered=False.
- Preserve tested release `ARCH3x2c-dev-g2955cc8a` as rollback checkpoint. No replay of historical ARCH3 operation. ProductionReady=False.
- Start ARCH4 on a separate development branch; reuse the general original MailMover and ArchiveVerifier instead of another fixed RunId pilot. See `docs/ARCH3-COMPLETED-ARCH4.md`. No new writer permission or ARCH4 package in this documentation-only checkpoint.

## 2.6.5-ARCH3x2c DEV — 2026-11-23

- User ARCH3x2 unified read-only Status PASS: NoRealTenWriterEntry, zero claims, invocations and returns. Original live Audit stopped at `ARCH3x1 full original preflight row drift at ordinal 1` before any PST or COM Move.
- Root cause: new ARCH3x1b live semantic audit row projection omitted `TargetFolderPath` despite exact verified archived route in ARCH3w1 Intent/ARCH3v Seal.
- Canonical `TargetFolderPath` is restored from ORIGINAL Intent only after equality to ARCH3v Seal, original per-item full semantic witness SHA, contract, SourceEntryId and actual attachment count. No historical witness rewrite, no physical PST size fence.
- Six new Pester tests (expected **4732 tests in 162 containers** on Windows PowerShell 5.1), including a full mocked 10-row `Get-OPA265ARCH3x1RealPreflight` and rejection of missing/changed route, source and attachment identity. Real Outlook Move remains operator-only and was not performed in CI.

## 2.6.5-ARCH3x2 unified DEV — 2026-11-23

- ARCH3x1b: eliminate source PST physical-length, whole-PST SHA and changing Inbox first-ten reselection from exact ten Move permit. Read precisely ten already sealed original POP3 messages and compare original ARCH2b full Body/HTML/recipients/user state/attachment byte SHA, original contract/parent/date/StoreID. No global Inbox-count equality; preserve strict per-message invariant.
- Historical archived Part2 validated by ORIGINAL live semantic ArchiveVerifier; original Year part paths and shared original DuplicateIndex guarded, not physical Part1/Part2 PST byte lengths.
- ARCH3x2: independent new Outlook-process original Test-OPAArchiveMoves verifies all ten source IDs absent, all ten archive destinations full semantic, preserved 12 attachments; no original journal/index writes during Review.
- Explicit protected Seal -> separately confirmed Commit, rechecks live ArchiveVerifier then ORIGINAL journal writer 10 Intent+10 Reconciled in distinct protected postrestart journal and ORIGINAL append-only shared DuplicateIndex 10 with sync/readback. Immutable historical ARCH3w1 10-Intent file untouched. Recovery mode can only finish journal/index after verified restart, never retry Move.
- 25 new Pester, expected 4726 tests/162 containers Windows PowerShell 5.1. CI never calls Outlook COM; project-only SHA256 ZIP; production Archive/Resume/Auto closed.

## 2.6.5-ARCH3x1a DEV — 2026-11-23
- Operator ARCH3w1 original real test PST ten Intent Prepare and independent Review passed: 10/10, 12 attachments, protected Manifest SHA 7568fb8..., Journal SHA a70fc0a...; ARCH3x1 Plan PASS.
- ARCH3x1 Audit failed closed because physical source PST length grew from 7735903232 to 7756473344 bytes (+20570112), although all original ten EntryID, Preview, StoreID, shared Index and Year2020 Part3 routing were unchanged, Part3 absent.
- Add opt-in bounded <=256 MiB growth exception **only** to internal ARCH3x1a historical full semantic read-only audit; original ARCH3v default strict / public Audit/Seal/Review, immutable original Seal/Manifest/Journal and original AuditSha remain unchanged.
- Original ARCH2b all-ten full Body/HTML/recipient/state/actual attachment bytes re-captured and compared before historical Audit digest projection; current source length separately pinned into new PreflightDigest, rechecked before real irreversible writer entry.
- 16 new Pester (full expected 4701/161 Windows PowerShell 5.1); original Archive/Resume/Auto production writer, journal Reconciled, shared index and auto-retry remain closed; no actual Outlook COM Move in CI.

## 2.6.5-ARCH3x1 DEV — 2026-11-20
- New original real TEST-PST 10-item provider route with exact immutable original ARCH3v full witnesses and original ARCH3w1 sealed ten Intent. Requires external SHA and explicit one-time operator approval; no production Archive/Resume/Auto.
- New original MailMover per-item protected Claim+Invocation/CreateNew/Flush(true) before exactly one real Outlook COM Move, then immutable Returned; 10-item prefix chained receipts, no replay after any writer-entry/claim/partial failure.
- Audit pins full original ARCH3u/ARCH2b source, original ArchiveVerifier historical Part2 and Part1 byte SHA, shared index and unused Part3. Protected writer entry precedes original new Year2020 Part3 PST allocation; only original Get-OPAArchiveFolder.
- Status forensic read-only, no Outlook contact; no original Journal Reconciled or shared DuplicateIndex write until independent real Outlook restart/verifier in separate ARCH3x2.
- 24 new Pester tests; expected 4685 tests / 160 containers Windows PowerShell 5.1; project-only SHA256 DEV zip. Real Outlook not called by CI.

## 2.6.5-ARCH3x DEV — 2026-11-20
- Ten synthetic-only original MailMover durable claim/provider/receipt stages with explicit OS TEMP scope and no real COM.
- Fixed published Invoke-ARCH3w1.ps1 module loader path to real ARCH3w1SemanticPart2Intents.ps1; added runtime regression.
- Four synthetic fault windows with no replay; original ARCH3w1 ten sealed Intent readback remains unchanged.
- 15 new Pester tests; expected 4661 in 159 containers Windows PowerShell 5.1, project-only SHA256 ZIP.
- Production Archive/Resume/Auto and real batch-10 remain closed (WriterPermit=False).

## 2.6.5-ARCH3w1 DEV — 2026-11-20
- Operator ARCH3w real Plan/Audit/WhatIf PASS, but Prepare FAIL CLOSED before any evidence: original 2020 Part2 binary SHA changed 43cbb392... to 468f2ef0... with exactly same 525312 bytes; original Part1 SHA and size unchanged; ARCH3w evidence folder absent. No original MailMover call.
- ARCH3w1 introduces distinct evidence root and stage digest, preserving ARCH3w and immutable ARCH3v baseline. Original Part1 binary SHA strict 8bc491f7... and 271360 bytes; Part2 exact 525312 bytes but SHA used in digest is semantic proof (not raw PST hash), from immutable original ARCH3q postcommit Reconciled, original ARCH3r 501 index and full original ARCH3i witness, matched independently by a new ORIGINAL live ArchiveVerifier and ARCH2b full Body/HTML/attachment SHA on the sole archived Part2 MailItem. Do not use original ARCH3p precommit Intent-only forensic reader after journal is Reconciled.
- Part2 full folder-tree check requires exactly one item in 2020\\Входящие and no additional items anywhere in archive, original destination EntryID, store and folder pinned, old source absent from POP3 Inbox, original shared index SHA pinned, destination Part3 absent. Unknown/unmounted/locked/changed archive => fail closed.
- Once source and archived Part2 verifier both pass, original ten durable OperationJournal Intent in protected LOCALAPPDATA with immutable manifest, independent SHA journal readback; no Move, MoveClaimed, PST or original index write; crash/partial protected directory no replay. 21 new Pester + original 4625; expected 4646 tests/158 containers Windows PowerShell 5.1; project-only DEV prerelease.

## 2.6.5-ARCH3w DEV — 2026-11-20
- User confirmed real ARCH3v original 10 complete full semantic source witnesses + 12 byte-hashed attachments, explicit Seal and independent Review PASS; original AuditSha 609e60e..., SealSha d071afb... and shared original DuplicateIndex 5ada35e... immutable.
- New ARCH3w protected evidence-only ORIGINAL journal ten Intent preparation: ARCH3v independent SHA seal readback, fresh ARCH3u source and original ARCH2b complete semantic comparison, strict original 2020 Part1+Part2 full file SHA, original shared index SHA, Part3 absent, exact full source StoreID proof and externally pinned PrepareDigest; then original protected ARCH3i ACL + original ARCH3c manifest CreateNew Flush(true) + ten ORIGINAL Write-OPAOperationJournalEvent Intent Flush(true); independent SHA-readback verifies full journal and original sealed ten.
- Partial 1..9, truncated journal, unknown files, inconsistent full witness or already existing run directory all fail-closed, never retry Prepare/Move. 26 new Pester, full expected 4625 tests/157 containers Windows PowerShell 5.1; project-only ZIP, no real Outlook in CI, no PST/Index writer, ProductionReady=False.

## 2.6.5-ARCH3v DEV — 2026-11-20
- Operator ARCH3u real Plan/Inventory PASS: same RunId 093b5ce9..., 26,872 Inbox, 128 sampled, 10 original unindexed 2020 Inbox letters and 12 attachment objects, original 501-entry DuplicateIndex sha 5ada35e..., existing Year part1/2; next part3 preview only.
- Exact same ARCH3u SHA-pinned original Inbox ten re-selection, original ARCH2b full Body/HTML/recipient/user flags and actual SaveAsFile attachment byte SHA with original ARCH3d witness digest; zero durable writes during Audit.
- Explicit evidence-only Seal requires externally pinned full ten AuditSha256 and second independent full real read, protected original ARCH3i NTFS ACL and original ARCH3c CreateNew+Flush(true) single file, original witness and source SHA rechecked after readback; Review SHA-pinned with no Outlook/PST contact. No Move or PST/Journal/Index writes. 30 new Pester, expected 4599 tests / 156 containers PS5.1; production Archive/Resume/Auto closed.

## 2.6.5-ARCH3u DEV — 2026-11-19
- User ARCH3t local 2/10 -> 10/10 index-only recovery verified, original journal SHA preserved, second Recover no-op (no real Move). Historical ARCH3q real one-mail checkpoint unchanged.
- ARCH3u read-only existing real TEST PST exactly ten original Inbox candidates from ONE year: original ARCH2d strict Outlook POP3 profile/store scope, original ArchiveSelector bounded 128 and second exact EntryID/parent/date readback, strict shared DuplicateIndex JSONL audit and original importer, existing year parts gate and original ARCH3b MailMover/Grouping contract for next UNUSED annual part; no new archive PST, no Intent/Claim/Journal/Index writes, no Move.
- 18 new Pester, expected 4569 tests / 155 containers Windows PowerShell 5.1. CLI Plan/Inventory only; production Archive/Resume/Auto disabled. Next ARCH3v full semantic and durable prepare.

## 2.6.5-ARCH3t DEV — 2026-11-19
- Strict synthetic OS TEMP-only recovery of ORIGINAL append-only DuplicateIndex after 10/10 Reconciled with partial 2/10 index: immutable journal/index SHA pins, raw conflict/duplicate/truncated JSONL rejects, exact claim/provider SHA chains and original fake Outlook ArchiveVerifier on all ten.
- Exclusive TEMP lease, only missing Add-OPADuplicateEntry records, Safe flush and independent readback; second Recover is idempotent and never replays Move or Reconciled.
- 15 new Pester, expected full 4551 tests / 154 containers Windows PowerShell 5.1, project-only ZIP. Real PST, Outlook and production Archive/Resume/Auto remain closed.

## 2.6.5-ARCH3s DEV — 2026-11-19
- User confirmed ARCH3r historical real one-mail completed checkpoint and ten fake original semantic/journal/index PASS; original shared 501-entry index unchanged.
- NEW fake Outlook ten MailItems with actual namespace GetItemFromID, Store.GetRootFolder, real original full ARCH2b MailItem semantic builder, per-recipient and attachment SaveAsFile TEMP byte SHA; UNMODIFIED ORIGINAL ArchiveVerifier Test-OPAArchiveMoves validates exactly ten target and source zero.
- After full original verifier PASS only: reuse ARCH3r TEMP-only original OperationJournal and append-only DuplicateIndex with crash injection AfterJournalReconciled or AfterIndexAppend, fail closed on missing/duplicate/ambiguous content, no Move or original production writes.
- 23 new Pester, expected full 4536 / 153 Windows PowerShell 5.1 CI, project-only ZIP and SHA256, ProductionReady=False. No real 10-item Outlook COM yet.

## 2.6.5-ARCH3r DEV — 2026-11-19
- User completed real ARCH3q Seal/Commit/Status/independent Review PASS: original journal Reconciled, original shared index 501. Historical SHA pinned: original journal 6c0a0fc5..., shared JSONL 5ada35eb..., original final commit seal 0fa26ba6...
- New read-only real checkpoint Plan/Audit reuses ORIGINAL ARCH3q Reconciled resolver, original shared DuplicateIndex importer, original full semantic witness and independent final SHA readback; no Outlook writer or data mutation.
- New 10-message synthetic original ARCH2b semantic witness comparer, original OperationJournal and original append-only DuplicateIndex only under OS TEMP, 10 distinct subjects/IDs and attachment digest fixtures. Inject unknown provider, claim crash, HTML drift, attachment drift, partially Reconciled journal or index append. Original full Outlook ArchiveVerifier is NOT integrated into this 10-item synthetic harness; no real writer.
- 27 additional Pester tests; full expected 4513 / 152 Windows PowerShell 5.1 CI, UTF8 BOM and project-only SHA-256 ZIP. ProductionReady=False.

## 2.6.5-ARCH3q DEV — 2026-11-19
- Operator ARCH3o real single Move + ARCH3p after actual Outlook process restart and ORIGINAL ArchiveVerifier PASS, including full original semantic witness and archive exactly one. Original journal Intent and shared index 500 still unchanged.
- ARCH3q Plan/Status, independent real Outlook original verifier Seal via protected immutable CreateNew, explicit Commit original OperationJournal Reconciled then original append-only DuplicateIndex + independent 501 readback and final immutable SHA.
- Original journal Intent byte prefix SHA anchored even after Reconciled; explicit Recover can complete only missing index/seal after Reconciled, NEVER a second journal event or Outlook Move. Fail-closed on indeterminate partial journal or unknown index state.
- 23 synthetic Pester tests; expected full 4486 / 151 containers on Windows PowerShell 5.1 PSScriptAnalyzer UTF-8 BOM. ProductionReady=False.

## 2.6.5-ARCH3p DEV — 2026-11-19
- User actual ARCH3o Audit/WhatIf/Status PASS: no real MoveClaimed, no Part2, original protected RunId/Intent/Journal and full source witness unchanged.
- New READ-ONLY independent real Outlook PostRestartReview: pins original ARCH3o durable WriterEntry/DestinationReady/MoveClaimed/ProviderInvocation/(optional MoveReturned) SHA chain, real process PID + start ticks greater, mounted Part2 exactly one source-matched mail.
- ORIGINAL ArchiveVerifier Test-OPAArchiveMoves + original full ARCH2b witness required; verify source EntryID absent, unique destination, HTML/body/recipients/attachment digests; no premature original Journal Reconciled or shared DuplicateIndex appends.
- Supports crash after real COM returned but before receipt persisted, with mandatory durable ProviderInvocation and NO automatic retry. 21 new Pester, full expected 4463 tests / 150 containers on Windows PS5.1. ProductionReady=False.

## 2.6.5-ARCH3o DEV — 2026-11-19
- User live read-only ARCH3n Plan/Audit PASS; original protected ARCH3j Intent and Journal hashes plus full source semantic witness remain unchanged.
- Added inside original MailMover optional -ARCH3oRequireNewUnusedPst to fail closed if old/mounted target PST exists, and one real MailItem.Move provider helper protected by second CreateNew+Flush(true) ProviderInvocation SHA fence.
- New operator-only Invoke-ARCH3o Plan/Audit/Move/Status uses exact original test POP3 scope, original archive creator and Year folder, 2 immutable pre-COM fences and no automatic retry; NEVER original DuplicateIndex append or terminal OperationJournal Reconciled before fresh Outlook restart.
- 20 new synthetic Pester tests, expected full 4442 tests in 149 containers Windows PowerShell 5.1. Real Outlook test ONLY explicitly operator-approved and with later independent verifier. ProductionReady=False.

## 2.6.5-ARCH3n DEV — 2026-11-19
- New exact READ-ONLY operator ARCH3j pinned real Intent/Journal/ARCH3i source witness binding to original Get-OPAArchiveDestination ARCH3m fake preallocation, rejects forged SHA/contract/EntryID/Year/part/index and consumed real Part2.
- New Invoke-ARCH3n Plan/Audit, Audit reuses original ARCH3k real source full witness and POP3 Inbox read-only, never authorizes Move/Resume/Auto.
- No persistent evidence writes, no PST creation, no original DuplicateIndex writes; fake-only optional bridge inside original MailMover before New-OPAArchivePst; real claims and postrestart index commit stay CLOSED.
- 22 new Pester tests; expected full 4422 tests in 148 containers, Windows PowerShell 5.1, BOM/PSSA gates.

## 2.6.5-ARCH3m DEV — 2026-11-19
- User real ARCH3k Plan/Audit PASS: exact old POP3 witness, Part1 271360 bytes, original shared 500-entry index, protected ARCH3j PrepareIntent+Journal SHA remain unchanged.
- Added original Get-OPAArchiveDestination forced Part2 preallocation branch guarded by original ARCH3d+ARCH3l fake TEMP scope. Original New-OPAArchivePst and Get-OPAArchiveFolder used under mocks; no real PST writes.
- Reuses original ARCH3d immutable synthetic PrepareIntent/DestinationReady/MoveClaimed/MoveReturned stop; zero DuplicateIndex heal/append, zero replay. Regular Archive/Resume/Auto remain closed.
- 22 additional Pester cases, expected full 4400 tests in 147 containers, Windows PowerShell 5.1 PSSA/BOM/JSON.

## 2.6.5-ARCH3l DEV — 2026-11-13
- Operator ARCH3k real Plan/Audit PASS, source ARCH2b witness 8782b410..., original Year2020 part2 contract, original shared 500-entry duplicate index, original SHA of MailMover accepted; still no real writer.
- Original MailMover Move-OPAItemsWithLimit now supports opt-in ARCH3lSyntheticPart2Boundary strictly within existing ARCH3d synthetic TEMP and fake Outlook scope, Year/Limit 1, no Resume. Original behavior unchanged without switch.
- ARCH3l refuses original Get-OPAArchiveDestination Part1/Part3/wrong folder before MoveClaimed; bypasses original shared DuplicateIndex Sync-OPADuplicateIndexFromJournal in SYNTHETIC mode only. The ARCH3d receipt still halts before DuplicateIndex append.
- Additional 20 Pester regression tests; expected full 4378 tests in 146 containers under Windows PowerShell 5.1. No actual PST/Outlook writer or production permit.

## 2.6.5-ARCH3k DEV — 2026-11-13
- Operator real ARCH3j Plan/WhatIf/Prepare/Review fully passed. Original protected one-time Intent SHA f0860d55..., Journal SHA a19f113a..., original ARCH2b full witness SHA 8782b410... accepted.
- New read-only original MailMover risk audit uses exact sealed original source, real POP3 StoreID/FolderID/semantic SHA, original Year Part2 routing and original shared DuplicateIndex read-only. Detects generic mover Part1 reuse risk and index append before independent restart.
- Reverted experimental unverified provider call; original MailMover restored bit-for-bit. Plan and Audit only, no real Move or PST/Journal/Index changes.
- 13 new Pester tests; expected 4358 tests in 145 containers, Windows PowerShell 5.1 full PSSA/BOM/JSON gates. No production certification.

## 2.6.5-ARCH3j DEV — 2026-11-13
- Confirmed original ARCH3i1 Review PASS: exact operator real test POP3 source full SHA and protected evidence readback. Existing Archive-2020.pst preserved.
- Added strict read-only original Year Part2 one-shot route + source identity witness SHA + shared DuplicateIndex check. Missing/truncated/indexed message STOPs with no writes. No old shared index healing/mutation.
- Optional explicit evidence-only Prepare writes protected immutable original source PrepareIntent and ORIGINAL OperationJournal Intent, readback SHA, no PST AddStoreEx/Move or duplicate append.
- 22 Pester cases; expected 4345 tests in 144 containers on Windows PowerShell 5.1. No production permit.

## 2.6.5-ARCH3i1 DEV — 2026-11-13
- Operator Plan and Seal PASS, RunId 3773bcd7-5a07-4c31-8ce5-dfb16ddd30bf; original full witness persisted and independently read back.
- Fixed public Review null-to-DateTime binding by passing Mode/RunId/SealSha256 only, leaving original writer and protected sealed file intact.
- Two public CLI regression tests added; expected 4323 Pester in 143 containers; no PST writer, Move or automatic retry.

## 2.6.5-ARCH3i DEV — 2026-11-13
- Operator ARCH3h independently pinned complete original ARCH2b semantic SHA256 8782b410253f54cc5374661077cdfc9279bcfba12805f0dab42b461320cb999c.
- Original full witness exposed only to internal ARCH3i Seal; CreateNew+Flush(true) in protected current user LOCALAPPDATA evidence folder, original schema/digest independent SHA256 readback, never overwrite RunId.
- Plan/Seal/Review, explicit ConfirmEvidenceWrite, WhatIf; no MailItem.Move, PST creation, OperationJournal Intent/Index or production permit. 23 new Pester tests, expected 4321/143 Windows PS5.1 CI.

## 2.6.5-ARCH3h DEV — 2026-11-13
- Real ARCH3g operator audit confirmed exact existing POP3 Inbox EntryID, FolderID, StoreID SHA256, original PST 7,694,763,008 bytes, existing 2020 archive part 1 271,360 bytes, 0 attachments.
- Added read-only exact pinned real Outlook original full ARCH2b Body/HTML/recipients/attachment SHA256 semantic witness, invoking existing original SHA bridge without another mover.
- New 17 pure and fake COM Pester tests, expected full 4298 tests in 142 containers. No real Move, pre-move durable intent or write permit; next step must handle existing DuplicateIndex without mutating previous records.

## 2.6.5-ARCH3g DEV — 2026-11-13
- ARCH3f operator showed an already existing `Archive-2020.pst`: prevent using its mere presence as a fresh one-shot target. New read-only original Year/Part collision inspection and separately pinned existing Inbox MailItem/StoreID/date/actual attachment COUNT audit.
- Enforces a non-reserved next-part preview, exact original POP3 scope, no writer permission, immutable historical evidence unchanged. No semantic attachment SHA snapshot, Move, PST creation, journal/index commit or production claim.
- 14 pure/fake-COM Pester cases; expected full Windows PowerShell 5.1 CI 4281 tests/141 containers; SHA256 ZIP only after PASS.

## 2.6.5-ARCH2b — existing main Archive/Resume semantic integrity integration (DEV, 2026-11-11)


## 2.6.5-ARCH3f DEV step 1 — 2026-11-13
- Operator-designated real-mail `info@stios.ru.pst` is a permitted TEST SOURCE for future bounded live pilots. New `Core/Archive/ARCH3fRealTestPstPreflight.ps1` and `Invoke-ARCH3f.ps1` provide read-only real Outlook 2019/POP3 source inventory: reuse original ARCH2d GetActiveObject verified POP3 scope, exact AccountType/StoreID/profile, original eligible mail-folder walker, official system-folder EntryIDs, original ArchiveSelector with SentOn and original Year/Part1/folder routing. Bounded 1..20 candidate samples per up to 128 folders, explicit separation of sample-year counts from full item count.
- 29 new Pester tests include fake Outlook Session/FolderWalker/Selector integration, nested folders, custom Drafts preserving original EntryId map, Outbox exclusion, SentOn/year partitions, limits, no source PST writes, strict read-only/production gates. Expected full CI 4267 Pester tests in 140 containers, PS5.1, BOM/PSSA/JSON gates.
- Real one-shot integration into ARCH3d/e and real restart reconciliation remain incomplete; mass Archive/Resume/Auto disabled. ARCH2d5 previous 100/100 evidence not replayed.


## 2.6.5-ARCH3e DEV — 2026-11-13
- Integrate original `Test-OPAArchiveMoves -RequireSemanticWitness` and original ARCH2b semantic source witness into the ARCH3d externally pinned synthetic original mover receipt chain. Require source=0, target-folder=1 in a strict isolated fixture to prevent hidden unknown/duplicate destination items. This is not a general production rule for existing multi-mail Year PST folders.
- Only on successful original verifier call, write immutable synthetic proof, original `Write-OPAOperationJournalEvent -Phase Reconciled`, verify original `Resolve-OPAOperationRecovery`, append via ORIGINAL `Add-OPADuplicateEntry`, `Sync-OPADuplicateJournalStreams`, re-import original DuplicateIndex and seal stage + original journal/index SHA256. Inject failures: source remains, unknown archive item, wrong Body/HTML, missing receipt pin, same fake Outlook process, existing PST, corrupt journal, replay. No real COM/PST, no worker, no 90GB permit.
- New read-only `Invoke-ARCH3e.ps1` Plan/Audit and 31 Pester tests, expected full Windows PS5.1 CI 4238/139. Existing `Archive/Resume/Auto` closed; original `ArchiveTransaction` persistent crash-repair and real post-restart Outlook proof remain FUTURE work.

## 2.6.5-ARCH3d DEV — 2026-11-13
- Real integration into existing `Core/Archive/MailMover.ps1` `Move-OPAItemsWithLimit`, via strict optional `-ARCH3dSyntheticBoundary` (nonexistent original PST only under OS TEMP, fake PSCustomObject Namespace/StoreID, no Resume, main Archive/Resume/Auto never enables it). Original production/year/part/folder routing and COM Move call remain unchanged by default and top-level writer fence stays closed.
- `Core/Archive/ARCH3dOriginalMoverBoundary.ps1` stages original before-destination `PrepareIntent` and original `OperationJournal` `Intent`, exact original selected Year/PST part and full folder binding, original ARCH2b source semantic witness SHA, immutable `MoveClaimed` after legacy forced Move Started and before mock COM, immutable `MoveReturned` receipt or `MoveIndeterminate` original journal. In protected mode stop before any legacy `Add-OPADuplicateEntry` pending independent restart reconciliation. Linked receipt SHA externally pins original journal bytes; never replay.
- New read-only `Invoke-ARCH3d.ps1` Plan/Audit for order/safety; 33 Pester tests include real original `Move-OPAItemsWithLimit` exercised with fake PSCustomObject `Move` and mocked unsafe dependencies; no actual PST or Outlook. Corrected ARCH3c `-WhatIf` unrelated `Set-Alias` notice during module import. Windows PS5.1 CI expected 4207 tests/138 containers. This is NOT yet real whole-archive integration or production certification.

## 2.6.5-ARCH3c DEV — 2026-11-12
- Added `Core/Archive/ARCH3cDurableOperationLedger.ps1`: seven SYNTHETIC permanent SHA-linked stage files CreateNew/Flush(true), canonical original ARCH3b plan OperationId, external final seal binding all stage hashes plus the **existing** `OperationJournal.ps1` SHA. No real Outlook, PST, MailMover, transaction or duplicate-index writes; synthetic run directory restricted to OS TEMP and never reopened for a replay.
- Calls original `Write-OPAOperationJournalEvent`, `Read-OPAOperationJournal` and `Resolve-OPAOperationRecovery` rather than writing a new competing journal. Exposes `Invoke-ARCH3c.ps1` Plan/SyntheticWrite/Evidence with explicit synthetic opt-in/WhatIf and hash-anchored read-only verification. A missing receipt after MoveClaimed, torn JSONL tail, mismatched external SHA, missing stage, partial operation and duplicate run all fail closed, never authorize retry.
- Identified original OperationJournal state-machine limitation: `Completed` is terminal, so cannot later add `Reconciled`; synthetic adapter records only Intent then mock Reconciled after the synthetic verification. Real multi-stage semantics must be redesigned safely in later integrations, without dropping old ledger invariants.
- 29 new Pester tests, expected full Windows PS5.1 CI 4174/137; production Archive/Resume/Auto and original MailMover untouched. Actual POP3/PST 90GB readiness not established.

## 2.6.5-ARCH3b DEV — 2026-11-12
- Added `Core/Archive/ARCH3bOriginalMoverContract.ps1` as a non-writing bridge to **existing** `ArchiveSelector` rows, original `Get-OPAArchivePartPath` and `Get-OPAArchiveTargetPath` functions, not a duplicate archiver or new COM mover. Canonical length-tagged source Transaction/Store/EntryID/date/folder/year/part/target sha256 identity and validation against changed originals; bounded duplicate-safe multi-year batch previews.
- Pure stage-order policy requires PrepareIntent BEFORE any existing destination-PST creation, source semantic SHA witness before durable claimed COM Move, independent Outlook restart verification before committing DuplicateIndex; fails closed on unknown COM result, duplicate/out-of-order or forged evidence. No step writes, no PST/COM touches, no writer/retry permits from this bridge; existing Archive/Resume/Auto closed.
- Read-only operator `Invoke-ARCH3b.ps1` with Plan/SyntheticPreview/SyntheticCrashReview; 48 Pester cases, expected full Windows PowerShell 5.1 CI 4145 tests / 136 containers, PSSA/BOM/JSON gates. Next ARCH3c is actual safe integration of a persisted receipt protocol with the original MailMover; not yet production-ready.

## 2.6.5-ARCH3a DEV — 2026-11-12
- Adopt [ADR ARCH3-001](docs/ADR-ARCH3-001-reuse-existing-archiver.md): use **original** OutlookPOP3Archive and legacy Year/PST routing, recursive POP3 Inbox/Sent/custom folder traversal, original transaction, index and verifier. Integrate ARCH2d5 safety constraints without building a parallel archiver.
- Correct prior inventory overstatement: original `ArchiveVerifier` already performs full semantic Body/HTML/recipients/by-value attachment SHA256 comparison under `-RequireSemanticWitness`, also passed by current main Archive/Resume callers. Remaining gap is cross-process independently anchored claims/receipts, multi-folder/year and crash-safe resume, not absent Year routing or absent hash verifier.
- Add read-only `Invoke-ARCH3a.ps1` and `Core/Diagnostics/ARCH3aLegacyIntegrationAudit.ps1`: 15 original-module fingerprints, 18 source capability contracts, six explicit outstanding integration gaps and real execution of **existing** pure Year/PST name/SentOn/Outbox and nested folder rules with synthetic path only. No PST/Outlook/writer, no change to legacy modules.
- 38 focused Pester regressions for existing-code reuse, immutable original safety gates and source policy; full Windows PS5.1 expected 4097 tests in 135 containers. `Archive/Resume/Auto` remain blocked, 90GB production not certified.

## 2.6.5-ARCH2d5 DEV — 2026-11-12
- Introduced `Invoke-ARCH2d5.ps1`, `Core/Archive/ARCH2d5Batch100Policy.ps1`, `ARCH2d5Batch100Core.ps1`: exactly 100 new real POP3 Inbox original EntryIDs, isolated new output archive PST, never historical ARCH2c4a/ARCH2d evidence.
- Original full by-value ARCH2b Body/HTML/recipients/state/attachment-byte SHA256 for all 100 before any target PST, second full manifest preflight, per-item source semantic checks, immutable global once-claim and per-item CreateNew/Flush(true) claims before one and only COM Move per item.
- Chained receipts: each next claim references previous return SHA256; after 10,20,...100 returns a checkpoint seal anchors previous checkpoint and most recent receipt; final seal binds ten checkpoints and 100th return. Externally operator-pinned final SHA256 required for clean full Evidence/Reconcile PASS. Partial failures never authorize automatic retry/resume.
- Read-only Evidence and post-Outlook-restart Reconcile validate exact anchored manifest/global/final original hashes, full 100-item archive semantics and absence of original EntryIDs. Attachment hashing uses protected ephemeral TEMP copies. Old Archive/Resume/Auto blocked.
- 36 new Pester regressions with hundred-item disk JSON fixture, tampered receipt/claim/checkpoint/final seal, 5/50/99 interrupted runs, approval and no-WhatIf side effects; full Windows PS5.1 expected 4059 tests / 134 containers. Actual hundred real Outlook acceptance pending.

## 2.6.5-ARCH2d4 DEV — 2026-11-12
- Add independent forensic operator entrypoint `Invoke-ARCH2d4.ps1` with Plan (no files), Evidence (anchored immutable JSON only) and LiveAudit (existing attached Outlook/PST read-only).
- Verify original externally pinned manifest/global-claim SHA256 and immutable original prepare intent, ten per-item claims/returns with full strict linkage and ordinal prefix, SHA self-consistency and duplicate returned IDs. Explicitly disclose that per-item SHA has no independent historic pin and cannot prove historical immutability.
- LiveAudit validates existing POP3 source/destination store/folder identities, Outlook restart, original ten source EntryIDs and full ARCH2b Body/HTML/recipient/state/attachment SHA256 semantics. Missing/torn receipts, indeterminate COM provider, duplicate/unexpected destination, semantic mismatch or claimed-original-still-present fail closed with no retry permit.
- New Pester tests include complete ten-item audit, missing/torn/forged journals, five-of-ten partial batch, moved content without receipt, unknown source MAPI and changed Body. Expected full Windows PS5.1 4023 tests in 133 containers. No physical PST or Outlook contact in CI; original ARCH2d remains unchanged.

## 2.6.5-ARCH2d3 DEV — 2026-11-12
- Recorded actual operator evidence: ARCH2d RunId 23ee0a5b-4780-45a2-9ef6-e12992b418f4 independently verified ten real saved POP3 mails after Outlook restart, including two with supported attachments, exact archive 10 and source original IDs 0. Original JSON and PST not modified by this build.
- New Core/Diagnostics/ARCH2d3FaultSimulator.ps1: 57 isolated synthetic fault cases (19 types × 1st/5th/10th), using the original durable ARCH2c4 Write-JsonOnce CreateNew+Flush(true) and ARCH2d semantic reconciliation policy, no Outlook COM or PST.
- Simulated preclaim/torn global, per-item claim faults, COM before/after apply ambiguity, missing/torn returns, crash after return, source/destination SHA mismatch, unexpected provider, duplicate target, missing restart. All never issue retry/replay permission.
- Added Invoke-ARCH2d3.ps1 with no-side-effect Plan and opt-in scratch-only Simulate; original Archive/Resume/Auto closed, original ARCH2d MoveBatch unchanged.
- 87 new regression tests, expected full Windows PS5.1 3976 in 132 containers; ZIP only OutlookPOP3Archive with SHA256, CI no production readiness.

## 2.6.5-ARCH2d DEV — 2026-11-12
- Core/Archive ARCH2dBatchCore + ARCH2dBatchPolicy and operator `Invoke-ARCH2d.ps1` — one explicit ten-mail batch from existing real POP3 Inbox, never the previous ARCH2c4a RunId or target PST.
- Batch source immutable manifest: ten unique original EntryIDs, original saved Body/HTML/recipients/user-state and protected by-value attachment SHA256 fingerprints, exact source/destination store/folder identity.
- Global one-batch claim and per-message claim force-flushed before every COM MailItem.Move; no continue, retry or unapproved resume on uncertain outcomes, no Copy/Delete/Send operations.
- Independent post-Outlook-restart read-only ten-item semantic reconciliation, explicit partial/manual-review statuses; all mail fingerprints must be unique.
- 42 new synthetic regression tests. Expected Windows PS5.1 full CI: 3889 Pester tests / 131 containers, no skips/failures. Real Outlook batch acceptance pending; production writer unchanged and blocked.

## 2.6.5-ARCH2c4a DEV hotfix — 2026-11-12
- Fix actual operator `Prepare` failure: `Get-OPAInternetMessageId` unavailable in one-shot core because `ArchiveSelector.ps1` and `ComManager.ps1` were omitted from standalone bootstrap.
- Restore original core dependency load order; test complete real ARCH2b semantic witness on fake Unicode, MAPI InternetMessageId, original by-value attachment content and protected TEMP; fail-closed on changed body/payload.
- Add 10 PowerShell 5.1 integration regression tests. Expected full CI: 3847 tests / 130 containers, zero failures/skips.
- Keep original ARCH2c4 one-shot scope, run layout, operator approvals, global claim and main Archive/Resume/Auto lockdown unchanged. No COM Move executed by Actions.

## 2.6.5-ARCH2c4 DEV — 2026-11-12
- New operator-authorized core-only one-shot pilot for a real `info@stios.ru.pst` POP3 Inbox item; no deleted historical BW4k PST fixtures required.
- New unique archive PST created only as output after explicit Prepare; independent Body/HTML/recipient/attachment-byte semantic witness before one irreversible MailItem.Move.
- Immutable original intent, manifest, global once-only claim, per-run Move claim and return observation using FileStream.Flush(true); never auto retry after claimed COM outcome.
- Separate read-only post-restart reconciliation of exactly one destination mail against original witnessed content. Main Archive, Resume and Auto remain blocked. Actual Outlook test pending.
- 33 new synthetic Windows PowerShell 5.1 Pester tests; expected full CI 3837 tests / 129 containers, zero skipped or failed.

## 2.6.5-ARCH2c3 DEV — 2026-11-12
- New read-only Outlook COM diagnostic for an existing mounted disposable BW4k7v/BW4k7v2a1 PST; exact SuiteId/path/store/subject/EntryId guards, never creates/mounts a PST or moves/deletes mail.
- By-value attachment SaveAsFile uses ARCH2c2 protected NTFS ACL/lease; independent original-file SHA256 + byte-length comparison, plus PostRestartProbe with changed Outlook process identity.
- 26 new PS5.1 synthetic Pester tests, target full CI 3804 tests / 128 containers. Actual Outlook operator acceptance pending, no production claims.
- Main Archive, Resume, Auto remain fail-closed by ARCH2a. No third-party code copied.

## 2.6.5-ARCH2c2 DEV — 2026-11-12
- Standard .NET Framework NTFS DACL creation at workspace creation (current SID and SYSTEM only), check owner/protected rules and fail-closed verification.
- Exclusive FileShare.None lease during attachment SaveAsFile/hash/cleanup; no automatic crash-orphan deletion; read-only LeaseState classification.
- Fourteen new synthetic Pester tests; expected 3778 tests in 127 containers after full PS5.1 gate. No live Outlook or production writer.
- Outbound Archive/Resume/Auto remain closed, historical Move claims immutable. Copy/Verify/Delete remains design stage.
- Source written independently in pure Windows PowerShell 5.1, no external code copied.

## 2.6.5-ARCH2c1 DEV — 2026-11-12
- Isolated per-witness GUID temporary directories for Outlook attachment SaveAsFile bytes; non-recursive normal/exception cleanup and fail-closed residue handling.
- Read-only crash residual workspace inventory. Ten synthetic Windows PowerShell 5.1 Pester cases; no real Outlook COM in CI.
- Writer Archive/Resume/Auto remain blocked by ARCH2a. Internal runtime 2.6.3-PREVIEW1 remains unchanged pending RC; no production certification.
- License review: independent implementation, no third-party code copied; see docs/2.6.5-arch2c1-temp-isolation.md.

- Based on operator confirmation ARCH2a **3709 Pester tests in 124 containers PASS**, `LegacyMoveFailureContinuePatternDetected=False`, `LegacyVerifierIncludesFullBodyHtmlAttachmentWitness=False`. **No more standalone Size/Flags MAPI investigation.**
- Reuses the real BW4j attachment-CRC approach: `Core/Archive/ARCH2bSemanticWitness.ps1` hashes exact already-saved MailItem Subject/Sender/To/Cc/Bcc/ordered recipients, Body, HTMLBody, message dates, UnRead, Importance/Sensitivity/Categories and each supported by-value attachment filename + actual saved payload bytes SHA256. Uses temporary SaveAsFile copies (sensitive crash residue risk) and fails closed for unsupported embedded/OLE or >128 attachments or >256MiB per attachment.
- The **real existing `Core/Archive/MailMover.ps1`**, not a separate diagnostic, now captures original source witness BEFORE durable `Move Started` / any COM Move; capture failure stops the batch before any claimed Move. `Save-OPAArchiveTransaction -SemanticWitness` writes only hash/length metadata into the append-only journal.
- The real `Core/Archive/ArchiveVerifier.ps1` joins the original `Move Started` witness with unique `Move Completed` by SourceEntryID; duplicate original claims blocked. It re-hashes the actual destination MailItem and compares content rather than relying only on Size/Subject/EntryID. Both normal `Archive` and `Resume` verifier callsites now use `-RequireSemanticWitness`: missing or invalid original pre-Move evidence cannot be promoted to verified. Provider-controlled `MailItem.Size` drift is diagnostic, not a content equality requirement.
- The fail-closed ARCH2a no-blind-retry remains in effect and main **`Archive`, `Resume`, `Auto` are still disabled** before Outlook/PST contact, until controlled disposable Outlook and crash/window acceptance plus missing unsupported-type handling in ARCH2c. No actual Outlook COM performed in GitHub Actions, no production 90GB authorization, no SEM-001 blanket waiver, no historical BW one-shot retries.
- **45 new Pester tests**: full expected **3754 tests in 125 containers**, Windows PS5.1, PSScriptAnalyzer, UTF-8 BOM, JSON gates and full historical BW4j6 fault matrix. External ZIP `2.6.5-ARCH2b-dev-g<commit>`; internal `Build=2.6.3-PREVIEW1` unchanged pending RC version alignment.
- [ARCH2b technical runbook](docs/2.6.5-arch2b-semantic-verifier.md), [project handoff](docs/PROJECT-HANDOFF-ARCH1.md), [ADR](docs/ADR-ARCH1-OUTLOOK-COM-BOUNDARY.md).

## 2.6.5-ARCH2a — fail-closed original MailMover and Resume, DEV writers closed (2026-11-11)

- Based on operator ARCH1 CI: **3660 PASS in 123 containers**, source static audit confirms legacy `MailItem.Move()` catch recorded `MoveFailed` / `Skipped` then continued, and main `ArchiveVerifier` does not compare full Body/HTMLBody/attachment-byte SHA; existing disabled Worker integration switches do NOT prevent direct legacy Archive mode.
- **Real main `MailMover.ps1` changed (not a new standalone MAPI forensic):** commit `Move Started` with `-WriteCheckpoint` and `Sync-OPAStepJournalStreams` before COM. On COM exception preserve original attempt and append `Move Indeterminate`, stop the **whole batch** without `Skipped`, without selecting next candidate and without retry. Outer catch also rethrows when a Move was claimed, even when COM itself threw.
- Resume now checks the **full persisted original Step Journal**, not the last 200 checkpoint steps, and refuses missing/empty/unterminated journal and any unresolved or duplicate attempt. Presence of original source in Outlook is not sufficient to allow replay. Independent content check remains separate.
- **Early explicit DEV writer closure:** `OutlookPOP3Archive.ps1 -Mode Archive|Resume|Auto` is blocked before Outlook is contacted, including `-WhatIf`. Analyze/Plan remain available as existing review operations. Do not manually remove this guard; 90GB production still blocked until ARCH2b integrates pre/post BW4k semantic witnesses into the main verifier.
- New pure `Core/Archive/ARCH2aMoveOutcomeFence.ps1`, 49 new Pester tests, full **3709 tests / 124 containers**, PS5.1/PSScriptAnalyzer/UTF-8 BOM and inherited JSON/historical BW4j6 matrix. No actual Outlook/PST operation or production authorization in CI; previous BW claims immutable.
- [Runbook](docs/2.6.5-arch2a-move-outcome-fence.md). Internal runtime/version remains `2.6.3-PREVIEW1` pending RC alignment; external ZIP `2.6.5-ARCH2a-dev-g<commit>`.

## 2.6.5-ARCH1 — delivery-first pivot, source readiness audit and MAPI stop-rule (DEV, 2026-11-11)

- **NO new Outlook COM, PST or mail mutation.** Captured binding [project handoff](docs/PROJECT-HANDOFF-ARCH1.md), [ADR COM-provider boundary](docs/ADR-ARCH1-OUTLOOK-COM-BOUNDARY.md), [delivery roadmap](docs/DELIVERY-ROADMAP.md) and [implementation code audit](docs/ARCH1-IMPLEMENTATION-AUDIT.md) to prevent reopening endlessly inconclusive MAPI-size/flag investigations after context loss. Existing SEM-001 requirement for user-visible Body/HTML/recipients/state and binary attachment SHA is preserved; no automatic waiver of unknown flags.
- Read-only **`Invoke-OPA265ARCH1DeliveryReadinessAudit.ps1` Plan/Audit** inventories main CLI, legacy `MailMover.ps1`, `ArchiveVerifier.ps1`, existing journal/dedup, Year grouping and POP3 folder scope; file SHA256 report; no Outlook/COM calls or PST reads/writes. Critical static findings: legacy `MoveFailed` catch/continue on ambiguous COM error and incomplete full semantic verifier integration; worker integration flags being false do NOT guarantee the legacy direct Archive entrypoint is disabled.
- Reuses historical evidence: four confirmed BW4k real moves of the five source formats, 1K binary attachment SHA; one more BW4k7v2a7 disposable synthetic Move after Outlook restart; original claims cannot be retried. Attachment256K remains missing a confirmed real Move. Provider Size/FLAGS differences recorded, not approved for production.
- **Next ARCH2:** integrate actual archive semantics into the core Archive Worker and fail-closed ambiguous Move protocol. Do not write new `BW4k7v2a9`-style standalone MAPI forensics without demonstrated customer-content impact.
- Expected Windows PowerShell 5.1 CI **3660 tests in 123 containers** (35 ARCH1 Pester tests), PSScriptAnalyzer, UTF-8 BOM legacy policy, strict JSON gates and full inherited BW4j6 synthetic matrix. External package `2.6.5-ARCH1-dev-g<commit>`; internal `RELEASE.Build/Core.Version=2.6.3-PREVIEW1` intentionally unchanged in this DEV branch and must be aligned before RC. No production authorization.

## 2.6.5-BW4k7v2a8 — successful real one-shot Move, read-only HASATTACH and +124-byte attribution (DEV, 2026-11-11)

- BW4k7v2a7 live one-shot move was confirmed after Outlook restart: exact synthetic source=0, target=1, semantic SHA matches actual saved pre-Move witness, no duplicate/retry. The first Reconcile call failed only because Outlook was still closed; the second after start succeeded. Original user output: `PR_MESSAGE_FLAGS 9 → 25` (XOR `0x10 MSGFLAG_HASATTACH`) and `MailItem.Size 1952 → 2076` (+124 bytes). Production SEM-001 still blocked.
- New exact old-suite **read-only** forensic with pinned manifest, one-shot claim, Move return SHA and destination EntryID. Independently revalidate exact source zero/target one, semantic SHA, original Outlook profile and unique mounted disposable PST. Read only destination `PR_MESSAGE_FLAGS`, `PR_HASATTACH`, actual `Attachments.Count`, optional per-attachment hidden/method/flags/size/type/position metadata and `PR_MESSAGE_SIZE`. Never read filenames, payload bytes or other mail bodies. Original pre-Move attachment count and root cause of size drift stay **UNKNOWN**.
- 40 new pure Pester tests, full **3625 tests in 122 containers**, Windows PowerShell 5.1/PSScriptAnalyzer, UTF8 BOM, JSON release guards and BW4j6 synthetic matrix. No Outlook COM in CI; no production archive/resume/auto, no Move retry, no SEM-001 waiver.

## 2.6.5-BW4k7v2a7 — fresh isolated one-shot Move with actual post-Save synthetic Body baseline (DEV, 2026-11-11)

- Operator BW4k7v2a6 proved source template full 82 bytes preserved and exactly 3 trailing whitespace characters added (one CRLF plus SPACE/TAB), independently read twice with identical SHA256; zero destination matches and no historical Move. Exact suffix order not known. Old BW4k7v2a1 and BW4k7v2a4 SuiteIds now quarantined from the new v2a7 policy.
- Fresh GUID, separate Unicode disposable PST, explicit IMAP/server-synced default Draft write approval. New one-shot CreatePilot does **not** use immediate `Items.Restrict.Count` to validate just-saved mail: it verifies exact `EntryID`, source StoreID, ParentFolderID twice and takes the actual saved Body as versioned SHA256/semantic **pre-Move** witness. Strictly allows unchanged Body or only the known three-character CRLF+SPACE/TAB synthetic fixture suffix. Any other change fails closed; no general SEM-001 allowance or inferred production acceptance.
- Independent ReviewPilot in a separate invocation requires **exact source=1/destination=0**, using a structured Query with explicit numeric `Count` rather than scalar COM-object `.Count`, hashes pinned against immutable manifest. Only separate explicit operator consent writes a single Move claim *before* one `MailItem.Move()`. Independent post-Outlook-restart read-only reconciles saved logical message; size/flags still manual SEM-001. 39 new Pester cases, full **3585 tests / 121 containers** plus all inherited BW4j6 fault matrix, PS5.1 PSScriptAnalyzer, BOM/JSON safety.

## 2.6.5-BW4k7v2a6 — original failed synthetic Draft Body mismatch fingerprint, read-only (DEV, 2026-11-10)

- Live BW4k7v2a5 reported exact original SuiteId `7451b8f5-6404-4496-ae7b-5b1cdfb9063a`, `OriginalIntentSha256=d31a549a4b9baca30a9bcce661230d2f545b1e538d7da4bbccf1a33f6b16e1f8`, source exact subject one, target zero, matching parent/ID and **BodyMatchesExpected=False**. Its prior read-only classifier did not include Body mismatch in status: this stage rectifies that gap without modifying old files.
- Strict original intent SHA pin, only default Drafts original exact synthetic, target fresh PST fixture empty. Read original plaintext Body and independently reopen exact EntryID; compute **SHA256, UTF8 byte lengths, UTF16 code units, CRLF/lone CR/lone LF counts, prefix length, line-ending/trailing-whitespace/suffix classification**. Do not print actual Body, signature, message text or excerpts.
- Regardless of cause, every Body mismatch remains SEM-001 blocked and the historical SuiteId never receives Move/Save/retry or archive/resume/auto permission. 34 new tests, full **3546 Pester / 120 containers**, Windows PowerShell 5.1, PSScriptAnalyzer, UTF8 BOM, strict JSON and inherited BW4j6 matrix gates.

## 2.6.5-BW4k7v2a5 — read-only failed CreatePilot count forensics (DEV, 2026-11-10)

- Actual operator BW4k7v2a4 `CreatePilot` failed immediately after Save at source one/target zero exact-subject count gate; original fresh Draft parent already verified, but the old code did not separately report `Restrict.Count` or PowerShell pipeline output count. The new original SuiteId `7451b8f5-6404-4496-ae7b-5b1cdfb9063a` and all prior historical fixtures are quarantined from retries.
- New **read-only** exact source/target folder diagnostic independently records bounded full Items.Count, direct Subject equality, Restrict.Count, enumerated Restrict count, matching synthetic subject by-ID/Body/To identity and original CreateIntent SHA256. Does not claim the original transient post-Save predicate was proved.
- No PST attachments, Save, Move, Send, Delete, evidence-file mutation or production worker. 32 new Pester cases; full 3512 tests / 119 containers plus inherited Windows PowerShell 5.1, PSScriptAnalyzer, JSON, UTF-8 BOM and BW4j6 matrix gates.

## 2.6.5-BW4k7v2a4 — One-shot controlled synthetic Outlook Move from default Drafts to new test PST (DEV, 2026-11-10)

- Actual operator BW4k7v2a3 observed one original pilot in default `\\bogoderov_e@stios.ru\Drafts` (store 1 of 9), verified independent GetItemFromID, none in the expected test PST. Old SuiteId `2c15cb7c-4c09-4bcf-bca1-9fec458af3a5` and all forensic claims quarantined unchanged.
- New per-GUID isolated synthetic default-Drafts source, one distinct disposable Unicode PST, separately confirmed first Save and later single `MailItem.Move(targetFolder)`. The default Drafts might be IMAP/server-synced; exact operator consent required before source creation and before Move.
- Original `create-intent.json`, pre-Move manifest, durable one-shot claim **before COM Move**, optional Move-return observation and read-only independent post-Outlook-restart reconciliation. No automatic retry, no source item cleanup or second Move. Record synthetic SHA256 witness, size/flags drift; SEM-001 unknown raw flag still manual review, not production acceptance.
- 37 new Pester cases; expected full CI 3480 tests / 118 containers with PS5.1 PSScriptAnalyzer, BW4j6 fault matrix, JSON, BOM source policies and all inherited safety gates. This stage does **not** enable Archive/Resume/Auto worker.

## 2.6.5-BW4k7v2a3 — Real failed pilot Drafts location, read-only exact-subject search (DEV, 2026-11-06)

- Operator BW4k7v2a2 confirmed exactly one mounted target test PST (271,360 bytes), exact fixture folder and **zero matching or other visible items** in it; original immutable Intent SHA256 d78b80450f84e182fef7549bfae6cc48e1b487eb190e216cecbee7be9e05f606. No manifest and no prior CreatePilot retry.
- Microsoft MailItem.Save docs permit a *new* item to be persisted to the **default folder for its type**, regardless of initial Items.Add target collection. A misrouted Drafts pilot is plausible, not yet observed.
- New read-only, original SHA256-pinned diagnostic visits only existing Stores' default Drafts via Store.GetDefaultFolder(16) and exact Subject Items.Restrict; capped 32 stores/8 per-folder/16 overall and provider error incompleteness. Does not read unrelated message bodies, attach PST, Save, Move, Send, Delete or retry old SuiteId.
- 24 Pester tests, CI target **3443 in 117 containers**, original BW4j6 matrix and all prior safety gates. Original evidence immutable, no production writer.

## 2.6.5-BW4k7v2a2 — Real post-save pilot failure forensic review, read-only (DEV, 2026-11-05)

- Operator BW4k7v2a1 real `Inspect` passed, eight stores and POP3 delivery confirmed; subsequent original `CreatePilot` failed in combined **post-Save** identity check. `HRESULT=0x80131501` from script throw is not an Outlook MAPI failure code; exact mismatched predicate unknown.
- New `Core/Diagnostics/Invoke-OPA265BW4k7v2a2FailedPilotReadOnlyReview.ps1` probes **only** the exact original SuiteId test PST and synthetic folder, bounded 16 items, verifies StoreID/FolderID/EntryID/Class/subject and optional independent by-ID read. No previous items or profile stores searched for mail, no file/PST/profile mutations, no retry.
- Pure classifier, 19 Pester cases; expected 3419 tests in 116 containers; all earlier and BW4j6 gates inherited. `ProductionReady=False`, `WriterPermit=False`.

## 2.6.5-BW4k7v2a1 — Existing Outlook POP3 test profile one-pilot extension (DEV, 2026-11-05)

- Previous BW4k7v2/v2a profile-isolation preflight and its passing CI checkpoint remain unchanged. New opt-in **ExistingTestProfile** one-shot pilot for existing `Outlook` profile and POP3 `info@stios.ru` account; requires exact `Account.DeliveryStore.StoreID`.
- Creates one **new disposable Unicode PST** inside current test Outlook profile with `Namespace.AddStoreEx(path, 2)` and saves exactly one pilot via `targetFolder.Items.Add('IPM.Note')`. Never writes to default Drafts, no default store switch, no changes to original POP3 mail items.
- Explicit `SuiteId` consent, `-WhatIf`, immutable intent before COM mutation, exact target StoreID + Parent Folder verification, independent two-read witness and post-Outlook-restart verification. No repeat after partial failure.
- 30 new PS5.1 Pester cases, expected full 3400 tests in 115 containers; synthetic CI cannot prove real Outlook 2019 provider behavior. No Move, Send, Delete, production Archive/Resume/Auto, or SEM-001 waiver. One new PST remains attached in the test profile until the operator decides on disposal.

## 2.6.5-BW4j6 — GitHub Actions-only synthetic BW4j4→BW4j6 protocol gates (DEV, 2026-11-01)

- **Rollback checkpoint**: branch `checkpoint/outlookpop3archive-2.6.5-bw4j-ci-pass-g5e458c92` pinned to passing BW4j commit `5e458c921aa3c1aaf9aad5cc4bc124984d788cd5`; subsequent work isolated in `feature/outlookpop3archive-2.6.5-bw4j6-synthetic-gates`.
- **BW4j4**: five deterministic GitHub runner-only synthetic fixture JSONs (including Unicode, HTML, 1 KiB and 256 KiB raw binary payloads). Immutable SHA256 manifest, durable per-TestId one-attempt claim with FileMode.CreateNew + Flush(true) BEFORE simulated same-volume atomic File.Move. No Outlook COM, mail send, PST or historical journal access.
- **BW4j5**: independent read-only SHA256 of each synthetic field and decoded attachment bytes, one external immutable reconciliation receipt per successful one-shot move and five-item aggregate report; fake +38-byte metadata delta is explicitly **model input**, NOT proof for real Outlook or other message types.
- **BW4j6**: Windows PowerShell 5.1 GitHub Actions-only matrix for 5/5 synthetic cases, reject all duplicate Move requests, simulate crash after claim (quarantine; never retry), crash after atomic simulated move (independent read-only reconcile), detect duplicate source/target and one-byte content tampering.
- Previous BW4i exact manual receipt, historical BW3a Intent and seven files, source POP3 PST, old BW4g claims never accessed/written. Production Archive/Resume/Auto disabled. Final Outlook test postponed until all CI gates pass.
- 33 new Pester tests; full gate 1968 tests in 80 containers; separate synthetic CI matrix before ZIP package.

## 2.6.5-BW4j — five-format synthetic suite manifest and read-only comparison (DEV, 2026-10-30)

- 5 NEW per-suite disposable TestIds: PlainSmall, UnicodePlain, HtmlBody, Attachment1K, Attachment256K. Write-once UTF8-BOM suite manifest under user AppData, SHA256 pinned. Does not send messages, prepare Outlook drafts, or auto-run Move.
- Read-only MAPI witness for exact subject/body marker, text/HTML UTF8 SHA256, Sender, PR_SEARCH_KEY, ReceivedUtcTicks, original Size; binary by-value attachment SHA256 computed from bounded ephemeral SaveAsFile copy, securely removed afterward; no attachment contents stored in JSON.
- Optional explicit one-shot SourceCapture per fixture (CreateNew / Flush(true)); DestinationReview needs independently pinned source JSON SHA256, exact GUID-derived destination PST and exact source-zero/destination-one MAPI read plus Outlook profile POP3 source-store check. Distinguishes HTML/attachment corruption from benign-only-MAPI-Size hypothesis; does NOT silently accept any difference.
- Preserves original BW3a seven historical evidence hashes and journal Intent via read-only preflight; does not modify prior BW4g/BW4i claims, PST or operation journals. No multi-fixture one-shot Move engine and no crash/resume batch integration yet; these require a separate gated BW4j continuation.
- Added 40 PowerShell 5.1 Pester tests; expected full project gate 1935 tests / 79 containers. Production Archive/Resume/Auto remains disabled.

## 2.6.5-BW4i — one-fixture bounded manual MAPI Size drift decision (DEV, 2026-10-30)

- Pinned to exact already executed BW4g1 TestId 841545a1-b5fa-4c69-964a-8c0318981d52, original 8760 bytes, destination 8798 bytes, size delta +38 bytes. Separate original BW4h2 pre-Move evidence SHA256 c0a7700d... and irreversible BW4g claim SHA256 809f047c... required; source-zero and destination-one.
- BW4i Review, Accept and Verify all re-run full BW4h2 DestinationCompare including BW4h independent Outlook MAPI dual read and historic BW3a seven-file / one-Intent quarantine. Subject, sender, Body, Received UTC must agree by individual SHA256, SearchKey/MessageId/EntryID pinned. No generic 38-byte policy.
- Review only inspects; Accept requires explicit -ConfirmExactSizeDrift and creates one separate UTC UTF-8 BOM per-user JSON acknowledgment with FileMode.CreateNew + Flush(true); Verify requires independently saved decision SHA256 and performs a fresh read-only audit. No prior historical operation journal writes or changes to one-shot claim, and no second MailItem.Move.
- Strict fail-closed existing decision, mismatched pins, symlink, altered historical evidence, changed body or changed mailbox identity. Full MAPI byte equality and physical PST durability remain unproven; production Archive/Resume/Auto Workers disabled.
- Add 41 Pester tests; total 1895 in 78 containers.

## 2.6.5-BW4h2 — durable BEFORE/AFTER five-field Outlook evidence (DEV, 2026-10-30)

- BW4h1 earlier reconstructed source 8760B vs destination 8798B (+38B) from composite SHA256, but no independent original source field values had been recorded. Do NOT turn this retrospective hypothesis into a proven source-size observation.
- For a FUTURE new disposable fixture TestId only, BW4h2 reads two independent Outlook source MAPI paths and historic BW3a seven-file chain, extracts original Size, Subject/Sender/Body/ReceivedTime hashes and original composite hash. It writes a single durable UTF8-BOM JSON under per-user AppData, by CreateNew and Flush(true), when explicitly invoked with -Mode SourceCapture -ConfirmWriteOnceEvidence.
- It will not backfill source evidence if a BW4g one-shot claim already exists. SourceReview does not write. DestinationCompare requires independently preserved expected evidence SHA256 and the actual BW4g claim, runs complete historical BW4h source-zero/destination-one read-only audit and compares each field individually. Size-only drift is a distinct manual-review status; no automatic acceptance, Move retry or original journal reconciliation.
- No Customer email text stored in evidence (SHA256 and lengths only); original historical Intent and seven files remain untouched; production Archive/Resume/Auto Worker disabled. Add 29 Windows PS5.1 Pester checks, total 1854 tests / 77 containers.

## 2.6.5-BW4h1 — post-Move MAPI five-field drift analysis (read-only DEV, 2026-10-30)

- Local BW4h observed exactly zero source and exactly one destination, same EntryID/MessageId/TestId/SearchKey, unchanged claim and historic BW3a seven-file chain, but changed composite content SHA256 (0b508d0d... -> 9bd953e5...). ExitCode=0 meant diagnostic execution, NOT reconciliation success.
- BW4h1 re-runs the entire original read-only BW4h preflight, reads the exact independently pinned moved MailItem, computes bounded per-field UTF-8 SHA256 and the exact legacy BW4c Subject/Sender/Body/Size/ReceivedUtcTicks length-prefixed digest.
- Tests candidate MAPI.Size-only deltas ±256 by default (maximum ±4096) against original full SHA256 without ever writing a message. A match reconstructs a conditional size-only hypothesis, NOT independent cross-PST byte equality or automatic size-waiver permission.
- Logs field lengths, body CR/LF count, original and destination digests, and claim SHA; no email text or sender address is displayed.
- 16 PS5.1 Pester tests include independent fixed golden SHA, ±8 MAPI.Size, Body/ReceivedTime drift, safe limits and read-only invariant. Expected 1825 tests / 76 containers.

## 2.6.5-BW4h — independent read-only reconciliation after confirmed one-shot BW4g1 (DEV, 2026-10-30)

- Operator observed BW4g1 one-shot real Outlook Move succeed with ExitCode=0, exactly one call, source EntryID E187..., destination EntryID CF619...4002000, durable per-user claim and unchanged original historical journal.
- BW4h reads exact one-shot claim, hashes it before and after; performs original BW3a seven-file invariant and visible Live3/Live4 journal catalog snapshots before and after COM.
- Re-checks source POP3 Inbox using exact MAPI InternetMessageId Restrict (must yield zero) and the separate GUID-named target Unicode PST/folder using independent GetItemFromID + Restrict paths (exactly one).
- Compares exact destination EntryID, original InternetMessageId, TestId, SearchKey SHA256 and deterministic Outlook field fingerprint. SHA mismatch reported as drift demanding manual review rather than auto-acceptance.
- Read-only; no Move, claim creation, journal reconciliation, production Archive/Resume Worker or automatic retry. Full PST physical durability and full MAPI binary equivalence remain unproven.
- Add 32 Pester cases covering immutable claim, no source duplicates, destination identity and drift; 1809 tests / 75 containers.

## 2.6.5-BW4g1 — one-shot disposable Move with confirmed BW4f3 Outlook fixture (DEV, 2026-10-30)

- Operator locally confirmed complete BW4f3 read-only candidate and historical fence: exact fixture TestId, SHA256 fingerprints, source Inbox 26541 items, zero full scans, historic seven files unchanged and single original Intent unmodified.
- Merge BW4f3 exact zero-or-one ASCII trailing-space marker recognition (original MailItem.Body content SHA never modified) into isolated BW4g one-shot worker. Include BW4f2 and BW4f3 regressions.
- Keep distinct new empty GUID-named Unicode PST, separate -Review and -Execute -ConfirmOneShotDisposableMove, local persistent per-fixture CreateNew+Flush(true) claim preceding exactly one Move, and independent reconciliation afterward.
- No BW3a Intent reconciliation or historical retry; Archive/Resume/Auto production Worker remains disabled.
- Add test for actual real POP3 Body length 250 and order of durable claim before one Move.

## 2.6.5-BW4g — operator-approved disposable one-shot Move (DEV, 2026-10-29)

- Add isolated Windows PowerShell 5.1 STA controller: -Review is strictly read-only; -Execute -ConfirmOneShotDisposableMove makes one disposable cross-PST MailItem.Move ONLY after complete BW4f historical and MAPI checks.
- Require separately created, exact GUID-named Unicode test destination PST with empty GUID-named folder; never use real client email or production Archive/Resume/Auto.
- Create irreversible user-local CreateNew+Flush(true) claim before Move; all timeouts, indeterminate outcomes and successful attempts are forever no-retry for the TestId.
- Fix strict BW4b schema handling to accept only documented legacy 10 fields or new BW4f 12 fields, including exact synthetic GUID validation; reject unexpected fields and disagreement.
- Add positive CreateNew/Flush(true) durability and same-fixture no-retry checks in isolated per-user TestDrive.
- No BW3a original Intent writes, no historical Reconciled, no automatic retries, no production Worker dispatch.

## 2.6.5-BW4f — exact operator disposable fixture scope (DEV, 2026-10-29)

- Add strict read-only operator TestId marker checks in both direct and targeted MAPI reads: exact Subject, Body header, one matching GUID and no attachments.
- BW4f scope never infers independent freshness, complete history or replay permission, and permanently denies Worker, MailItem.Move, journal writes and automatic retry.
- Preserve original BW3a one Intent, seven pinned SHA256 historical files and BW4d LIVE3/4 independent journal audit.
- Add 28 native Pester regression tests; Windows PowerShell 5.1, PSScriptAnalyzer, UTF-8 BOM and project-only DEV ZIP gates.

## 2.6.5-BW4e2 — targeted MAPI read-only lookup for large POP3 Inbox (DEV, 2026-10-28)

- Source Inbox contains 26485 items, exceeding BW4c original cap of 1000/5000; do not raise old full-scan threshold.
- New explicit WorkerPilotUseTargetedMessageIdReadOnly uses direct Namespace.GetItemFromID plus Folder.Items.Restrict exact DASL equality on MAPI PR_INTERNET_MESSAGE_ID.
- Fail closed for zero/duplicate matches, StoreID/EntryID mismatch, unsupported Restrict, unsafe message IDs, unbounded folder counts or inconsistent two-path MAPI hashes.
- BW4a original seven historic hashes, single unresolved Intent and BW4d read-only LIVE3/4 replay audit remain required. No Move, claim, journal writing or Worker dispatch.
- 18 mocked MAPI regressions exercise a 26485-item Inbox with zero full enumeration, duplicates and conflicting evidence.

## 2.6.5-BW4e1 — read-only Review SwitchParameter collision hotfix (DEV, 2026-10-28)

- Correct the PowerShell case-insensitive collision between -Review ([switch]) and the BW4d PSCustomObject stored as $review in the BW4e diagnostic.
- Preserve the explicit -Review consent and rename the result variable to $bw4dSnapshot; output and safety flags remain read-only/no-Move.
- Add five real-wrapper tests with a synthetic BW4d mock, explicit denial of missing consent and AST no-shadow check.
- Previously used LIVE3 synthetic MailItems remain blocked, regardless of matching MAPI pins and prior test results; no production Worker activation.

## 2.6.5-BW4e — new disposable synthetic candidate read-only pre-Move evidence (DEV, 2026-10-28)

- Revalidates a separately selected disposable candidate using BW4d Outlook/MAPI and independent file-journal snapshots; rejects known LIVE3/LIVE4 historical test items.
- Requires operator-pin consistency on exact MailItem EntryID, InternetMessageId and two SHA-256 readbacks from a previous BW4c observation.
- Unmatched candidate only receives FreshCandidatePinsConsistentButNoProofOfNewnessOrMovePermit, never Worker authorization.
- Explicitly preserves incomplete journal history, original BW3a single Intent, all seven historic hashes, and no journal write, claim, retry or MailItem.Move.
- 29 new native Windows PS5.1 Pester regressions; UTF-8 BOM and full GitHub CI mandatory.

## 2.6.5-BW4d1 — strict Outlook folder identity diagnostics (DEV, 2026-10-28)

- Fix a false-negative possibility in BW4c/BW4d: hexadecimal Outlook EntryID and StoreID may differ in letter case while referring to the same binary identity.
- Require equal-length even-character hexadecimal strings for case-insensitive matching; arbitrary or absent identities fail closed.
- Distinguish folder lookup COM error, null result, folder EntryID mismatch, and StoreID mismatch without fallback to other PSTs.
- Add six PowerShell 5.1 regression tests; no Worker dispatch, historical Intent mutation, journaling, claims, retry or Move.

## 2.6.5-BW4d — independent read-only historical replay audit (DEV, 2026-10-28)

- Compares exact BW4c Outlook MailItem observation with bounded LIVE3/LIVE4 on-disk journal events and persistent claims.
- Same history snapshots SHA-256 before and after COM; rechecks seven original BW3a evidence hashes and unresolved Intent.
- Stops reuse of any previously created LIVE3 synthetic InternetMessageId even if its journal is missing; history coverage is never declared complete.
- Zero matches, uncertain history, and PASS tests do NOT authorize Move, journal writes, claims, Worker dispatch or automatic retry.
- Windows PowerShell 5.1, UTF-8 BOM, PSScriptAnalyzer and Pester regression tests via GitHub CI.

## 2.6.5-BW4c — native Outlook dual-path per-item read-only review (DEV, 2026-10-28)

- Requires already-running Outlook PowerShell 5.1 STA, exactly one mounted POP3 DeliveryStore PST and explicit folder/Item EntryIDs.
- Reads the selected item using Namespace.GetItemFromID and exact bounded Folder.Items enumeration, then applies unchanged BW4b historical per-item quarantine.
- Rechecks all seven historical hashes and original one-Intent before and after COM. No start/mount, file writes, Worker dispatch, Move, journal, claims or retry.
- Warns that same-session dual paths are NOT independently authenticated external proof, not full MAPI byte equality, and cannot guarantee Outlook did not touch PST bytes.
- 18 mock MAPI regression cases and mandatory GitHub Windows PS5.1 BOM/Analyzer/Pester gate.

## 2.6.5-BW4b (DEV): read-only per-item historical fencing

- Two independent-labelled JSON item witnesses; historical EntryIDs and InternetMessageId block even across a shared PST.
- Malformed, conflicting and incomplete candidate proof fails closed. No actual Outlook readback, Worker dispatch, Move, journal or claim.
- Read-only opt-in Archive/Resume CLI preflight, repeat pinned original BW3a hash and one-Intent checks before and after.
- Windows PS5.1, BOM and full Pester CI mandatory; package remains non-production.

## BW4a — Option B historic one-Intent quarantine, Worker Archive/Resume read-only boundary (2026-10-28; CI pending)

- BW3m local 1491/62 and actual Outlook read-only -Review PASS. User selected Option B: preserve historical BW3a one Intent, no historical journal append or claims, never auto-retry previous Move.
- New pure historical fence and collision classifier, exact immutable evidence and 7 SHA256 before/after, historic RunId/OperationId/WorkerRequestId/journal hash/EntryIDs/Message-ID, same-source/archive PST requiring per-item BW4b fence. Every candidate remains WorkerDispatchAllowed=False/ProductionReady=False.
- Opt-in new -WorkerPilotReviewHistoricalFence for Archive/Resume through existing -WorkerPilot/WhatIf/TEST profile/Limit 1 gate; exits before Outlook COM, Worker process, MailMover, transaction or journal changes. Standalone -Review diagnostic available. Original FIX13b when pilot disabled, BW2 probe unchanged.
- +81 fail-closed Pester regressions, target 1572 tests / 63 containers native Windows PS5.1, 4 new PowerShell files BOM. No Worker Move permitted, no production integration.

## BW3m — historical writer final security review, original journal READ ONLY (2026-10-28; CI pending)

- BW3l local 1429/61 PASS and actual Outlook independent review/copy-only Reconciled PASS. BW3m independently inspects copy-only claim, exact original byte prefix, second journal event, destination/identity, final SHA256 and recovered Reconciled replay. Read-only original seven hashes, still one unresolved historical Intent and no original claim, verified before/after.
- Strict 26-field BW3l verdict and rejection of synthetic offline fixtures as actual historical evidence; test-only offline reader proves checks of tampered claim, journal, marker, authorization flags, duplicated records, forged Replay and original evidence drift.
- No historical writer, write switch, original claim, PST write, Outlook Move or automatic retry. Future exact RunId explicit separate human permission and dedicated original-writer review remain mandatory.
- +62 native PS5.1 Pester tests, CI target 1491/62; 3 new PowerShell sources UTF-8 BOM.

## BW3l — exact historical BW3a Intent TEMP copy rehearsal, original READ ONLY (2026-10-28; CI pending)

- Build a strictly no-execution historical writer rehearsal from verified BW3j real Outlook review, existing BW3h seven-hash proofs and pinned original Intent SHA256. Original historical journal opened ONLY for reading; an exact byte-for-byte duplicate is stored in fresh OS TEMP OPA-BW3l-Copy-{GUID}.
- Only the temporary copy accepts an isolated CreateNew resolution claim, SHA256 recheck under exclusive lock, Sequence=2 Reconciled append/Flush(true) and journal recovery replay; original seven hashes and original one-Intent replay verified again after rehearsal.
- BW3l includes no original-path writer, no historical journal write permit, no PST changes, no MailItem.Move and no retry. Simulated offline replica fixtures cannot impersonate actual byte copies; copy claim crash gap preserved.
- New 74 negative and positive Pester tests; target native PS5.1 1429/61; all new PS files single UTF-8 BOM.

## BW3k — isolated synthetic journal one-shot reconciliation and crash injection (2026-10-28; CI pending)

- BW3j actual local Outlook -Review PASS, historical synthetic Move/7 hashes verified and no original journal writes or claims.
- BW3k implements a NEW strictly OS-TEMP sandbox journal writer, generated random identifiers, fake ArchivePst (no PST), signed Intent JSONL, durable CreateNew resolution claim with Flush(true), exclusive journal FileStream lock, original SHA256 recheck under lock, single Reconciled event Sequence 2, Flush(true) and recovery replay verification.
- Fault injection AfterClaim, PartialAppend, AfterAppend. A prior or partial claim always blocks retry, never deleted. Tests cover tampered identities/original bytes, terminal/duplicate events, concurrent lock, outside-TEMP paths and no production linkage.
- +54 native Windows PS5.1 regression tests, target 1355 tests in 60 containers; 3 new PowerShell files UTF-8 BOM. A self-contained -SelfTest generates fresh synthetic TEMP data, never accepts a user-provided journal or PST path.
- NO historical Intent/PST/claims/approval file mutation; NO actual Outlook Move, NO historical Reconciled authorization, NO production activation. Claim/append crash gap remains a separate manual-review stop.

## BW3j — distinct BW3a-scoped one-Intent journal resolution DESIGN, strictly read-only (2026-10-28; Windows CI pending)

- BW3i1 local 1250/58 PASS and historical BW3a vs controlled LIVE4 crash protocol incompatibility independently confirmed; legacy LIVE6 -Execute remains prohibited.
- BW3j scopes all evidence to exact BW3a RunId/OperationId/PST/archive EntryID, immutable original single Intent journal SHA256 and recorded BW3g1 +8 byte acceptance JSON SHA256. Requires legacy live6-resolution.claim and RESERVED hypothetical bw3j-resolution.claim both absent.
- BW3j DOES NOT call LIVE4/LIVE5/LIVE6 and DOES NOT implement any journal writer. Rechecks seven file hashes and original one-event Intent before/after rerunning BW3h read-only actual Outlook evidence. Output includes only hypothetical Reconciled sequence=2 and separate future consent requirements, NOT a write permit.
- Explicit design covers one-shot CreateNew claim, exclusive journal lock with fresh byte hash, crash after claim/before append, crash after append/before verification, no retries, concurrency and tamper checks; implementation of writer and all journal/PST changes are out of scope.
- +51 native PS5.1 Pester negative/positive tests; total CI target 1301 in 59 containers; new code UTF-8 with BOM EF BB BF.

## 2.6.5-BW3i1 — legacy LIVE6/BW3a read-only protocol incompatibility diagnosis (2026-10-27; CI pending)

- BW3i native Windows PS5.1 local CI PASS 1212 tests / 57 containers. Actual Outlook reached legacy LIVE6 -Review before stopping: LIVE6 decision did not match one original synthetic Intent.
- Root architectural issue: BW3a used one-shot BW3 Worker claims, NOT a LIVE4 controlled-crash simulation. Old LIVE6 requires LIVE5->LIVE4 crash-barrier.json and controller-dispatch.claim/controller-result.json to classify MoveConfirmed. Missing LIVE4 crash provenance is a reason to STOP, not to synthesize or bypass claims.
- BW3i1 reads the legacy LIVE6 ReviewOnly/InspectionFailed result strictly (no measured MAPI sizes, entry ID or authorization), checks all 3 legacy crash files absent, reaudits BW3h and all original seven hashes, requires a single original Intent, and emits a nonauthorizing **HistoricalBW3EvidenceVerifiedLegacyLive6ExecutorBlocked** verdict.
- +38 offline native PS5.1 regressions, target 1250 tests / 58 containers; new source PowerShell UTF-8 BOM mandatory.
- No journal/claim/approval/PST write, no MailItem.Move, no legacy LIVE6 -Execute and no retry. A new BW3-scoped journal-resolution design plus separate explicit user authorization is needed before considering Reconciled.

## 2.6.5-BW3i — independent original Intent and legacy LIVE6 read-only protocol preflight (2026-10-27; CI pending)

- BW3h local real Outlook PASS and Windows PS5.1 Pester 1142/56; historical separate synthetic +8-byte acceptance JSON SHA256 pinned and verified, original Intent/claims unchanged.
- New BW3i -Review-only diagnostic checks original journal exact pinned SHA256, one complete Intent, schema, sequence=1, bounded length and trailing LF; requires missing live6-resolution.claim and reruns strict BW3h read-only evidence chain plus legacy LIVE6 -Review only.
- A hypothetical next event would be Reconciled sequence=2, but no write permit is issued. Legacy LIVE6 CanExecuteWithExplicitSizeConsent=True is a technical indicator, NOT authorization. BW3i rejects any actual completed journal, claim, changed evidence or booleans masquerading as consent.
- Preserves seven original file SHA256s, acceptance JSON, PST, journal, all claims and FIX13b. Adds 70 native PS5.1 regression tests (target 1212/57), UTF-8 BOM for all new PowerShell sources.
- No claim creation, journal append, MailItem.Move, automatic retry or production promotion. A later journal write requires a new, separate and exactly scoped human authorization and crash-gap safety review.

## 2.6.5-BW3h — pinned seven-artifact independent read-only chain audit (2026-10-27; CI pending)

- User completed BW3g1 one-shot synthetic +8-byte manual acceptance JSON write, independently verified SHA256 c7b066436b03d5f9cd400ebf560c82852e46d943d15d276a2d42e3fa3fb01161 and subsequent read-only HistoricalSyntheticSizeAcceptanceRecordVerified.
- BW3h pins historical RunId, OperationId, WorkerRequestId, archive EntryID, original journal SHA256 and independently observed acceptance JSON SHA256. Fingerprints original Intent, fixture request, fixture scope, Move attempt claim, dispatch claim, controller result and acceptance JSON before/after an independent BW3g1 -Review (which reruns BW3f/BW3e/BW3d/BW3b).
- Strict Boolean and exact status/schema/path checks reject false journal completion, unauthorized Reconciled, changed evidence and unrelated size acceptance. Only prints a pending journal-decision verdict; JournalReconciliationAuthorized=False and JournalWritePermitIssued=False.
- +52 new native Windows PowerShell 5.1 Pester regression cases (target 1142/56); mandatory UTF-8 BOM for new source.
- No PST/claim/acceptance-file/journal mutation, Move, automatic retry or production activation; full MAPI byte equality and +8 root cause still unproven.

## 2.6.5-BW3g1 — one-shot manual size acceptance variable shadowing hotfix (2026-10-27; CI pending)

- Native local BW3g Pester PASS 1084/54 and real Outlook `-Review` PASS. First `-Record` invocation failed with PS5.1 cannot convert PSCustomObject to SwitchParameter at assignment `$record=New-OPA265BW3gManualAcceptance ...`. Root cause: parameter `[switch]$Record` and `$record` local variable collide case-insensitively.
- Rename the **local object**, not the switch or authorization logic, to `$sizeAcceptanceEntry` in creation, validation and CreateNew writer call. Original one-time operation produced no successful record status; local file existence remains independently unverified and must be checked before ANY future write.
- +6 regression tests with PowerShell AST assignment scan and native switch/object separation. Target 1090/55 native Windows PowerShell 5.1; mandatory UTF-8 BOM retained.
- Operator safety: read-only `Test-Path` and `-Review` first. Never delete/overwrite an existing or partial record; do not automatically retry. Any new `-Record` run after the failed attempt requires fresh explicit approval and preflight review. No MailItem.Move, journal write, claim mutation, automatic retry or production change.

## 2.6.5-BW3g — one-time standalone synthetic +8-byte size acceptance record (2026-10-27; CI pending)

- After BW3f independent real Outlook read-only PASS, operator explicitly approved the +8-byte MAPI size deviation for this ONE historical synthetic RunId only; journal reconciliation was NOT authorized.
- Adds native Windows PowerShell 5.1 opt-in `-Review` (read-only) and `-Record` (explicit single-use size token) to create only a separate `bw3g-manual-size-acceptance.json` under the original synthetic fixture directory, never the journal or claims.
- Record stores exact identities, size 1436/1444/+8, uncertainty statement, independent BW3f evidence fingerprint, six original file hashes and UTC record time. FileMode.CreateNew + Flush(true); never overwrite/retry, including partially written files. JSON data uses UTF8 without BOM; source PS code uses mandatory BOM.
- +54 new offline Pester regressions. Expected native Windows PS5.1 CI 1084/54. No new Move, automatic retry, journal Reconciled or production FIX13b change.

## 2.6.5-BW3f - read-only human size decision dossier (2026-10-27; CI pending)

- BW3e local Windows PS5.1 Pester 980/52 PASS and Outlook live read-only Body tail PASS: 50-character assigned fixture Body plus SPACE/CR/LF (53), SHA256 matched; archive size 1444 versus 1436 Intent, +8 remains unexplained/unapproved.
- New dev-only Test-OPA265BW3fManualSizeDecisionDossier.ps1 -Review reruns BW3e -> BW3d -> BW3b and fingerprints original journal/request/scope/dispatch/attempt/controller files before and after. Pure classifier checks exact historical identities, success fields, typed booleans and Unicode arrays; forged size waiver, content byte equivalence or journal completion fails closed.
- Produces a read-only manual evidence packet. HumanSizeDecisionRecorded=False, SizeDifferenceApproved=False, ManualJournalDecisionAuthorized=False, WriteableReconciliationPermitIssued=False, JournalReconciled=False. Any future waiver or journal write requires distinct explicit user authorization and safety review.
- +50 new Pester tests; Windows PowerShell 5.1 CI target 1030 tests / 53 containers, mandatory UTF-8 with BOM for all new code.
- No additional Move, PST mutation, claim creation/deletion, automatic retry, production Worker or FIX13b changes.

## 2.6.5-BW3e - exact archived synthetic Body trailing Unicode proof (2026-10-27; CI pending)

- Historical BW3d read-only Outlook check: 942/51 local PASS, but Body hash differs from fixture literal, archived MAPI size 1444 against Intent 1436. User independently reproduced observed SHA256 for exact literal + SPACE + CR + LF.
- New BW3e independent read-only inspector requires BW3d (which reruns BW3b), pinned RunId/OperationId/WorkerRequestId/journal, and single exact archive EntryID, then checks *entire* Body text plus exactly U+0020/U+000D/U+000A, length and SHA256.
- No raw Body output; original six journal/claim/request/scope files rehashed before and after COM getters; no code path for Move, journal writes or size consent.
- +38 native PowerShell 5.1 Pester cases (target 980/52); all new code and tests strictly UTF-8 BOM (TZ-ENC-001).
- Trailing whitespace does NOT establish when it was added or explain eight additional provider MAPI size bytes. Journal remains unresolved; no Reconciled, retries or production changes.

## 2.6.5-BW3d - independent archived synthetic +8-byte size evidence (2026-10-27; CI pending)

- BW3c independently verified previous BW3a Move (source=0, archive=1, EntryID correlated, immutable Intent) but Intent size 1436 differs from archived MailItem.Size 1444. No size approval exists.
- New read-only Test-OPA265BW3dSyntheticSizeAudit.ps1 invokes previous BW3b audit and then inspects the exact synthetic archived Body, zero attachments, MessageClass, MailItem.Size, optional MAPI PR_MESSAGE_SIZE. Reports diagnostic UTF8 text hashes and CRLF-only normalized comparison, never claiming stored-byte equivalence.
- Strict pinned old run/operation/WorkerRequestId/archived EntryID/POP3 PST/journal; hashes six durable files before and after COM. Fail closed for duplicate mail, unexpected content, wrong size or corrupted evidence.
- All new PowerShell sources have UTF-8 BOM. +41 Pester cases, expected native Windows PS5.1 gate 942 tests in 51 containers.
- No MailItem.Move, automatic size waiver, journal Reconciled, PST writes, production Worker or FIX13b changes.

## ТЗ-ENC-001 — обязательная кодировка PowerShell UTF-8 с BOM (2026-10-27)

- В `docs/TECHNICAL_SPECIFICATION.md` формализовано требование для всех новых/изменённых `.ps1`, `.psm1`, `.psd1`: UTF-8 с BOM `EF BB BF`, независимо от наличия кириллицы.
- Добавлен `.editorconfig` с `charset = utf-8-bom`. В `Invoke-CI.ps1` введён ранний fail-closed байтовый контроль и проверка корректности UTF-8.
- Зафиксирован неизменяемый переходный SHA-256 для 82 старых BOM-less файлов. Их изменение возможно только после миграции конкретного файла в BOM. Девять новых Pester-тестов кодировки, локальный и Windows CI на 901 тест/50 контейнеров.
- JSON, JSONL, журналы и PST исключены из автоматической BOM-конверсии. Маршруты Archive/Resume и production FIX13b не изменены.

## 2.6.5-BW3c — native PS5.1 Cyrillic SourcePst audit hotfix (2026-10-27; CI pending)

- User's BW3b 880/48 native Windows CI PASS, but its first live read-only audit stopped at exact source-PST parameter check without Outlook COM.
- Root cause: native Windows PowerShell 5.1 decodes a UTF-8-without-BOM .ps1 as ANSI; embedded Cyrillic in exact SourcePst check was corrupted. CI had not compared that path with the real operator-provided Unicode input.
- BW3c retains the same fully pinned source PST, RunId, OperationId, WorkerRequestId, archive EntryID and journal SHA256. It constructs the Cyrillic folder name from ASCII-only [char] Unicode code points in the pinned proof, without relaxing -cne case-sensitive scope validation.
- Existing 43 offline evidence tests now use the common pinned identity; +12 dedicated native PS5.1 charset and safety regressions. Windows CI target 892/49.
- No new Move, no new fixture, no journal modifications and no automatic Reconciled. Production FIX13b unchanged and production Worker disabled.

## 2.6.5-BW3b — independent synthetic post-Move audit (2026-10-27; CI pending)

- BW3a real Outlook one-shot Worker returned Succeeded for RunId a7b51427-7494-43f4-bc96-64915f6bee7e; independent LIVE3 read-only inspector observed source 0/archive 1; both durable dispatch/Move claims exist and original journal SHA256 unchanged.
- Dedicated DEV-only `Test-OPA265BW3bIndependentMoveAudit.ps1 -Review` for that one historical RunId, worker RequestId and archive destination EntryID. Strictly read-only: no MailItem.Move, no PST store modifications, no journal writes.
- Correlate immutable Intent, full dispatch record, attempt claim, controller result, WorkerRequestId, expected archive EntryID and exact synthetic POP3 test scope. Reject missing/foreign claims, extra fields, changed journal, wrong folder/store/subject/InternetMessageId, missing/duplicate mail.
- New direct Outlook archive EntryID lookup and before/after raw durable evidence comparison. Source 0/archive 1 + exact archived EntryID yields an identity-only classification; archive MAPI size drift is reported but NEVER automatically approved. Content byte equality is not asserted.
- +43 offline tests. Target native Windows PS5.1 CI 880/48; production FIX13b, Archive/Resume/Auto, RealMailMoveViaWorker=False and ProductionReady=False unchanged.

## 2.6.5-BW3a - reserved PID hotfix, no replay of claimed synthetic run (2026-10-27; CI pending)

- User BW3 real operator-approved one-shot controller hit PowerShell read-only automatic variable `$PID` while executing case-insensitive `$pid=0` **AFTER** flushing `bw3-dispatch.claim` and **BEFORE** any Worker invocation.
- Historical RunId e2399ba1-38e9-48e8-bf43-d39cc1c19edb is permanently claimed. Preserve the dispatch claim and original Intent, do not retry with old/new scripts even when the independent read-only observation shows no Move.
- BW3a renames the controller-local variable to `$workerProcessId` in initialization, assignment and reporting. 15 new AST/static regression tests prevent regression; Windows CI target 837 tests/47 containers.
- No change to one-shot claim order, Outlook scopes, Worker Move, journal policy, or production FIX13b. ProductionReady=False, RealMailMoveViaWorker=False. New fixture/Move will require separate explicit approval.

## 2.6.5-BW3 — crash-safe one-shot synthetic Worker dispatch (2026-10-26; DEV CI pending)

- BW2c real Windows read-only PRE-MOVE and POST-MOVE canaries PASS with unchanged original journal SHA256. Old RunIds never reused for Move.
- Dedicated BW3 controller supplies read-only fixture -Review and explicit -Execute/-ConfirmBW3SyntheticMove with operator-pinned journal SHA256. Does not modify production Archive/Resume/Auto route or FIX13b.
- Strict new fixture scope, complete durable Intent and original SHA; durable CreateNew+Flush(true) dispatch claim BEFORE Worker start, then child durable CreateNew+Flush(true) attempt claim BEFORE sole synthetic MailItem.Move.
- Native Win PS5.1 STA child attaches to existing TEST Outlook and unique POP3+disposable-PST synthetic folders only; checks EntryID, Parent, InternetMessageId, Subject, untouched Intent size, source=1/archive=0; no size waiver, existing Inbox or PST mounting.
- Any error/timeout/invalid response is permanent stop for that RunId; no automatic retry, no Completed/Reconciled write, independent fresh read-only review always required.
- Legacy LIVE3/LIVE4 entry points refuse BW3-dispatched fixture, preventing simultaneous claims/races.
- 38 new offline tests, Windows CI target 822 tests / 46 containers. Real BW3 Outlook execution NOT performed. Production Worker Move disabled.

## 2.6.5-BW2c — single-fixture read-only source MAPI size consent (2026-10-26; CI pending)

- User BW2b pre-Move read-only probe observed unchanged SourceEntryId, but Intent.Size=1436 vs source MailItem.Size=1808 (+372). Previous LIVE6a +8 destination size approval is unrelated.
- New explicit paired switches acknowledge exactly 1808 observed SOURCE bytes only for pinned pre-Move RunId 77854a93-...; OperationId, original journal SHA256, stored Intent.Size, matching EntryID, synthetic folder and POP3 identity remain mandatory. Both parent and child independently validate. Original source-size mismatch still fails without consent.
- Read-only inspection ONLY, no durable Intent edits, no journal resolution, PST/Outlook modifications, retry or real MailItem.Move. No other RunId can use this consent.
- Added 28 offline regression tests; Windows PS5.1 target 784 tests, 45 containers. Production flags unchanged.

## 2.6.5-BW2b - independent source EntryID/size evidence (2026-10-26; DEV CI pending)

- Real Windows BW2a 732/43 CI PASS. BW2a real pre-Move synthetic probe stopped at source MailItem identity: EntryID or Size differs from durable Intent. Which component differs remains unknown.
- BW2b keeps strict fail-closed matching and adds both comparison booleans, Intent/observed sizes, signed delta and SHA256 hashes of raw EntryIDs instead of echoing raw EntryID strings. A size mismatch is NOT auto-approved.
- No new Outlook COM scope, MailItem.Move, journal append, PST writes, automatic retry or fallback to FIX13b. Production flags remain false.
- 24 offline regression tests; native Windows PS5.1 CI target 756 tests / 44 containers.

## 2.6.5-BW2a - fail-closed child Worker diagnostic fix (2026-10-26; CI pending)

- Native Windows BW2 718/42 CI PASS. First real read-only synthetic pre-Move probe safely stopped with a generic Worker error.
- Underlying child status, exit code and original error were hidden; BW2a reports them in bounded printable text, while preserving fail-closed no-retry policy.
- Child labels narrow read-only COM inspection stages, not new mutation logic.
- Original synthetic fixture scope, journal SHA256, no PST edits, no MailItem.Move and FIX13b remain unchanged.
- 14 new offline tests; native Windows PS5.1 expected 732 tests/43 containers. Outlook cause pending real inspection.

## 2.6.5-BW2 — isolated synthetic-only Outlook read-only probe (2026-10-26; CI pending)

- Real Windows BW1 Archive/Resume one-Ping worker canaries PASS. New explicit BW2 opt-in inspects only exact existing LIVE3 synthetic folders from an isolated native Windows PS5.1 STA Worker.
- Supports unresolved Intent (NoMoveObserved) and completed LIVE6a Reconciled (MoveConfirmed) with durable claim/EntryID and immutable journal SHA256.
- Parent and child independently validate fixture, output and identity; only an already-running TEST Outlook profile, POP3 DeliveryStore and exactly two synthetic folders may be examined. No Inbox, new PST mount, MailItem.Move, journal mutation, automatic retries, or fallback to Archive/Resume.
- 44 new offline tests; Windows CI target 718 tests / 42 containers.
- Default FIX13b production path unchanged; RealMailMoveViaWorker=False, ProductionReady=False.

## 2.6.5 — opt-in bounded Archive/Resume Worker canary (2026-10-26; DEV CI pending)

- LIVE6a real Outlook review, explicit +8-byte cross-PST size consent, one-shot synthetic Reconciled journal append and subsequent independent AlreadyReconciled check PASS. Archived mail was not moved again.
- Main Archive/Resume entry supports a strictly gated read-only WorkerPilot switch. Requires explicit -ConfirmDevWorkerPilot, -WhatIf, -Mode Archive or Resume, -ProfileName Outlook, -Limit 1, exactly one Ping operation, and bounded 1..30-second timeout. Resume additionally requires an explicit GUID -Transaction.
- Canary exits before Outlook COM, transaction/PST creation, journal writes and MailMover. Failed/indeterminate responses stop; no retry and no fallback to legacy mail Move.
- Default FIX13b is unchanged. RealMailMoveViaWorker remains false; no Auto Worker; production remains unpromoted.
- Added 43 offline tests; native Windows PS5.1 gate expected 674/41.

## 2.6.4-LIVE6a — cross-PST store-computed MailItem.Size safety fix (2026-10-26; CI pending)

- User's LIVE6 real Outlook pre-Move review PASS; post-Move review rejected because source-side durable Intent.Size differed from archive MailItem.Size after the cross-PST Move. Journal was not changed.
- Source-side and archive-side MAPI message sizes are now independently reported as exact observed values. A mismatch cannot be silently accepted: Execute requires new explicit size-difference consent plus an exact separately pinned destination byte count.
- Existing run-specific synthetic message ID/subject, StoreIDs, folder EntryIDs, source-empty/archive-one, original SHA-256 journal, exclusive claim, and no-Worker retry protections remain.
- Persist source/archive size evidence and explicit drift approval in single-use durable claim. Added 17 offline tests; expected Windows PS5.1 CI 631/40.
- No live Execute performed; no production routing changes.

## 2.6.4-LIVE6 — controlled journal resolution (2026-10-26; Windows CI pending)

- LIVE5 real Outlook independently confirmed source=1/archive=0 pre-Move and source=0/archive=1 post-Move crash, with unchanged journals and no re-Move.
- LIVE6 introduces explicitly approved synthetic-only manual journal Reconciled append ONLY after independently re-observed MoveConfirmed, exact target MailItem.EntryID, pinned original SHA256 and durable exclusive claim + compare-and-append.
- Refuses NoMoveObserved, corrupt/torn/ambiguous/stale journal, unapproved Outlook profiles, missing target identity, concurrent claim, and repeat writes. Subsequent read-only review returns AlreadyReconciled.
- 31 new offline fail-closed tests; expected native Windows PS5.1 614 tests / 40 containers. No production Archive/Resume/Auto changes and no automatic retry.

## 2.6.4-LIVE5 — independent journal reconciliation (2026-10-26; pending Windows CI)

- User confirmed LIVE4 Windows PS5.1 Pester 551/38 PASS and two real synthetic-only crash scenarios (before Move: 1/0; after Move before response: 0/1).
- New read-only LIVE5 journal replay, durable Intent fingerprint validation, independent LIVE4 Outlook re-inspection, explicit NoMoveObserved/MoveConfirmed/AmbiguousDuplicate/MissingItem/Ambiguous/InspectionFailed decisions and SHA-256 journal stability check.
- 32 offline regression tests; expected LIVE5 Pester 583/39, NOT yet independently run on Windows.
- No automatic retry, journal commit, PST mutation, production integration, or build version bump; FIX13b and 2.6.3-PREVIEW1 remain unchanged.

﻿## 2.6.4-LIVE4 (2026-10-26; real synthetic Worker crash windows DEV)

- User-confirmed LIVE3C native Windows 5.1 CI PASS 523 tests in 37 containers, and real one-shot cross-PST synthetic-only MailItem.Move PASS: source 1->0; archive 0->1; exact synthetic match; claim and response present; no normal production Worker enable.
- Add separate test-only LIVE4 controlled crash Worker + parent-owned controller: WorkerStartedBeforeMove and AfterMoveBeforeResponse durable, RunId/OperationId/PID verified crash barriers; kill only launched child, never Outlook; parent dispatch claim precedes spawn; no retry or optimistic journal completion.
- Add read-only independent LIVE4 crash recovery probe; validates controller/barrier/claim, then exact synthetic source/archive matches. No automatic reconciliation or Move; production gates remain closed.
- Block direct LIVE3 diagnostic Worker from replay of a LIVE4 dispatched RunId; LIVE4 Worker also refuses pre-existing crash barrier/controller results.
- Add 28 offline regression tests in one additional container. LIVE4 native Windows CI target **551 tests / 38 containers** (PENDING), real Outlook crash windows NOT YET RUN.
- Preserve prior claimed RunIds. For each crash scenario, create a fresh synthetic test fixture in existing test POP3 PST with a new disposable archive. No repeated 7 GB backup/restore exercise.

## 2.6.4-LIVE3C (2026-10-26; Microsoft Outlook new unsent mail Save placement DEV)

- User-confirmed LIVE3B native Windows PowerShell 5.1 CI PASS: 517/37; real Outlook fixture reported SourceItemsNotOne and UnexpectedParentFolder before any Worker Move or journal Intent.
- Microsoft MailItem.Save documentation allows new mail to be saved in default Drafts. The fixture now validates the exact newly created RunId-stamped mail, performs an explicit one-item staging Move into the GUID-scoped source folder only when needed, verifies parent StoreID + EntryID and 1/0 folder counts, then writes durable Intent.
- Worker still performs exactly one independently claimed archive Move later; fingerprint now checks stable parent MAPI folder identity rather than visual FolderPath. Fixture response discloses FixtureStagingMoveExecuted. Existing Inbox/2019/2020 archives not touched by test.
- Add 6 offline tests for folder identity, placement ordering and one staging Move; Windows CI target 523/37 PENDING. Old incomplete fixtures remain untouched, fresh RunId on every attempt.

## 2.6.4-LIVE3b (2026-10-26; real Outlook synthetic mail identity fix DEV)

- LIVE3 native Windows PowerShell 5.1 CI user-verified PASS: 507 Pester / 37 containers. First real Outlook synthetic fixture failed at the aggregated identity check BEFORE durable journal/request/marker and BEFORE any Move.
- Remove unstable SenderEmailAddress and PST-dependent strict Size requirements from synthetic fixture, one-shot Worker and independent inspector. Keep exact folder/store/EntryId plus run-unique InternetMessageId and Subject. Source fixture now reports the specific failed identity predicate instead of an opaque combined error.
- Add 10 regression Pester tests for unsent mail identity, forged Intent and zero Size, target 517/37 native CI PENDING.
- Do not reuse incomplete first fixture RunId; new GUID fixture is isolated. No full PST re-backup, no LIVE2B dependency, production Worker remains disabled.

## 2.6.4-LIVE3 (2026-10-23; user-directed return to Move/Worker roadmap DEV)

- User confirmed existing Outlook profile and POP3 PST are intentional test data; historical mail risk accepted. Do not require new profile, another byte-for-byte backup, or LIVE2B mismatch follow-up to develop the archiver.
- LIVE2 real Outlook temporary PST mount/read/detach succeeded; one CountMismatch (9 folders on both sides) was observed, potentially because inbox contents changed. User has not tested LIVE2B; that diagnostic branch is deferred.
- Add a separate test-only fixture for an existing uniquely bound POP3 PST: one GUID-scoped synthetic folder and one synthetic MailItem, new temporary destination PST, durable MailMove Intent. Existing Inbox mail is never selected.
- Add one-shot diagnostic Worker invoking MailItem.Move on only the exact synthetic fingerprinted item after a durable claim, plus separate read-only source/destination folder observation.
- Add 17 offline safety and path tests; LIVE3 target 507 tests in 37 containers, native Windows CI PENDING. Production Archive/Resume/Auto and standard Worker allowlist unchanged.

## 2.6.4-LIVE2 (2026-10-23; test-only Outlook cloned backup restore drill DEV)

- LIVE1 exact-source native Windows PowerShell 5.1 CI user-confirmed 478 tests/35 containers PASS.
- User created a reference POP3 PST backup with SHA256-matched byte copy; original unchanged. This is not yet a functional Outlook restore test.
- Add immutable reference backup guard, one-shot RunId-specific TEMP restored PST clone, distinct -Review/-PrepareClone/-ProbeClone actions, Outlook-closed cloning and full SHA256 verification.
- The opt-in restore probe uses the CURRENT test Outlook profile; requires unique source POP3 DeliveryStore, opens only an exact temporary clone using Unicode AddStoreEx, compares read-only folder structure/counts and detaches only that confirmed clone.
- Add 12 offline Pester tests; LIVE2 expected 490 tests in 36 containers (not yet run). No MailItem.Move, journal completion, Worker retry or production Archive/Resume/Auto changes.

## 2.6.4-LIVE1 (2026-10-23; existing test POP3 PST backup gate DEV)

- User confirmed the current Outlook profile is the dedicated test context; the selected info@stios.ru.pst maps uniquely to the POP3 DeliveryStore. Read-only audit measured 9 folders and 26,310 Inbox items (~7,200.98 MB PST). Existing 2019/2020 archives are protected.
- User-reported 2.6.4-G Windows PS5.1 CI PASS: 464 tests/34 containers, and separately independently pinned extracted ZIP audit ExactContentMatch. Live Outlook PST Move/crash tests not yet executed.
- Added safe scripts to list current mounted PSTs, verify a specified POP3 source StoreID and folder scope, preview cleanup of ONLY old opa263_archive*.pst, and (optionally) enforce an isolated profile.
- Added preview/explicit-approval backup flow for existing PST while Outlook is closed: copy into a distinct local directory via .partial and CreateNew, flush, SHA-256 verify, then publish to new .pst. Never changes or overwrites source or archive files.
- Added 14 offline backup guard tests; LIVE1 Windows CI target 478 tests / 35 containers, currently unverified. No existing PST MailItem.Move and no production Worker integration.

## 2.6.4-G (2026-10-23; source/package integrity and release gate DEV)

- User-reported Windows PowerShell 5.1 Pester CI PASS for F: 442 tests in 33 containers, zero failures/skips. G Windows CI is pending.
- Added offline SHA-256 inventory of source files and byte-level verification of every ZIP entry against source, exact single root/stem, externally pinned Git commit and SHA-256, BUILD-INFO and safe Worker flags.
- Added standalone read-only package/DEV-readiness audit and 22 new offline tests. Expected G CI: 464 tests in 34 containers, zero failures/skips.
- Blocked formal release, tag, merge-to-stable and production Archive/Resume/Auto Worker integration until REAL isolated Outlook COM crash/restart/reconciliation and PST identity tests are completed with human review and version metadata bumped.
- Source application version intentionally remains 2.6.3-PREVIEW1 as an integration baseline; no production MailMove or journal Auto/Reconciled route changes.

## 2.6.4-F (2026-10-23; machine-readable crash evidence audit DEV)

- User-reported Windows PowerShell 5.1 Pester PASS for stage E: 409 tests in 32 containers, zero failures/skips. F native CI remains pending.
- Added pure, fail-closed JSON-ready audit validator for 2.6.4-D read-only reconciliation and optional 2.6.4-E PST identity stability evidence; strict RunId/OperationId correlation, safety flags, controlled crash-barrier classification and privacy-limited output.
- Added opt-in read-only diagnostic CLI invoking existing 2.6.4-D fresh Outlook recovery scan, no MailMove or journal mutation; it reports evidence but cannot prove Move correctness or production readiness.
- Added four-window diagnostic evidence coverage, but ProductionReady remains false unconditionally pending REAL isolated Outlook crash/restart tests.
- Added 33 non-COM audit tests; full Windows CI target 442 in 33 containers, pending. Production Archive/Resume/Auto remain unchanged.

## 2.6.4-E (2026-10-23; test-only PST detach/reopen identity stability DEV)

- User-reported Windows PS5.1 CI PASS on 2.6.4-D: 381 tests in 31 containers; E has not yet passed Windows CI.
- Added disposable identity observation and fail-closed comparison of StoreID, FolderID, folder path and synthetic MailItem EntryID after reattaching two NEW PSTs.
- Added a separate triple-opt-in diagnostic CLI with durable one-shot identity-probe claim; refuses prior Worker operations, default Outlook stores, nonmatching or missing PSTs. Never deletes, retries, moves mail or rewrites journals.
- Added 28 synthetic no-Outlook Pester tests; target 409 tests in 32 containers. Real detach/reopen COM testing remains pending in a dedicated isolated Outlook test profile.
- Production Archive/Resume/Auto and FIX13b remain unchanged. Unicode PST AddStoreEx uses olStoreUnicode=2.

## 2.6.4-D (2026-10-23; independent read-only restart recovery DEV)

- User-reported 2.6.4-C Windows PowerShell 5.1 CI PASS: 358 tests in 30 containers; this does NOT validate the D source.
- Added an independent recovery-only STA CLI that attaches to already running Outlook, checks the two exact mounted disposable PSTs and scans source/target folders read-only.
- Added strict claim, barrier, journal and response identity checks with fail-closed classification. Does not retry Move, append a terminal event, mount/detach PSTs or terminate processes.
- Fixed B2 disposable fixture AddStoreEx parameter: 2 is olStoreUnicode; 3 is olStoreANSI, per Microsoft OlStoreType documentation.
- Added 23 offline recovery/regression tests; full Windows CI target is 381 in 31 containers, CI pending. No live Outlook COM experiment in this increment.

## 2.6.4-C (2026-10-23; controlled crash injection DEV)

- User-reported B2 Windows PS5.1 Pester PASS: 334 tests in 29 containers; C testing still pending.
- Added strict run-scoped, PID-correlated and durably flushed controlled crash barriers; parent may terminate only its own test Worker process.
- Supports opt-in AfterIntentBeforeDispatch, WorkerStartedBeforeMove, AfterMoveBeforeResponse and AfterResponseBeforeTerminal (diagnostic-report boundary; no journal terminal) windows. DuringMove is not deterministically injectable.
- Added 24 offline crash barrier tests: expected full Windows CI 358 tests in 30 containers. No live Outlook MailMove has been executed in C.
- Production WorkerProtocol, Archive, Resume and Auto remain unchanged on FIX13b; no retries or automatic journal completion.

## 2.6.4-B2 (2026-10-23; disposable fixture and owned-worker controller DEV)

- User-reported Windows PS5.1 Pester PASS on exact preceding 2.6.4-B increment: 320 tests in 28 containers, zero failures/skips; this does NOT certify B2.
- Added opt-in NEW two-PST fixture generator, synthetic test mail, durable single Intent and last-written scope marker. No production/user mail copied.
- Added parent-owned bounded test-only Worker controller with one-shot dispatch claim and fail-closed Indeterminate result. No retries, no Completed/Reconciled.
- Added 14 offline safety tests, target 334 tests in 29 containers. B2 Windows CI and real Outlook testing PENDING; no production routing changes.

## 2.6.4-B (2026-10-23; isolated test-only scope DEV; Windows CI pending)

- Added diagnostic-only WorkerTestMove.ps1: fixed run-unique TEMP PST scope, identity/fingerprint check, one verified Intent, durable one-shot claim, one MailItem.Move call.
- Added separate opt-in Windows PowerShell 5.1 STA test-worker entry point. The regular Worker allowlist, Archive/Resume/Auto and FIX13b remain unchanged.
- Added 16 new non-COM tests (target: 320 cases in 28 containers) and a safety runbook. Windows CI and live disposable-PST fixture gate are PENDING.
- This is a development ZIP only. Application version remains at 2.6.3-PREVIEW1 as an integration baseline, not a new 2.6.3 release.

## 2.6.4-A (2026-10-23; staged crash-protocol DESIGN ONLY)

- Added pure WorkerCrashProtocol.ps1: eight crash windows, safe correlation plans, timeline invariant checks and fail-closed read-only replay directives.
- Added 23 non-COM Pester tests: worker/journal timing, unknown outcomes, missing/corrupt journals, identity conflicts, no executable MailMove/Kill/journal write.
- Interim feature CI test count 304 in 27 containers. Application version remains at 2.6.3-PREVIEW1 solely as the 2.6.4-A integration baseline; do not publish this branch as a new 2.6.3 release.
- Does not change Worker protocol allowlist, archive/resume/auto integration, production FIX13b or operation-journal schemas. See docs/2.6.4-crash-window-protocol.md and GitHub Issue #4.

## 2.6.3-PREVIEW1 (2026-10-23; DEV, exact-source build gate pending Windows CI)

- Fixed false-positive restart read-only safety test: old raw-text negative regex matched a harmless `New-Object -ComObject` reference in a comment. New test inspects PowerShell CommandAst/InvokeMemberExpressionAst nodes instead; still forbids executable COM construction, PST store mutations, mail moves/copies/deletes, and operation-journal writes.
- User Windows CI of preceding source `053c37ef`: 280 tests passed and 1 test failed in 26 containers; CI correctly failed. Latest source requires a new full Windows CI and exact-source package verification.

- Hardened the project-only packager: a full Git SourceCommit must accompany an independently pinned SHA-256 of all packaged source file identities and bytes. Prevents mislabeled archives assembled from old extracted trees.
- CI now checks expected **26 containers and 281 tests** from `RELEASE.json`; added 3 source-integrity regression tests.
- Previous `gd4bc6974` ZIP was generated from older `g8e4be719` directory (272 tests/25 containers, 70 source files), therefore not verified as source commit `d4bc6974` despite its filename and SourceCommit metadata.

- 272 Pester tests in 25 containers passed for source `8e4be719`; user also verified all four real Outlook COM scenarios with disposable PSTs, two matching destination fingerprints, stable MailItem.Size=375442 and blocked retry.
- Added a standalone **read-only new-process replay** of the preserved journal and mounted source/archive PSTs with strict StoreID/PST/folder identities and unchanged SHA-256; six regression tests. This latest addition requires a fresh CI run.

- Added independent read-only MailMove Intent reconciliation with source/target snapshots, fingerprint and store/path validation.
- All outcomes fail closed with no automatic retry or journal mutation; legacy/partial Intents are not treated as proof.
- Added Pester tests for false duplicates, missing messages, incomplete MAPI enumeration and mismatched identities.
- Removed obsolete version-prefixed 2.6.2 design filename from active package; content retained under docs/OPERATION-JOURNAL.md.
- Corrected malformed MoveReconciliation test fixture: `EntryID` and `EntryId` are duplicate keys in case-insensitive PowerShell hash literals.
- Fixed critical CI false-positive: 229 tests passed but a Pester container could fail discovery while old CI printed PASS. CI now checks run Result, failed containers and blocks, discovered container count, and test parse errors.
- Added 12 CI release-gate regression tests, including a failed discovery container with zero failing It tests.
- Added an opt-in Outlook COM integration harness operating on two fresh, disposable PSTs, with a copied donor test message and four crash-window observation scenarios. The donor test PST can temporarily receive a copied message.
- Live Outlook test on prior commit: first three scenarios PASS (SourceOnly / DestinationCandidate / BothPresent) and MailItem.Size remained 375442 bytes across the first Move; Ambiguous FAIL because the second plain Copy() did not produce a second matching destination item. Changed diagnostic duplicate staging to Copy -> Move into disposable source -> Move back into disposable archive and added diagnostic snapshot/fingerprint counts. Needs re-test on Windows.
- Worker Move still disabled; FIX13b remains the production archive engine. Full PS5.1 CI required for each new revision.

## 2.6.2-PREVIEW1 (2026-10-22; candidate pending full CI)

- Introduced append-only SHA-256 Durable Operation Journal for diagnostic Worker; controller-supplied RequestId, durable Intent and terminal outcome, exclusive journal lock and fail-closed replay.
- Independent PowerShell restart, Worker crash and truncated-tail fault injection tested successfully by the user on the preceding development snapshot; Pester worker journal suite 11 passed, 0 failed.
- Distinguished diagnostic-only unresolved events from potential PST reconciliation requirements; malformed journal tails conservatively require manual reconciliation.
- Hardened the release gate: Core/Version, RELEASE, MANIFEST, current docs and test version checks; mandatory Pester/PSScriptAnalyzer and reviewed source-only ZIP packaging with SHA-256.
- Updated dynamic Worker SelfTest version display; Transaction schema 2.5.4, DuplicateIndex schema 1.2 and Worker protocol 1.0 are unchanged.
- Production Archive/Resume/Auto and real MailItem.Move continue using FIX13b; 2.6.2 does not activate Worker COM mutations.
- Full Windows PowerShell 5.1 CI and packaging verification required before promotion.

## 2.6.1-PREVIEW1a (2026-10-22)

- Fixed the Windows PowerShell 5.1 CI manifest validator: version fields are now generated as four separate output lines rather than one concatenated array expression.
- Added a PS5.1-compatible shared manifest guard and seven behavioral Pester tests, including rejection of collapsed, missing, duplicate and stale metadata.
- Preserved worker, Archive, Resume and Auto implementations from PREVIEW1; packaging/version metadata updated only.

## 2.6.1-PREVIEW1 (2026-10-22)

- Added typed worker control results (`Succeeded`, `Failed`, `Indeterminate`) with deadlines, elapsed time, spawned PID, exit code and request correlation.
- Timeout, abrupt crash and invalid/missing response are fail-closed: no automatic retries, recovery disposition `ReconcileBeforeRetry`.
- Validated STA/timestamps and response process PID; added optional preserved diagnostic request artifacts.
- Release CI gate checks Core/Version.ps1, MANIFEST.txt, RELEASE.json, README.md and rejects obsolete release documents.
- Removed legacy root-level FIX test plans and duplicate build notes from release ZIP; active tests and transaction-related code retained.
- Existing Archive/Resume/Auto, transaction schema and DuplicateIndex schema remain unchanged; worker mail mutations still disabled.

## 2.6.0-PREVIEW1a — CI version-test correction (2026-10-22)

- Fixed `Tests/Core/Version.Tests.ps1` still expecting 0.9.3 after the 0.9.4 version bump.
- The format check is release-neutral and validates that the manifest matches the declared application version.
- Worker operations, Outlook Archive/Resume/Auto logic, transaction schemas, and worker protocol are unchanged.
- CI target remains 170 Pester tests (169 passed / 1 failed in PREVIEW1 before this correction).

## 2.6.0-PREVIEW1a (2026-10-22)

- Introduced a separate Windows PowerShell 5.1 STA worker executable path,
  versioned JSON request/response envelopes with GUID correlation, atomic
  staging, validated results and structured failures.
- Added explicit synthetic process self-test and opt-in read-only Outlook COM
  `ProbeOutlook`; no COM Move is delegated, and the legacy Archive/Resume/Auto
  behavior from FIX13b remains unchanged.
- Added host deadline and best-effort termination of the **spawned child only**;
  process crashes or timeouts do not silently count as success.
- Added 19 Pester tests; expected 170 total (previously 151).
- Deferred durable mutating-operation recovery, reconciliation and production
  routing to later 2.6.x phases.

## 2.5.7-FIX13b (2026-10-22)

- Fix Windows PowerShell 5.1 `Math.Max(0, <byte difference>)` overload resolution in `Get-OPAStoragePolicyDecision`. At a 7.03 GB source and 35 GB target the negative intermediate is ~-28 GB and previously caused an Int32 conversion error in Plan.
- Use explicit Int64 operands for physical-vs-target and cumulative logical progress, storage reclaim diagnostics, archive PST growth telemetry, and remaining destination capacity diagnostics.
- Add nine behavioral regression tests using mocked PST file sizes up to 45 GB; no real large file or Outlook needed. Protect low-PST NoAction, between-target/high NoAction, high-PST ArchiveRequired, CompactRequired, 64-bit reclaim telemetry, negative 64-bit archive growth and destination overcapacity.
- Expected CI suite: 151 Pester tests, 0 failures. Full CI must be run on Windows PowerShell 5.1; this packaging environment does not provide that runtime.

## 2.5.7-FIX13a (2026-10-22)

- Corrected the Pester expectation for `UnmatchedLogicalReductionBytes`: 2 MB logical freed less 1 MB observed physical PST shrink equals 1 MB still unmatched (the production formula was already correct).
- Added regression tests for shrink larger than logical reduction and no observed shrink; Compact remains assessment-only.
- Retains all FIX13 Auto progress, Resume and capacity controls, with no production logic changes.
- Expected Pester count: 142 tests (140 original + 2 boundary cases).

## 2.5.7-FIX13 (2026-10-21)

- Added durable, per-source `*.auto-storage.state` progress ledger, independent of the removable Completed checkpoints. Only independently verified Auto batches (including Auto Resume) are credited.
- Logical reduction is subtracted from the remaining objective on future Auto runs while the physical PST has not shrunk. Auto stops with `CompactRequired` once the logical target is reached instead of repeatedly moving more old mail because the PST file stays large.
- `AutoPaused` after two consecutive independently verified batches moving no logical bytes (`-AutoMaxEmptyBatches` changes this threshold).
- Safeguard ordering: the ledger is updated after verification but BEFORE saving the Completed checkpoint. A failed ledger write leaves the checkpoint pending for safe Resume; transaction IDs prevent re-credit on repeated verification.
- Physical shrink greater than 1 MiB resets the accounting epoch on the next successful Auto batch; Plan and WhatIf never modify this state.
- Corrupt/foreign progress sidecars fail closed. Manual Archive is unaffected; Auto decisions never touch IMAP sources.
- Archive Report separates logical moved bytes, observed physical size reduction, physical growth and a non-predictive Compact review indicator. Compact remains assessment-only and is never invoked.
- Added 23 Pester tests using sparse temporary PST files and simulated completed transactions. No live Outlook/PST needed for unit tests.
- FIX12a remains the latest integration-tested baseline until FIX13 passes Windows PowerShell 5.1 CI and non-mutating checks.

## 2.5.7-FIX12a (2026-10-21)

- Corrected duplicate `New-OPAArchivePst` invocation when selecting a brand-new first archive part. Reuse the same Outlook Store object for initialization and destination folder creation.
- Updated the legacy FIX10 capacity assertion to verify the FIX12 tri-state post-Move handling: `RolloverNext` continues while `HardLimitExceeded` marks `VerificationFailed` and throws.
- Regression coverage retained: first-part allocation must open the PST only once; existing-part reuse must also open it once.
- Fix addresses the two CI failures reported for FIX12 (115 passed, 2 failed); PS5.1/Pester execution of FIX12a is still required.

## 2.5.7-FIX12 (2026-10-21)

- Behavioral capacity tests with real temporary part files and mocked Outlook COM to verify choice of existing/archive parts, rollover to -02/-03, continuity across a simulated Resume and independence of archive years.
- Post-Move physical size classification: WithinSafe, RolloverNext, HardLimitExceeded. A detected hard-limit overrun stops the batch after journaling the successful Move and marks VerificationFailed; Auto refuses automatic retry. No claim of absolute prevention of asynchronous PST growth.
- Reject projected-oversized messages before creating the first archive PST part, and recheck measured size after PST initialization before Move.
- Fail closed when a transaction refers to an archive PST part that no longer exists on disk; never silently re-create it.
- Detect archive parts numbered 100+ correctly.
- Maintains FIX11 Auto, FIX10a folder policy, FIX9a verification and FIX8b Resume.

## 2.5.7-FIX11 (2026-10-21)

- Fail-closed Auto selection for unsupported/multiple unfinished checkpoints and orphan step journals.
- Conservative cleanup preserves all unresolved checkpoints and orphan journals. Auto -WhatIf no longer deletes old Completed checkpoints.
- Planner marks age-exclusion counts as incomplete when optimized scans terminate early.
- New behavior tests for Auto selection and cleanup; no changes to MailMover/Resume.

## 2.5.7-FIX10a — Sent mail and nested folder policy; PS5.1 encoding (2026-10-21)

- Fixed FIX10Safety.Tests.ps1 UTF-8 encoding for Windows PowerShell 5.1.
- Unified full-depth source folder enumeration across Plan, Archive and Resume, with fail-closed errors if nested enumeration is unavailable.
- Includes Sent Items and all eligible nested POP3 mail folders; preserves complete source folder hierarchy under Year/Quarter in target PST.
- Excludes the Outbox subtree unconditionally and excludes Deleted Items, Drafts and Junk subtrees by default (configurable except Outbox).
- Uses SentOn for Sent Items and descendants when resolving archive age, including when the default Sent folder is renamed.
- Adds FolderHierarchy.Tests.ps1 with nested Sent hierarchy, excluded subtrees, custom folder handling, SentOn selection and target path tests.
- Does not change transaction schema or FIX9a Resume/recovery algorithms.

## 2.5.7-FIX10 — Policy, Rollover & Auto Safety (2026-10-21)

- FIX9a is the verified regression baseline. Independent Outlook item verification and Resume reconciliation are retained.
- After a post-Move safe-capacity overrun, the candidate loop continues. The destination selector re-checks the physical PST and creates the next archive part when necessary. Size growth can still be asynchronous in Outlook; safe margin remains mandatory.
- Outbox is always excluded (even if a partial well-known ID map is present); Junk is excluded by default and can be included via `-ArchiveJunk`.
- Plan and Archive exclude non-mail Outlook folders using `DefaultItemType` when available.
- DASL date Restrict filters quote the property URI separately from the comparison and format UTC timestamps invariantly, and enforce the exact age cutoff in managed code.
- With no cutoff, candidate selection uses chronological Sort or scans the entire folder if sorting fails (instead of an arbitrary prefix).
- `-OlderThanMonths 0` now requires an explicit `-IgnoreAge` switch in Plan/Archive/Auto.
- Auto persists per-checkpoint retry counts in `.auto-retry` sidecars. After `-AutoMaxResumeAttempts` (default 3), Auto fails closed, leaving all transaction files intact and allowing manual Resume.
- New transactions persist Deleted/Drafts/Junk folder policies so subsequent Resume respects the original policy.
- Added FIX10 regression tests covering folder policy, DASL syntax, selection fallback, retry guard, transaction state and rollover logic.
- Does not implement worker-process isolation for COM Move hangs or independently prove the physical archive PST size never briefly exceeds its safety margin.

## 2.5.7-FIX9a — CI dependency correction (2026-10-21)

- IndependentVerifier.Tests.ps1 now imports ArchiveTransaction.ps1 before ArchiveVerifier.ps1, matching production.
- Added regression coverage for Test-OPAStateHasKey with OrderedDictionary and PSCustomObject.
- No change to mail-moving, verification, resume or on-disk schema.

## 2.5.7-FIX9 — Independent Verification & Recovery Accounting (2026-10-21)

- Archive verification observes source and destination Outlook folders; DuplicateIndex alone is no longer accepted as verification evidence.
- Completed move identities are reconstructed from the full step journal and DuplicateIndex and constrained to the persisted plan.
- Destination EntryID is checked in its archive store and recorded target folder; stale IDs may be verified only by a **unique** InternetMessageId plus size/subject/sender fingerprint.
- Reported `Source left` now uses observed Outlook item counts, not source-before minus completed.
- LogicalFreedBytes and per-PST LogicalAddedBytes are reconciled from unique completed planned items after Archive/Resume; Resume also reconstructs accumulated logical bytes before moving new items.
- Reports distinguish new COM moves, recovered archive moves, and repaired journal steps.
- Added behavioral Pester tests with an Outlook-like mock for the independent verifier and accounting.
- Does not address COM Move hangs, source lock races, or full recovery when InternetMessageId is absent. Fail-closed behavior is intentional.

## 2.5.7-FIX8b — deterministic Resume (2026-10-21)

- Resume works only on persisted PlannedItems; replacement candidates are prohibited.
- Validate plan IDs and counts before any Move.
- Count confirmed source IDs only when archive IDs are available and unique.
- A missing planned source message is reconciled from the recorded archive folder if uniquely identified by InternetMessageId and additional properties; ambiguous cases stop safely.
- Phase performance reports newly completed moves, not cumulative transaction total.
- Implements fail-closed archive-side fingerprint reconciliation for Move Started with missing Move Completed (still requires Outlook integration verification).

## 2.5.7-FIX7a — PS5.1 generic List CI corrections

Correct the two List[string] array conversions flagged in FIX7 CI. No movement logic changed.

## 2.5.7-FIX7a — Recovery Safety Baseline (2026-10-20)
- Protect active transaction step journals from orphan cleanup (correct checkpoint path).
- Quarantine malformed unterminated JSONL tail before truncating; preserve valid unterminated JSON.
- Propagate DuplicateIndex append failures rather than suppressing them.
- No fix for Resume candidate substitution in this build. DO NOT test Resume until FIX8b.

## 2.5.7-FIX5
- Fix: durability-mode detection now handles both ordered-dictionary state from a new transaction and PSCustomObject state loaded from a checkpoint.
- Fix: Resume now correctly detects the stored durability mode when inheriting it without an explicit `-DurabilityMode` argument.
- Adds regression tests for dictionary and PSCustomObject state key detection.

## 2.5.7-FIX4
- Fix: archive startup now recognizes the schema 1.2 append-only `DuplicateIndex.jsonl` as a valid index when the optional legacy `DuplicateIndex.json` base is absent. Previously the stale guard rejected a valid journal and stopped before moving any messages.
- Preserves the FIX3 COM lifetime fix.

## 2.5.7-FIX3
- Fix: avoid releasing the source Outlook Items COM object at the end of candidate selection. DIAG1 regression test moved and verified 50/50 items on ADMIN-5.
- Retains the other 2.5.7 reliability changes.

# CHANGELOG

## 2.5.7 — 2026-10-08

### Reliability Hardening
- Added explicit `Move Started` / `Move Completed` transaction events.
- Resume completion logic ignores `Move Started` and remains compatible with legacy `Move n/n` records.
- DuplicateIndex append failure after a successful Move now stops the batch after forcing the primary step journal to disk.
- Added a post-Move physical archive-size guard; the already moved item is retained and the next item rolls to a new PST part.
- Partial verified phases remain `Running` until the transaction target is actually completed, preventing premature `Completed` status during capacity rollover.
- Auto cleanup now removes orphan `*.steps.jsonl` journals when the checkpoint is absent and the retention period has elapsed.
- `Get-OPAAverageMessageSize` uses only `Completed` transactions.
- Added `-AutoTargetMinimum` (default 50) for target-driven Auto sizing.
- Selection diagnostics retain up to 20 concrete errors.
- `-Transaction` is valid only with `-Mode Resume`.
- Fixed a Windows PowerShell 5.1 HashSet materialization path by using `@($hashSet)` instead of `.ToArray()`.

### Preserved
- `DurabilityMode Fast/Safe`.
- Stored durability mode restoration on Resume.
- Transaction schema `2.5.4` for backward compatibility.

## 2.5.6 — 2026-10-08

- Fixed missing `Performance` state on Resume/Archive finalization.
- Initialized transaction performance counters for new transactions.
- Used dictionary-safe performance updates for Windows PowerShell 5.1.
- Removed the unsafe `HashSet[string].ToArray()` conversion path from skipped EntryID handling.

## 2.5.5
- Added validated `DurabilityMode Fast/Safe` implementation.
- Added stored-mode restoration on Resume.
- Added durability reporting.


### FIX7a — Resume completion accounting
- Restrict Resume completed-item tracking to EntryIDs present in the transaction PlannedItems.
- Prevent stale or unrelated inline Move steps from inflating Completed items and Executed counts.
- Keep DuplicateIndex reconciliation scoped to the current transaction and its planned source IDs.

## 2.6.5-BW4k7v2a (DEV, 2026-11-05)

- Added fail-closed, read-only traversal of a freshly provisioned account-free Outlook profile's sole default PST before the first pilot folder or template is written. Any preexisting visible MailItem, duplicate/missing folder identity, incomplete child scan or >128 folders/depth 32 prevents CreatePilot.
- Existing BW4k7v2 OFT explicit InFolder pilot, per-GUID approval, actual StoreID/Parent check, immutable manifest, restart readback and old failed SuiteId quarantine remain mandatory. No MailItem.Move/Send/Delete, no automatic retry, no production Worker dispatch.
- Added 23 pure Pester tests and separate security policy; planned full 3370 tests/114 containers. Actual Windows CI status is determined only by its own run.


## ARCH8c1 DEV — 2026-12-02

ARCH8c1 DEV: real RDS all-Held first batch (10/10 Move receipts, 0 Verified, SenderMismatch); next batch blocked by missing shared index. Proven all-Held history allows fresh selection with in-memory empty index only; no fabricated or empty on-disk index and no promotion of Held. All matching archive parts must have completed durable held receipt evidence; zero verified history and no orphan journals, exact deferred exclusion and source/store scope. SenderMismatch remains strict; direct recorded EntryID+folder+store avoids unrelated fallback scans, logs safe representation and witness-match codes. User archive filename matching unchanged. 5 added regression tests; expected 4984/168. CI and real server recovery pending, ProductionReady=False.


## ARCH8c2 — 2026-12-02

ARCH8c2 DEV: reuse exact source-derived archive PST names in the same directory even when all previous transaction and DuplicateIndex history is absent. Start new accounting without scanning historical archive contents or reconstructing old SourceEntryIDs. Preserve surviving completed Held exclusions (including real RDS 10 all-Held + zero-move recovery); permit extra named existing parts not covered by Held history. No fabricated or empty on-disk index; first genuinely verified new receipt creates the index. A surviving incomplete/verified checkpoint with missing index, orphan or redirected historical journal, or mismatched source/store still blocks. Keep original per-year/latest-part routing and ordinary user PST exclusion. Fix ARCH8c1 diagnostic test line wrapping; 110 focused tests, 4989/168 expected. Duplicate risk exists if old mail is copied back or journals were removed mid-Move. SenderMismatch remains strictly Held, actual cause unresolved. CI and real RDS verification pending; ProductionReady=False.


## ARCH8c3 — 2026-12-02

ARCH8c3 DEV: prioritize bulk progress. In long Auto, a single terminal durable Move Intent without provider receipt (including explicit Move Indeterminate) is a separate MoveOutcomeUnknown deferred item, never counted as verified and never retried within this journal epoch. Independently verify previous returned receipts, preserve Held and actual index entries, persist deferred exclusion, close pending and select the next batch from remaining source. Unknown location is not resolved by the journal, no source deletion or destination receipt invented. Validate exact claim/intent prefix, source/store, route, journal continuity and count conservation; corrupted/missing intents, unproven scope or active workers still block. Long Auto no longer stops solely for a durable attachment-export failure burst. Capture original Move HResult, isolate unforeseen semantic witness read errors. Real RDS 500 planned/103 returned/1 unknown/396 unprocessed regression; 116 focused tests, 4995/168 expected. CI and actual Outlook recovery pending, ProductionReady=False.

## ARCH8c4 — 2026-12-02

ARCH8c4 DEV: long Auto may select a fresh batch after an independently completed interrupted batch with zero Verified, zero Deferred and a positive Unprocessed count, only after the pending marker is gone. Maximum two additional attempts for consecutive empty recoveries; real progress resets the counter. Explicit finite attempt caps, ordinary short-pilot behavior, unknown worker/Move handling and integrity fences remain unchanged. No claimed Move replay. 119 focused tests, 4998/168 expected. CI and actual Outlook acceptance pending; ProductionReady=False.

## ARCH8c5 — 2026-12-02

ARCH8c5 DEV: unlimited group-scoped RDS Auto waits for Outlook absence/not-ready every 30 seconds between batches and after known exited-worker failures with no progress. Re-entry requires observed readiness loss or a changed PID/start-time generation; source profile and original POP3 delivery store are revalidated. Existing pending recovery, worker identity and journal fences remain authoritative. No repeat of unknown Move; no Outlook activation/termination. Startup wait remains configured, finite pilots unchanged. 124 focused tests, 5003/168 expected; CI and actual Outlook reconnect acceptance pending. ProductionReady=False.

## ARCH8c6 — 2026-12-02

ARCH8c6 DEV: actual live Folder.Name ancestry for provider-escaped FolderPath; exact encoded path for verification; local pre-Move folder mismatch in the correct archive year/group deferred while PST/year fences remain. Historical Held read-only recheck uses original completed journal receipts and semantic witnesses; automatic optional review after unlimited RDS Auto exhaustion, or explicit Core/Diagnostics/Test-OPAHeldArchive.ps1. New sidecar report only; original Held, index and Move evidence remain unchanged. 129 focused / 5008 total in 168 containers expected; live acceptance pending. ProductionReady=False.

## ARCH8c6a — 2026-12-02

Real 499 original pre-Move witnesses in one RDS batch contain empty SHA256 for sender/body/HTML, zero body/HTML lengths and zero recipients; attachment witnesses were present. This supports a systemic read anomaly, not a confirmed cause or proof of data loss. Long Auto defers the all-empty pattern before Move (rare genuinely empty items are also conservatively deferred). Historical review separates exact archive presence with fresh content from a fully matching trustworthy original witness; `ArchivePresentOriginalWitnessSuspect` remains Held, not Verified. No baseline replacement, no duplicate Move, no index rewriting. 131 focused / 5010 total / 168 containers expected. ProductionReady=False.

## ARCH8c7 — 2026-12-02

Long Auto (and explicit long archive) now retries proven pre-Move FolderRouteUnavailable, SemanticReadUnavailable and UnknownItemPreMove with COMException/InvalidComObjectException only after ordinary selection is exhausted and 30 minutes have elapsed since last recorded deferral. At most three additional recorded failed attempts per source EntryID; no in-session timer after exhaustion, later logon or manual run considers due items. Historical deferred proof is retained; validated chronological retry chains are supported. A subsequent Held, indeterminate Move, threat or other permanent disposition is never released. Verified index IDs always excluded. Ambiguous attachment export failures remain excluded (Kaspersky/other AV cannot be ruled out). Historical Held recheck unchanged. 135 focused / 5014 total / 168 containers expected; real RDS acceptance pending. ProductionReady=False.

## ARCH8c8 — 2026-12-03

Continuous Auto now distinguishes independently proven exhaustion from a temporarily incomplete scan, recovered empty transaction and critical/unknown worker outcome. Explicit read/connect transient response uses a separate schema; existing pending is recovered before fresh selection. Natural Outlook restart and closed empty interrupted batch no longer cause immediate stop. Classified transient failures back off 30/60/120/240/300 seconds (cap 300), unlimited in long Auto; finite pilot caps and critical journal/identity/worker fences remain. Partial selection in long mode may process valid identified candidates, while an incomplete empty scan cannot claim exhaustion. Initial continuous RDS launch waits in dispatcher rather than exiting after 20 minutes. Prior deferred retry policy unchanged. Unknown non-progress errors retain bounded stop; no blanket retry of unknown Move. 140 focused / 5019 total / 168 containers expected. ProductionReady=False, live RDS acceptance pending.

## ARCH8e1 — 2026-12-03

ARCH8c8 CI run 47064285910: completed/success (commit 3d50a3ee1c773060fd9ca3fe482bd631ce689c82). Live c8 acceptance not yet reported. ARCH8c7 manual RDS run continues on user data; operator reports 60 GB source and two archive PSTs totaling 9 GB, not proof of physical source shrink. New experimental builds are workstation-only until explicit acceptance. ARCH8e1 adds aggregate Stopwatch profiling in existing long Archive/Resume workers, one safe JSON line prefixed ARCH8e1 PERFORMANCE in existing worker stdout, no extra COM reads, no new per-item log files, no new transaction authority. Expected 143 focused / 5022 full tests / 168 containers. No change to eligibility, Move, hashes, journal durability, retry policy, retention or deployment. Read [ARCH8e roadmap](docs/ARCH8e-ROADMAP.md) and [project context](docs/PROJECT-CONTEXT.md) from project root before further development. ProductionReady=False; CI and local profiling acceptance pending.

## ARCH8e2 — 2026-12-03

ARCH8e1 CI [47074849349](https://github.com/paruzelk/powershell/actions/runs/47074849349) PASS 5022/168. Local operator test accepted 2495/2500 Verified, 5 Deferred, 0 Held/Indeterminate/Unprocessed, no pending, 5 complete batches. Actual aggregate baseline in docs/ARCH8e2-SOURCE-SCAN.md. ARCH8e2 explicit long DEV Resume attempts unfiltered visible Folder.GetTable('' ,0), EntryID-only GetArray blocks <=512, exact Items.Count/Table.GetRowCount before/after, unique nonempty string IDs and complete coverage; on any rejected observation reacquire Items and use original scan. All source folder scope, cross-folder presence checks, archive semantic/attachment checks, independent verification and journal/index durability preserved. Full DuplicateIndex readback retained, per-receipt linear lookup replaced by transient dictionary. Additional aggregate source path and index readback metrics, existing profiling schema kept. 8 new focused tests, 151 focused / 5030 full / 168 containers expected. No production deployment, checkpoint cadence, historic ledger deletion, attachment policy, retry or GPO changes. Real Table behavior/equivalence and speed require local acceptance. ProductionReady=False.

## ARCH8e3 — 03.12.2026

ARCH8e2 CI [47086685743](https://github.com/paruzelk/powershell/actions/runs/47086685743) PASS 5030/168; local next five batches 2489 verified, 11 deferred, no Held, source verification 0.412 s/batch, 40 Table folders/zero fallback. Cumulative 4984 verified. ARCH8e3 adds opt-in disposable per-transaction proof memos for completed Deferred/Held in long fresh Archive under existing lease, SHA256 of exact checkpoint, step, operation and disposition ledger bytes, scoped to source/store/profile/directory/transaction/kind and validation domain; full original replay on missing/changed/damaged memo or evidence. Current retry decisions and cross-history checks still run. No deletion of original proof or automatic retry of unknown Move. Memo is a local optimization under existing trusted-directory model, not authentication against a malicious local writer. All original bytes are still read/hash-checked, so linear byte I/O remains. Index preparation now iterates one shared index with HashSet and normalized source scope cache (long fresh only); full on-disk index import and commit readback remain. Eight new tests, expected 5038 total / 159 focused / 168 containers. Metrics: DeferredProofCacheHits/Misses/Writes, DeferredProofFingerprintMs, IndexImportMs, IndexSourceFilterMs. See docs/ARCH8e3-HISTORY.md and ARCH8e-ROADMAP.md. No server deployment, no change to checkpoints or retry policy.

## ARCH8e4 — 03.12.2026

ARCH8e3 CI [47096738942](https://github.com/paruzelk/powershell/actions/runs/47096738942) PASS 5038/168; ten further local batches 4995 verified, 5 deferred, 0 Held, 9979 cumulative. Warm Deferred history ~0.355 s without new proofs; index import grows 1.768 -> 4.607 s, source filter ~0.03–0.056 s. Intent average 21.161 s per batch. ARCH8e4 reduces long fresh claim checkpoint frequency to candidate positions 1,51,...,451; original sealed plan, each witness and Intent flush before Move, durable returns and final/failed checkpoints retained. Original recovery tolerates lagged counters and reconstructs exact processed prefix from complete journals. Full parsed step records can be reused from the same disk replay within one validation phase; re-read after writes. Long verified commit uses one fresh shared index import for Held and conflict checks, dictionary plus append buffer (materialize once), original per-row durable append and full independent disk readback. No persistent/incremental index loader yet; evaluate after measurements. Adds lightweight worker CPU/working set and same Outlook generation resource samples, no background monitoring. 8 new tests, 5046 total / 167 focused / 168 containers expected. See docs/ARCH8e4-CHECKPOINT.md. No pipeline/prefetch, no server changes, no journal deletion, no retry policy changes.

## ARCH8e4a — 03.12.2026

ARCH8e4 CI [47107785053](https://github.com/paruzelk/powershell/actions/runs/47107785053) failed in ARCH8aLongAuto.Tests.ps1 (20 passed, 4 failed, all from obsolete mock of Get-OPAARCH4ReturnedFromDisk returning no DiskSteps); ARCH4 focused 167/167 passed, mandatory full CI and package skipped. ARCH8e4a updates the legacy synthetic mock to return a fresh state with the current replay rows when IncludeSteps is passed, makes the separate replay mock fail if invoked, and asserts the two proof calls use IncludeSteps with no second read. All existing assertions retained, no new It blocks, expected 5046/168, 167 focused ARCH4 and 24 ARCH8a. Runtime source unchanged from ARCH8e4. CI and local acceptance still required; no pipeline, no RDS changes. Next: verify actual HEAD/run, if green provide exact release ZIP and cumulative local 500 x 5–10 without resetting journals. If additional failures, inspect exact logs and fix without relaxing proof gates.

## ARCH8e4b — 03.12.2026

ARCH8e4a CI [47109750508](https://github.com/paruzelk/powershell/actions/runs/47109750508) PASS 5046/168; operator local ZIP (7) reopened, 60 performance rows, e4a 10 Archive + 10 Resume workers, mean combined 117.701 s, 100 full claim checkpoints + 4887 journal-only claims, mean IntentWrite 6.753 s. First to last e4a index import 3.401 -> 4.841 s, commit preparation 3.274 -> 4.853 s, append 1.303 -> 1.356 s, independent readback 3.400 -> 4.925 s. Cumulative 14965 Verified reported; one new Held did not block further batches. ARCH8e4a accepted for local performance, real interrupted recovery and parity remain separate before RDS. ARCH8e4b implements bounded optional binary projection of six required index fields, original prefix SHA256 from locked file, complete UTF-8 suffix replay, cache body checksum and scope/version; fallback original loader on legacy base, missing/partial/unusual original, cache corruption or errors. Independent final readback checks original prefix plus actual new rows, not append RAM. Original index and missing-history fences remain. No persistent trusted state beyond disposable derived cache; local directory trusted, checksum not authentication. Still O(history bytes) hash and compact projection materialization/write, measure net gain. 9 additional tests, expected 5055/168, 176 focused. See ARCH8e4b-INDEX.md. No pipeline, GPO/server changes or PST/journal deletion. Operator accepted exact existing filename/location as ARCH8c2 ownership convention; no extra marking. RDS c7 running large PST, discuss e4a update separately after complete logoff and transaction backup; no PST backup available per operator, higher risk, no automatic deployment.

## ARCH8e4b1 — 03.12.2026

ARCH8e4b CI [47119914402](https://github.com/paruzelk/powershell/actions/runs/47119914402) failed: ARCH4 focused 174 passed / 2 failed / 0 skipped; both failures IndexCacheWrites expected 1 actual 0 on replacement, cold save and correct tail projection passed. Likely Windows PowerShell 5.1 null string backup argument in File.Replace; exact exception was swallowed by optional cache save, not independently observed. ARCH8e4b1 uses an explicit unique same-directory backup path, matching existing ARCH8e3 implementation. Reopens published cache, checks exact length, SHA256 of payload and checksum trailer before reporting save success; cleans only generated temporary/backup cache paths best effort. No changes to original index, prefix validation, journal durability, Move or recovery. Existing failing tests strengthened to verify next warm import; one new locked-cache test proves failure of cache replacement does not prevent correct actual tail replay and later cache repair. Expected 5056/168, 177 focused. CI pending; local cumulative 10 x 500 after PASS, no reset. RDS c7 remains unchanged; operator may choose latest build after local validation. RDS pending recovery and no PST backup remain material risks; no automatic deployment. If further failure inspect actual logs and retain all gates. No pipeline.

## ARCH8e5 — 03.12.2026

ARCH8e4b1 [CI 47121830735](https://github.com/paruzelk/powershell/actions/runs/47121830735) PASS 5056/168, 177 focused. Local ZIP (9) independently reopened: 421 ZIP entries, CRC OK, 80 performance records, last ten Archive/Resume means 64.476/35.955 s (100.432 s combined); destination resolution 8.124 s, source witness 28.004 s, archive verification 21.138 s; index import 0.981 s, prepare 0.634 s, readback 1.046 s. Prior local report 19960 cumulative Verified; e4b1 accepted for local performance. Operator installed e4b1 via managed Update on pilot RDS (RuntimeInstalled at 747e353a); real pending recovery next logon not yet proven, no PST backup available, do not deploy e5 automatically.
ARCH8e5 caches only exact normal-route destination string identities inside one fresh explicit long worker (max 500 keys). Still selects PST part and measures capacity with original code on every item, fresh GetFolderFromID, validates live store/ID/path, falls back original resolver on stale/missing/changed identity, escaped source routes unchanged. Retains all original pre-claim fences. Releases transient destination folder per item in long worker, cache cleared on caught item failure, no persisted/parallel COM. For long source and exact direct independent destination witness, an actual live integer zero Attachment.Count avoids private workspace creation; null count/collection fails, nonempty still private export and original full content/byte SHA, no shared witness or attachment cache. New route hit/miss/invalidation/bypass and EmptyAttachmentWorkspacesSkipped metrics. No optimization of other message properties yet; measure before further changes. Nine tests, expected 5065/168, 186 focused; no real Outlook test in CI. Local cumulative 500 x 5–10, preserve all original journals. RDS remains e4b1; no pipeline, no scheduler/retention or retry policy changes. GetTable parity and real interrupted recovery remain open. 

## ARCH8e6a — 04.12.2026

ARCH8e5 commit 7dfb0106ba837ccebe45d41f48f18a262c145e64, [CI 47133080115](https://github.com/paruzelk/powershell/actions/runs/47133080115) completed/success including full Windows PowerShell 5.1 CI, packaging and prerelease. Expected 5065/168 and 186 focused gates passed; published [ZIP](https://github.com/paruzelk/powershell/releases/download/outlookpop3archive-2.6.5-arch8e5-dev-g7dfb0106/OutlookPOP3Archive-2.6.5-ARCH8e5-dev-g7dfb0106.zip) digest SHA256 68e7922fe33f2bac313fe0bc425c7513e02c1c703fa473cd51819899eac3a682. No ARCH8e5 local performance or live Outlook acceptance supplied yet. RDS remains at last reported e4b1; no server/GPO change.

First bounded implementation of ARCH8e6: remove the four-row lifetime limit in the historical pre-Move retry decision, including validation of extended histories; keep the existing narrow reason allowlist, every 30-minute inter-attempt proof, full original ledger validation, ordinary-first selection, fresh source folder/date/duplicate checks, terminal exclusions and Held/threat fences. No blind Move retry, no new timers, no pipeline. Legacy readers can still exclude all deferred IDs; do not downgrade to a pre-e6a build once an identity has over four deferred rows, because older history validators reject it. Existing c7 test updated to check cooldown after the fourth failure and still reject duplicate history; four additional tests (5069 total / 190 ARCH4 focused / 168 containers expected). CI for this checkpoint not yet observed; no live Outlook evidence. Next: check actual HEAD and CI, correct any failed gate, give exact tested ZIP and cumulative local 500-item batches preserving archives/index/journals, inspect e5 route/witness metrics and e6a retry outcomes. Remaining ARCH8e6 work: stale plan/user actions and mutable post-Move metadata, ROT diagnosis, controlled retry/live integration tests; then e7/e8/Final. GetTable parity and interrupted real recovery remain open. ProductionReady=False.

## ARCH8e5ab — 04.12.2026

ARCH8e6a parent 71600b4e8bd90858115bcc9b3983341e2dbdc066, [CI 47285369814](https://github.com/paruzelk/powershell/actions/runs/47285369814) completed/success. Operator approved combined ARCH8e5a/e5b on top of e6a. RDS remains e4b1: operator reports live recovery 267 Verified, next batches 499 and 489 Verified, 12 skipped, Table source verification 198 folders/0 fallbacks, 4.11/5.46/4.47 s, warm index import 0.97/1.00 s, warm history 5.34 s versus cold 113.94 s. Latest worker pair 377.40 s: selection 112.95, source witness 75.23, destination 30.87, archive verification 54.17, commit 17.88. First pair 515.47 s; transaction wall-clock disagreement not resolved. Limited evidence only, no claim of constant throughput. Initial GPO launch did not occur or ended; manual managed launch works. Unlimited mode has no initial 20-minute deadline; cause unknown. Do not touch live RDS or reset its data.

ARCH8e5ab: only fresh explicit long DEV MailMover uses complete visible Folder.GetTable in bounded blocks with EntryID, MessageClass and local built-in ReceivedTime or SentOn (existing sent-like detection). Count/shape/ID/folder guards, strict IPM.Note and valid primary dates; unsupported rows or provider errors fall back to original folder selection. Rank oldest by date/EntryID, hydrate globally selected rows from live exact Store/Folder/EntryID and date before the unchanged durable plan; no table text or new schema in journals. Changed/stale hydration or empty rank triggers a full original selection pass, retry selection remains original. Not an atomic snapshot; live parity required. Table selection requires ordinary IPM.Note; folders with special classes or unsupported dates may fall back. E5b reuses one SHA256 object only within each optimized witness, same UTF8 bytes and digest, no source/archive or cross-item reuse, no reduction of COM reads, full recipient/body/HTML and attachment verification retained; adds aggregate phase timings for further targeted optimization. Expected 5077 total /198 ARCH4 focused/168 containers (8 new tests). Real Outlook and upgrade acceptance pending, no measured new speed claim. Next: check CI, provide exact ZIP, test local fresh baseline and separate interrupted e4b1/e5/e6a pending upgrade without clearing evidence. Operator explicitly plans to restore local test mail; never restore source into a live archive/index generation, use isolated consistent reset or preserve old complete generation separately. RDS remains unchanged; no pipeline.

## ARCH8e5abcd — 04.12.2026

Parent 9ea84757fa6e70f0c85281910c63d08c46c2be93 ARCH8e5ab [CI 47290473745](https://github.com/paruzelk/powershell/actions/runs/47290473745) completed/success; published ZIP digest 258ab3d285a70e812a6ed063cb73eadb44b5f1e5cb961f2472fc283b9a88d315. Local operator reported 1341 Verified (500+500+341), final zero candidate batch, no Deferred/Unprocessed on this run, pending cleared and same Outlook process. Age cutoff explains the recent mail remaining; operator confirmed. Uploaded history checked: 38 exact type-5 unsupported policy rows and one antivirus block, no historical rewrite. All four new Archive worker telemetry rows used one Table fallback and zero Table successes. Root cause not logged by previous build. No production acceptance.

Combined scope e5ab1/b1/b2/c/d: table ranking now opens up to 128 exceptional rows individually by exact store/folder/entry and original Class/date, only actual non-MailItem excluded. Unreadable/changed rows, incomplete table, or budget excess still discard and fall back; logs fixed safe reason or provider exception type/HResult for table/hydration failures. Real cause and parity still require live test. Long fresh DEV source witness enables only type 5 recursive MailItem proof (existing private export, two independent MSG reads, depth/budget, original hashes, no UI/activation; nested OLE remains excluded). Explicit old bounded complex experiment unchanged. Destination verifier unchanged and uses original recorded witness independently. Historical retry permits only exact type-5 policy refusal with proven preclaim history, existing 30-minute cooldown, ordinary-first, index/Held/threat guards. AV/export failures and uncertain Move stay excluded; unknown embedded failures are not a promise of repeatability; cleanup failure stops for recovery. Old journals readable; new SourcePlanChanged and later disposition of old type-5 rows require new reader, do not downgrade. Known preclaim subject/folder/identity or date drift now defers and may later reselect from live data, never rebaseline persisted Move evidence. Actual disappeared folder/item behavior and mutable post-Move metadata/Held resolution not implemented; no relaxation of original full witness. Add per-user logon Start/Exit stage diagnostics under LocalApplicationData/OutlookPOP3Archive-Logon, best effort, no raw messages, no change to launcher policy, no new scheduler, ROT readiness result exposes reason/HResult; dispatcher readiness behavior unchanged. No permanent monitor; no forced Outlook restart. Expected 5085 tests/168 containers, 206 focused (8 added). Tests include policy selection, historical cooldown, synthetic embedded proof route; real nested Outlook verification and actual upgrade pending. Next: check CI, local same PST/journals with remaining skipped letters, then isolated stable source GetTable parity/performance; RDS stays at e4b1.

## ARCH8e5abcd1 — 04.12.2026

Parent 2b9b64e1042ac6175c1f7f36b9fc75a0ba954f7b [CI 47298986600](https://github.com/paruzelk/powershell/actions/runs/47298986600) failed at the initial 47-test ARCH6ae gate: a source-edit substitution expanded a regex end anchor plus quote into the original file suffix, duplicating ARCH6Deferred.ps1 and causing a PowerShell ParseException. No package or live test. Reconstructed that file from the last passing parent with the two exact intended edits, checked single function definitions and the literal anchored type-5 pattern; no policy or journal format changes from the intended combined build. Other modified PowerShell files checked for duplicate function declarations. CI rerun on new commit, same 5085/168 and 206 focused expected; actual result pending. RDS unchanged. Next: verify complete CI and published ZIP before local test on unchanged skipped-mail fixture.

## ARCH8e6-Final — 04.12.2026

Parent a5198c290c94e03306dba5e1f4d1f6348d01ba49 ARCH8e5abcd1 [CI 47299417267](https://github.com/paruzelk/powershell/actions/runs/47299417267) completed/success, 5085 tests / 168 containers, 0 failed/skipped, 206 focused; published ZIP SHA256 a9080765f7faebfad68e079a96c977a2bd1b5507f084cf7fd3269f216aae5549. Operator supplied live 38/38 Verified/Reconciled/Indexed previously skipped type-5 messages, zero new Held, same Outlook process. Subsequent local fresh-history load test using retained archive structure reported 21348 Verified, one Held (SubjectMismatch), one AV skip, no pending, 42 full batches mean ~99 seconds and no Table fallback (one normal empty-rank legacy confirmation); treat as operational evidence, not full per-folder parity or interrupted-upgrade proof. RDS remains e4b1; submitted snapshot reported 38580 Verified, 743 Deferred including 731 type 5, 517 Held. Exact server ZIP checked again: nine Held ledgers, 517 original witnesses, 500 all-empty sender/recipient/body/HTML witnesses including 499 in one batch; snapshot pending exists. Do not infer data loss or release these holds; no live server access.

New combined closeout: explicit fresh long DEV preclaim missing folder, missing/reopened source item and changed class join existing SourcePlanChanged durable deferral, with 30-minute retry on current date/route and original index fences. Not proof of source absence. No change to post-claim safeguards. Held review remains read-only: full original ledger, exact identity/store/route, original source absence check with Table fallback; direct full witness comparison for all per-item archive verification failures (not just suspect baselines). Reverified is report-only; no changes to original Held, checkpoints, index, no Move. Distinguish ArchivePresentOriginalWitnessSuspect, ArchivePresentMetadataDrift (only UnRead/Categories), ArchivePresentContentMismatch, ReviewIncomplete. Flags are not present in original witness; do not claim they were verified or changed. Do not classify an actual content mismatch as user action. Continuous group Auto already performs review on exhaustion; optional explicit manual script also available. Known attach-only readiness races before discovery/reopen retry up to three times with renewed group/session readiness, 30s delay and diagnostic reason/HResult in quiet log including initial waiting. Existing process identity, mutex, pending and store guards retained; no general retry of worker unknown outcome or forced Outlook restart. A blocking COM call in readiness remains a limitation, scheduler/retention in e7. Nine additional focused tests, expected 5094/168, 215 focused. CI and real tests pending. No RDS/GPO changes. Next: verify CI; local test preclaim drift, explicit Held review, attach outage and upgrade recovery; then e7 scheduler/retention, e8-Final targeted recovery/parity, SAFE-STABLE. Freeze further Safe performance optimization; Fast MAPI separate after Safe acceptance, shared scheduling and compatibility gate FAST0.

## ARCH8e7 — 07.12.2026

Parent f3d47f8edf9022c10450e9296f6f432ef1589328 ARCH8e6-Final [CI 47361727795](https://github.com/paruzelk/powershell/actions/runs/47361727795) completed/success, published ZIP SHA256 11a19b3a0bf41c003a704836f46e2deebf76aa0279e4a6131e943318bc57271b. Local new log upload not yet available. Operator reported server continuation on e4b1, pending after Outlook unavailable and manual task restarted. No live deployment performed.

Opt-in `Install-OPADomain.ps1 -PeriodicMinutes 30` (0 restores original Run path; omitted preserves existing policy). Existing machine GPO Run entry becomes user bootstrap: after existing policy, token, group, lease and deployment guards, create-only exact SID/deployment-specific task with daily 30-minute repetition, InteractiveToken, LeastPrivilege, IgnoreNew, hidden, no timeout, no password/elevation/forced termination. Bootstrap starts that task rather than direct Auto; task calls protected launcher with pinned SID/deployment and rechecks policy. Registration/readback failure logs and falls back to original direct logon path; after Run attempt no fallback. Stale periodic tasks when policy disabled/rolled back exit without touching mail; task records are not automatically deleted. When no Outlook process in scheduled session, exit 40; next periodic trigger may retry. Existing dispatcher mutex and transaction leases remain authoritative; no changes to MailMover or journals. Registration under ordinary user and actual Scheduler XML normalization require local/RDS acceptance. Existing manual task should be retired only by operator after verifying periodic task; no automatic removal or override. Automatic Held review remains existing behavior on exhaustion; frequency/cost under periodic execution requires measurement, manual review always available.

Auxiliary retention: once per UTC day per diagnostic root, exclusive marker, exact filenames, nonredirected directories, terminal log record and closed stream, 30-day successful/90-day error default. Incomplete, locked, oversized, malformed or unknown logs retained. Only LocalApplicationData quiet/launcher diagnostics, never transaction directory, no evidence/index/PST deletion. No runtime logon policy changes on existing server without explicit deployment. Nine new focused tests (6 RDS, 3 quiet); expected 5103/168, 37 RDS, 13 quiet, 215 ARCH4. New CI pending. Next: check CI then local prior Held review and periodic task in isolated permitted test installation; targeted recovery/parity/upgrade e8-Final; SAFE-STABLE before FAST0.

## ARCH8e8-Final — 07.12.2026

Parent ab1cfac3745e2d35b76df61aceef6b3de40c832a ARCH8e7 [CI 47800879465](https://github.com/paruzelk/powershell/actions/runs/47800879465) completed/success; 5103 tests / 168 containers, 0 failed/skipped; 37 RDS and 13 quiet focused gates passed; published ZIP SHA256 443889a2d1b4310af7bbf4b7e5e1573aa3fbc7c8066304a31b73a5b1c7e24e63. Operator supplied local ARCH8e7 supervisor output on unchanged e5abcd1 history: NoEligibleMessages, 24 Verified/Reconciled/Indexed, zero new Deferred/Held, MoveInvocations=0 during Resume, same Outlook PID, pending cleared. Local Held review reported 1 Reverified, no index/evidence mutation. These are operator-reported live results, not independent proof of remaining scenarios. RDS remains e4b1. No domain/server writes.

New acceptance-only diagnostics: attach-only exact POP3 source, existing exclusive leases, no pending, original Items EntryIDs before and after original GetTable reader; per-folder parity counts, explicit incomplete/mismatch, no body/attachment reads or moves, no writes to transaction history, no atomic snapshot or date/rank parity claim. Separate read-only supervisor JSONL trace checks recorded worker identity, recovery accounting, zero Move invocations, matching transaction and final supervisor result. Trace consistency is not independent PST or original ledger certification. No change to writer, retry policy, scheduler, retention or defaults. Six additional focused tests; expected 5109/168, 221 ARCH4, 37 RDS, 13 quiet. Actual CI pending. Runbook below: controlled 10-item interruption, RecoverOnly, natural Outlook close, worker/supervisor loss, logoff and scheduler in permitted test environment, upgrade pending and selection date/rank parity remain to be tested. Periodic optional full Held review cost and real scheduler registration remain open. No full 21k rerun needed until SAFE-STABLE decision; use remaining local source messages with temporary 6-month cutoff. Never change dates or reset evidence. SAFE-STABLE remains gated on actual acceptance, not CI alone.

## SAFE-STABLE-RC1 — подготовка 07.12.2026

Parent 55d641c70fa55082ec6ac1f0bc3d22d03b946a84; [CI 47810242931](https://github.com/paruzelk/powershell/actions/runs/47810242931) tests 5109/168 PASS, package/artifact PASS, release HTTP 403 despite contents: write. Prior published e8 b847829e [CI 47804595737](https://github.com/paruzelk/powershell/actions/runs/47804595737) PASS. Operator reported local recovery 500/500 same Outlook, 0 repeat Move, pending cleared; non-elevated shell restored COM; subsequent NoEligibleMessages 1849 Verified, final 443/443, 0 Deferred. Operator reported server e8 RuntimeInstalled; user logged off, server follow-up pending. Do not repeat accepted tests or claim new server acceptance. Logoff/forced worker kill deferred, date/rank parity, upgrade pending, real periodic registration and server historical retry open.

RC1: diagnostic-only context + transient worker stdout (no additional COM); four RDS tests, expected 5113/168, 41 focused. Four Russian guides and README quick start; required files in ZIP; separated release job with SHA check, actual 403 root cause unresolved. No writer/safety gate changes; ProductionReady=False. See docs/SAFE-STABLE-RC1-AUDIT.md. Next: verify actual CI and release, validate Get-Help/WhatIf on Windows and server evidence, then decide SAFE-STABLE. FAST0 only after Safe release decision. No server changes from this commit.

## SAFE-STABLE-RC2 — 08.12.2026

Parent bad42f3b32e084462f059a1c73fcd69400f754d9, [RC1 CI 47835196711](https://github.com/paruzelk/powershell/actions/runs/47835196711) completed/success, 5113/168, 0 failed/skipped, separate publication job PASS, released ZIP SHA256 f2cfff5b87f95f57b855ca93e110a6571129649fe0bd231288e0a2154996da32. Previous 403 did not recur; exact cause not proven. Operator's RDS e8 logs reported 139 completed transactions, 53331 Verified, 1008 newly verified, no pending, no duplicate index IDs; historical type-5 retry and recovery accepted with limitations. 12 final workspace cleanup errors reported (7 unexpected entries, 5 directory not empty); recovery completed, no repeat Move. This checkpoint records earlier analysis, not new independent ZIP inspection. No claim that Outlook/AV was the cause.

RC2 changes only final close of recursive extended witness workspaces, both source and destination. Three observations, two 100 ms delays maximum per affected workspace; ERROR_DIR_NOT_EMPTY (145, unwrapped CLR IOException) only. Retain unexpected entries in original user/SYSTEM protected workspace, release lease, never traverse or delete unknown entries; warning AttachmentWorkspaceRetained contains generated directory name only. If lease already removed before late entry, do not recreate or delete late lease. Preserve capture exception; valid full witness unchanged. Path/ACL/lease mismatch, visible reparse, per-export deletion and unrelated IO failures remain fatal. Strict legacy close preserved. No Move/retry/index/schema/GPO changes. Residue can contain sensitive copies and consume space; inventory/manual review, no automatic orphan deletion. See docs/SAFE-STABLE-RC2.md.

Eight added tests in existing ARCH5 container, 43 focused and 5121/168 total expected; actual CI pending. Next: verify CI and release, test RC2 on approved test PST/representative embedded mail or synthetic residue; no forced repeated bulk archive of accepted history. Remaining RDS logoff/worker interruption, date/rank parity, pending upgrade, periodic registration, documentation execution and Held uncertainty explicitly open. SAFE-STABLE still gated; ProductionReady=False. No server/PST changes by this commit.

## SAFE-STABLE — 08.12.2026, завершение текущей линии Safe

Parent RC2 734c8b8e686bb6590f84c01bf3178b5e78a8a0a1. [RC2 CI 48030342573](https://github.com/paruzelk/powershell/actions/runs/48030342573): full-ci success, 5121/168, 0 failed/skipped, ARCH5 43/43, ZIP SHA256 88892d47c1dc4ff2c66dfa055b0b5ac6d745121668633b17331a9fcdf88e1b0b. Publication alone failed HTTP403 despite Contents: write; artifact 16154881715. RC1 CI 47835196711 both jobs success, 5113/168. No permission bypass.

Operator-approved SAFE-STABLE decision after RDS RC2 smoke. Reopened both server transaction ZIPs: 139 -> 141 completed, Verified 53331 -> 53337, Executed 53867 -> 53873, index prefix identical for all old rows, +6 new, 0 duplicates source IDs or archive IDs within PST, exact per-transaction Verified/index counts, no unknown transaction IDs, no Pending. RC2 run 6/6 verified/reconciled/indexed, MoveInvocations=0 on Resume, PendingCleared=True, NaturalOutlookRestart=False; empty probe NoEligibleMessages, no cleanup-failure or retained-workspace markers in new worker logs. Final workspace race not reproduced; only synthetic evidence for that exceptional branch. Earlier Held review 536 = 36 Reverified + 476 suspect original witnesses + 24 residual StillHeld, no rewriting of proof; not independent PST verification. Local e8 evidence accepted earlier, no repeat required. Server RC2 remains installed. No actual deployment in this commit.

Freeze all PowerShell runtime and tests at RC2, retain explicit consent, production writer closure and ProductionReady=False; SAFE-STABLE names controlled-scope accepted baseline, not universal production certification. Legacy Version/Release fields retained for original compatibility; new SafeRelease metadata, BUILD-INFO scope/baseline. New CI step checks Get-Command/Get-Help, documented manual/recovery/Auto no-write WhatIf and current guide links; no AD/Outlook execution, no change to Pester counts or old gates. Normal versioned release tag with --latest=false to avoid altering repo-wide latest for other projects; publish-release depends on full-ci artifact + SHA256. Expected 5121/168, actual CI and publication pending. Public [SAFE-STABLE.md](docs/SAFE-STABLE.md) states evidence/limitations; updated Russian guides and README. Deferred live logoff, forced worker kill, pending upgrade, periodic standard-user registration, multi-POP3 concurrency, date/rank parity; no universal certification. Historical Held uncertainty retained. Full AD/Outlook example execution unverified. No new performance work.

Next: verify actual SAFE-STABLE HEAD/run, 5121/168, new CLI gate, byte-identical runtime/tests and ZIP digest, release status. If only publishing fails, retain tested artifact, rerun failed job after permissions resolved; do not mark published or create redundant code builds. No need to reinstall existing RC2 solely for release label. After release decision, separate Fast branch from exact Safe commit, [FAST-ROADMAP.md](docs/FAST-ROADMAP.md), FAST0 read-only architecture and history compatibility before native helper/Move. Keep Safe branch frozen except necessary fixes.
