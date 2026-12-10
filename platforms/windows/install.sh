#!/usr/bin/env bash
# Install agyr, agy-run and agy-task as small wrappers that run this clone (Windows, Git Bash).
#
# Usage: platforms/windows/install.sh [BIN_DIR]     (default: ~/.local/bin)
# Or use the top-level install.sh which auto-detects the platform.
#
# Git Bash cannot make working symlinks here, so each command is a one-line script that execs bin/<name> in this clone.
# Both bash wrappers ($BIN_DIR/<name>) and Windows cmd/PowerShell wrappers ($BIN_DIR/<name>.cmd) are created.
# The clone path is written into the wrappers: run this script again if the clone is moved. It only writes those wrappers.
# It never logs in, never saves or forgets a login, and never reads the Credential Manager entry.
set -euo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
BIN_DIR="${1:-$HOME/.local/bin}"
COMMANDS=(agyr agy-run agy-task)

missing=0
for c in jq git; do
  if ! command -v "$c" >/dev/null; then echo "missing: $c (required; winget install jqlang.jq for jq)" >&2; missing=1; fi
done
[ "$missing" = 0 ] || exit 1

for n in "${COMMANDS[@]}"; do
  for f in "$n" "$n.cmd"; do
    if [ -e "$BIN_DIR/$f" ] && [ ! -L "$BIN_DIR/$f" ]; then
      # a file this script did not write (a previous wrapper is also a plain file, so check its content first)
      if ! grep -q "$REPO/bin/$n" "$BIN_DIR/$f" 2>/dev/null; then
        echo "refusing to replace $BIN_DIR/$f: it is not a wrapper for this clone" >&2
        exit 1
      fi
    fi
  done
done

mkdir -p "$BIN_DIR"
for n in "${COMMANDS[@]}"; do
  printf '#!/usr/bin/env bash\nexec "%s/bin/%s" "$@"\n' "$REPO" "$n" > "$BIN_DIR/$n"
  chmod +x "$BIN_DIR/$n"
  if [ "$n" = "agy-run" ]; then
    csc=""
    for csc_cand in \
      "/c/Windows/Microsoft.NET/Framework64/v4.0.30319/csc.exe" \
      "/c/Windows/Microsoft.NET/Framework/v4.0.30319/csc.exe"; do
      if [ -x "$csc_cand" ]; then csc="$csc_cand"; break; fi
    done
    if [ -z "$csc" ] && command -v csc.exe >/dev/null 2>&1; then
      csc="csc.exe"
    fi

    if [ -n "$csc" ]; then
      rm -f "$BIN_DIR/$n.cmd"
      script_win="$REPO/bin/$n"
      wrapper_src="$REPO/platforms/windows/agy-run-wrapper.cs"
      out_exe="$BIN_DIR/$n.exe"
      cfg_cs="$(mktemp "${TMPDIR:-/tmp}/agy-run-cfg.XXXXXX.cs")"
      if command -v cygpath >/dev/null 2>&1; then
        script_win="$(cygpath -m "$script_win")"
        wrapper_src="$(cygpath -w "$wrapper_src")"
        out_exe="$(cygpath -w "$out_exe")"
        cfg_cs_win="$(cygpath -w "$cfg_cs")"
      else
        cfg_cs_win="$cfg_cs"
      fi
      script_win_cs="${script_win//\"/\"\"}"
      printf 'internal static partial class Program { private const string ScriptPath = @"%s"; }\n' "$script_win_cs" > "$cfg_cs"
      MSYS2_ARG_CONV_EXCL='*' "$csc" /nologo /optimize+ /platform:anycpu "/out:$out_exe" "$wrapper_src" "$cfg_cs_win" >/dev/null
      rm -f "$cfg_cs"
      echo "wrote $BIN_DIR/$n -> $REPO/bin/$n"
      echo "wrote $BIN_DIR/$n.exe -> $REPO/bin/$n"
    else
      cat << CMD_EOF > "$BIN_DIR/$n.cmd"
@echo off
rem $n for PowerShell / cmd: runs the bash script with Git Bash (avoids WSL bash.exe)
if exist "%ProgramFiles%\\Git\\bin\\bash.exe" (
  "%ProgramFiles%\\Git\\bin\\bash.exe" "$REPO/bin/$n" %*
) else if exist "%LocalAppData%\\Programs\\Git\\bin\\bash.exe" (
  "%LocalAppData%\\Programs\\Git\\bin\\bash.exe" "$REPO/bin/$n" %*
) else (
  bash "$REPO/bin/$n" %*
)
exit /b %ERRORLEVEL%
CMD_EOF
      chmod +x "$BIN_DIR/$n.cmd"
      echo "wrote $BIN_DIR/$n -> $REPO/bin/$n"
      echo "wrote $BIN_DIR/$n.cmd -> $REPO/bin/$n"
    fi
  else
    cat << CMD_EOF > "$BIN_DIR/$n.cmd"
@echo off
rem $n for PowerShell / cmd: runs the bash script with Git Bash (avoids WSL bash.exe)
if exist "%ProgramFiles%\\Git\\bin\\bash.exe" (
  "%ProgramFiles%\\Git\\bin\\bash.exe" "$REPO/bin/$n" %*
) else if exist "%LocalAppData%\\Programs\\Git\\bin\\bash.exe" (
  "%LocalAppData%\\Programs\\Git\\bin\\bash.exe" "$REPO/bin/$n" %*
) else (
  bash "$REPO/bin/$n" %*
)
exit /b %ERRORLEVEL%
CMD_EOF
    chmod +x "$BIN_DIR/$n.cmd"
    echo "wrote $BIN_DIR/$n -> $REPO/bin/$n"
    echo "wrote $BIN_DIR/$n.cmd -> $REPO/bin/$n"
  fi
done

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "note: $BIN_DIR is not on PATH; add it before using the commands" ;;
esac
