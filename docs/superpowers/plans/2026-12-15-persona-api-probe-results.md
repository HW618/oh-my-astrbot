# Persona API probe results (Task 0)

**Status:** No-Go for PR4 / P0-B

**Date:** 2026-12-15

**Reason:** This run had no AstrBot instance credentials (`ASTRBOT_TOKEN` unset, no `~/.astrbot/credentials`). The curl probe matrix was not executed. No status codes or write-path fixtures were locked.

**P0-A outcome:** List, detail, and honest apply ship without write CRUD. That matches the design gate.

**Next when credentials exist**

1. Reuse the curl matrix in `2026-12-11-persona-management-p0.md` (prefix `__p0_probe_`, clean up).
2. Fill status codes in this file.
3. Update `docs/API_MAPPING.md` for every write path that returns 200.
4. Commit sanitized fixtures under `test/fixtures/sanitized/`.
5. Decide apply `user_id` contract from evidence.
6. Go only if `POST /personas` is not 404/405. Otherwise keep P0-A as the release.
