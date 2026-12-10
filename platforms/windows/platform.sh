# Windows platform layer (Git Bash / MSYS / Cygwin). Sourced by bin/agyr and bin/agy-run; never run on its own.
#
# The login is ONE Windows Credential Manager entry (gemini:antigravity) that agy reads and that 'agyr use' overwrites, so
# agy needs no keyring trick here: the D-Bus bypass is Linux-only. The helper scripts in this folder read and write it.
PLATFORM_ENV_KEYRING=(DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent)
# Git Bash rewrites arguments that look like POSIX paths (a prompt such as "/tmp/x ..." or "/...") before they reach
# the native agy.exe. agy-run uses this assignment so the prompt and --add-dir path are handed over exactly as given:
PLATFORM_ENV_NOCONV_ALL=(MSYS2_ARG_CONV_EXCL='*')
# Largest prompt file agy-run accepts: Windows caps the WHOLE command line at 32767 characters, and the other arguments
# (agy.exe path, --add-dir, --model, ...) and the resume note need room too.
PLATFORM_MAX_PROMPT_BYTES=30000
# Git Bash has no setsid: agy is started plainly, and its process tree is stopped with taskkill (platform_kill_tree).
PLATFORM_DETACH=()
PLATFORM_DETACH_WAIT=()
PLATFORM_WIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

platform_init() {
  # a native Windows jq.exe prints CRLF; the \r would end up inside names and numbers (-b / --binary prevents that)
  if command jq -b -n . >/dev/null 2>&1; then jq() { command jq -b "$@"; }; fi
}

# Path of a directory as the native agy.exe should receive it: cygpath -m gives the form with forward slashes.
platform_arg_path() {
  if command -v cygpath >/dev/null; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

# Stop the whole process tree of the agy.exe started as bash PID $1 (taskkill), then reap it. Returns 1 when that is not
# possible (no taskkill, or no Windows PID for the process), so the caller falls back to the process group.
platform_kill_tree() {
  local pid="$1"
  if [ ! -r "/proc/$pid/winpid" ] || ! command -v taskkill >/dev/null; then return 1; fi
  taskkill //T //F //PID "$(cat "/proc/$pid/winpid")" >/dev/null 2>&1 || true
  kill -KILL "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  return 0
}

# Terminate any remaining child processes spawned inside agy's process tree (e.g. detached Gradle daemons) after agy exits.
platform_cleanup_tree() {
  local pid="$1" tree_id="${2:-}"
  if [ -n "$pid" ] && [ -r "/proc/$pid/winpid" ] && command -v taskkill >/dev/null; then
    taskkill //T //F //PID "$(cat "/proc/$pid/winpid")" >/dev/null 2>&1 || true
  fi
  if [ -n "$tree_id" ]; then
    local f p
    if command -v grep >/dev/null; then
      for f in $(grep -alF "AGY_RUN_TREE_ID=$tree_id" /proc/[0-9]*/environ 2>/dev/null || true); do
        p="${f#/proc/}"; p="${p%/environ}"
        if [ -n "$p" ] && [ "$p" != "$$" ]; then
          [ -r "/proc/$p/winpid" ] && command -v taskkill >/dev/null && taskkill //T //F //PID "$(cat "/proc/$p/winpid")" >/dev/null 2>&1 || true
          kill -KILL "$p" 2>/dev/null || true
        fi
      done
    fi
    if command -v powershell.exe >/dev/null; then
      local ps1
      ps1="$(platform_arg_path "$PLATFORM_WIN_DIR/kill-tree-env.ps1")"
      powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$ps1" -Tag "$tree_id" >/dev/null 2>&1 || true
    fi
  fi
  return 0
}
