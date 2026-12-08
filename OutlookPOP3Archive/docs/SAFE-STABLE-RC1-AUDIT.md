# SAFE-STABLE RC1 — целевой аудит 07.12.2026

Родитель 55d641c70fa55082ec6ac1f0bc3d22d03b946a84. Опубликованный e8 b847829e: CI 47804595737 PASS 5109/168. CI 47810242931: 5109/168 и ZIP PASS, публикация HTTP 403 несмотря на Contents: write. Public rulesets endpoint пуст; настройки workflow permissions недоступны. Не обходить запрет и не расширять права.

## Границы (статический целевой обзор, не полный независимый аудит)

- Main: явные DEV allowlist/confirm, Safe long Auto, точный источник или group scope, WhatIf без COM. Catch классифицирует перечисленные transient ошибки. Новый контекст best-effort только при OutlookUnavailable, без второго COM, не изменяет response schema или Move/Resume.
- Supervisor: отдельный STA worker, worker lease, уникальный response, ожидание без убийства процесса, pending scope, RecoverOnly перед новыми Move.
- RDS: SID группы, обычный интерактивный сеанс, проверка owner/session, attach-only readiness, launcher group до dispatcher, protected lease. Реальный periodic LeastPrivilege ещё требует приёмки.
- Installer: точная область GPO, preflight, блокировка активных процессов, резерв runtime. Update with pending не принят.
- Исходные Move/receipt/witness/индекс/отбор не изменены. EntryID parity не доказательство date/rank parity; журнальная согласованность не независимая проверка PST. Риски коллизии имён архивов и неизвестного postclaim исхода остаются.
- Публикация отдельным job needs full-ci, exact artifact, SHA256 check, contents: write; failure не маскируется. Причина 403 не устранена доказанно. Rerun failed jobs после устранения. 
- Документация: четыре руководства и README. Get-Help/WhatIf и выполнение всех примеров на Windows ещё не проверены. 

## Приёмка

Оператор сообщил local e8 recovery 500/500 после закрытия родительского PowerShell, тот же Outlook PID, ноль повторных Move, PendingCleared и RecoveryTraceConsistent; обычная консоль восстановила COM. Затем NoEligibleMessages 1849 Verified, последняя партия 443/443, 0 Deferred. Совпадение исторических ID заявлено предыдущим анализом, ZIP здесь повторно не проверен. Сервер: e8 установлен оператором, продолжение после входа ожидается. Logoff и forced worker kill отложены по согласованию; date/rank parity, upgrade pending, periodic registration и серверный retry открыты.

Ожидается 5113/168 (4 новых теста, 41 RDS focused). Фактический CI неизвестен. Не маркировать ProductionReady; SAFE-STABLE после решения по остаточным рискам. FAST0 отдельно. Ни сервер, ни PST этим коммитом не изменяются.
