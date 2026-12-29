# agyr: full reference

Overview and quick install: [README](../README.md).

Rotate between multiple Google accounts for `agy` (Antigravity CLI) when an account runs out of quota (429), and view the real quota of each account.

Works exclusively with the official `agy` binary by swapping authentication credentials back and forth between saved slots (`~/.gemini/antigravity-cli/accounts/`). Both Linux and Windows are supported as first-class platforms. No proxy is used, and it never reads or prints token contents.

> Disclaimer: Google has previously restricted accounts that used third-party proxies or tools to harvest Antigravity quota. Swapping credentials behaves the same as manually signing in to another account, but comes with no zero-risk guarantee. Use in moderation.

Provides three commands in `bin/`:

- `agyr`: manage slots, inspect quota, switch accounts. This is the command you run directly.
- `agy-run`: run a headless agy task and automatically switch accounts on quota exhaustion. Primarily called by an AI orchestrator via the `agy` skill; see [agy-run](#agy-run-for-ai-agents).
- `agy-task`: run an end-to-end implement task in a dedicated git worktree, check scope, and clean up; see [agy-task](#agy-task-for-ai-agents).

## Installation

If you are an AI agent asked to install this repository on a machine, read [AGENT.MCP.md](../AGENT.MCP.md) for the step-by-step instructions and hard rules (never log in, never save/modify slots, never read token files).

Requires `bash`, `git`, and `jq`.
- **Linux:** `timeout` (coreutils) and `setsid` (util-linux) are used when available, though not required.
- **Windows (Git Bash / MSYS):** `jq` (e.g. `winget install jqlang.jq`), PowerShell (`powershell.exe` on PATH), `cygpath`, and `taskkill` (included with Git for Windows).

```bash
# Unified auto-detect installer (recommended):
bash install.sh

# Or invoke the specific platform installer directly:
bash platforms/linux/install.sh        # Linux: creates symlinks in ~/.local/bin
bash platforms/windows/install.sh      # Windows: creates Git Bash + .cmd wrappers in ~/.local/bin
```

The install scripts only create symlinks or wrappers; they never sign in or read token files. After installation, `agyr help` should work and `bash test/run.sh` should pass with `0 fail` (1350+ checks) without needing any login. For installing the `agy` skill and orchestrator rules, see [docs/agent-setup.md](agent-setup.md).

### Repository layout

- `bin/`: the three entry-point commands (`agyr`, `agy-run`, `agy-task`), free of platform-specific code. `bin/agyr` resolves its real location with `readlink -f` before sourcing `../lib/agyr/`, so installed symlinks and Windows wrappers work from any current directory.
- `auto5h/`: event-driven 5-hour renewal hook (`acct-reset-hook` and `README.md`) invoked by `agyr auto5h`.
- `lib/agyr/`: sourced Bash modules: `common.sh` (state/time helpers), `login.sh` (live login and locks), `accounts.sh` (account commands), `rotation.sh` (`next`/`rotate` and ordering), `quota.sh` (measurement), `table.sh` (terminal formatting), `list.sh` (list/run), `test.sh` (test workflow/table), and `help.sh` (usage/help text).
- `install.sh`: unified root installer (auto-detects OS via `uname -s`).
- `platforms/linux/`: `platform.sh` (Linux invocation layer: keyring bypass, `setsid`) and `install.sh` (symlink installer).
- `platforms/windows/`: `platform.sh` (Git Bash: path conversion, `taskkill`, argument conversion guard), `cred.sh` and `cred.ps1` (read/write Credential Manager entries), `inspect-cred.ps1` (metadata diagnostics), and `install.sh` (writes bash and `.cmd` wrappers).
- `skills/agy/`: the `agy` skill (`SKILL.md` and `references/`) for Claude Code, Antigravity, and Gemini CLI.
- `templates/`: runtime templates used by `agy-task` (`hard-rules.txt`, `agy-task.conf.example`).
- `docs/`: technical reference (`reference.md`) and orchestrator setup guide (`agent-setup.md`).
- `test/`: modular test suite (`run.sh` runner, `sections/*.sh` platform-independent core sections run in parallel, `linux.sh` Linux suite, `windows.sh` Windows suite, and fake helpers `fake-agy`, `fake-agy-run`, `fake-cred`).

## How it works & platform backends

`agyr` automatically selects the appropriate backend for the operating system (`agyr backend`): `file` on Linux and `wincred` on Windows. You can override the backend with `AGYR_BACKEND=file|wincred`.

### Linux backend (`file`)

- **Token storage:** Credentials are stored as JSON in `~/.gemini/antigravity-cli/antigravity-oauth-token` (or, for interactive logins on `agy` >= 1.6.1, `~/.gemini/antigravity-cli/antigravity-oauth-token-unified`). When both files exist, `agyr` reads whichever was modified most recently (preferring the old name on equal mtimes); which file `agy` reads depends on the marker `antigravity-oauth-token-unified-session`: once it exists (after the first interactive login on `agy` >= 1.6.1) `agy`, interactive and headless alike, reads ONLY the unified file and ignores the old name; without the marker it reads only the old name. So `agyr use` writes the selected slot to both files (slot content works under either name).
- **Keyring bypass:** Starting with version **1.2.14**, `agy` stores its login in the **GNOME keyring** (`libsecret` over D-Bus; item `Password for 'antigravity' on 'gemini'`) and **ignores the token file** whenever the keyring is reachable. As a result, swapping the token file would have no effect if the keyring is reachable. `agyr` and `agy-run` hide the keyring by running `agy` with an unreachable D-Bus session bus address (`DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent`), forcing `agy` to fall back to the token file in its `HOME`. When running `agy` interactively, always run `agyr` (or `agyr -c`, `agyr -p "..."`) rather than bare `agy`.
- **Parallel quota measurement:** `agyr list` runs quota probes for all accounts in parallel (~10–20 seconds total). Each probe runs in a temporary `HOME` directory with a copy of the slot's token, so it never touches the live token file and never disturbs an open `agy` or a running `agy-run`. Probes are detached via `setsid` with `/dev/null` stdin so parallel processes do not contend on terminal modes.
- **Process control:** Headless tasks run in their own process group via `setsid`, allowing `agy-run` to cleanly kill the entire group.

### Windows backend (`wincred`)

- **Token storage:** On Windows, `agy` stores its login in a **single Windows Credential Manager entry** (target `gemini:antigravity`, generic type, containing JSON identical to the Linux token file).
- **Credential swapping:** Because Windows Credential Manager cannot be redirected per-process, `agyr use` backs up the active login to `accounts/.last-token.bak`, then writes the slot over the Credential Manager entry using `platforms/windows/cred.sh` + `cred.ps1`. Afterwards, a bare `agy`, `agyr`, and `.cmd` wrappers behave identically (no D-Bus bypass needed on Windows).
- **Sequential quota measurement:** Because Credential Manager is a single global store and each read/write invokes PowerShell (~1 s), `agyr list` measures accounts sequentially: it swaps each slot in, runs `agy usage --json`, saves back the refreshed token, and restores the original active login when finished (or on Ctrl+C/error).
- **Wrappers for Git Bash, PowerShell, and CMD:** `platforms/windows/install.sh` writes both bash scripts (`$BIN_DIR/<name>`) and Windows `.cmd` batch wrappers (`$BIN_DIR/<name>.cmd`), allowing `agyr`, `agy-run`, and `agy-task` to be invoked directly from Git Bash, Windows PowerShell, and CMD.
- **Git Bash argument conversion:** Git Bash rewrites POSIX-like arguments into Windows file paths by default (e.g. turning a prompt starting with `/` into a Windows path). `platforms/windows/platform.sh` sets `MSYS2_ARG_CONV_EXCL='*'` for `agy-run` so arguments are preserved. Paths handed to `agy` use forward-slash Windows paths via `cygpath -m`.
- **Process tree termination:** Process groups do not exist in Git Bash, so `platforms/windows/platform.sh` reaps the native Windows process tree using `taskkill //T //F //PID <winpid>`.
- **Helpers:** Windows-specific helpers live in `platforms/windows/`: `cred.sh` + `cred.ps1` (read/write/delete the Credential Manager entry without ever printing secrets) and `inspect-cred.ps1` (prints entry metadata only, for diagnostics). Override the target name with `AGY_CRED_TARGET`.

### Cross-platform locking & slot safety

- **Cross-platform lock (`accounts/.swap.lock`):** Serializes all login swaps, slot writes, and `state.json` updates across both `file` and `wincred` backends using atomic exclusive file creation (`set -o noclobber`). This prevents concurrent `agy-run` or `agyr list` operations from clobbering credentials.
- **Atomic file writes:** Token files, slots, backups, and `state.json` are written to temporary files in the same directory and renamed into place atomically.
- **Slot naming:** Slot names may contain only ASCII letters, digits, `-`, and `_` (e.g. `acct1`, `work`). No spaces, dots, `@`, or `/`.
- **File permissions:** On Linux, permissions are managed via `umask 077` and `chmod 600`/`700`. On Windows, slots are protected by NTFS user profile ACLs.

## One-time setup

For each account, sign in with `agyr` and save the slot. This must be done interactively in a browser. **Do not use agy's built-in logout** (which may revoke the token on Google's side); instead run `agyr forget` (clears the local login while preserving saved slots):

```bash
agyr                            # sign in to account 1 in browser, then quit agy
agyr save acct1                 # save active login as a slot
agyr forget                     # clear active login locally
agyr                            # sign in to account 2, then quit
agyr save acct2
agyr forget
agyr                            # sign in to account 3, then quit
agyr save acct3
agyr use acct1                  # select daily active account
agyr list                       # verify all slots are alive and report quota
```

- On Linux, `agyr forget` deletes the local token file (`~/.gemini/antigravity-cli/antigravity-oauth-token`, and `antigravity-oauth-token-unified` if present).
- On Windows, `agyr forget` removes the Credential Manager entry `gemini:antigravity`.
- On both platforms, `agyr forget` refuses (exit 1, removing nothing) when the active login has not been saved to a slot yet, preventing accidental loss; pass `-f` to force discarding it (a backup remains in `accounts/.last-token.bak` until the next `use` or `forget`).
- After any manual sign-in, run `agyr save <name>`. If you forget, `agyr list` warns that the active token matches no slot, and `agyr use` will not overwrite any slot with it.

## Commands

```bash
agyr list                     # measure real quota of all accounts and print table (* = selected account)
agyr list -c                  # print cached numbers without calling agy (fast)
agyr list -w                  # show Gemini and Claude/GPT quotas, adapting to terminal width
agyr list --claude            # show Claude/GPT quota in the standard layout if it fits
agyr use <name>               # switch account
agyr rotate                   # interactive agy ran out of quota: cool down current account + switch to the ready account with the best weekly pace
agyr cooldown <name> 4h13m    # mark an account on cooldown manually (also accepts "… Resets in 4h13m27s")
agyr clear <name>             # clear an account's cooldown
agyr lock <name>              # exclude account from automatic rotation (agyr next / agy-run)
agyr unlock <name>            # re-enable automatic rotation for account
agyr locked [<name>]          # query locked accounts (list all, or exit 0 if <name> is locked)
agyr next [-v]                # ready account with the best weekly pace (exit 3 if whole pool is on cooldown or locked); -v explains why on stderr, --best may keep the one in use
agyr active                   # print active account name
agyr save <name>              # save current token as a slot
agyr rename <old> <new>       # rename a slot (login, cooldown, and quota snapshot move with it); refuses if <new> exists
agyr del <name>               # permanently delete slot <name> (alias: rm; removes token, state, and active login if matching)
agyr swapui <n1> <n2>         # swap UI display order of two accounts in agyr list without affecting agyr next rotation
agyr swapui --reset           # restore default weekly reset display order in agyr list
agyr sort [--lock]            # sort agyr list by weekly reset ascending (--lock: unlocked first, locked below)
agyr test [-w] [name...]      # send "Hi" to every account to start its 5-hour window (spends real quota; see below)
agyr auto5h [action]          # enable/manage automatic 5h renewal hook (on|off|status|run|schedule|uninstall; Linux)
agyr forget                   # drop current local login to sign in to another account; refuses if unsaved (-f to force)
agyr                          # start agy with the selected account (replaces bare `agy`); agyr -c, agyr -p "..." also work
agyr run [agy args]           # identical to `agyr [agy args]`; use when the first arg is a word, e.g. `agyr run models`
agyr help [command]           # overview, or detailed help for one command (`agyr <command> --help` also works)
```

## When interactive agy runs out of quota

Exit `agy` (a running process keeps its old token in memory), then run:

```bash
agyr rotate        # cool down current account (reads "Resets in …" from agy log) + switch to the ready account with the best weekly pace
agyr -c            # reopen with the new account and continue the last conversation
```

`rotate [duration]` accepts a manual duration (e.g. `rotate 4h13m`) if the log has no quota error within the last hour (defaults to `5h`). If the entire pool is on cooldown, it exits with code `3` without changing the token.

## `agyr list`: inspecting quota

```
  ACCOUNT        GEMINI 5H                   GEMINI WEEK                 STATUS
  acct1            1%  01/10/2026 04:02 PM    67%  07/10/2026 09:24 AM   low
  acct2            1%  01/10/2026 03:03 PM    75%  07/10/2026 11:46 AM   low
* work            46%  01/10/2026 05:53 PM    74%  07/10/2026 02:02 PM   ready
  acct3          100%  01/10/2026 07:14 PM   100%  08/10/2026 02:02 PM   ready
Measured at 01/10/2026 02:58 PM   (* = selected account)
```

`agyr list` runs `agy usage --json` (0 tokens, no model call; requires `agy` 1.5.22 or newer — older `agy` has no `usage` command and every account would show `measure failed`) for **every account in parallel** (~10–20 seconds total) and caches the result. Each probe runs in a temporary `HOME` directory with a copy of the slot's token, so **it never touches the live token file** and never disturbs an open `agy` or a running `agy-run`. Each probe is detached from the terminal (`setsid`, `/dev/null` stdin) so parallel `agy` processes do not race on terminal mode settings.

- **Row order:** sorted by weekly reset time, soonest first (so quota about to renew is used first). Unmeasured or failed accounts appear last; ties break by name.
- **`TOTAL` row & pace lines:** shown at the bottom of the table across all measured accounts (including locked `!!` accounts), summing remaining quota over combined capacity (e.g. `850%/1000% (15% used)` across 10 accounts) and evaluating in `STATUS` plus `Pace 5H` / `Pace WK` lines below whether the current burn rate finishes before reset (`runs out in ...`) or leaves spare `%` at reset (`won't finish before reset`).
- **`*` marker:** marks the slot whose `refresh_token` matches the live token file, rather than relying on stored state. If you sign in manually to an unsaved account, the table warns that the active login matches no slot and omits `*`.
- **`!!` marker:** a locked account (`agyr lock`) shows `!!` in the same marker column as `*` (`*!!` when the selected account is the locked one), then its name; the column is only as wide as the markers and the longest name need, and the note under the table then reads `(* = selected account, !! = locked account, do not use this)`. Its status column is unchanged.
- **Colors** (terminal only): remaining percentage is **green** above 40%, **yellow** from 11% to 40%, **red** at 10% or below. Status column: `ready` green; `not measured` and `stale` yellow; `low`, `cooldown`, and `measure failed` red. Disable with `NO_COLOR=1` or `AGYR_COLOR=never`; force with `AGYR_COLOR=always`.
- **Automatic cooldown sync:** measuring `0%` sets a cooldown until the reported reset time; measuring `>0%` clears any stale cooldown.
- **Status values:** `ready`; `low` (≤10%); `weekly limit reached, 1h36m left` (when the weekly limit is exhausted, `agy` reports the 5-hour limit as `disabled` with no reset time, shown as `off` in the `GEMINI 5H` column, and sets a cooldown until the weekly reset); `cooldown, 15m left`; `not measured`; `stale, past reset time` (with `-c` only); `measure failed` (expired/revoked token or `agy` error; exits with code `1`).
- **Responsive tiers:** When rendered on a terminal (or under `AGYR_RESPONSIVE=1`), the layout adapts progressively to fit the terminal width without wrapping:
  - **Full table:** The `STATUS` column shrinks (min 16 characters). Columns requested with `--claude` alone are hidden if width is constrained.
  - **Compact table:** When narrower than the full table minimum, quota cells render compactly (`% dd/mm HH:MM`, 24-hour time without year) and `STATUS` shrinks further (down to 8–10 characters); long account names truncate with an ellipsis (`…`).
  - **Vertical blocks:** When even the compact table cannot fit, switches to one aligned block per account with quota reset lines, keeping marker gutter and status intact.
  - Printed lines never exceed the terminal width for any width ≥ 30 (hard-truncated below 30).
- **Wide mode (`-w`, `--wide`):** Shows Gemini and the shared Claude/GPT limits reported by `agy usage --json`. When terminal width is known, it adapts from the full table to compact cells or vertical blocks while retaining those limits. When terminal width is unknown, it renders at full width. Use `list -w` once to refresh older cached snapshots with Claude/GPT quota.

## `agyr test`: sending "Hi" to each account

```
$ agyr test
Sending "Hi" to 3 account(s): one real request each, so it uses a little quota...
  ACCOUNT        HI                                             GEMINI 5H    RESETS
  acct3          ok in 11s: "Hello! How can I help yo"          16%>16%      05/10/2026 04:49 PM
  work           ok in 9s: "Hello! How can I help yo"           100%>99%     05/10/2026 07:31 PM (was 07:04 PM)
  acct1          skipped (cooldown, 45m left)
Measured at 05/10/2026 02:19 PM   (GEMINI 5H = before>after; RESETS = end of the account's current 5-hour window; "(was ...)" = it moved because of the Hi)
```

Each account has its quota measured (0 tokens), receives one `agy -p Hi` request (`--model gemini-4-hydrogen-low`, the lowest-effort variant of Hydrogen, which shares the Gemini Models quota with the Helium model agy tasks use), and is measured again. The table shows the response or error, the 5-hour quota before and after, and the reset time with `(was ...)` if the request shifted the reset window. Quota-only Argon columns appear for accounts that still report those limits.

- **Spends real quota:** one request per tested account by default and two with `-w`.
- **Purpose:** trigger the 5-hour countdown window across accounts simultaneously. Note that the hypothesis "the 5-hour window starts on the first request" is unverified in official documentation; check whether `RESETS` prints `(was ...)` on a 100% account to see if the window moved.
- A locked account (`agyr lock`) is marked `!!` in the first column, like in `agyr list` (the note under the table then adds `!! = locked account, do not use this`). The ACCOUNT column is only as wide as the markers and the longest name need.
- **Responsive tiers:** When rendered on a terminal (or under `AGYR_RESPONSIVE=1`), the layout adapts progressively to fit the terminal width without wrapping:
  - **Full table:** The `HI` and `RESETS` columns shrink (min 18 characters each). Optional Claude and Argon columns are hidden if width is constrained.
  - **Compact table:** When narrower than the full table minimum, `RESETS` cells render compactly (`dd/mm HH:MM`, 24-hour time without year, with an optional `*` or `(was HH:MM)` if the window moved), `HI` text truncates with an ellipsis (preserving `ok in <N>s`), and long account names truncate with an ellipsis (`…`).
  - **Vertical blocks:** When even the compact table cannot fit, switches to one aligned block per account with `HI`, `GEMINI 5H`, and optional Argon/Claude lines.
  - Printed lines never exceed the terminal width for any width ≥ 30 (hard-truncated below 30).
- **Wide mode (`-w`, `--wide`):** Also sends "Hi" on `claude-sonnet-5-5-low` and shows the Claude result, `CLAUDE 5H`, and `CLAUDE RESETS`. When terminal width is known, it adapts across the same progressive tiers (full table → compact cells → vertical blocks) without hiding columns. When terminal width is unknown, it renders at full width.
- Without arguments, accounts on cooldown are skipped. Named accounts (`agyr test acct1 work`) are always tested. A locked account (`agyr lock`) is tested like any other, with or without names and with `-w`: the lock only keeps automatic rotation (`next`, `rotate`, `agy-run`) away from it.
- Never touches the active login. Timed out after `AGYR_TEST_TIMEOUT` seconds (default 120).
- Exit code: `0` if every tested account answered, `1` otherwise.

## `agyr auto5h`: automatic 5-hour window renewal (Linux)

```bash
agyr auto5h              # enable (default): install ~/.local/bin/acct-reset-hook & systemd --user units, arm timer
agyr auto5h status       # show live timer, unit states, per-account schedule, and recent log lines
agyr auto5h run --dry-run
agyr auto5h schedule     # recompute timer manually
agyr auto5h off          # stop and disable all auto5h units
agyr auto5h uninstall    # disable and remove units, config, and ~/.local/bin/acct-reset-hook (keeps logs)
```

`auto5h/acct-reset-hook` is an event-driven hook shared with `codexr` (no 60s polling):

- Reads reset timestamps from `agyr` (`$AGY_HOME/accounts/state.json`) and `codexr` (`$CODEX_HOME/accounts/state.json`) and schedules a one-shot `acct-reset-hook.timer` `90s` (`ACCT_HOOK_GRACE`) after the next reset (`Persistent=true` catches up after sleep/reboot).
- Clusters slots due within `5 minutes` (`ACCT_HOOK_BATCH_CLUSTER=300`) of the earliest due slot into one run.
- Watches both `state.json` files via `acct-reset-hook-watch.path` (`PathChanged=`) and reconciles on user-manager start via `acct-reset-hook-startup.service` (`default.target`), blocking on `hook.lock` so events during a run are never dropped.
- Refreshes quota via `list` (0 tokens) first, skips active `< 100%` windows, cooldowns, and exhausted weekly windows, then runs `agyr test` (Gemini only, never `-w`, including locked accounts) and `codexr test` inside file-backed output capture and a transient `systemd-run --user --scope` when available.
- Treats `100%` with a reset that is only "measured + 5h" as due at once, so a `list` right after a reset does not postpone the test by 5 hours; after the refresh, an unchanged reset means the window already runs (no test), a moved one means it is idle (test).
- Requires a fresh post-test quota snapshot strictly after the pre-test `list` timestamp before marking a window started; applies exponential backoff (`15m → 4h` on failure, `30m → 4h` on non-advancing reset or still-exhausted weekly limit) and schedules a delayed retry if rearming the timer fails.
- Writes paths to `~/.config/acct-reset-hook/paths.json` (preserving the other tool's entry) and logs to `~/.local/state/acct-reset-hook/hook.log`.
- Requires Linux `systemd --user` and `python3` (Windows is unsupported). Override wrapper paths with `ACCT_HOOK_AGYR_BIN` / `ACCT_HOOK_CODEXR_BIN` (not `AGY_BIN` / `CODEXR_BIN`). See [auto5h/README.md](../auto5h/README.md).

## Deleting an account slot (`agyr del`, alias `rm`)

```bash
agyr del <name>        # permanently delete a saved slot (alias: agyr rm <name>)
```

Permanently removes:
- The saved slot token file (`~/.gemini/antigravity-cli/accounts/<name>.token`).
- Cooldown and quota records for `<name>` in `accounts/state.json`.
- The live login (and `accounts/.last-token.bak`) if the active account matches `<name>`, clearing `state.json`'s active entry.

Refuses (exit 1) if `<name>` is invalid or the slot does not exist.

## Locking an account slot (`agyr lock`, `agyr unlock`, `agyr locked`)

```bash
agyr lock <name>          # exclude slot from automatic rotation
agyr unlock <name>        # re-enable automatic rotation for slot
agyr locked [<name>]      # query locked slots without taking locks or writing state
```

When an account's quota is shared with another tool or product, locking it ensures it will never be chosen by automatic rotation (`agyr next`, `agyr rotate`, and `agy-run`). If `agy-run` starts while the active account is locked, it automatically rotates to a ready account first before running agy. A locked account remains usable by hand (`agyr use <name>`), and `agyr list` continues to measure and display its quota.

## Customizing display order (`agyr swapui`, `agyr sort`)

```bash
agyr swapui <name1> <name2>    # swap UI display positions of two accounts in agyr list
agyr swapui --reset            # reset display order to default (weekly limit reset order)
agyr sort                      # sort agyr list by weekly reset time ascending (clears swapui order)
agyr sort --lock               # sort agyr list with unlocked accounts first, locked below (by weekly reset ascending)
```

Customizes the row order in `agyr list` without affecting account rotation (`agyr next`). Rotation follows the weekly pace (see `agyr next` below) regardless of UI ordering. With `agyr sort --lock`, newly locked, unlocked, or added accounts stay grouped with unlocked accounts on top and locked accounts at the bottom, each sorted by weekly reset time ascending.

## Time zone

All displayed timestamps default to **UTC+7** in `dd/mm/yyyy hh:mm AM|PM` format (e.g. `01/10/2026 07:14 PM`), regardless of the host's locale or time zone. Override with `AGY_TZ` (e.g. `AGY_TZ=UTC`; in POSIX TZ syntax `UTC-7` means UTC+7, which is the default).

The same zone is used to read the timestamps of `agy`'s own log lines (which carry no zone) when `agyr rotate` looks for the last quota error. On a machine outside UTC+7, set `AGY_TZ` to the local zone (for example in `~/.bashrc`); otherwise `agyr rotate` misreads when the error happened: it either ignores it as older than one hour (and falls back to the default 5-hour cooldown) or sets a cooldown that is too long by the difference.

## `agy-run` (for AI agents)

`agy-run` runs a headless `agy` task with `--dangerously-skip-permissions --output-format stream-json`. As soon as the log shows `Individual quota reached`, it kills `agy` immediately (without waiting for backoff retries), sets a cooldown from `Resets in …`, switches to the next ready account, and resumes the same conversation via `--conversation <id>`.

To continue an existing conversation from the first attempt, pass `--conversation ID`: the first attempt runs `agy --conversation ID -p ...`, and any subsequent quota rotation continues resuming that same conversation.

**Account selection (`agyr next`):** among ready accounts (not on cooldown and not locked), picks the one with the **best weekly pace**: weekly % left ÷ time left until the weekly reset (at least 5 hours).

- **Why:** a full 5-hour window costs roughly a quarter of an account's week (about 27% in six measured pairs, 2026-12). Using up one account after the other leaves fewer and fewer accounts with a 5-hour window to work in. With equal reset times the pace rule uses the accounts evenly; with different reset times, quota that is about to expire still goes first. The total quota does not change.
- **Order:** normal accounts, then accounts that are almost empty (5-hour ≤ 10% or weekly ≤ 3%, a task would stop halfway), then accounts without numbers or whose automatic measurement just failed. Ties break by name. A limit whose reset time has passed since the measurement counts as full.
- **Fresh numbers:** `next`, `rotate` and `agy-run` first measure the ready accounts whose numbers are older than 15 minutes (`AGYR_MAX_AGE`; 0 tokens, about 10 s). Parallel runs share one measurement. Failures and a hanging `agy` (45 s) never block the choice. File backend only: on Windows a measurement swaps the shared login, so run `agyr list` yourself.
- **Account in use:** `next` returns it only if no other account is ready. `next --best` keeps it unless another one's pace is at least 20% better.

**Choice before every run:** `agy-run` applies the `--best` rule before it starts agy, not only after a 429, so it can switch away from the account you selected with `agyr use`. `AGY_RUN_REPICK=0` keeps the account in use as long as it is ready. After a 429, a run joins the account another run has already switched to if that one is still a good choice.

The prompt file is handed to `agy` as one command-line argument (`-p`), which the OS caps (Linux: 128 KiB per argument; Windows: 32767 characters for the whole command line). `agy-run` therefore refuses a prompt file over 129024 bytes on Linux or 30000 bytes on Windows with exit `2`, before touching any account; override with `AGY_RUN_MAX_PROMPT_BYTES`. Put large context in a file under `--add-dir` and have the prompt tell `agy` to read it.

Exit codes: `0` done, `1` other `agy` failure, `2` bad arguments (including an option without its value, or a prompt file over the size limit), `4` login error or no active account, `5` whole pool out of quota, `6` exceeded `AGY_RUN_MAX_SWITCH` (default 10) switches.

### Parallel runs and slot safety

Multiple `agy-run` processes can run in parallel while sharing a single live token file:

- **Single private snapshot per operation:** `use`, `forget`, and `list` take one private snapshot of the active login and make all identity checks and write-backs from that snapshot, preventing a concurrent switch from writing one account's token into another account's slot.
- **Cross-platform lock (`accounts/.swap.lock`):** serializes all login swaps, slot writes, and `state.json` updates across both `file` and `wincred` backends using atomic exclusive file creation (`set -o noclobber`).
- **Atomic file writes:** token files, slots, backups, and `state.json` are written to temporary files in the same directory and renamed into place.
- **Identity-checked measurement write-back:** `agyr list` only writes a refreshed token back to a slot if its `refresh_token` still belongs to that same account.

- **No switch while a run is starting (`accounts/.starting.<pid>`):** `agy` reads the login file once, about a second after it starts, and refreshes its token in memory afterwards. `agy-run` therefore chooses its account and leaves a marker in one locked step (`agyr claim`, internal) and removes the marker when the `init` event appears (30 s at most). While another run's marker exists, a starting run stays on the account in use if that is ready, and otherwise waits up to 20 s before switching.

Remaining limitation: `agyr use`, `agyr rotate` or a manual login typed in that same second is not held back by the marker, so that run may use another account than it reports, and a later cooldown may be recorded against the wrong account until the next `agyr list`.

## `agy-task` (for AI agents)

`agy-task` is a deterministic wrapper that runs a **single delegated implement task end to end** without any LLM in the wrapper: it creates an isolated git worktree, runs setup commands, invokes `agy-run`, checks scope and forbidden files, and writes a compact summary. It runs no tests itself; the reviewing agent verifies the diff and runs targeted tests afterwards. For read-only exploration, call `agy-run` directly against the main checkout.

### Typical workflow

1. Write the task specification to a file (e.g. `.agy-sessions/x.task.txt`).
2. Run `agy-task run --name x --task .agy-sessions/x.task.txt --scope 'paths' --model gemini-helium-high` in the background.
3. Read `.agy-sessions/x.summary.txt` and inspect `git diff` in `.worktrees/agy-x`.
4. For a correction round: write a follow-up task file and run `agy-task run --name x --resume --task fix.txt --scope 'paths' --model gemini-helium-high` (resumes the same conversation from the last `init` event in `.agy-sessions/x.jsonl` and implies `--reuse-worktree --no-setup`).
5. Commit verified changes and integrate into the target branch.
6. Clean up with `agy-task rm x -f`.

### Configuration file

`agy-task` sources `<repo>/.agy-sessions/agy-task.conf` (or `$AGY_TASK_CONF`) as a trusted bash file defining:

- `SETUP_CMDS`: array of bash commands executed in order inside the new worktree before `agy` starts.
- `COPY_FILES`: array of repo-relative file/directory paths copied from the main checkout into the worktree after `SETUP_CMDS`.

See [templates/agy-task.conf.example](../templates/agy-task.conf.example).

### `run` options

| Option | Meaning |
|---|---|
| `--name NAME` | Task name (`[a-z0-9-]+`, required). Creates worktree `<repo>/.worktrees/agy-NAME`, branch `agy/NAME`, and session files `<repo>/.agy-sessions/NAME.*`. |
| `--task FILE` | File containing only the task body of the prompt (required). |
| `--repo DIR` | Main checkout (default: current directory; resolves linked worktrees back to the main checkout). |
| `--base REF` | Commit-ish for the new branch (default: `HEAD`). |
| `--scope PATHSPEC` | Repeatable pathspec of files `agy` is allowed to modify (relative to worktree root). |
| `--allow-path PATH` | Repeatable override allowing `agy` to touch a normally forbidden path. |
| `--no-setup` | Skip `SETUP_CMDS` and `COPY_FILES`. |
| `--reuse-worktree` | Reuse an existing worktree instead of failing. |
| `--resume` | Resume the previous `agy` conversation from `.agy-sessions/NAME.jsonl` (implies `--reuse-worktree --no-setup`). |
| `--model M` | Model ID passed through to `agy-run`. |

### `rm` subcommand

```bash
agy-task rm NAME [-f] [--repo DIR]
```

Removes worktree `<repo>/.worktrees/agy-NAME`, branch `agy/NAME`, and `.agy-sessions/NAME.prompt.txt`, while keeping the audit logs (`NAME.jsonl`, `NAME.summary.txt`, `NAME.setup.log`, `usage.tsv`). Without `-f`, refuses (exit 2) if the worktree has uncommitted/untracked changes or if `agy/NAME` has commits not reachable from the main checkout's `HEAD`.

### Exit codes

- `0`: Success (`run`: `agy-run` succeeded and no scope violation; `rm`: removed).
- `1, 4, 5, 6`: Propagated from `agy-run`.
- `2`: Invalid arguments, config error, resume error, or `rm` refused.
- `7`: `SETUP_CMDS` failed.
- `8`: Scope or forbidden-file violation (`RESULT=SCOPE_VIOLATION`).

### Summary file layout

Written to `.agy-sessions/NAME.summary.txt` and printed to stdout:
- First line: `RESULT=OK`, `RESULT=SCOPE_VIOLATION`, `RESULT=SETUP_FAILED`, or `RESULT=AGY_FAILED`.
- Environment metadata: `worktree`, `branch`, `base`.
- `agy`: status, turns, tokens, elapsed seconds.
- `changed files`: `git diff --stat` and untracked files (`??`).
- `scope`: `scope: OK` or list of violation lines.
- `agy report`: up to 25 lines of `.result.response`.
- `logs`: paths to `.jsonl` and `.setup.log`.

### Scope and forbidden-path checks

- Forbidden by default unless allowed via `--allow-path`: `.env*`, lockfiles (`pnpm-lock.yaml`, `package-lock.json`, `yarn.lock`), and AI instruction files (`CLAUDE*.md`, `AGENTS.md`, `GEMINI*.md`).
- When `--scope` is given, any modified or untracked file outside the pathspecs triggers a violation.
- **HEAD movement:** `agy` is forbidden from committing. If `START_HEAD != NOW_HEAD`, `agy-task` flags `scope: violation: agy moved HEAD (committed)...`.

### Usage log (`usage.tsv`)

Every `agy-task run` that reaches summary output appends a tab-separated row to `<repo>/.agy-sessions/usage.tsv` with columns `timestamp`, `name`, `result`, `agy_status`, `turns`, `tokens`, `agy_seconds`, `exit_code`.

### Known limitations of `agy-task`

- The worktree starts from `--base` and does not inherit uncommitted changes from the main checkout.
- Scope and forbidden-file checks only see files reported by `git status` / `git diff` (gitignored files are invisible to git).

## Environment variables

| Variable | Default | Purpose |
|---|---|---|
| `AGY_HOME` | `~/.gemini/antigravity-cli` | `agy` data directory |
| `AGY_BIN` | `agy` | `agy` binary |
| `AGY_TZ` | `UTC-7` (UTC+7) | Time zone for displayed timestamps and for reading `agy` log times (`agyr rotate`) |
| `AGY_NOW` | current epoch | Test hook: override current time |
| `AGYR_COLOR` | `auto` | `auto` (colored on TTY when `NO_COLOR` is unset), `always`, or `never` |
| `AGYR_TEST_TIMEOUT` | `120` | Per-account timeout in seconds for `agyr test` |
| `AGYR_MAX_AGE` | `900` | Seconds after which `next` / `rotate` / `agy-run` measure the quota again before choosing (`off` = never) |
| `AGY_RUN_REPICK` | `1` | `0` = `agy-run` starts on the account in use instead of choosing the best one |
| `AGY_RUN_MAX_SWITCH` | `10` | Maximum account switches per `agy-run` |
| `AGY_RUN_POLL` | `1` | Poll interval in seconds for `agy-run` |
| `AGY_RUN_MAX_PROMPT_BYTES` | `129024` (Linux), `30000` (Windows) | Largest prompt file `agy-run` accepts |

## Skill `agy` and orchestrator setup

`skills/agy/` contains the `agy` skill (`SKILL.md` and `references/`), and [docs/agent-setup.md](agent-setup.md) contains the recommended `CLAUDE.md` / `GEMINI.md` / `AGENTS.md` role-split snippet:

```bash
rm -rf skills/agy && cp -r ~/.claude/skills/agy skills/agy                   # sync from local skill into repo
mkdir -p ~/.claude/skills && cp -r skills/agy ~/.claude/skills/              # install for Claude Code
mkdir -p ~/.gemini/skills && cp -r skills/agy ~/.gemini/skills/              # install for Antigravity / Gemini
```

The `HARD RULES` block for implement tasks is in `templates/hard-rules.txt` (automatically appended by `agy-task`); the read-only exploration block is in `skills/agy/references/hard-rules-explore.txt`.

## Tests

```bash
bash test/run.sh              # all suites (core + linux + windows)
bash test/run.sh core         # platform-independent core sections (test/sections/*.sh)
bash test/run.sh linux        # Linux suite
bash test/run.sh windows      # Windows suite
```

Runs 1350+ checks using fake tokens and `test/fake-agy` (emulating `init`, `429`, and `usage --json` output) without touching real credentials. The `wincred` suite runs on all platforms against `test/fake-cred`. On Windows, two checks (POSIX `600`/`700` file modes and `pgrep`) are intentionally skipped.

## Known limitations

- Running `agy` processes keep their initial token in memory; `agy-run` always kills and resumes the conversation rather than hot-swapping tokens.
- `agy-run` only triggers a quota switch on plain-text `error: Individual quota reached …` or `AGY_ERROR: … RESOURCE_EXHAUSTED (code 429)` lines. When a conversation that previously hit 429 is resumed, `agy` still echoes the old quota error inside the final `{"event":"result"}` JSON (`status: "ERROR"`, `error: "Individual quota reached …"`) even when the resumed turn completed normally; `agy-run` ignores JSON lines so it does not switch accounts falsely, and returns exit `0` when `.result.response` is non-empty (or exit `1` if `response` is empty).
- `503 No capacity` errors are not switched automatically by `agy-run`; follow `skills/agy/references/503-fallback.md` (no model fallback: retry once on `gemini-helium-high`, then stop and tell the user).
- Parallel `agy-run` processes share one pool best-effort (see above).
- **`measure failed` on many accounts at once (Linux):** on the `file` backend, `agyr list` and `agyr test` measure every account in parallel, each in a throwaway `HOME` under `${TMPDIR:-/tmp}` (~3 MB per account for unpacked builtin assets, logs, and sqlite files). When `/tmp` (often a small `tmpfs`) is nearly full, `agy` fails with `no space left on device` in its own log and exits silently with code `2`, producing `measure failed` on random subsets of accounts. `agyr` prints an early warning on stderr before measuring when free space is below 3 MB per account, and after the table prints a note stating how many accounts failed due to `no space left on device` (confirming it is not a token problem); free space in `/tmp` or point `TMPDIR` at an existing directory on a real disk (`mkdir -p ~/.cache/agyr-tmp && TMPDIR=~/.cache/agyr-tmp agyr list`).
- **Unified login file (`agy` >= 1.6.1, Linux):** interactive logins on `agy` >= 1.6.1 write `~/.gemini/antigravity-cli/antigravity-oauth-token-unified` instead of `antigravity-oauth-token`. Once the marker file `antigravity-oauth-token-unified-session` exists (created by that first login), `agy` reads ONLY the unified file, for the interactive UI and for headless runs (`agy-run`); without the marker it reads only `antigravity-oauth-token` (this is why throwaway HOMEs, which have no marker, are measured through the old name). `agyr` selects whichever of the two files is newer (the old name wins ties), and `agyr use` writes the selected slot to both files, so every mode sees the same account. Before this was fixed (2026-12-21), `agyr use` deleted the unified file and plain `agyr` showed the login screen.
- **Windows:** the `wincred` backend is tested against `test/fake-cred`; because each Credential Manager read/write spawns PowerShell (~1 s), `agyr list` measures accounts sequentially rather than in parallel, and you should not sign in manually while `agyr list` or `agyr use` is running.
