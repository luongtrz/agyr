# Parallel agy runs (max 20 at a time)

Read this when the user wants several independent tasks done at once.

**Limit:** up to **20** concurrent agy runs (user rule 2026-10-12, raised from 12 and earlier from 6). The reason is that agy and `agy-task` run no tests, so parallel agy runs do not load the machine; the load comes from YOUR verification afterwards, so run those one at a time (a worktree at a time), never several suites at once. Count live runs before launching more, both implement (`agy-task`) and read-only (`agy-run`): `pgrep -fc '^bash .*agy-(task run --name|run --prompt)'`. Other sessions' runs on the host count too.

**Never drive the same task from two Pi sessions concurrently.** Before launching check `pgrep -af "agy -p"`; if another session is already driving the same task or worktree, stop and tell the user first.

**Rules**
- **One `bash` tool call per task (NEVER bundle into a wrapper script or `wait` loop):** emit each `agy-task run` or `agy-run` as its own separate `bash` tool call in the same turn (Pi executes tool calls in parallel by default when `toolExecution` is `"parallel"`). Omit `timeout` so long runs are not cut short. Never write a batch launcher (`launch.sh`, `queue.sh`, or `for pid in "${pids[@]}"; do wait "$pid"; done`) inside one `bash` command, and never detach with `&` + polling loops (`pi`'s `bash` tool waits on inherited stdio pipes and has no async wakeup event).
- **Implement tasks: one git worktree per run** — `agy-task run --name <task> --base <same-sha> …` creates and prepares it (setup + copied generated files from the repo config), so give each parallel run its own `--name` and the same `--base`. Never let two runs write the same worktree — even disjoint files collide in concurrent vitest/tsc runs and make the diff impossible to attribute.
- **Splitting a multi-part feature across parallel runs:** split by non-overlapping `--scope` paths (e.g. DB/repo layer, service layer, server adapter/handler) and pin the exact exported names, function signatures, types and sentinel errors that both sides rely on in every task file (the sibling's code does not exist in that worktree yet). For backend/Go-only tasks where `SETUP_CMDS` (e.g. `pnpm install` + `api:gen`) is unneeded, pass `--no-setup` to save time. Note that `COPY_FILES` in `agy-task` copies from the MAIN checkout: if your current branch is in a linked worktree with new routes not on the main checkout, copy `routeTree.gen.ts` from your branch worktree into the agy worktree before running `tsc`.
- Read-only review runs can share the main checkout (they must not write).
- Each parallel run burns its own quota; a 429 in one run doesn't stop the others — check every run's `result` event. All runs share one account pool (see `quota-auth.md`).
- If the tasks touch the same files heavily, run them sequentially in one worktree instead; parallelism pays only when the conflict surface is small.

**Integrate one worktree at a time:** once the batch of `bash` tool calls returns, review each worktree diff and run its targeted tests yourself one worktree at a time, then commit/integrate it before starting the next batch. Tasks touching the same files (validator + its test, same dialog) usually conflict at the ends of test files — resolve by keeping both sides, then re-run the full verify on the integrated branch before fast-forwarding the MR branch.

**More than 20 tasks:** run batches of at most 20 separate parallel `bash` tool calls, review/integrate them, then launch the next batch. Never use a `queue.sh` or `wait` loop.
