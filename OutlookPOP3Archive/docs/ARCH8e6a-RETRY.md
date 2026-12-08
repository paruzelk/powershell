# ARCH8e6a — temporary pre-Move retries


## ARCH8e6a — 04.12.2026

ARCH8e5 commit 7dfb0106ba837ccebe45d41f48f18a262c145e64, [CI 47133080115](https://github.com/paruzelk/powershell/actions/runs/47133080115) completed/success including full Windows PowerShell 5.1 CI, packaging and prerelease. Expected 5065/168 and 186 focused gates passed; published [ZIP](https://github.com/paruzelk/powershell/releases/download/outlookpop3archive-2.6.5-arch8e5-dev-g7dfb0106/OutlookPOP3Archive-2.6.5-ARCH8e5-dev-g7dfb0106.zip) digest SHA256 68e7922fe33f2bac313fe0bc425c7513e02c1c703fa473cd51819899eac3a682. No ARCH8e5 local performance or live Outlook acceptance supplied yet. RDS remains at last reported e4b1; no server/GPO change.

First bounded implementation of ARCH8e6: remove the four-row lifetime limit in the historical pre-Move retry decision, including validation of extended histories; keep the existing narrow reason allowlist, every 30-minute inter-attempt proof, full original ledger validation, ordinary-first selection, fresh source folder/date/duplicate checks, terminal exclusions and Held/threat fences. No blind Move retry, no new timers, no pipeline. Legacy readers can still exclude all deferred IDs; do not downgrade to a pre-e6a build once an identity has over four deferred rows, because older history validators reject it. Existing c7 test updated to check cooldown after the fourth failure and still reject duplicate history; four additional tests (5069 total / 190 ARCH4 focused / 168 containers expected). CI for this checkpoint not yet observed; no live Outlook evidence. Next: check actual HEAD and CI, correct any failed gate, give exact tested ZIP and cumulative local 500-item batches preserving archives/index/journals, inspect e5 route/witness metrics and e6a retry outcomes. Remaining ARCH8e6 work: stale plan/user actions and mutable post-Move metadata, ROT diagnosis, controlled retry/live integration tests; then e7/e8/Final. GetTable parity and interrupted real recovery remain open. ProductionReady=False.

### Acceptance

- Existing 1–4-row histories remain readable and a fifth or later proven temporary deferral can be retried after the last 30-minute cooldown.
- A terminal failure at any attempt excludes the item; later contradictory rows, duplicate/too-close timestamps and malformed multi-row history remain invalid.
- No changes to Move, witness, duplicate index, recovery authority, Held review or deployment. The existing retry scan only runs after complete ordinary selection is empty and still requires current eligible source folder and cutoff.
- CI is synthetic. On the designated test PST, inspect actual deferred histories and run normal cumulative local Auto; no resetting the PST or evidence. A successful empty eligible selection with cooldown exclusions is exhaustion of currently available work, not proof that every deferred item is archived. Re-evaluate on a subsequent normal launch. Real provider behavior still requires operator evidence.
