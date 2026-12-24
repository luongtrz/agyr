# ---- which account to use next ---------------------------------------------------------------------------------------------
# Every account has a weekly limit and, inside it, a 5-hour limit; one full 5-hour window costs roughly a quarter of the week.
# Using up one account after the other therefore leaves fewer and fewer accounts with a 5-hour window to work in. So the
# accounts are ranked by PACE = weekly % left / time left until the weekly reset: with equal reset times this evens the
# accounts out (all of them keep a usable window), and quota that is about to expire still goes first.
LOW_G5=10            # an account with this much (%) or less of its 5-hour limit left would stop mid-task: only used when nothing better is ready
LOW_GW=3             # the same amount of work, expressed as weekly %
MIN_RESET_SECS=18000 # time left counts as at least one 5-hour window (a reset in 2 minutes must not make 1% look like a treasure)
SWITCH_MARGIN=120    # 'next --best' leaves the account in use only for one whose pace is at least this % of its own

# Print every account as "<group> <pace> <name> <weekly % left> <seconds to the weekly reset> <5-hour % left>", best first.
# group 0 = good, 1 = low (see above), 2 = never measured or the last automatic measurement failed. Ties are broken by name.
# Limits whose reset time has passed since the measurement count as full again. One jq call, however many accounts.
rank_accounts() {
  local n grp pace w left g5
  local -A row=()
  while IFS=$'\t' read -r n grp pace w left g5; do
    [ -n "$n" ] && row["$n"]="$grp $pace $n $w $left $g5"
  done < <(jq -r --argjson t "$(now)" --argjson lg5 "$LOW_G5" --argjson lgw "$LOW_GW" --argjson min "$MIN_RESET_SECS" '
    (.auto_measure // {}) as $am |
    ((.quota // {}) | if type == "object" then . else {} end) | to_entries[] | .key as $n | .value as $v |
    select(($v.gw | type) == "number" and ($v.gwr | type) == "number") |
    (if $v.gwr <= $t then [100, 604800] else [$v.gw, $v.gwr - $t] end) as [$w, $left] |
    (if ($v.g5 // -1) < 0 or ($v.g5r // 0) <= $t then 100 else $v.g5 end) as $g5 |
    (((($am.failed // []) | index($n)) != null) and (($am.at // 0) >= ($v.at // 0))) as $failed |
    [$n, (if $failed then 2 elif $g5 <= $lg5 or $w <= $lgw then 1 else 0 end),
     ($w * 1000000000 / ([$left, $min] | max) | floor), $w, $left, $g5] | @tsv' "$STATE" 2>/dev/null)
  while read -r n; do
    printf '%s\n' "${row["$n"]:-2 0 $n - - -}"
  done < <(slots) | sort -k1,1n -k2,2nr -k3,3
}

# pick_account <why> <best>: print the account to use, from the numbers in state.json (measures nothing, switches nothing).
# best=0: the best ready account OTHER than the one in use (which is returned only when nothing else is ready).
# best=1: the best ready account; the one in use is kept unless another one is clearly better (SWITCH_MARGIN).
# why=1 explains the choice on stderr. Exit 3 when every account is on cooldown or locked.
pick_account() {
  local why="$1" best="$2"
  local cur t n grp pace w left g5 until earliest=0 earliest_n="" total=0 nready=0 nlocked=0
  local pick="" p_grp=0 p_pace=0 p_w="-" p_left=0 p_g5=0 c_ready=0 c_grp=0 c_pace=0 c_w="-" c_left=0 c_g5=0
  cur="$(active_name)"; t="$(now)"
  local STATE_LOADED=1; local -A s_locked=() s_cooldown=() # lock / cooldown of every account from ONE jq call, not 2 per account
  state_cache_fill
  while read -r grp pace n w left g5; do
    total=$((total + 1))
    if is_locked "$n"; then
      nlocked=$((nlocked + 1))
      continue
    fi
    until="$(cooldown_until "$n")"
    if [ "$until" -gt "$t" ]; then
      if [ "$earliest" -eq 0 ] || [ "$until" -lt "$earliest" ]; then earliest=$until; earliest_n=$n; fi
      continue
    fi
    nready=$((nready + 1))
    if [ "$n" = "$cur" ]; then c_ready=1 c_grp=$grp c_pace=$pace c_w=$w c_left=$left c_g5=$g5
    elif [ -z "$pick" ]; then pick=$n p_grp=$grp p_pace=$pace p_w=$w p_left=$left p_g5=$g5; fi
  done < <(rank_accounts)
  [ "$total" -gt 0 ] || die "no accounts yet" 2
  local note=""
  if [ "$c_ready" = 1 ]; then
    if [ -z "$pick" ]; then note="no other account is ready, so the one in use stays"
    elif [ "$best" = 1 ] && { [ "$c_grp" -lt "$p_grp" ] ||
      { [ "$c_grp" -eq "$p_grp" ] && [ $((p_pace * 100)) -lt $((c_pace * SWITCH_MARGIN)) ]; } ||
      { [ "$c_grp" -eq "$p_grp" ] && [ "$p_pace" -eq "$c_pace" ]; }; }; then
      note="stays in use, no other ready account is clearly better"
    fi
    if [ -n "$note" ]; then pick=$cur p_grp=$c_grp p_w=$c_w p_left=$c_left p_g5=$c_g5; fi
  fi
  if [ -n "$pick" ]; then
    if [ "$why" = 1 ]; then
      if [ "$p_w" = "-" ]; then
        echo "agyr: next account '$pick': ${note:-first of the ready accounts by name}; no quota data yet (run 'agyr list')" >&2
      else
        [ -n "$note" ] || note="the best pace of the $nready ready account(s)"
        if [ "$p_grp" = 1 ]; then note="$note; its 5-hour limit has $p_g5% left"; fi
        echo "agyr: next account '$pick': $p_w% of the week left, resets in $(fmt_dur "$p_left") ($note)" >&2
      fi
    fi
    echo "$pick"
    return 0
  fi
  local reason="on cooldown"
  if [ "$nlocked" -eq "$total" ]; then
    reason="locked"
  elif [ "$nlocked" -gt 0 ]; then
    reason="on cooldown or locked"
  fi
  if [ "$earliest" -gt 0 ]; then
    echo "agyr: all $total accounts are $reason; earliest: '$earliest_n' resets at $(fmt_time "$earliest") ($(fmt_dur $((earliest - t))) left)" >&2
  else
    echo "agyr: all $total accounts are $reason" >&2
  fi
  return 3
}

# Ready accounts whose numbers are older than $1 seconds, one per line. Nothing when at most one account is ready (no choice
# to make). An account whose automatic measurement just failed is not tried again before $1 seconds have passed.
stale_accounts() {
  local max="$1" t n nready=0
  local -a out=()
  local -A fresh=()
  t="$(now)"
  local STATE_LOADED=1; local -A s_locked=() s_cooldown=()
  state_cache_fill
  while read -r n; do [ -n "$n" ] && fresh["$n"]=1; done < <(jq -r --argjson from "$((t - max))" '
    ((.quota // {}) | to_entries[] | select((.value.at // 0) >= $from) | .key),
    ((.auto_measure // {}) | select((.at // 0) >= $from) | .failed[]?)' "$STATE" 2>/dev/null)
  while read -r n; do
    if is_locked "$n" || [ "$(cooldown_until "$n")" -gt "$t" ]; then continue; fi
    nready=$((nready + 1))
    [ -n "${fresh["$n"]:-}" ] || out+=("$n")
  done < <(slots)
  if [ "$nready" -gt 1 ] && [ "${#out[@]}" -gt 0 ]; then printf '%s\n' "${out[@]}"; fi
}

# The choice is only as good as the numbers: measure the ready accounts whose numbers are older than AGYR_MAX_AGE seconds
# (default 900; 0 or 'off' = never). 0 tokens. Never fails: without fresh numbers the choice is made from the old ones.
# File backend only: with wincred a measurement swaps the one shared login, which must not happen behind the user's back.
# Parallel agy-run ask at the same moment: one measures, the others wait for it. Runs in the main shell (see measure_all).
refresh_stale() {
  local max="${AGYR_MAX_AGE:-900}" owner waited=0
  case "$max" in off|0) return 0 ;; esac
  [[ "$max" =~ ^[1-9][0-9]*$ ]] || die "AGYR_MAX_AGE must be a number of seconds, or 'off' (got '$max')" 2
  [ "$BACKEND" = file ] && command -v "$AGY_BIN" >/dev/null || return 0
  local -a names=()
  mapfile -t names < <(stale_accounts "$max")
  [ "${#names[@]}" -gt 0 ] || return 0
  until ( set -o noclobber; echo "$$" >"$MEASURE_LOCK" ) 2>/dev/null; do
    owner="$(cat "$MEASURE_LOCK" 2>/dev/null || true)"
    if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then
      if [ "$(cat "$MEASURE_LOCK" 2>/dev/null || true)" = "$owner" ]; then rm -f "$MEASURE_LOCK"; fi # abandoned
      continue
    fi
    waited=$((waited + 1))
    [ "$waited" -le 450 ] || return 0 # 90 s: go on with the numbers there are
    sleep 0.2
  done
  MEASURE_LOCK_HELD=1
  mapfile -t names < <(stale_accounts "$max") # whoever held the lock has probably just measured them
  if [ "${#names[@]}" -gt 0 ]; then
    echo "agyr: quota numbers of ${#names[@]} account(s) are missing or older than $(fmt_dur "$max"); measuring them first (0 tokens)" >&2
    warn_low_tmp_space "${#names[@]}" list
    # a hanging agy must not hold up an agy-run for ever
    if command -v timeout >/dev/null; then USAGE_CAP=(timeout -k 5 45); fi
    measure_all "${names[@]}"
    USAGE_CAP=()
    state_update '.auto_measure={at:$t,failed:($f | split(" ") | map(select(. != "")))}' --argjson t "$(now)" --arg f "$MEASURE_FAILED"
    if [ -n "$MEASURE_FAILED" ]; then echo "agyr: could not measure: $MEASURE_FAILED (they are only used when nothing else is ready)" >&2; fi
  fi
  measure_lock_release
  live_load
}

measure_lock_release() {
  if [ "$MEASURE_LOCK_HELD" = 1 ]; then rm -f "$MEASURE_LOCK"; MEASURE_LOCK_HELD=0; fi
}

cmd_next() {
  local why=0 best=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -v|--why) why=1 ;;
      -b|--best) best=1 ;;
      *) die "usage: agyr next [-v|--why] [-b|--best]" 2 ;;
    esac
    shift
  done
  need_jq; init_state
  refresh_stale
  pick_account "$why" "$best"
}

# Is another agy-run (not pid $1) between "account chosen" and "its agy has read the login"? Each one leaves a marker file
# .starting.<pid>. A marker is void when its process is gone, or after a minute.
others_starting() {
  local f pid
  for f in "$ACCTS"/.starting.*; do
    [ -e "$f" ] || continue
    pid="${f##*.}"
    [ "$pid" != "$1" ] || continue
    if ! kill -0 "$pid" 2>/dev/null || [ -n "$(find "$f" -mmin +1 2>/dev/null)" ]; then rm -f "$f"; continue; fi
    return 0
  done
  return 1
}

# claim [--keep] <pid>   (internal, used by agy-run right before it starts agy)
# Choose the account for the run <pid>, switch to it if needed, leave the marker .starting.<pid> and print the account's name;
# agy-run removes the marker as soon as its agy has read the login. All of it happens under the lock: agy reads the shared
# login file once, about a second after it starts, so a switch in that second would run it on another account than agy-run
# thinks, and a later 429 would put the wrong account on cooldown. So while another run is starting, the account in use is
# kept if it is usable; if it is not, wait (at most 20 s) for that run.
# --keep: stay on the account in use whenever it is ready. Exit 3 when every account is on cooldown or locked.
cmd_claim() {
  local keep=0 pid pick cur t usable waited=0 rc
  if [ "${1:-}" = --keep ]; then keep=1; shift; fi
  [ $# -eq 1 ] && [[ "$1" =~ ^[0-9]+$ ]] || die "usage: agyr claim [--keep] <pid>" 2
  pid="$1"
  need_jq; init_state
  if [ "$keep" = 0 ]; then refresh_stale; fi
  while :; do
    lock_acquire
    live_load
    cur="$(active_name)"; t="$(now)"; usable=0
    if [ -n "$cur" ] && [ -f "$ACCTS/$cur.token" ] && ! is_locked "$cur" && [ "$(cooldown_until "$cur")" -le "$t" ]; then usable=1; fi
    if [ "$usable" = 1 ] && { [ "$keep" = 1 ] || others_starting "$pid"; }; then pick="$cur"; break; fi
    rc=0; pick="$(pick_account 1 1)" || rc=$?
    if [ "$rc" -ne 0 ]; then lock_release; return "$rc"; fi
    if [ "$pick" = "$cur" ] || [ "$waited" -ge 100 ] || ! others_starting "$pid"; then break; fi
    lock_release
    waited=$((waited + 1)); sleep 0.2
  done
  : >"$ACCTS/.starting.$pid"
  if [ "$pick" != "$cur" ]; then cmd_use "$pick" >&2; fi # releases the lock once the login is in place
  lock_release
  echo "$pick"
}

# Find the most recent quota hit in agy's logs; print the seconds left until reset (counted from "now").
# Log line format: E1001 12:49:02.672827 ... Individual quota reached ... Resets in 3h13m51s.
# Lines older than 1 hour are ignored (most likely from another account / an earlier hit).
detect_reset_secs() {
  local logdir="$AGY_HOME/log" f line best_ts=0 best_reset=0 ts reset d t y t0
  [ -d "$logdir" ] || return 1
  t0="$(now)"
  y="$(date -d "@$t0" +%Y)"
  while read -r f; do
    line="$(grep -E 'Individual quota reached.*Resets in [0-9dhms]+' "$f" | tail -n 1)" || true
    [ -n "$line" ] || continue
    if [[ "$line" =~ ^[A-Z]([0-9]{2})([0-9]{2})\ ([0-9:]{8}) ]]; then
      d="$y-${BASH_REMATCH[1]}-${BASH_REMATCH[2]}"; t="${BASH_REMATCH[3]}"
      ts="$(date -d "$d $t" +%s 2>/dev/null)" || continue
      [ "$ts" -gt $((t0 + 86400)) ] && ts="$(date -d "$((y - 1))-${BASH_REMATCH[1]}-${BASH_REMATCH[2]} $t" +%s)"
    else
      continue
    fi
    reset="$(parse_duration "$(grep -oE 'Resets in [0-9dhms]+' <<<"$line" | tail -n 1)")" || continue
    if [ "$ts" -gt "$best_ts" ]; then best_ts=$ts; best_reset=$reset; fi
  done < <(find "$logdir" -maxdepth 1 -name 'cli-*.log' -mmin -61 2>/dev/null)
  [ "$best_ts" -gt 0 ] || return 1
  [ $((t0 - best_ts)) -le 3600 ] || return 1
  local remain=$((best_ts + best_reset - t0))
  [ "$remain" -gt 0 ] || return 1
  echo "$remain"
}

# Out of quota while using agy by hand: put the active account on cooldown, then switch to the next account.
cmd_rotate() {
  need_jq; init_state
  local cur secs src
  cur="$(active_name)"
  [ -n "$cur" ] || die "no active account (see: agyr list)"
  if [ $# -ge 1 ]; then
    secs="$(parse_duration "$*")" || die "cannot parse duration '$*' (example: 4h13m)"
    src="as you entered"
  elif secs="$(detect_reset_secs)"; then
    src="read from the agy log"
  else
    secs=$DEFAULT_COOLDOWN
    src="no recent quota error in the log, using default 5h"
  fi
  local until=$(($(now) + secs))
  state_update '.cooldown[$n]=$u' --arg n "$cur" --argjson u "$until"
  echo "account '$cur' cooldown $(fmt_dur "$secs") ($src; reset $(fmt_time "$until"))"
  local nxt
  refresh_stale # here, not inside $(...): it must run in the main shell
  if ! nxt="$(pick_account 1 0)"; then return 3; fi
  cmd_use "$nxt"
  echo "reopen agy (it must be a new process) with: agyr -c"
}

# Run `agy usage --json` (no model call, 0 tokens) with HOME = $1 (a temp dir holding a copy of the token);
# print lines "<group>\t<metric>\t<percent>\t<reset time UTC>". Returns 1 on failure.
# AGY_HOME is also pointed there so the fake agy in tests reads the right token; real agy ignores it.
# Slot names ordered by when the weekly limit resets (from the last measurement), soonest first. Accounts without usable data
# (never measured, or just failed to measure) come last; ties are broken by name.
# $1 = " names that failed " (padded with spaces), $2 = 1 to put unlocked accounts before locked accounts (each group sorted by reset time).
rows_by_week_reset() {
  local failed="$1" group_lock="${2:-0}" n gwr is_l grp
  # every weekly reset time (and lock state) in ONE jq call (not one per account)
  local -A week_reset=() locked_map=()
  while IFS=$'\t' read -r n gwr is_l; do
    [ -n "$n" ] || continue
    [ "$gwr" != "-" ] && week_reset["$n"]="$gwr"
    [ "$is_l" = 1 ] && locked_map["$n"]=1
  done < <(jq -r '
    ((.quota // {}) | if type == "object" then . else {} end) as $q |
    ((.locked // {}) | if type == "object" then . else {} end) as $l |
    (($q | keys) + ($l | keys) | unique)[] as $n |
    [$n, ($q[$n].gwr | if . != null and . != false then . else "-" end), (if $l[$n] == true then 1 else 0 end)] | @tsv
  ' "$STATE" 2>/dev/null)
  while read -r n; do
    gwr="${week_reset["$n"]:-}"
    if [[ "$failed" == *" $n "* ]] || [ -z "$gwr" ]; then gwr=99999999999; fi
    grp=0
    if [ "$group_lock" = 1 ] && [ "${locked_map["$n"]:-0}" = 1 ]; then grp=1; fi
    printf '%s %s %s\n' "$grp" "$gwr" "$n"
  done < <(slots) | sort -k1,1n -k2,2n -k3,3 | cut -d' ' -f3
}

# Display order for 'agyr list': user-customized order from .ui_order in state.json (or lock-grouped when .ui_sort=="lock"),
# followed by any new/unpositioned slots in weekly-reset order.
rows_for_list() {
  local failed="$1" ui_sort="" line first=1 group_lock=0
  local -a ui_order=()
  while IFS= read -r line; do
    if [ "$first" = 1 ]; then
      first=0
      ui_sort="$line"
    else
      ui_order+=("$line")
    fi
  done < <(jq -r '(.ui_sort // ""), ((.ui_order // [])[])' "$STATE" 2>/dev/null)
  [ "$ui_sort" = "lock" ] && group_lock=1
  if [ "${#ui_order[@]}" -eq 0 ]; then
    rows_by_week_reset "$failed" "$group_lock"
    return 0
  fi
  local -A seen=()
  local n
  for n in "${ui_order[@]}"; do
    if [ -f "$ACCTS/$n.token" ] && [ -z "${seen[$n]:-}" ]; then
      seen["$n"]=1
      echo "$n"
    fi
  done
  while read -r n; do
    [ -n "$n" ] || continue
    if [ -z "${seen[$n]:-}" ]; then
      echo "$n"
    fi
  done < <(rows_by_week_reset "$failed" "$group_lock")
}

