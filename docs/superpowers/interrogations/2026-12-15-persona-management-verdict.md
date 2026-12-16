# Interrogate verdict — persona management design

**Intent:** Mobile end-to-end persona management (list/search/detail/create/edit/copy/delete/apply) with graceful read-only fallback, without inventing server capabilities beyond locked `API_MAPPING` and fixtures.

**Scope:** Plan `2026-12-11-persona-management-p0.md` plus live `PersonaInfo`, `applyPersona`, `chat_config_sheet`, PRD FR-06, fixtures.

## Findings (verified on main tree)

| Finding | Proof | Breaks intent how |
| :--- | :--- | :--- |
| Write routes invented | `invented_routes_probe.py` → `INVENTED_WITHOUT_API_MAPPING_EVIDENCE`; probe results file missing | Ships CRUD on unproven APIs |
| Folders path wrong | plan `/persona-folders` vs mapping `GET /personas/tree` | Half-feature on unlocked path |
| Dual persona caches | sheet Expando + planned `PersonaCache` | CRUD leaves chips stale |
| Cache `toJson` drops `name` | plan `toJson` has no `name` | Search/display identity corrupts |
| `id` preferred over `persona_id` | live `fromJson` | Apply may send wrong wire id |
| `applyPersona` / `user_id` unsettled | live omits; §2.4 silent | Apply contract unproven |
| FR-06 switch-only vs plan CRUD | PRD vs plan goal | Product scope unlocked late |
| Read-only ≠ stated 闭环 | Task 0 drops write ops | Goal incoherent without rewrite |
| Empty `Allow` ⇒ writable | plan lines 814–815 `return true` | Write chrome on no-write hosts |
| Soft-success apply | plan snack vs live throw | Claims bind that did not happen |
| `PersonaCache` ctor mismatch | positional def vs named call | Plan does not compile |
| Incomplete copy/detail/folder/tools scope | plan text probes | Half-wired P0 surface |

Adversary notes: [adv1](./2026-12-15-persona-adv1.md), [adv2](./2026-12-15-persona-adv2.md), [adv3](./2026-12-15-persona-adv3.md).

## Dropped

Style-only and unverified claims from adversaries were dropped. Unicode go_router / Dio encoding probes passed (adv2).

## Outcome

Design revised. Implementation gate is P0-A then Task 0 then P0-B. See the new spec and plan.
