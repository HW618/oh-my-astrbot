# Adversary 1 findings — persona-management P0

Worktree: `/home/jp3-wchajl/oh-my-astrbot/.worktrees/persona-adv-1`  
Intent under test: end-to-end mobile persona management (list/search/detail/create/edit/copy/delete/apply) with graceful read-only fallback, without inventing server capabilities the locked OpenAPI/fixtures do not support.

Repros live under `docs/superpowers/interrogations/repros/`. Flutter SDK is not installed on this host; behavioral probes ran via Node/Python against live Dart sources and the plan text. Flutter widget test file is present but was not executed.

---

## 1. Write CRUD + `/persona-folders` are invented ahead of locked contract / Task 0

**Why it breaks the intent:** The plan specifies full create/edit/delete UI and `GET /persona-folders` while the authoritative mapping and fixtures only lock `GET /personas` and `GET /personas/tree`. Task 0 Go/No-Go is still unchecked, so P0 can ship write UX for APIs the instance may not have.

**Command:**
```bash
bash docs/superpowers/interrogations/repros/adv1_api_contract_probe.sh
node docs/superpowers/interrogations/repros/adv1_persona_design_probe.mjs
```

**Output (excerpt):**
```
=== API_MAPPING persona routes (authoritative) ===
| GET /personas?scope=persona | ... | personas.json |
| persona | ... | GET /api/v1/personas, GET /api/v1/personas/tree |

=== Fixture files mentioning persona ===
test/fixtures/sanitized/personas.json

=== Plan invents these paths ===
... POST /api/v1/personas ... PUT ... DELETE ... persona-folders ...

PASS  API_MAPPING locks GET personas/tree only; no write/folders/user_id
PASS  fixtures only provide list sample; write/detail/folder fixtures absent
PASS  PLAN designs full write UI while Task 0 Go/No-Go remains unchecked
```

**Intent requires:** No write UI (or hard-gated read-only default) until Task 0 results exist and `docs/API_MAPPING.md` / fixtures lock the write paths.

---

## 2. Folder half-feature calls `/persona-folders` instead of locked `/personas/tree`

**Why it breaks the intent:** P0 treats folders as optional grouping, but wires `fetchPersonaFolders` to a path that is not in `API_MAPPING`. The locked grouping route is `/personas/tree`. Best-effort catch-all hides a wrong endpoint rather than using the documented one.

**Command:**
```bash
bash docs/superpowers/interrogations/repros/adv1_api_contract_probe.sh
```

**Output (excerpt):**
```
=== Grouping path conflict: tree (API_MAPPING) vs persona-folders (plan) ===
-- API_MAPPING --
GET /api/v1/personas, GET /api/v1/personas/tree
-- plan --
"$API/persona-folders"
() => _dio.get<dynamic>('/persona-folders'),
```

**Intent requires:** Folder read uses `/personas/tree` (or folders are omitted from P0 entirely).

---

## 3. OPTIONS write-probe defaults to writable when `Allow` is empty; controller never probes on load

**Why it breaks the intent:** Graceful read-only fallback must be decided before showing create/edit. `probePersonaWriteSupport` returns `true` when `Allow` is missing (common on servers that ignore OPTIONS). `PersonaController.load` never calls the probe; `readOnly` is set only after a write returns 404/405/403.

**Command:**
```bash
node docs/superpowers/interrogations/repros/adv1_persona_design_probe.mjs
```

**Output (excerpt):**
```
PASS  PLAN OPTIONS probe returns true when Allow is empty
  got:  true
  want: false (treat unknown Allow as read-only until POST proven)
PASS  PLAN PersonaController.load never probes write support; readOnly only after failed write
  got:  loadCallsProbe=false; writeSetsReadOnly=true
  want: load() should call probePersonaWriteSupport before showing create FAB
```

**Intent requires:** Unknown write capability ⇒ read-only UI up front; confirm POST via Task 0 or a safe probe, not empty `Allow`.

---

## 4. Live `applyPersona` omits `user_id`; plan’s fix conflicts with `API_MAPPING`

**Why it breaks the intent:** Applying a persona to the current session is core P0. Live code PATCHes without `user_id`. The plan adds `queryParameters: {'user_id': profile.username}`, but `API_MAPPING` documents `ConversationPatchRequest` as `persona_id` + `title` only—no `user_id` query. Spec vs mapping are unresolved; Task 0 is supposed to settle this and has not.

**Command:**
```bash
node docs/superpowers/interrogations/repros/adv1_persona_design_probe.mjs
sed -n '665,695p' lib/core/network/api_client.dart
```

**Output (excerpt):**
```
PASS  LIVE applyPersona omits user_id query parameter
  got:  ... _dio.patch('/conversations/$conversationId', data: {'persona_id': personaId}) ...
  want: PATCH /conversations/{id}?user_id={username} with data {persona_id}

# live source
await _guard(
  () => _dio.patch<dynamic>(
    '/conversations/$conversationId',
    data: {'persona_id': personaId},
  ),
);
```

From contract probe:
```
ConversationPatchRequest` 含 `persona_id`、`title`.
plan: queryParameters: {'user_id': profile.username}
```

**Intent requires:** One verified apply contract (with or without `user_id`) locked in Task 0 + `API_MAPPING`, then match live `applyPersona` to it.

---

## 5. Dual `id` / `name` identity: JSON `id` wins over `persona_id`

**Why it breaks the intent:** List/apply/detail all key off `PersonaInfo.id`. Live `fromJson` prefers `json['id']` over `json['persona_id']`. If both differ, chips show the display name while PATCH sends the internal id. Fixture samples only have `persona_id`, so this stays latent until a richer payload appears.

**Command:**
```bash
node docs/superpowers/interrogations/repros/adv1_persona_design_probe.mjs
```

**Output (excerpt):**
```
PASS  LIVE dual id/name: json id wins over persona_id for wire identity
  got:  {"id":"uuid-internal-99","name":"代码评审专家",...}
  want: id === persona_id (代码评审专家) so applyPersona patches the display name
```

**Intent requires:** Wire identity is always `persona_id` (plan’s own constraint: “persona_id 就是服务端显示名”).

---

## 6. `PersonaInfo` field overload: list truncation destroys full prompt today; planned cache `toJson` still drops identity fields

**Why it breaks the intent:** Detail/edit need full `system_prompt`. Live model folds prompt into an 80-char `description` and has no full-text field. Planned `toJson` (for `PersonaCache`) omits `name`/`emoji`; round-trip rebinds `name` to `id`, so cached list/search/apply display identity can diverge from the server.

**Command:**
```bash
node docs/superpowers/interrogations/repros/adv1_persona_design_probe.mjs
```

**Output (excerpt):**
```
PASS  LIVE PersonaInfo truncates system_prompt and has no full-text field
  got:  {"promptLen":200,"description":"你是一名代码评审专家。你是一名代码评审专家。...…","keys":["id","name","description","emoji"]}
  want: full systemPrompt retained (>80) plus optional truncated preview

PASS  PLAN PersonaCache toJson drops name/emoji; restore rebinds name to id
  got:  original.name=Friendly Writer → restored.name=uuid-1, emoji=null
  want: round-trip preserves display name and emoji
```

**Intent requires:** Separate preview vs full prompt; cache serialization must round-trip every field the UI reads (or cache raw server JSON).

---

## 7. `PersonaCache` is weakly justified and duplicates existing sheet caching

**Why it breaks the intent:** Cold-start cache is optional; wrong cache (finding 6) actively corrupts identity. Live `chat_config_sheet` already keeps an `Expando` cache of personas per API client. The plan still adds SharedPreferences `PersonaCache` without reconciling the two.

**Command:**
```bash
bash docs/superpowers/interrogations/repros/adv1_api_contract_probe.sh
node docs/superpowers/interrogations/repros/adv1_persona_design_probe.mjs
```

**Output (excerpt):**
```
=== Live chat_config Expando cache (PersonaCache necessity) ===
final Expando<_ChatConfigCacheEntry> _chatConfigCache =
...
client.fetchPersonas().catchError(...)

PASS  LIVE chat_config Expando already caches personas; PLAN still adds PersonaCache
  want: justify PersonaCache or reuse existing cache; avoid dual caches
```

**Intent requires:** One caching story; if P0 always network-refreshes on enter (plan risk table), drop SharedPreferences cache from P0.

---

## 8. Odd `begin_dialogs` are client-validated on write but silently truncated on read/edit

**Why it breaks the intent:** Server may return odd-length history. Detail/editor pairing (`index += 2`) drops the trailing user turn; a later save would persist the truncated even list and destroy data.

**Command:**
```bash
node docs/superpowers/interrogations/repros/adv1_persona_design_probe.mjs
```

**Output (excerpt):**
```
PASS  PLAN detail/editor pairing silently drops odd trailing begin_dialogs turn
  got:  [["用户1","助手1"]]
  want: reject odd begin_dialogs or surface the orphan turn in UI
```

**Intent requires:** Same even-length rule on load/display as on create/update—block edit-save or show the orphan.

---

## 9. Rename-via-copy keys uniqueness off `source.name`, not wire `id`

**Why it breaks the intent:** Plan says `persona_id` is the display name and rename = copy+create. `duplicate` calls `_uniqueCopyName(source.name, ...)` then `createPersona(personaId: newId)`. When `name != id` (finding 5), copy uniqueness ignores existing wire ids and can collide or create the wrong id.

**Command:**
```bash
node docs/superpowers/interrogations/repros/adv1_persona_design_probe.mjs
```

**Output (excerpt):**
```
PASS  PLAN duplicate/rename-via-copy keys uniqueness off name, creates persona_id from name
  got:  ... _uniqueCopyName(source.name, state.personas); await client.createPersona(personaId: newId!, ...)
  want: unique copy id must key off persona.id (wire identity), not display name
```

**Intent requires:** Copy id derived from `source.id` (persona_id), with uniqueness against existing ids.

---

## 10. Three-screen IA is pushed on top of modal `ChatConfigSheet` without closing it

**Why it breaks the intent:** Task 7 explicitly keeps the BottomSheet open and `context.push('/personas')`. Live sheet is `showModalBottomSheet` via `showInstantModalSheet`. Users get a route stacked over a live modal; back stack / refresh semantics are undefined vs “manage personas then return to chips”.

**Command:**
```bash
node docs/superpowers/interrogations/repros/adv1_persona_design_probe.mjs
```

**Output (excerpt):**
```
PASS  PLAN opens three-screen IA via push atop modal ChatConfigSheet without closing it
  got:  task7KeepsSheet=true; sheetIsModal=true
  want: pop/close sheet before push, or present manager inside the sheet
```

Plan text also states: `这里不关闭 BottomSheet：人格管理页压在弹窗上方`.

**Intent requires:** Close the sheet before navigating, or embed list/editor inside the sheet flow.

---

## 11. `PUT /personas/by-id` candidate omits `persona_id` query used by GET/DELETE

**Why it breaks the intent:** Update’s first fallback candidate is `PUT /personas/by-id` with body only. GET/DELETE by-id pass `persona_id` as query. If the server requires the query form, every update pays a guaranteed 404 before path fallback—or fails entirely if path routes are absent.

**Command:**
```bash
python3 - <<'PY'
from pathlib import Path
plan = Path('docs/superpowers/plans/2026-12-11-persona-management-p0.md').read_text()
for i, line in enumerate(plan.splitlines(), 1):
    if "/personas/by-id" in line and any(k in line for k in ("put", "query", "path:", "DELETE", "GET")):
        print(f'{i}:{line.strip()}')
PY
```

**Output:**
```
649:(path: '/personas/by-id', query: {'persona_id': personaId}),
743:() => _dio.put<dynamic>('/personas/by-id', data: data),
2705:| 删除人格 | DELETE .../personas/by-id?persona_id= ...
```

**Intent requires:** Same by-id addressing for PUT as GET/DELETE (`?persona_id=`), decided by Task 0.

---

## 12. `applySelection` → `Future<String?>` is not wired through `chat_config_sheet`

**Why it breaks the intent:** Task 7 changes apply to return an error string for persona-manager apply, but the existing sheet still `await applySelection(...)` then always snacks `配置已应用` and pops. Apply failures from the primary chat config path stay silent success.

**Command:**
```bash
python3 - <<'PY'
from pathlib import Path
sheet = Path('lib/features/persona_model/presentation/chat_config_sheet.dart').read_text()
plan = Path('docs/superpowers/plans/2026-12-11-persona-management-p0.md').read_text()
idx = sheet.find('applySelection(selection)')
print(sheet[idx-80:idx+160])
print('plan Future<String?> applySelection:', 'Future<String?> applySelection' in plan)
t7 = plan[plan.find('## Task 7'):plan.find('## Task 8')]
print('Task 7 updates sheet error handling:', 'applySelection' in t7)
PY
```

**Output:**
```
await ref.read(chatControllerProvider.notifier).applySelection(selection);
if (mounted) {
  showAppSnack(context, '配置已应用');
  Navigator.pop(context);
}
plan Future<String?> applySelection: True
Task 7 updates sheet error handling: False
```

**Intent requires:** Every apply entry point (sheet + persona detail) handles the `String?` error the same way.

---

## Not filed (ran, but not a break)

- Plan OPTIONS probe correctly returns `false` when `Allow` is `GET, HEAD, OPTIONS` (only the empty-`Allow` default is wrong).
- Flutter `test/interrogation/adv1_persona_design_probe_test.dart` was authored but **not executed** (`flutter: command not found` on this host).

## Assumptions for the operator

- Authoritative contract for this client is `docs/API_MAPPING.md` + `test/fixtures/sanitized/`, not the unchecked expert-bots OpenAPI notes alone.
- “No findings” was possible; these twelve each have a command run in this worktree.
