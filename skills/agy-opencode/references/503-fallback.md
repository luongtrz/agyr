# 503 "No capacity" and stalled runs: no model fallback (user rule, 2026-11-27)

Read this when a run ends with, or a running session keeps showing, `UNAVAILABLE (code 503): No capacity available for model gemini-4-hydrogen-high on the server`, or when a run stalls.

The only model is `gemini-4-hydrogen-high` (SKILL.md invariant 1). The old fallback to `gemini-3.8-flash-medium` and then `-low` (user rule 2026-10-13) no longer applies. Never relaunch on another model, whether another Hydrogen tier or Flash, unless the user explicitly asks.

**A single 503 that clears on its own:** just retry once after ~60 s.

**Sustained 503:** the session's result is that error, or `~/.gemini/antigravity-cli/log/cli-*.log` shows repeated 503 / `retrying in …` with no successful `streamGenerateContent` for ~5+ minutes. Then relaunch ONCE on the same model (steps below). If that fresh run fails the same way, **STOP**: tell the user which task is blocked by the 503 and since when, and wait for them. Do not retry in a loop, do not switch models, and do not fall back to doing the task yourself.

- 503 is Google-side capacity, not quota/auth: re-login or an account switch does not help.
- `agy-run` does not handle 503: it ends with exit 1 and the 503 in the log.
- Before the one relaunch: first check `grep -c '^{' <task>.jsonl` and `tail -1` to be sure `step_update` events are not still growing (`agy-run` stderr only logs account switches and looks idle during a normal run). Then kill the stuck run (`kill -KILL` the `agy-run` pid and its `agy -p` child, `pgrep -P <agy-run pid>`), check the worktree is still clean (or note partial edits in the new prompt), archive the old `.jsonl` by renaming it (do not delete), reuse the same prompt file unchanged, and relaunch through `agy-run … --model gemini-4-hydrogen-high` (never a bare `agy`).

**Stalled or erroring without a clean 503 (2026-10-01):** a session that sits under ~5 events after ~5 min, or a `result` of ERROR/500 with a clean worktree → kill it (`pgrep -P <agy-run pid>`), archive the jsonl, relaunch once on `gemini-4-hydrogen-high`. If it stalls again, stop and tell the user.
