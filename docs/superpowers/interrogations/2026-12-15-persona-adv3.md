# Adversary 3 findings — persona-management P0

Worktree: `/home/jp3-wchajl/oh-my-astrbot/.worktrees/persona-adv-3`  
Intent under test: mobile end-to-end persona management (list/search/detail/create/edit/copy/delete/apply), graceful read-only when write APIs are absent, **without inventing server capabilities OpenAPI/fixtures do not support**.

Evidence logs: `docs/superpowers/interrogations/adv3-evidence/`  
Repro scripts: `tool/persona_adv3_repro/`  
Flutter SDK was not available in this environment; repros are Python/bash probes against the live tree + plan text (equivalent assertions to the drafted Dart tests under `test/adv3_repro/`).

---

## Finding 1 — Plan invents persona write/detail routes OpenAPI mapping and fixtures do not support

**Why it breaks the goal:** The stated constraint is “without inventing server capabilities.” Authoritative `docs/API_MAPPING.md` and `test/fixtures/sanitized/` only lock `GET /personas`. The P0 plan still ships `POST/PUT/DELETE /personas`, `/personas/by-id`, and `/persona-folders`, and Task 0 probe results are missing — so CRUD is designed on unproven routes.

**Command:**
```bash
cd /home/jp3-wchajl/oh-my-astrbot/.worktrees/persona-adv-3
python3 tool/persona_adv3_repro/invented_routes_probe.py
bash tool/persona_adv3_repro/openapi_write_evidence.sh
```

**Actual output:**
```
API_MAPPING_persona_by-id=False
API_MAPPING_persona-folders=0
API_MAPPING_POST_personas=0
...
probe_results_exist=False
INVENTED_WITHOUT_API_MAPPING_EVIDENCE: ['/personas/by-id', '/persona-folders', 'POST /api/v1/personas']
RESULT=FAIL
...
API_MAPPING_WRITE_HITS=0
FIXTURE_WRITE_FILES=NONE
MISSING docs/superpowers/plans/2026-12-11-persona-api-probe-results.md
```

**Required for intent:**
```
INVENTED_WITHOUT_API_MAPPING_EVIDENCE: []
API_MAPPING_WRITE_HITS>=1 (or fixture/probe results locking each write path)
probe_results_exist=True
RESULT=PASS
```

---

## Finding 2 — Live `applyPersona` omits `user_id`; API_MAPPING §2.4 does not document it either

**Why it breaks the goal:** Apply-to-session is part of the management闭环. Live code PATCHes `/conversations/{id}` with only `{'persona_id': ...}`. Expert-bots design and the P0 plan claim OpenAPI requires `?user_id=`, but the locked mapping §2.4 never states that — so the “fix” is still unverified invention, and today’s client cannot correctly bind before/at apply.

**Command:**
```bash
cd /home/jp3-wchajl/oh-my-astrbot/.worktrees/persona-adv-3
python3 tool/persona_adv3_repro/apply_persona_user_id_probe.py
python3 - <<'PY'
from pathlib import Path
m = Path('docs/API_MAPPING.md').read_text()
sec = m[m.find('### 2.4'):m.find('### 2.5')]
print('section_2_4_user_id_count=', sec.count('user_id'))
PY
```

**Actual output:**
```
...
        () => _dio.patch<dynamic>(
          '/conversations/$conversationId',
          data: {'persona_id': personaId},
        ),
...
has_conversation_patch=True
sends_user_id_query=False
intent_sends_user_id_query=True
RESULT=FAIL live applyPersona omits user_id
section_2_4_user_id_count= 0
```

**Required for intent:**
```
sends_user_id_query=True
section_2_4_user_id_count>=1
(+ Task 0 probe proving PATCH ?user_id= works before first message)
RESULT=PASS
```

---

## Finding 3 — PRD FR-06 is switch-only; P0 plan expands to full CRUD before product lock

**Why it breaks the goal:** Locked PRD capability is list + apply. The plan Goal/Tasks implement create/edit/copy/delete and only rewrites FR-06 in Task 8. That ships a product scope the current PRD does not authorize, and conflicts with “do not invent capabilities.”

**Command:**
```bash
cd /home/jp3-wchajl/oh-my-astrbot/.worktrees/persona-adv-3
python3 - <<'PY'
from pathlib import Path
prd = Path('docs/PRD.md').read_text()
plan = Path('docs/superpowers/plans/2026-12-11-persona-management-p0.md').read_text()
start = prd.find('### FR-06'); end = prd.find('### FR-07', start); fr06 = prd[start:end]
print('FR06_TITLE:', fr06.splitlines()[0])
print('FR06_MENTIONS_CREATE:', '创建' in fr06)
print('FR06_SWITCH_ONLY_APIS:', 'GET /api/v1/personas' in fr06 and 'PATCH /api/v1/conversations' in fr06)
print('PLAN_GOAL_HAS_CRUD:', '创建、编辑、复制、删除' in plan)
print('RESULT=FAIL PRD FR-06 is switch-only; P0 plan ships full CRUD and only updates PRD at Task 8')
PY
```

**Actual output:**
```
FR06_TITLE: ### FR-06：Config Profile / Persona / 模型切换（M2）
FR06_MENTIONS_CREATE: False
FR06_SWITCH_ONLY_APIS: True
PLAN_GOAL_HAS_CRUD: True
RESULT=FAIL PRD FR-06 is switch-only; P0 plan ships full CRUD and only updates PRD at Task 8
```

**Required for intent:**
```
FR06 documents create/edit/copy/delete (or P0 Goal narrowed to switch+detail)
PLAN_GOAL matches locked FR-06 before implementation tasks
RESULT=PASS
```

---

## Finding 4 — Read-only fallback cannot meet the stated management闭环

**Why it breaks the goal:** Goal promises end-to-end management including create/edit/copy/delete, with read-only as graceful degradation. Task 0 explicitly says if `POST /personas` is 404/405: do not implement write UI — only list/detail. That branch drops four of eight required ops, so the “success” path for likely v1.0.0 instances is not a management闭环.

**Command:**
```bash
cd /home/jp3-wchajl/oh-my-astrbot/.worktrees/persona-adv-3
python3 tool/persona_adv3_repro/readonly_vs_goal_probe.py
```

**Actual output:**
```
GOAL_REQUIRES: list,search,detail,create,edit,copy,delete,apply
TASK0_READONLY_RULE: `POST /personas` 返回 404/405：P0 进入只读模式，不实现写 UI；只保留列表/详情。
CONTROLLER_LOAD_CALLS_PROBE: False
READ_ONLY_SET_ONLY_IN_WRITE: True
READONLY_DROPS_GOAL_OPS: create,edit,copy,delete
MEETS_MANAGEMENT_CLOSED_LOOP: False
RESULT=FAIL read-only mode drops create/edit/copy/delete; not an end-to-end management闭环
```

**Required for intent:**
```
Either write APIs are Go-proven before P0 claims CRUD,
or Goal is rewritten so read-only (list/detail/apply) is an accepted P0 success criterion
MEETS_MANAGEMENT_CLOSED_LOOP=True under the chosen Goal
RESULT=PASS
```

---

## Finding 5 — `probePersonaWriteSupport` lies when `Allow` is empty; controller never probes on load

**Why it breaks the goal:** Plan Task 2 returns `true` when OPTIONS succeeds with an empty `Allow` header. Task 3 `PersonaController.load` never calls the probe; `readOnly` is set only after a failed write (404/405/403). Users on no-write instances see create/edit UI until a write fails — not “graceful” read-only.

**Command:**
```bash
cd /home/jp3-wchajl/oh-my-astrbot/.worktrees/persona-adv-3
python3 - <<'PY'
def probe_persona_write_support(options_status, allow_header):
    if options_status in (404, 405):
        return False
    allow = (allow_header or '').lower()
    if allow == '':
        return True
    return 'post' in allow
print('options_status=200 allow=<empty>')
print('probe_reported_write_support=', probe_persona_write_support(200, None))
print('actual_post_would_succeed=False')
print('RESULT=FAIL probe lies; UI would show create/edit until write 404/405')
PY
python3 tool/persona_adv3_repro/readonly_vs_goal_probe.py | rg 'CONTROLLER_LOAD|READ_ONLY_SET'
```

**Actual output:**
```
options_status=200 allow=<empty>
probe_reported_write_support= True
actual_post_would_succeed=False
RESULT=FAIL probe lies; UI would show create/edit until write 404/405
CONTROLLER_LOAD_CALLS_PROBE: False
READ_ONLY_SET_ONLY_IN_WRITE: True
```

**Required for intent:**
```
probe_reported_write_support=False when POST would 405
CONTROLLER_LOAD_CALLS_PROBE=True (or equivalent proactive capability gate before showing write UI)
RESULT=PASS
```

---

## Finding 6 — Task 0 treats pre-first-message bind as critical; Task 7 soft-succeeds without a conversation

**Why it breaks the goal:** Apply before first message is called out as “最关键” in Task 0 (`PATCH ...?user_id=` on a `/chat/sessions/new` id). Task 7 instead treats the live “尚未建立” error as success (“发送第一条消息后会应用”), so the manager’s Apply can report success while no server bind occurred — first reply may use the default persona.

**Command:**
```bash
cd /home/jp3-wchajl/oh-my-astrbot/.worktrees/persona-adv-3
python3 - <<'PY'
from pathlib import Path
api = Path('lib/core/network/api_client.dart').read_text()
plan = Path('docs/superpowers/plans/2026-12-11-persona-management-p0.md').read_text()
print('live_applyPersona_throws_without_conversation=', '当前会话尚未建立' in api)
print('plan_task7_treats_尚未建立_as_success=', '人格已选中；发送第一条消息后会应用到当前会话' in plan)
print('plan_task0_expects_prebind_with_user_id=', 'user_id=$ASTRBOT_USER' in plan)
print('RESULT=FAIL plan Task7 soft-succeeds without conversation while Task0 says pre-bind is the critical path')
PY
```

**Actual output:**
```
live_applyPersona_throws_without_conversation= True
plan_task7_treats_尚未建立_as_success= True
plan_task0_expects_prebind_with_user_id= True
RESULT=FAIL plan Task7 soft-succeeds without conversation while Task0 says pre-bind is the critical path
```

**Required for intent:**
```
Apply either creates/binds session_id from /chat/sessions/new with user_id before claiming success,
or UI clearly fails/warns that bind did not happen (not soft-success)
RESULT=PASS
```

---

## Finding 7 — Plan `PersonaCache` snippets do not compile together

**Why it breaks the goal:** Task 3 defines `PersonaCache(this._preferences)` (positional) but wires `PersonaCache(preferences: preferences)` (named). Implementing the plan as written fails at the cache bootstrap step — blocking the feature path.

**Command:**
```bash
cd /home/jp3-wchajl/oh-my-astrbot/.worktrees/persona-adv-3
python3 - <<'PY'
from pathlib import Path
plan = Path('docs/superpowers/plans/2026-12-11-persona-management-p0.md').read_text()
print('defines_positional_ctor=', 'PersonaCache(this._preferences)' in plan)
print('calls_with_named_preferences=', 'PersonaCache(preferences: preferences)' in plan)
print('RESULT=FAIL plan PersonaCache ctor is positional but AppBootstrap calls named preferences:')
PY
```

**Actual output:**
```
defines_positional_ctor= True
calls_with_named_preferences= True
RESULT=FAIL plan PersonaCache ctor is positional but AppBootstrap calls named preferences:
```

**Required for intent:**
```
defines_positional_ctor and call site agree (or named ctor `PersonaCache({required SharedPreferences preferences})`)
RESULT=PASS
```

---

## Summary

| # | Failure | Severity for stated goal |
| - | --- | --- |
| 1 | CRUD routes invented vs API_MAPPING/fixtures; Task 0 results absent | Blocks Go |
| 2 | `applyPersona` missing `user_id`; mapping silent | Blocks apply |
| 3 | FR-06 switch-only vs P0 full CRUD | Scope break |
| 4 | Read-only path ≠ management闭环 | Goal incoherent |
| 5 | Write probe false-positive + never used on load | Broken degradation |
| 6 | Task7 soft-success vs Task0 pre-bind | Apply lie |
| 7 | PersonaCache ctor mismatch in plan | Implementation break |

**Verdict:** The P0 design is **not sound enough to implement as written**. Harden Task 0 evidence + lock FR-06/Goal coherence before CRUD UI work; otherwise the change invents server capabilities and ships a read-only “success” that fails the user’s management闭环.
