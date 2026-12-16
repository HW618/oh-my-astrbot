# Persona management design (revised)

**Goal:** Let an AstrBot admin manage personas on mobile: browse, search, inspect, apply to the current chat, and (only when the instance proves write APIs) create, edit, copy, and delete.

**Status:** Replaces the architecture in [2026-12-11-persona-management-p0.md](../plans/2026-12-11-persona-management-p0.md). Implementation follows [2026-12-15-persona-management-plan.md](../plans/2026-12-15-persona-management-plan.md).

> **2026-12-16 scope update:** On `feat/persona-manage-full`, the product request expanded persona management to create/edit/delete plus tools/MCP tools and Skills selection aligned with the AstrBot dashboard REST API. `docs/PRD.md` FR-06 and `docs/API_MAPPING.md` §2.4 are the current contract; copy and folder management are not included. Default model remains a Config Profile concern and is not edited here.

**Evidence:** Interrogate run 2026-12-15. Findings in [../interrogations/](../interrogations/). Verified breaks include invented write routes, `/persona-folders` vs locked `/personas/tree`, dual persona caches, `applyPersona`/`user_id` unsettled, FR-06 switch-only vs full-CRUD goal, read-only probe false positives, and incomplete copy/detail/folder scope.

## Verdict

The 2026-12-11 P0 plan is **not sound to implement as written**. The product loop is right. The data model and API claims are not. Ship a gated, smaller design.

## What stays

- `AstrBotApiClient` as the only network entry for personas.
- List → detail → apply as the core loop.
- Write UI only when the instance supports it.
- `system_prompt` required and non-empty on write.
- `begin_dialogs` must be even length on write.
- No credentials or real prompts in fixtures.

## What changes

### 1. Two delivery slices, hard gate between them

| Slice | User outcome | Gate |
| :--- | :--- | :--- |
| **P0-A** | List, search, detail (full prompt), apply with honest errors | Locked today: `GET /personas`, conversation or session-rule apply |
| **P0-B** | Create, edit, copy, delete | Task 0 probe results + `API_MAPPING` + fixtures lock every write path |

P0-A is a success even when the instance is read-only. P0-B does not start until the gate is green. PRD FR-06 updates in the same change that starts P0-A so product scope and code agree.

### 2. Domain model

Wire identity is always `persona_id`. Prefer `persona_id` over a generic `id` when both exist. Display name may equal `persona_id` on current fixtures; do not invent a separate rename API in P0.

```dart
class PersonaInfo {
  final String id; // == persona_id on the wire
  final String name; // display; often same as id
  final String? systemPrompt; // full text; never truncated
  final String? description; // optional server field, not a truncated prompt
  final List<String> beginDialogs;
  final List<String>? tools; // read-only in P0
  final List<String>? skills; // read-only in P0
  final String? folderId; // from tree if present; not editable in P0
  // emoji, sortOrder, timestamps as available
  String get promptPreview; // derived, ≤80 chars
}
```

`toJson` for any cache must round-trip every field the UI reads, including `name`. Prefer caching the raw server JSON blob over a lossy model dump.

### 3. One catalog owner

`PersonaCatalog` (Riverpod) owns the persona list for the active profile.

- `chat_config_sheet` reads `personaCatalogProvider`. It does not call `fetchPersonas` or keep an Expando persona list.
- CRUD in P0-B updates the catalog. The sheet sees the new list without a second fetch path.
- Drop SharedPreferences `PersonaCache` from P0-A. Memory + network refresh on enter is enough. Revisit disk cache only if cold start measurement demands it.

### 4. Capability state

```text
unknown → readOnly | writable
```

- UI chrome for create/edit/copy/delete is off until `writable`.
- Empty `Allow` on OPTIONS means `unknown`, not writable.
- An unregistered `OPTIONS` on FastAPI/Starlette returns 405 with only the first route's method in `Allow` (for example `GET`); that must stay `unknown`, not `readOnly`. Prefer OpenAPI route inspection (`paths` with collection POST and update/delete PUT/DELETE) before falling back to OPTIONS, or a Task 0 proven POST.
- `load()` sets capability before showing write controls. A failed write (404/405/403) may demote to `readOnly`; it must not be the first time the user sees the truth.

### 5. Grouping

Use `GET /personas/tree` if P0-A needs folders. Do not call `/persona-folders` until that path is locked in `API_MAPPING` and fixtures. If tree parsing is costly, ship flat list only in P0-A.

### 6. Apply contract

Do not invent `?user_id=` until Task 0 proves it and `API_MAPPING` §2.4 documents it.

Until then, keep the live paths:

- `PATCH /conversations/{id}` with `{persona_id}` when a conversation exists.
- `POST /sessions/rules` when only `umo` exists.
- If neither exists, **fail visibly**. Do not snack success. Offer "pending until first message" as an explicit local selection state, not a pretend server bind.

If Task 0 proves pre-first-message bind via `sessions/new` + PATCH with `user_id`, adopt that in one follow-up and delete the soft-success path.

Every apply entry (sheet and detail) handles the same error shape.

### 7. Detail

The list payload already carries every editable persona field, so detail renders from the shared catalog (refreshed on enter). Copy is not part of the current scope; there is no rename API.

### 8. Navigation

Close `ChatConfigSheet` before `push` to persona routes. Drawer "人格管理" is the primary entry. Sheet "管理" pops the sheet, then opens the list.

### 9. Editor scope

Editor fields: `persona_id` (create only), `system_prompt`, `custom_error_message`, `begin_dialogs` pairs, and tools/MCP tools and Skills selection (`null` all, `[]` none, legacy names, or `SourceSelectionGroup` with source grouping and member subsets) aligned with the dashboard form.

Out of current UI: copy, folder move, rename, default model override. Detail shows custom error message and resolved capability summaries; default persona cannot be deleted.

Odd-length `begin_dialogs` on read: block save and show the orphan turn. Do not silently drop it.

### 10. Route fallbacks

Update uses `PUT /personas/by-id` with the full body and falls back to `PUT /personas/{persona_id}` on 404/405; delete uses `DELETE /personas/by-id?persona_id=...` and falls back to `DELETE /personas/{persona_id}`. Capability is probed from the OpenAPI document first (collection `POST` plus update/delete `PUT`/`DELETE`), falling back to `OPTIONS /personas` (`Allow` must include `POST`; a 405 with only `GET` stays unknown); write responses 403/404/405 demote to read-only. The editor blocks create/edit when capability is not writable.

## Rejected alternatives

| Idea | Why rejected |
| :--- | :--- |
| Ship full CRUD UI behind late 404 demotion | Users see dead controls; fails graceful read-only |
| Keep sheet Expando + `PersonaController` | Two lists; CRUD leaves chips stale |
| SharedPreferences cache in P0-A | Duplicates sheet cache; planned `toJson` lost `name` |
| `/persona-folders` in P0 | Not in `API_MAPPING`; tree is the locked path |
| Tools/skills/folder edit in P0 | Half-wired in the old plan; cut until end-to-end |
| Soft-success apply without conversation | Lies about server bind |

## Open product call (operator)

P0-B still needs a real instance probe (Task 0). Credentials stay out of the repo. Until probe results land, implementers stop at P0-A.
