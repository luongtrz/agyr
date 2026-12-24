#!/usr/bin/env bash
# Independent core test section: agyr sort and agyr sort --lock.
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$TEST_DIR/lib.sh"

echo "== sort"
order_of() { grep -oE '[│ ]*[ *!]+ +(acc[0-9]|-n|-e)' <<<"$1" | tr -d '│ *!' | tr '\n' ' ' | sed 's/ *$//'; }

setup4() {
  setup
  echo "tok-acc4" >"$AGY_HOME/antigravity-oauth-token"
  "$ACCT" save acc4 >/dev/null
  "$ACCT" use acc1 >/dev/null
}

# With FAKE_WEEK_ORDER=1, higher digit resets sooner: acc4 < acc3 < acc2 < acc1
setup4
export FAKE_WEEK_ORDER=1
"$ACCT" list >/dev/null 2>&1
eq "initial list order (weekly reset ascending)" "acc4 acc3 acc2 acc1" "$(order_of "$("$ACCT" list -c)")"

# sort --lock puts unlocked on top and locked at bottom, each sorted by weekly reset ascending
"$ACCT" lock acc4 >/dev/null
"$ACCT" lock acc2 >/dev/null
out="$("$ACCT" sort --lock)"
has "sort --lock confirms" "unlocked accounts first and locked below" "$out"
eq "sort --lock stores .ui_sort=lock" "lock" "$(jq -r '.ui_sort' "$AGY_HOME/accounts/state.json")"
eq "sort --lock clears .ui_order" "null" "$(jq -r '.ui_order // "null"' "$AGY_HOME/accounts/state.json")"
eq "list -c after sort --lock: unlocked (acc3 acc1) then locked (acc4 acc2)" "acc3 acc1 acc4 acc2" "$(order_of "$("$ACCT" list -c)")"
eq "live list preserves sort --lock order" "acc3 acc1 acc4 acc2" "$(order_of "$("$ACCT" list 2>/dev/null)")"
eq "agyr next unaffected by sort --lock (skips locked, picks the best ready)" "acc3" "$("$ACCT" next)"

# Locking or unlocking later dynamically updates the grouped order
"$ACCT" lock acc3 >/dev/null
eq "locking acc3 moves it into locked group (sorted by reset)" "acc1 acc4 acc3 acc2" "$(order_of "$("$ACCT" list -c)")"
"$ACCT" unlock acc4 >/dev/null
eq "unlocking acc4 moves it back to top of unlocked group" "acc4 acc1 acc3 acc2" "$(order_of "$("$ACCT" list -c)")"

# New unmeasured unlocked account stays above the locked group (at the bottom of unlocked)
echo "tok-acc5" >"$AGY_HOME/antigravity-oauth-token"
"$ACCT" save acc5 >/dev/null
"$ACCT" use acc1 >/dev/null
eq "new unmeasured unlocked acc5 sits at bottom of unlocked group, above locked" "acc4 acc1 acc5 acc3 acc2" "$(order_of "$("$ACCT" list -c)")"

# Failed accounts sit at the bottom of their own group (unlocked failed above locked; locked failed at very bottom)
# (Note: live list also measures acc5, whose FAKE_WEEK_ORDER=1 reset is earlier than acc1)
export FAKE_DEAD_TOKENS="tok-acc4 tok-acc3"
eq "failed unlocked above locked; failed locked at bottom of locked" "acc5 acc1 acc4 acc2 acc3" "$(order_of "$("$ACCT" list 2>/dev/null)")"
unset FAKE_DEAD_TOKENS

# Short flag -l works identically to --lock
"$ACCT" del acc5 >/dev/null
"$ACCT" sort >/dev/null
out="$("$ACCT" sort -l)"
has "sort -l confirms" "unlocked accounts first and locked below" "$out"
eq "sort -l sets .ui_sort=lock" "lock" "$(jq -r '.ui_sort' "$AGY_HOME/accounts/state.json")"

# swapui after sort --lock swaps from the current lock-grouped order and switches to custom .ui_order
out="$("$ACCT" swapui acc4 acc1)"
has "swapui after sort --lock works" "swapped UI positions" "$out"
eq "swapui clears .ui_sort" "null" "$(jq -r '.ui_sort // "null"' "$AGY_HOME/accounts/state.json")"
eq "list -c reflects swap on top of lock-sorted order" "acc1 acc4 acc3 acc2" "$(order_of "$("$ACCT" list -c)")"

# agyr sort (default) resets both .ui_order and .ui_sort back to weekly reset ascending
out="$("$ACCT" sort)"
has "agyr sort confirms" "weekly limit reset time (ascending)" "$out"
eq "agyr sort clears .ui_order" "null" "$(jq -r '.ui_order // "null"' "$AGY_HOME/accounts/state.json")"
eq "agyr sort clears .ui_sort" "null" "$(jq -r '.ui_sort // "null"' "$AGY_HOME/accounts/state.json")"
eq "list -c restored to weekly reset ascending (acc4 acc3 acc2 acc1)" "acc4 acc3 acc2 acc1" "$(order_of "$("$ACCT" list -c)")"

# swapui --reset also clears .ui_sort=lock
"$ACCT" sort --lock >/dev/null
"$ACCT" swapui --reset >/dev/null
eq "swapui --reset clears .ui_sort" "null" "$(jq -r '.ui_sort // "null"' "$AGY_HOME/accounts/state.json")"
eq "list -c restored after swapui --reset" "acc4 acc3 acc2 acc1" "$(order_of "$("$ACCT" list -c)")"

# rename moves lock and quota data cleanly with sort --lock active
"$ACCT" sort --lock >/dev/null
"$ACCT" rename acc3 acc9 >/dev/null
eq "rename keeps lock-grouped sort working" "acc4 acc1 acc9 acc2" "$(order_of "$("$ACCT" list -c)")"

unset FAKE_WEEK_ORDER

# Odd slot names (-n, -e) work under sort --lock
setup
jtok "-n" "tok--n" >"$AGY_HOME/accounts/-n.token"; chmod 600 "$AGY_HOME/accounts/-n.token"
jtok "-e" "tok--e" >"$AGY_HOME/accounts/-e.token"; chmod 600 "$AGY_HOME/accounts/-e.token"
"$ACCT" lock "-n" >/dev/null
"$ACCT" sort --lock >/dev/null
out="$(LC_ALL=C "$ACCT" list -c)"
eq "odd slot names sorted with unlocked first and locked -n last" "-e acc1 acc2 acc3 -n" "$(order_of "$out")"

# Bad arguments exit 2
"$ACCT" sort --bogus >/dev/null 2>&1; eq "sort unknown flag -> exit 2" "2" "$?"
"$ACCT" sort extra >/dev/null 2>&1; eq "sort unexpected arg -> exit 2" "2" "$?"
"$ACCT" sort --lock extra >/dev/null 2>&1; eq "sort --lock with extra arg -> exit 2" "2" "$?"

# Help and zero side effects
mkdir -p "$T/empty-sort"
h="$(AGY_HOME="$T/empty-sort" "$ACCT" sort --help 2>&1)"; rc=$?
eq "agyr sort --help -> exit 0" "0" "$rc"
has "sort --help has Usage: agyr sort" "Usage: agyr sort" "$h"
has "sort --help mentions --lock" "--lock" "$h"
eq "agyr help sort == agyr sort --help" "$h" "$("$ACCT" help sort 2>&1)"
eq "sort --help does not create accounts dir" "no" "$([ -e "$T/empty-sort/accounts" ] && echo yes || echo no)"
has "overview help lists sort" "  sort" "$("$ACCT" help)"

# Spawn count under sort --lock does not grow with pool size
REAL_JQ="$(type -P jq)"
SHIM_DIR="$(mktemp -d)"; TMPS+=("$SHIM_DIR")
JQ_LOG="$SHIM_DIR/jq.log"
cat << SHIM_EOF > "$SHIM_DIR/jq"
#!/usr/bin/env bash
echo "jq" >> "$JQ_LOG"
exec "$REAL_JQ" "\$@"
SHIM_EOF
chmod +x "$SHIM_DIR/jq"
PATH="$SHIM_DIR:$PATH"
unset -f jq 2>/dev/null || true

setup
"$ACCT" lock acc2 >/dev/null
"$ACCT" sort --lock >/dev/null
"$ACCT" list >/dev/null 2>&1
: >"$JQ_LOG"; "$ACCT" list -c >/dev/null
calls_3="$(wc -l <"$JQ_LOG" | tr -d ' ')"

setup
for i in 1 2 3 4 5 6 7 8 9; do
  jtok "acc$i" "tok-acc$i" >"$AGY_HOME/antigravity-oauth-token"
  "$ACCT" save "acc$i" >/dev/null
done
"$ACCT" use acc1 >/dev/null
"$ACCT" lock acc2 >/dev/null
"$ACCT" lock acc5 >/dev/null
"$ACCT" sort --lock >/dev/null
"$ACCT" list >/dev/null 2>&1
: >"$JQ_LOG"; "$ACCT" list -c >/dev/null
calls_9="$(wc -l <"$JQ_LOG" | tr -d ' ')"
eq "list -c under sort --lock keeps constant jq call count ($calls_3 == $calls_9)" "$calls_3" "$calls_9"

exit 0
