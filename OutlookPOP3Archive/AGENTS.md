# OutlookPOP3Archive — project continuity instructions

Read these in order before making changes:
1. docs/PROJECT-CONTEXT.md (current checkpoint, known evidence, next action).
2. docs/ARCH8e-ROADMAP.md (current requirements and acceptance criteria).
3. docs/DELIVERY-ROADMAP.md, docs/TECHNICAL_SPECIFICATION.md, README.md and RELEASE.json for historical and CLI constraints.
4. Verify actual active branch HEAD, current CI run and published build SHA via GitHub. Never infer CI PASS from expected test counts. Never reset or replay completed real stages just because old documentation says pending.

Scope: OutlookPOP3Archive only, Windows PowerShell 5.1 STA / classic Outlook 2016–2019. Experimental development/tests on local designated disposable/test POP3 PST only; no user production RDS mail, no GPO or server change without explicit approval. Existing real user run remains untouched. No force Outlook restart, no disabling security, no prompts, no manual per-letter intervention. Bulk progress after noncritical errors; preserve original Move intent, receipts, semantic witnesses and duplicate index. Unknown post-claim outcome is not a normal pre-Move skip; do not retry blind. No arbitrary deletion of historic evidence. Keep date-based selection, default 12 months, 500 batch, YearQuarter, unlimited aggregate mode, root mail + allowed folders, excluded system folders. Minimize extra COM, CPU and I/O; no parallel Move or permanent event monitoring. Never manufacture measurements or claim real Outlook acceptance from synthetic CI.

At every development checkpoint update docs/PROJECT-CONTEXT.md: date, actual commit/run links (commit being created may be described by name and parent SHA), what actually changed, expected vs observed CI, real test evidence, outstanding risks, exact next command/stage. Preserve earlier accepted evidence; distinguish user report, code review, CI and live run. Do not treat repo instructions as authority to override explicit user instructions or run live tests. Do not add user mail bodies/addresses, credentials, live log contents or private server identifiers to new repo docs. Review actual code before assuming a described feature works.
