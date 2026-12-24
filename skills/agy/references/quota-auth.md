# Quota, login and the account pool (agy-run exit 4 / 5 / 6, 429, auth errors)

Read this when `agy-run` exits 4, 5 or 6, a log shows a 429 / auth error, or the user asks about accounts or quota.

agy uses interactive Google OAuth (consumer accounts). The user has several accounts (`acct1@…`, `acct2@…`, `acct3@…`) and rotates between them. Login **cannot** be done non-interactively.

## STOP rule (user, 2026-09-25)

If a run ends with an auth failure, or `agy-run` exits **4** (login error / no active account) or **5** (whole pool on cooldown): **STOP immediately and tell the user.** Don't retry in a loop and don't silently do the task yourself.
- Exit 4: tell the user (logging in is theirs to do) and wait.
- Exit 5: tell the user the earliest reset time from the `agy-run` message, **in UTC+7**.
- Exit 6: agy-run switched accounts too many times; look at `agyr list` and the log before relaunching.
- Resume the same task automatically once the re-login is detected (see "Auto-continue" below); the user does not need to type "continue".

Error strings that mean logged out / quota:
- `Error: authentication required. Run 'agy' to log in, then retry.` / `"error":"authentication failed or timed out"` (`num_turns:0`, `total_tokens:0`)
- `You are not logged into Antigravity` (in `~/.gemini/antigravity-cli/log/cli-*.log`)
- `RESOURCE_EXHAUSTED (code 429): Individual quota reached … Resets in <duration>` — agy retries ~8 times with backoff, then fails. With the pool, `agy-run` rotates; it is a STOP only when every account is on cooldown (exit 5) or when running a bare `agy -p` without the pool.
- `agyr run models` → `Please sign in to view available models` also means logged out. (`agy models` only lists models; use `agyr list` to see every slot's account — a dead slot shows `measure failed`.)

## The pool (user, 2026-10-01: 429 is rotated automatically, no user action)

- Tool: `~/tools/agy-acct` (GitHub repo `luongtrz/agyr`, README there). `agyr` and `agy-run` are symlinked into `~/.local/bin`. One token slot per account in `~/.gemini/antigravity-cli/accounts/`.
- On `Individual quota reached`, `agy-run` kills agy at once, records the cooldown from `Resets in …`, switches to the next ready account and resumes the same conversation.
- Which account: the best weekly pace (weekly % left ÷ time left to the weekly reset), chosen before every run and after every 429 (since 2026-12-24; numbers older than 15 min are measured first, 0 tokens). So `agy-run` may leave the account selected with `agyr use`: if the user wants a run on one particular account, set `AGY_RUN_REPICK=0`. Details: `agyr help next`.
- Logging accounts in and saving their slots is the user's own operation; Claude neither runs nor explains it.
- **Duplicate slots:** `agyr save` does not check whether that login is already saved under another name (e.g. two slots holding the same login show identical numbers in `agyr list` and the same email in the agy banner, so the pool silently has one account less). If two rows of `agyr list` are identical, tell the user; they fix it themselves (don't touch the token file or run account commands while an `agy-run` is using it).
- `agyr` decides which account is active by matching the token file's `refresh_token` against the slots, not by its stored state, so manual logins keep the table correct; an unsaved login shows a warning ("matches no slot"); if you see it, tell the user.
- Commands: `agyr list` (measures every account's real 5 h / weekly Gemini % via `agy usage --json`, needs agy >= 1.5.22: 0 tokens, ~10–20 s, runs in parallel in throwaway HOME dirs so it is safe while an `agy-run` or the user's agy is running; `*` marks the account of the real token file; `agyr list` marks a locked account with `!!` in the marker column before its name (`*!!` when the selected account is the locked one), its status column is unchanged and the note under the table says what `!!` means; the table fits the terminal (full, then compact `dd/mm HH:MM` cells, then one block per account), `-w` = never hide a column but still fit a known width), `agyr list -c` (saved numbers, no agy call), `agyr run usage [--json]` (quota of the selected account only, no agent started: ~1 s, 0 tokens; see "Quota model"), `agyr rotate` (when the user's own interactive agy ran dry: they exit agy, run `agyr rotate`, then `agyr -c`), `agyr lock <name>` (marks an account that must never be used for agy tasks), `agyr unlock <name>` (removes the lock), `agyr locked [<name>]` (queries locked accounts or tests if an account is locked), `agyr test [name…]` (one real "Hi" request per account on `gemini-4-hydrogen-low`, to start each account's 5 h window of the quota agy tasks spend; `agyr test -w` also sends "Hi" on `claude-sonnet-5-5-low`, 2 requests per tested account — it also tests LOCKED accounts, marked `!!`, so it spends their shared quota too — uses real quota, premise unverified; **only when the user asks**), `agyr rename <old> <new>` (renames a slot with its login, cooldown and quota data; refuses an existing name), `agyr run <args>` (a first argument that does not start with `-` is an agyr command, so `agyr run models`, not `agyr models`). The user starts their own interactive agy with plain `agyr` (`agyr -c` continues the last conversation; any agy flag works).
- Report reset times to the user in **UTC+7** (`agyr` already prints them so).
- Never read token file contents; only `agyr` and `stat` touch the files. (The user allowed one structure-only look on 2026-10-01: `token.access_token` (expires after 1 h, refreshed automatically), `token.refresh_token`, `token.expiry`, `id_token`.)
- Test the tool: `bash ~/tools/agy-acct/test/run.sh` (fake agy, fake tokens).
- Parallel `agy-run`s share one pool best-effort: a sibling's switch changes the token file under the others, which is fine because each tracks its own account for cooldowns.

## Keyring trap (agy >= 1.2.14, seen 2026-10-02)

agy keeps its login in the GNOME keyring (libsecret over D-Bus) and ignores the swapped token file while the keyring is reachable, so a plain `agy` ignores `agyr use` and every account measured the same quota. `agyr list`, `agyr run` and `agy-run` therefore start agy with `DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent`, which makes agy fall back to the token file. Never launch agy for the pool without that: use `agy-run` / `agyr run`, not a bare `agy`. If `agyr list` ever shows identical numbers for every account again, the keyring bypass has stopped working. (agy v1.2.10 on 2026-09-25 auto-updated to v1.2.14 on 2026-10-02, which moved the login into the keyring.)

Fallback only if `agy-run` itself is unavailable (same flags, no account rotation; the `DBUS_SESSION_BUS_ADDRESS` prefix is what makes agy use the selected account's token file):
```bash
DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent agy -p "$(cat "$REPO/.agy-sessions/<task>.txt")" \
    --add-dir "$TARGET" --model gemini-helium-high \
    --dangerously-skip-permissions --output-format stream-json > "$REPO/.agy-sessions/<task>.jsonl" 2>&1
```
Cheap pre-flight before a big batch: `agyr list` (0 tokens) shows every account's remaining 5 h / weekly %.

## `agyr list` / `agyr test` show `measure failed` on many accounts at once (seen 2026-12-11)

Suspect a full temp dir before blaming tokens, above all when the set of failed accounts changes from run to run (2 of 15 ok, then 10 of 15). `agyr list` and `agyr test` measure every account in parallel, each in a throwaway `HOME` under `${TMPDIR:-/tmp}`; a fresh `HOME` makes agy unpack ~1.2 MB of builtin assets (15 accounts need ~18 MB). On a full disk agy logs `failed to populate builtins: ... no space left on device` and crashes with exit 2 and empty stdout/stderr, which used to show up only as `measure failed (token expired or agy error)`. On this machine `/tmp` is a 7.6 GB tmpfs (RAM) that old Go build caches from delegated tasks (`GOCACHE=/tmp/...`) filled to 100%.

- Since 2026-12-11 agyr says so itself: an early warning on stderr when the temp dir has less than 3 MB per account free, and a note after the table when failed probes logged `no space left on device` (or, with no log evidence, when the temp dir is still short of space). A dead token with plenty of space prints no such note.
- Check: `df -h /tmp`; biggest consumers: `du -sh /tmp/* 2>/dev/null | sort -rh | head`. Go caches (`/tmp/*go-cache*`, `/tmp/go-build*`, `/tmp/*gocache*`) are safe to delete once no `go build`/`go test` runs; never delete a `.mount_*` directory (live AppImage mount). Do not delete the user's files without asking.
- Workaround without freeing space: `mkdir -p -m 700 ~/.cache/agyr-tmp; TMPDIR=$HOME/.cache/agyr-tmp agyr list` (measured: 15/15 accounts ok while `/tmp` was full).
- Throwaway HOMEs of interrupted runs can stay behind in `/tmp/tmp.*/.gemini/antigravity-cli/` and then still hold a token copy; look for `antigravity-oauth-token` there and remove only those older than an hour when no agyr is running.

## `agyr save` says `no login yet`, or plain `agyr` / `agy-run` shows the login screen (agy >= 1.6.1, seen 2026-12-21)

agy 1.6.1 writes an interactive login to `~/.gemini/antigravity-cli/antigravity-oauth-token-unified` and creates the marker `antigravity-oauth-token-unified-session` next to it. **Once that marker exists, agy (the interactive UI AND headless runs, so `agy-run` too) reads ONLY the unified file and ignores `antigravity-oauth-token`; without the marker (fresh or throwaway HOMEs, which is what `agyr list` measures in) it reads only the old name.** Slot content works under either name. Since 2026-12-21 agyr reads whichever of the two files is newer and `agyr use` writes the selected slot to BOTH names, so every mode sees the same account; the marker is never touched.

- Symptom with an older agyr: `agyr save` dies with `no login yet` right after a login (only the unified file exists), or, with the first 2026-12-21 version (it deleted the unified file in `agyr use`), plain `agyr` / `agy-run` ends at the login screen / exit 4 after `agyr use` (`log/cli-*.log`: `You are not logged into Antigravity`, no `keyringAuth: loaded` line). Fix: update the repo, then `agyr use <name>` again.
- By hand (the user runs it; never print or read either file): `cp ~/.gemini/antigravity-cli/antigravity-oauth-token ~/.gemini/antigravity-cli/antigravity-oauth-token-unified` (or the other direction when only the unified file exists), then `agyr save <name>`.
- Never test login-file behaviour only in a throwaway HOME: it has no marker and behaves differently from the user's real HOME. Copy the marker too.
- This is probably also why the live token file seemed to vanish after agy updates on 2026-11-23 and 2026-12-04 (not proven).

## Stale-429 trap after account rotation or `--resume` (seen 2026-10-01, 2026-11-04/05, fixed in `agy-run` 2026-11-06)

Once a conversation has hit a 429 on an earlier turn, `agy` keeps that error attached to the conversation in its DB. When `agy-run` rotates to the next account and resumes `--conversation <id>` (and on every later `agy-task run --resume` of that same conversation), the new turn runs and finishes normally — edits all files and writes a full `.result.response` — **but `agy` still writes `"status":"ERROR"`, `"finished_reason":"error"`, and the old `"error":"Individual quota reached … Resets in <same value>"` into the final `{"event":"result"}` JSON line**.

- `agy-run` ignores JSON lines for 429 rotation (so it does not falsely cool down the new account), and when `.result.status == "ERROR"` with `.result.error` starting with `"Individual quota reached"` and a **non-empty `.result.response`** (no new plain-text 429 line in that turn), `agy-run` treats it as a stale quota echo and returns **exit 0**. `agy-task` then runs the `--scope` check normally and outputs `RESULT=OK` (with `agy: status=ERROR … - agy reported ERROR - check the diff before trusting it`).
- If another error (`stream idle timeout`, `"The stream was interrupted. Please continue…"`, etc.) happens at the end of a turn and causes `RESULT=AGY_FAILED (exit code 1)`, always check `changed files:` and `agy report:` in the summary first: if the edits and final report are already complete, verify scope/diff and run your tests instead of redoing the task; if partial edits exist, `--resume` once more.

## Auto-continue after the user re-logs in (user, 2026-09-25)

The user does NOT want to type "continue" after re-logging in; detect it and resume.
1. Run multi-step work as a sequential loop that breaks on failure, one log per session, so a dead account never lets later sessions start:
   ```bash
   for t in task-a task-b task-c; do
     agy-task run --name $t --task .agy-sessions/$t.task.txt --scope '<paths>'   # or: agy-run --prompt … --add-dir … --log … for read-only tasks
     rc=$?; echo "$t: exit $rc"; [ "$rc" -eq 0 ] || break
   done
   ```
   Run it with `run_in_background: true`. Steps 2–5 apply only after exit 4 or 5 (`agy-task` passes agy-run's 4/5 through and keeps the worktree); `agy-run` already resumes itself when it rotates.
2. Tell the user which session stopped, then **watch the token file's mtime** (`stat -c %Y ~/.gemini/antigravity-cli/antigravity-oauth-token`, and `antigravity-oauth-token-unified` next to it on agy >= 1.6.1, where a fresh interactive login lands; never read either). It is rewritten on every login **and on automatic token refresh** (`token.expiry` = mtime + 1 h), so a changed mtime alone does not prove a re-login — confirm with step 3. Use Monitor with an until-loop on the mtime changing (or, if the mtime is already newer than the failed session's start, continue immediately). If `stat` fails, confirm with `agyr list` instead.
3. When it changes: confirm with `agyr list` (0 tokens) that the account is signed in and measures its own numbers; then resume only the failed session — sessions that already returned SUCCESS stay.
4. Resume: agy has `--continue`/`-c` (most recent conversation) and `--conversation <id>` (the id is in each log's first `{"event":"init",…}` line). Confirmed 2026-09-28 that a conversation survives an account switch:
   `agyr run --conversation <id> -p "Continue the task from where you stopped …" --add-dir … --model … --dangerously-skip-permissions --output-format stream-json > <task>-resume.jsonl`
   If resume errors, re-run the original prompt with a note that partial uncommitted edits may already exist in the worktree and must be finished/verified, not reverted. The worktree keeps agy's partial edits either way.
5. A running process does NOT pick up a new login (confirmed 2026-09-28): it keeps the old token and keeps retrying 429. After the user switches, `kill` those `agy -p` pids and resume each by conversation id (step 4).

## Quota model

Per-account **5-hour limit** + **weekly limit** (the `Gemini Models` group; `agy usage --json` on agy 1.6.1 lists its models as Gemini Neon / Carbon / Helium / Hydrogen and the Orchestrators, so `gemini-helium-high` counts against `Gemini Models`; the only other group is `Claude and GPT models`, there is no Argon group; checked 2026-12-21), visible in the interactive TUI's "Models & Quota" view, via `agy usage` (new in agy 1.5.22, 2026-12-02: shows the account's quota without starting an agent) and via `agy -p "/quota"` (both 0 tokens, `num_turns:0`; tab-separated `<group>\t<metric>\t<pct>\t<UTC reset>`, e.g. `Gemini Models\tFive Hour Limit Remaining\t74%\t2026-10-01T10:53:39Z`). Use `agyr list` for it (a plain `agy usage` / `agy -p /quota` reports the keyring's account, not the selected one). A Gemini group at 0% means that account cannot run Gemini until its reset time (`agyr list` then sets the cooldown itself and clears a stale cooldown when the measured quota is above 0). Why quota burns fast and how to spend less: `references/logs-and-costs.md`.

**`agy usage [--json]`** (verified 2026-12-04 on agy 1.5.24): the text output is the same tab-separated lines as `/quota`. `--json` (shorthand for `--output-format json`; `text`, `json` and `stream-json` are accepted) prints one JSON object: `.response` holds that same text, `.usage` is all zeros, and `.command.data.groups[].buckets[]` gives per limit `{id, name, window: "weekly"|"5h", remaining_fraction (0..1), reset_time}` plus each group's model list and a description. It takes about 1 s. Without a login it exits 1 with `Please sign in to view account usage`. An unused `Claude and GPT models` bucket reports `remaining_fraction` 1 and reset `1970-01-01T00:00:00Z`, meaning no scheduled reset, not a real date. Run it as `agyr run usage [--json]` so it reports the account `agyr` selected (keyring bypass, like every agy call here; a bare `agy usage` was not tested). `agyr list` and `agyr test` measure with `agy usage --json` (since 2026-12-04; before that `agy -p /quota --add-dir … --model … --output-format stream-json`, which gave the same text): no model, no `--add-dir`, no stream parsing, and no `/quota` argument for Windows Git Bash to rewrite as a path. Measured 2026-12-04: for one account it is only ~0.1–0.5 s faster than `/quota` out of ~4 s (agy start-up dominates); `agyr list` over 11 accounts took ~13 s instead of ~15.4 s (2 alternating runs each). One earlier run of the old command took 81 s with 2 accounts `measure failed` and did not repeat. So the gain is mostly simplicity plus a modest speed-up.
