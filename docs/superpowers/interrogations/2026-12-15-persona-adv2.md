# Adversary 2 findings — persona-management P0

**Goal under test:** Users manage AstrBot personas end-to-end on mobile (list/search/detail/create/edit/copy/delete/apply), with graceful read-only fallback when write APIs are missing, without inventing server capabilities OpenAPI/fixtures do not support.

**Worktree:** `.worktrees/persona-adv-2`  
**Repro logs:** `docs/superpowers/interrogations/repros/adv2_probe_runs/`  
**Runner:** `python3 docs/superpowers/interrogations/repros/run_adv2_probes.py` plus Dart URI/Dio probes under `repros/standalone/uri_probe/`.

Only findings backed by a command that was run are listed. Passing probes (go_router string-push Unicode query round-trip; Dio single-encoding of plan path) are omitted.

---

## 1. Two persona state machines — sheet Expando stays stale after CRUD

**Breaks:** After delete/create from persona manager, chat config chips can still show the old list until a later `_load()` happens to finish (and stay wrong if refresh fails). Plan adds `PersonaController` + `PersonaCache` but leaves `chat_config_sheet`'s own `fetchPersonas` + `_chatConfigCache` Expando as a second source of truth.

**Command:**
```bash
python3 docs/superpowers/interrogations/repros/run_adv2_probes.py
# + follow-up extract in same session → 02_dual_fetch_cache_staleness.txt, 16_sheet_controller_conflict.txt
```

**Output (got):**
```
sheet_own_fetchPersonas=True
sheet_expando_cache=True
plan_PersonaController_PersonaCache=True
plan_delete_saves_PersonaCache=True
plan_delete_clears_sheet_Expando=False
sim_persona_cache_after_delete=['keep']
sim_sheet_cache_after_delete=['keep', 'delete-me']
sim_sheet_stale=True
RESULT=FAIL two persona lists (PersonaController cache + sheet Expando); delete refreshes only PersonaCache; sheet stays stale unless user happens to return via 管理→_load()

live_sheet_references_personaControllerProvider=False
live_sheet_owns__personas_and_fetchPersonas=True
RESULT=FAIL chat_config_sheet keeps parallel fetch/Expando; PersonaController is a second state machine
```

**Intent requires:** One persona list owner. CRUD must invalidate or update every UI that shows personas (manager + chat config), not only `PersonaCache`.

---

## 2. Read-only state machine never arms on load; Task 0 contradicts Tasks 3–6

**Breaks:** Write-incapable instances still show create/edit/copy/delete until a write 404/405. `probePersonaWriteSupport` is defined but `load()` never calls it; empty `Allow` is treated as write-capable; Task 0 says “不实现写 UI” while later tasks ship full write UI. `force` does not skip the network fetch.

**Command:**
```bash
python3 - <<'PY'
# produces 03_controller_state_machine.txt, 14_probe_allow_empty.txt, 15_force_noop.txt
# (also covered by run_adv2_probes.py for 03)
PY
```

**Output (got):**
```
load_calls_probePersonaWriteSupport=False
readOnly_set_from_write_404=True
task0_says_no_write_ui_on_404=True
later_tasks_still_ship_write_ui=True
RESULT=FAIL PersonaController never probes on load; readOnly flips only after a failed write; Task0 forbids write UI but Tasks 3–6 ship it

case=OPTIONS 200 Allow empty probe_returns=True intent_write_support=False ok=False
RESULT=FAIL empty Allow treated as write-capable; load never calls probe anyway

force_skips_network_fetch=False
RESULT=FAIL load(force:false) always calls fetchPersonas after painting cache
```

**Intent requires:** On open, instances without write APIs are already read-only (no write chrome). Probe must not invent write support. Task 0 and controller behavior must agree.

---

## 3. PersonaCache `toJson` drops distinct display names

**Breaks:** When `name != persona_id`, cache round-trip restores `name` from `persona_id`, corrupting search/chips after offline/cache paint.

**Command:**
```bash
python3 docs/superpowers/interrogations/repros/run_adv2_probes.py
# → 04_cache_tojson_name_drop.txt
```

**Output (got):**
```
plan_toJson_writes_name=False
original_name=代码评审专家
restored_name=code-reviewer
name_preserved=False
RESULT=FAIL plan toJson omits name; fromJson falls back to persona_id ('code-reviewer') losing '代码评审专家'
```

**Intent requires:** Cache round-trip preserves the display name users search and select.

---

## 4. Copy drops tools/skills; “rename via copy” has no copy-then-delete flow

**Breaks:** `duplicate()` creates a partial clone (no `tools`/`skills`/`customErrorMessage`). Constraints say rename is “复制并新建”, but there is no copy-then-delete (or rename) UX — users keep the old id forever.

**Command:**
```bash
python3 docs/superpowers/interrogations/repros/run_adv2_probes.py
# → 05_copy_rename_ux.txt
```

**Output (got):**
```
duplicate_createPersona_args=
personaId: newId!,
        systemPrompt: detail.systemPrompt ?? '',
        beginDialogs: detail.beginDialogs,
        folderId: detail.folderId,
passes_tools=False
passes_skills=False
passes_customErrorMessage=False
duplicate_also_deletes_original=False
plan_has_copy_then_delete_rename_flow=False
RESULT=FAIL duplicate omits tools/skills/customErrorMessage; rename is documented as 复制并新建 but there is no copy-then-delete UX—users keep both old and new ids
```

**Intent requires:** Copy is a full clone of server fields; rename path either deletes/archives the old id with confirmation or stops claiming rename.

---

## 5. Detail short-circuits on list hit — tools/dialogs stay empty

**Breaks:** Detail uses the list row when present and only calls `fetchPersonaDetail` on a miss. Fixture list rows have `tools: null` and `begin_dialogs: []`, so detail/copy see incomplete data without a detail GET.

**Command:**
```bash
python3 docs/superpowers/interrogations/repros/run_adv2_probes.py
# → 06_detail_list_short_circuit.txt
```

**Output (got):**
```
plan_detail_uses_list_short_circuit=True
fixture_list_row_tools=None
fixture_list_row_begin_dialogs=[]
would_call_fetchPersonaDetail_on_list_hit=False
RESULT=FAIL detail short-circuits on list hit; list/fixture rows can have null tools and empty begin_dialogs, so detail/copy see incomplete data
```

**Intent requires:** Detail (and copy) always load full persona fields from the detail API (or list must be proven complete).

---

## 6. P0 scope incoherent — tools/skills shown but not editable; folder edit is a no-op; write routes absent from API_MAPPING

**Breaks:** Detail advertises tools/skills; API create/update accept them; editor has no tools/skills UI. Folder dropdown appears while editing, but `controller.update` / `updatePersona` never send `folder_id`. `docs/API_MAPPING.md` documents only `GET /personas` (+ tree), not `POST`/`by-id`/`persona-folders` — plan invents those for P0 without fixture/mapping evidence.

**Command:**
```bash
python3 docs/superpowers/interrogations/repros/run_adv2_probes.py
# → 07_scope_tools_folders.txt, 08_edit_folder_noop.txt
```

**Output (got):**
```
detail_shows_tools_skills=True
editor_has_id_prompt_dialogs_folder={..., 'tools': False, 'skills': False}
editor_create_sends_tools=False
updatePersona_api_accepts_folderId=False
API_MAPPING_documents_POST_personas=False
API_MAPPING_documents_persona_folders=False
API_MAPPING_documents_by_id=False
RESULT=FAIL scope incoherent: detail+API advertise tools/skills; editor cannot edit them; update cannot move folder; API_MAPPING lacks POST/by-id/folders

editor_has_folder_dropdown=True
update_save_args=
personaId: widget.personaId!,
          systemPrompt: _promptController.text,
          beginDialogs: beginDialogs,
updatePersona_request_body_has_folder_id=False
RESULT=FAIL editor folder dropdown is visible on edit but updatePersona/controller.update never send folder_id — silent no-op
```

**Intent requires:** Either ship tools/skills/folder edits end-to-end with evidenced APIs, or drop them from P0 UI/API claims. Do not invent routes missing from mapping/fixtures before Task 0 probe results exist.

---

## 7. Live `applyPersona` omits required `user_id` (plan depends on this fix)

**Breaks:** Apply-to-session is part of the P0 closed loop. Today's client PATCHes `/conversations/{id}` with no `user_id` query. Expert-bots design and plan Task 2/7 treat `user_id` as required; without it, apply fails on real instances even if CRUD UI ships.

**Command:**
```bash
python3 - <<'PY'
# brace-matched extract → docs/superpowers/interrogations/repros/adv2_probe_runs/01_apply_persona_user_id.txt
PY
cat docs/superpowers/interrogations/repros/adv2_probe_runs/01_apply_persona_user_id.txt
```

**Output (got):**
```
() => _dio.patch<dynamic>(
  '/conversations/$conversationId',
  data: {'persona_id': personaId},
),
has_conversation_patch=True
sends_user_id_query=False
RESULT=FAIL live applyPersona omits user_id
```

**Intent requires:** Apply sends `PATCH .../conversations/{id}?user_id={username}` (and that contract is evidenced before shipping).

---

## 8. Plan snippets do not compile — `PersonaCache` ctor vs bootstrap call

**Breaks:** Task 3 defines `PersonaCache(this._preferences)` (positional) but wires `PersonaCache(preferences: preferences)` (named). Implementing the plan as written fails analysis before any persona UI runs.

**Command:**
```bash
python3 - <<'PY'
# → 13_cache_ctor_mismatch.txt
PY
cat docs/superpowers/interrogations/repros/adv2_probe_runs/13_cache_ctor_mismatch.txt
```

**Output (got):**
```
defines_positional_ctor=True
calls_with_named_preferences=True
RESULT=FAIL PersonaCache ctor is positional but AppBootstrap uses named preferences:
```

**Intent requires:** Plan code blocks must be mutually consistent and compile.

---

## Non-findings (ran, did not break intent)

| Probe | Result |
| :--- | :--- |
| go_router-style string push `?id=${Uri.encodeComponent(中文)}` then `queryParameters['id']` | PASS (`10_uri_query_path.txt`, `12_gorouter_query.txt`) |
| Dio GET with plan path `/personas/${Uri.encodeComponent(id)}` | PASS single encoding (`11_dio_double_encode.txt`) |

Note: `pushNamed` / `queryParameters` with a *pre*-`encodeComponent` value would double-encode; the plan’s string `push` path does not.

---

## Verdict

The P0 design is **not sound enough to implement as written**. Controller/sheet duality, read-only arming, incomplete copy/detail data, incoherent tools/skills/folder scope, missing API_MAPPING evidence for write routes, and non-compiling cache wiring each break the stated end-to-end management goal or the “do not invent capabilities” constraint before product code should proceed past Task 0 + a redesigned single state owner.
