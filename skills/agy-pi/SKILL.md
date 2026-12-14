---
name: agy
description: Delegate a well-scoped coding or read-only investigation task from Pi to the local `agy` CLI (a separate agent). Implement tasks go through `agy-task run` (worktree, setup, scope check, compact summary; it runs no tests); read-only exploration through `agy-run`. Use only for self-contained tasks with a mechanical way to verify the result; never for architecture decisions or ambiguous requirements. agy runs with --dangerously-skip-permissions, so implement tasks run only in a dedicated git worktree and every prompt carries the HARD RULES block (`agy-task` adds it). The Claude Code, Codex, and OpenCode skills are maintained separately as `agy`, `agy-codex`, and `agy-opencode`.
---

# Delegate work to agy from Pi

`agy` is a separate coding-agent CLI (`~/.local/bin/agy`). Launch it only through `agy-task` (implement) or `agy-run` (read-only). Paths like `references/…` are relative to this skill's base directory; **read a reference file only when its situation comes up** — they are kept out of this file on purpose to save context.

## Invariants

1. **Model: `gemini-4-hydrogen-high` only** (user rule 2026-11-27). Pass `--model gemini-4-hydrogen-high` explicitly on every agy call (`agy-task`, `agy-run`, resume, fallback commands), never omit it (`agy-run` defaults to `gemini-4-hydrogen-high` since 2026-11-27, but an explicit flag keeps every command self-describing). No other model, ever, unless the user explicitly asks: not the other Hydrogen tiers (`gemini-4-hydrogen-{low,medium,xhigh}`), not `gemini-3.8-flash-*`, not `gemini-4-argon-*`, Claude or GPT-OSS, not even for cross-checks or small tasks. There is no model fallback either: a sustained 503 means stop and tell the user, see `references/503-fallback.md`.
2. **Never a bare `agy -p`.** agy >= 1.2.14 reads its login from the OS keyring and ignores the token file that `agyr` swaps; `agy-run` neutralizes that and rotates accounts on 429. The user starts their own interactive agy with plain `agyr`, not `agy`.
3. **Never trust agy's exit code or report.** `agy-task` only checks scope and runs no tests (verify step removed 2026-10-08); you read the diff and run the tests yourself. agy has reported green while tsc was broken, a resumed run can echo an old 429, and a content-filter block (agy >= 1.4.5/1.5.0) finishes with `RESULT=OK`, exit 0, and `changed files: (none)` ("This request was blocked by Gemini's filters…"). Always check that the worktree diff is non-empty.
4. **Implement tasks only via `agy-task`** (it creates the worktree; never ask agy to `git worktree add`). Explore / bug-finding tasks target the main repo read-only via `agy-run --add-dir "$REPO"` (always pass `--add-dir`: without it agy silently writes into `~/.gemini/antigravity-cli/scratch/` and still reports success).
5. **One small task per session**, exact files/lines in the task file (quota burns with context size; `references/logs-and-costs.md`). At most **20 runs in parallel** (user rule 2026-10-12, raised from 12; `references/parallel.md`). Check `pgrep -fc '^bash .*agy-(task run --name|run --prompt)'` before launching more. **Launch each `agy-task` or `agy-run` as its own separate `bash` tool call with `background: true`** (via `pi-bg-bash`; omit `timeout` so long runs are not cut short) — never bundle multiple tasks into one shell loop, wrapper script (`launch.sh`), or `for pid in ...; wait` command (bundling hides per-task status from the user and delays completion notifications until the slowest task finishes). Do not sleep or poll `bash_output` while waiting — in interactive Pi sessions, `pi-bg-bash` wakes the agent automatically when tasks exit; if nothing else is independent, end your turn and wait. (In non-interactive `pi -p` / `--mode json`, collect with `bash_wait` before finishing because the session exits when the turn ends.)
6. **Task files and logs live in `<repo>/.agy-sessions/`** (gitignored), never `/tmp` or agy's scratch dir. Keep the logs, delete prompt files when done. For `agy-task`, use the compact summary (`<repo>/.agy-sessions/<task>.summary.txt`). For `agy-run`, filter the JSONL locally with `jq` and read only the final `result` event; never load the full `.jsonl` into Pi context unless debugging.
7. **Report reset times to the user in UTC+7.** Never read the contents of the oauth token file (only `stat -c %Y`).
8. **agy never runs tests** (user rule 2026-10-08: test runs lag the machine). No prompt may ask agy to run tests, builds, type-checks or linters, not even "one test file": the HARD RULES blocks and the `agy-task` prompt tail forbid it, so the task file must not contradict that (write acceptance criteria as observable code behavior, never "make `pnpm test` pass"). `agy-task` has no verify step either: Pi is the only one who runs tests, after agy has answered and the diff is read, one targeted command at a time (never several suites in parallel).
9. **Locked accounts:** `agyr lock <name>` marks an account that must never be used for agy tasks (its quota is shared with another product). `agy-run`/`agy-task` check this at start: if the active account is locked they rotate with `agyr next` first (exit 5 if every unlocked account is on cooldown) and every 429 rotation skips locked accounts too. Never `agyr use` a locked account before launching a task, never unlock one without the user asking, and do not use `agyr rotate`/`agyr cooldown` to get away from a locked account (that would put a cooldown on it); `agyr use $(agyr next)` is the way. `agyr test` (only when the user asks) deliberately tests locked accounts too, so it does spend their shared quota.

`--dangerously-skip-permissions` (passed by `agy-run`) is the user's choice (2026-09-25); safety comes from the worktree isolation, the HARD RULES block and the scope check. If user confirmation or an extension blocks that flag, tell the user instead of working around it.

## When to use / not

- **Use** when the task is small and self-contained enough for one prompt with no back-and-forth, and either mechanically verifiable (build/lint/test, diff mirrors an existing pattern) or a read-only investigation whose findings you can sanity-check; or when you want a real separate-process perspective.
- **Don't** for architecture/design decisions, security-sensitive code or nuanced judgment calls; anything you can't fully specify in one prompt (agy has zero context from this conversation); big multi-bug batches (split them); or when writing the task file takes the same research as doing it (then just do it). If you already found the exact line(s), edit directly.

## Workflow: implement task (`agy-task`)

1. **Plan, don't over-specify** (user rule 2026-09-25): goal, root cause / suspected area, relevant files, the pattern to mirror, acceptance criteria. Don't pre-trace every line or paste full code — trace the code afterwards during review.
2. **Write ONLY the task part** to `<repo>/.agy-sessions/<task>.task.txt`: Repo/stack, Task, Plan, Acceptance criteria, an ENVIRONMENT NOTE ("the env is prepared; on an env failure STOP: no pnpm install, no symlinks, no copying from outside"). Do not write the working directory, scope, HARD RULES or verify list: the script adds them. Never tell agy to run or "make pass" any test/build/lint (invariant 8).
3. **Run via `bash` with `background: true`** (**one separate `bash` tool call per task** — never a batch script or `wait` loop, and omit `timeout`) and wait for each automatic completion notification — don't poll `bash_output`:
   ```bash
   agy-task run --name <task> --task <repo>/.agy-sessions/<task>.task.txt \
     --scope '<pathspec>' [--scope …] [--base <ref>] --model gemini-4-hydrogen-high
   ```
   `--model` takes the FULL model id from invariant 1 (`gemini-4-hydrogen-high`). The short words `high` / `hydrogen` are not model names: agy rejects them at once with `error: invalid model selection (--model "high" …)`, `turns=0`, exit 1, the worktree stays clean, and the message is not a quota or login problem. Check the spelling of `--model` first when a run fails this way.
   `--base`: commit-ish the worktree branches from (default: `HEAD` of the current worktree). **When running from a linked worktree (e.g. an MR/feature worktree) whose branch differs from the main checkout, ALWAYS pass `--base <branch|sha>` explicitly** (e.g. `--base HEAD` or `--base $(git rev-parse --short HEAD)`). `agy-task` resolves git paths back to the repository's main checkout, so explicitly pinning `--base` ensures all parallel tasks branch from the exact target commit and prevents any risk of drifting to the main checkout's branch.
   Always give `--scope` (paths agy may change; a moved HEAD, i.e. an agy commit, is a violation too). Setup and file copies come from `<repo>/.agy-sessions/agy-task.conf` (any leftover `VERIFY`/`DEFAULT_VERIFY` there is ignored; `--verify*` flags no longer exist and fail with exit 2). `agy-task` runs NO tests: you run them afterwards (step 5); when Go tests hit a shared dev DB, use a targeted `cd backend && go test ./internal/foo/...`. stdout = a compact summary, also saved as `.agy-sessions/<task>.summary.txt`; progress goes to stderr. The user can watch with the live command in `references/logs-and-costs.md`.
   Pre-flight note: `agyr locked "$(agyr active)" && agyr use "$(agyr next)"` is optional because agy-run does it itself; it only matters when you need to know which account will be used.
4. **Read the exit code and the summary:**

   | exit | Meaning | Do |
   |---|---|---|
   | 0 | agy finished and scope is ok (`RESULT=OK`); NOTHING was tested | check `changed files` is non-empty (if `(none)` with a "blocked by Gemini's filters" report, reword neutrally without exploit/race phrasing and rerun with `--reuse-worktree --no-setup`). Note: if an earlier turn hit 429 and rotated accounts, the summary may show `agy: status=ERROR … - agy reported ERROR - check the diff before trusting it` while `RESULT=OK` because `agy` echoes the old quota error in `result` JSON; review (step 5) and run the tests yourself |
   | 8 | `RESULT=SCOPE_VIOLATION` | read the violation lines; send agy a corrected follow-up (see "Correction round" below), don't hand-fix |
   | 7 | setup failed (worktree kept) | fix the environment, rerun with `--reuse-worktree` (setup reruns) |
   | 2 | bad arguments, config, or worktree/branch conflict | fix the command |
   | 4 | login error / no active account | **STOP**, tell the user; `references/quota-auth.md` |
   | 5 | whole pool on cooldown | **STOP**, tell the user the earliest reset (UTC+7); `references/quota-auth.md` |
   | 1, 6 | other agy failure / too many account switches | first check `changed files:` and `agy report:` in the summary — if the edits and report are already complete (e.g. a stream timeout or interrupt echo at the very end), check scope/diff and run tests instead of redoing the task. Otherwise check the log for `invalid model selection` (wrong `--model` value, see step 3); a 503 → `references/503-fallback.md` (no switching to another model); other quota/auth errors → `references/quota-auth.md` |

   **A 429 on one account is NOT a stop, and the user does not switch accounts for it.** `agy-run` (and `agy-task`, which calls it) kills agy at once, puts that account on cooldown from its `Resets in`, switches to the next ready account and resumes the same conversation by itself. So do not tell the user "out of quota, switch accounts" for a 429 and do not wait for them. Stop only on exit 4 (login) or exit 5 (every account on cooldown: tell the user the earliest reset in UTC+7). Never retry in a loop or fall back to doing the task yourself on 4/5.

   **Correction round** (review or your tests found a problem in what agy wrote): continue the SAME agy conversation, since agy wrote that code and its tests and remembers why. Write a short new task file (what is wrong, file/line, what it should do; the code already in the worktree is agy's earlier work, fix it, don't redo it) and run `agy-task run --name <task> --resume --task <new-task-file> --scope '<pathspec>' --model gemini-4-hydrogen-high`. `--resume` takes the conversation id from the last `init` event of `.agy-sessions/<task>.jsonl` and implies `--reuse-worktree --no-setup`; it exits 2 if there is no log or id. Use `--reuse-worktree --no-setup` WITHOUT `--resume` (fresh conversation) only when the old conversation went the wrong way or has grown huge (quota burns with context size). Same rules as any run: agy runs no tests, you review the diff and test again afterwards.

   **Round limit:** at most 2 `--resume` rounds per task. Before declaring a run stuck, check `grep -c '^{' .agy-sessions/<task>.jsonl` and `tail -1` (stderr / `.err` only logs account switches and looks idle while `step_update` events are still growing). If the task still is not right after 2 rounds, or event count has stopped growing / produced no new file for ~10 min, stop it with `bash_kill` (and `kill -KILL` any surviving `agy-task`, `agy-run`, or `agy --conversation` pids; SIGTERM does not stop the child, exit 137 is then expected). Commit the reviewed good part on `agy/<task>` (the worktree branch, not the target branch) so nothing is lost, then start a fresh conversation on the same worktree with a narrow task file: `agy-task run --name <task> --reuse-worktree --no-setup --task <narrow-task-file> --scope '<pathspec>' --model gemini-4-hydrogen-high`. Put the exact facts agy kept searching for into that task file.
5. **Review** (tiered): mechanical change → summary + skim the diff + one targeted check; risky (auth, payment, migrations, concurrency) → read the full `git -C <repo>/.worktrees/agy-<task> diff` and run the key checks yourself. Nothing has been tested before this point (neither agy nor `agy-task` runs tests), so this is the only test run: targeted, run in the worktree, one command at a time. agy reads code accurately but misjudges cross-file consequences and over-rates severity. Mutation-checking agy's tests: never undo the mutation with `git checkout -- <file>` while agy's changes are uncommitted (it wipes them; happened 2026-09-29): copy the file to the scratchpad or commit first. Run `gofmt -l` on Go files agy touched.
6. **Integrate and clean up:** stage only in-scope files explicitly (never `git add -A`), commit on the worktree branch `agy/<task>` (only when the user asks), cherry-pick/ff to the target branch, then `agy-task rm <task> -f` (without `-f` it refuses after a cherry-pick: the commits are not reachable from HEAD). It keeps the logs/summary and appends nothing else; `.agy-sessions/usage.tsv` accumulates tokens and seconds per task.

If `agy-task` is unavailable or too rigid: `references/manual-worktree.md`.

## Workflow: explore / bug-finding task (read-only, `agy-run`)

Write the task part to `.agy-sessions/<task>.task.txt` (say which verify commands were already run and point at exact files), append the read-only HARD RULES, launch via `bash` with `background: true`, then after completion inspect only the final `result` event and confirm the repo is untouched (pre-flight note: `agyr locked "$(agyr active)" && agyr use "$(agyr next)"` is optional because agy-run does it itself; it only matters when you need to know which account will be used):
```bash
{ cat "$REPO/.agy-sessions/<task>.task.txt"; echo; \
  sed "s#<ABS_PATH>#$REPO#g" "${AGY_SKILL_DIR:-$HOME/.pi/agent/skills/agy}/references/hard-rules-explore.txt"; } > "$REPO/.agy-sessions/<task>.txt"
agy-run --prompt "$REPO/.agy-sessions/<task>.txt" --add-dir "$REPO" --log "$REPO/.agy-sessions/<task>.jsonl" --model gemini-4-hydrogen-high   # bash with background: true
```
Once the completion notification arrives, filter the JSONL locally and read only the final `result` event, then verify the working tree is clean:
```bash
grep '^{' "$REPO/.agy-sessions/<task>.jsonl" | jq -cs '[.[] | select(.event=="result")] | last | if . == null then error("no result event") else .result | {status,response,finished_reason,error,num_turns,usage} end'
git -C "$REPO" status --short                                        # must still be clean
```
`agy-run` exit codes are the same as above (0 ok, 1, 2, 4, 5, 6); a missing `result` event requires diagnosis and is not success. Check findings against the code before reporting them; delete the prompt files afterwards.

## References (read on demand)

- `references/quota-auth.md` — exit 4/5/6, 429, login, account pool (`agyr`), keyring trap, stale-429, auto-continue after a re-login
- `references/503-fallback.md` — sustained 503 / stalled runs: no model fallback, retry rules, when to stop and tell the user
- `references/parallel.md` — running several tasks at once, integration, queueing many tasks
- `references/logs-and-costs.md` — stream-json events, jq commands, the `--add-dir` trap, why quota burns, smoke test
- `references/manual-worktree.md` — the manual implement workflow `agy-task` automates
- `references/hard-rules-explore.txt` — HARD RULES block for read-only tasks (`<ABS_PATH>` placeholder); the implement block is `~/tools/agy-acct/templates/hard-rules.txt`
