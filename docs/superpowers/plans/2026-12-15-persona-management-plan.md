# Persona management implementation plan

> Supersedes [2026-12-11-persona-management-p0.md](./2026-12-11-persona-management-p0.md). Design: [../specs/2026-12-15-persona-management-design.md](../specs/2026-12-15-persona-management-design.md).

**What changes for the user:** Browse and apply personas with full prompt detail on any instance. Create/edit/copy/delete only after the instance proves write APIs.

**PR landing order**

```text
PR1 (trunk) ──► PR2 (trunk) ──► PR3 waits PR2 ──► PR4 waits PR3 + Task0 gate
```

| PR | Change | Depends on | Independent? | Review-gated? |
| :--- | :--- | :--- | :--- | :--- |
| PR1 | Domain model + `persona_id` identity + full `systemPrompt` | trunk | yes | no |
| PR2 | `PersonaCatalog` + sheet uses catalog; drop Expando personas | PR1 | no | interaction review |
| PR3 | List/detail routes, drawer entry, honest apply errors | PR2 | no | interaction review |
| PR4 | Write CRUD + capability gate | PR3 + Task 0 results locked in mapping/fixtures | no | interaction review |

Files each PR may touch are listed in its section. Do not start PR4 until `docs/superpowers/plans/2026-12-15-persona-api-probe-results.md` exists and `docs/API_MAPPING.md` documents every write path used.

---

## PR1 — Persona domain model

**Depends on:** nothing (trunk)

**Files:**
- Modify: `lib/core/models/chat_models.dart`
- Create: `test/core/persona_models_test.dart`
- Modify: `docs/PRD.md` (FR-06: detail + apply; write ops marked P0-B / capability-gated)

**One change:** Parse and retain full persona fields without truncating `system_prompt` into `description`. Wire `id` from `persona_id` first.

- [ ] Unit: `flutter test test/core/persona_models_test.dart`
  - full prompt length > 80
  - `persona_id` wins over generic `id` when both differ
  - `promptPreview` derived, ≤80
- [ ] Live: N/A (model only)
- [ ] Perf: N/A

**Result you see:** Existing list chips still work. Full prompt available to later screens.

---

## PR2 — Single catalog owner

**Depends on:** PR1

**Files:**
- Create: `lib/features/persona_manager/application/persona_catalog.dart`
- Modify: `lib/features/persona_model/presentation/chat_config_sheet.dart`
- Modify: `lib/core/network/api_client.dart` (only if fetch helpers need shared parsing)
- Create: `test/features/persona_catalog_test.dart`
- Create or adjust: widget/unit test for sheet reading the catalog

**One change:** One Riverpod catalog loads personas for the active profile. Sheet stops owning `fetchPersonas` / Expando persona list.

- [ ] Unit: catalog load / error / empty
- [ ] Live: open chat config sheet → personas match `GET /personas` on a real instance (or fixture-backed integration)
- [ ] Perf: sheet open still paints cached catalog synchronously; network refresh does not block first frame. Baseline: time sheet open before change on same device. Fail if first paint regresses >100ms median over 10 opens.

**Result you see:** One list. Refreshing the catalog updates chips.

**Out of scope:** SharedPreferences disk cache.

---

## PR3 — List, detail, apply (P0-A)

**Depends on:** PR2

**Files:**
- Create: `lib/features/persona_manager/presentation/persona_list_screen.dart`
- Create: `lib/features/persona_model/presentation/persona_detail_screen.dart` (or under `persona_manager/`)
- Modify: `lib/app/router.dart`
- Modify: `lib/features/sessions/presentation/sessions_drawer.dart`
- Modify: `lib/features/persona_model/presentation/chat_config_sheet.dart` (管理: pop sheet, then push)
- Modify: `lib/features/chat/application/chat_controller.dart` (`applySelection` returns error; sheet + detail both handle it)
- Modify: `lib/core/network/api_client.dart` only after Task 0 proves apply query needs (otherwise leave apply as today)
- Tests: list/detail/apply error paths
- Docs: `docs/API_MAPPING.md` apply section matches live code; `docs/IMPLEMENTATION_STATUS.md`

**One change:** Users open 人格管理, search, read full prompt, apply with truthful success/failure.

- [ ] Unit: list empty/error; detail shows full prompt from catalog or detail GET; apply error surfaces in sheet
- [ ] Live:
  - Drawer → 人格管理 → open a persona → full `system_prompt` visible
  - Apply with active conversation → next reply uses that persona (or server-confirmed patch)
  - Apply with no conversation → UI shows failure or explicit pending state, never "配置已应用" alone
  - Sheet 管理 → sheet closed → list visible
- [ ] Perf: list first paint from in-memory catalog <100ms after route push (instrumented or stopwatch). Fail if blank spinner >500ms when catalog already loaded.

**Capability:** Write FAB and edit actions absent. No OPTIONS inventing writable.

**Grouping:** Flat list, or `/personas/tree` only if parsing is tested. No `/persona-folders`.

---

## Task 0 gate (before PR4)

**Files:**
- Create: `docs/superpowers/plans/2026-12-15-persona-api-probe-results.md`
- Update: `docs/API_MAPPING.md`
- Create fixtures under `test/fixtures/sanitized/` for every path that returns 200

**Commands:** reuse the curl matrix from the superseded plan (list/create/detail/update/delete/tree/apply). Prefix `__p0_probe_`. Clean up. No credentials in git.

- [ ] Table filled with status codes
- [ ] Each write path used by PR4 appears in `API_MAPPING.md`
- [ ] Fixtures committed for locked responses
- [ ] Apply contract (`user_id` or not) decided and documented
- [ ] Go/No-Go: if `POST /personas` is 404/405, **stop**. P0-A is the release. Do not open PR4.

---

## PR4 — Write path (P0-B)

**Depends on:** PR3 + Task 0 Go

**Files:**
- Modify: `lib/core/network/api_client.dart` (create/update/delete/detail fallbacks per probe order)
- Modify: `lib/features/persona_manager/application/persona_catalog.dart` (capability + mutations)
- Create: `lib/features/persona_manager/presentation/persona_editor_screen.dart`
- Modify: list/detail for create/edit/copy/delete actions when `writable`
- Tests: API routes, validation, capability default readOnly until proven, copy full clone after detail GET
- Docs: FR-06 write ops, `API_MAPPING`, status

**One change:** Writable instances get create/edit/copy/delete. Read-only instances never show those controls.

- [ ] Unit: empty Allow ⇒ not writable; `load` probes before write chrome; odd `begin_dialogs` blocks save; copy sends tools/skills when present; PUT by-id query matches GET/DELETE shape from probe results
- [ ] Live:
  - Create → appears in list and sheet chips without restart
  - Edit prompt → detail shows new text
  - Copy → new id, full fields
  - Delete → gone from catalog and sheet
  - Instance without POST → no create FAB after load
- [ ] Perf: create round-trip measured; fail if catalog refresh after write >2s on LAN to the probe host (baseline measured in Task 0).

**Editor fields only:** name/id (create), system prompt, begin_dialogs pairs. No tools/skills/folder editors.

---

## Unproven until Task 0

- Whether `POST/PUT/DELETE /personas` exist on target instances
- Whether `/personas/by-id` exists and which query shape it needs
- Whether apply requires `?user_id=`
- Whether pre-first-message bind works

## Assumptions for the operator

- Authoritative contract is `docs/API_MAPPING.md` + sanitized fixtures, updated only from probe evidence.
- The superseded 2026-12-11 plan remains as historical detail; do not implement from it.
