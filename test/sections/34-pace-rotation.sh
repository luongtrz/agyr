#!/usr/bin/env bash
# Independent core test section.
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$TEST_DIR/lib.sh"

ST() { echo "$AGY_HOME/accounts/state.json"; }
# q <name> <5h %> <weekly %> <hours to the weekly reset> [age of the numbers in seconds]: write a quota snapshot
q() {
  jq --arg n "$1" --argjson a "$2" --argjson b "$3" --argjson r "$((AGY_NOW + $4 * 3600))" --argjson r5 "$((AGY_NOW + 7200))" \
    --argjson at "$((AGY_NOW - ${5:-0}))" '.quota[$n]={at:$at,g5:$a,g5r:$r5,gw:$b,gwr:$r}' "$(ST)" >"$T/s.tmp" && cp "$T/s.tmp" "$(ST)"
}
usage_calls() { grep -c '|usage --json' "$FAKE_ARGS_LOG" || true; }

echo "== rotation by weekly pace: which account"
setup
q acc1 100 41 106; q acc2 100 39 106; q acc3 100 75 106
eq "same reset time: the account with most of its week left" "acc3" "$("$ACCT" next)"
jq '.quota.acc2.gwr -= 960' "$(ST)" >"$T/s.tmp" && cp "$T/s.tmp" "$(ST)"
eq "a reset a few minutes earlier does not matter" "acc3" "$("$ACCT" next)"
q acc2 100 39 20
eq "quota that expires soon goes first (39% in 20h beats 75% in 106h)" "acc2" "$("$ACCT" next)"
q acc2 100 4 1
eq "a tiny rest that expires in an hour is not a treasure (counts as 5h: 4%/5h beats 75%/106h only just)" "acc2" "$("$ACCT" next)"
q acc2 100 3 1
eq "3% of the week or less counts as almost empty" "acc3" "$("$ACCT" next)"
q acc2 100 50 106; q acc3 10 75 106
eq "10% or less of the 5-hour limit left: comes after the others" "acc2" "$("$ACCT" next)"
"$ACCT" cooldown acc2 1h >/dev/null
eq "... but is used when nothing better is ready" "acc3" "$("$ACCT" next)"
has "... and next -v says so" "its 5-hour limit has 10% left" "$("$ACCT" next -v 2>&1 >/dev/null)"
"$ACCT" clear acc2 >/dev/null
jq --argjson r "$((AGY_NOW - 60))" '.quota.acc3.g5r = $r' "$(ST)" >"$T/s.tmp" && cp "$T/s.tmp" "$(ST)"
eq "a 5-hour limit whose reset time has passed counts as full" "acc3" "$("$ACCT" next)"
q acc3 100 1 -1; q acc2 100 50 160
eq "a weekly limit whose reset time has passed counts as full" "acc3" "$("$ACCT" next)"
"$ACCT" next --bogus >/dev/null 2>&1; eq "next: unknown option -> exit 2" "2" "$?"

echo "== next --best: the account in use stays unless another one is clearly better"
setup
q acc1 100 60 106; q acc2 100 71 106; q acc3 100 50 106
eq "18% better: stays" "acc1" "$("$ACCT" next --best)"
has "... and -v says why" "no other ready account is clearly better" "$("$ACCT" next --best -v 2>&1 >/dev/null)"
eq "plain next still leaves the account in use" "acc2" "$("$ACCT" next)"
q acc2 100 72 106
eq "20% better: switches" "acc2" "$("$ACCT" next -b)"
q acc2 5 90 106
eq "better pace but hardly any 5-hour quota: stays" "acc1" "$("$ACCT" next --best)"
q acc1 5 60 106
eq "the account in use is almost empty: leaves it for a normal one with a worse pace" "acc3" "$("$ACCT" next --best)"
q acc1 100 90 106; "$ACCT" cooldown acc1 1h >/dev/null
eq "the account in use is on cooldown: switches" "acc3" "$("$ACCT" next --best)"
setup
eq "no numbers at all: stays" "acc1" "$("$ACCT" next --best)"

echo "== old numbers are measured before choosing"
setup
export AGYR_MAX_AGE=900
q acc1 100 90 72 100; q acc2 100 90 72 100; q acc3 100 1 72 100; : >"$FAKE_ARGS_LOG"
eq "fresh numbers: used as they are" "acc2" "$("$ACCT" next)"
eq "... nothing is measured" "0" "$(usage_calls)"
q acc3 100 1 72 901
out="$("$ACCT" next 2>"$T/err")"
eq "only the account with old numbers is measured" "1" "$(usage_calls)"
eq "... and the new number is stored" "70" "$(jq -r .quota.acc3.gw "$(ST)")"
eq "... stdout stays the name alone" "acc2" "$out"
has "... stderr says what happens" "measuring them first (0 tokens)" "$(cat "$T/err")"
q acc3 100 1 72 901; "$ACCT" lock acc3 >/dev/null; : >"$FAKE_ARGS_LOG"
"$ACCT" next >/dev/null 2>&1; eq "a locked account is not measured" "0" "$(usage_calls)"
"$ACCT" unlock acc3 >/dev/null; "$ACCT" cooldown acc3 1h >/dev/null
"$ACCT" next >/dev/null 2>&1; eq "an account on cooldown is not measured" "0" "$(usage_calls)"
"$ACCT" cooldown acc2 1h >/dev/null; q acc1 100 90 72 5000
"$ACCT" next >/dev/null 2>&1; eq "only one account ready: no choice, nothing is measured" "0" "$(usage_calls)"

setup
export FAKE_ZERO_TOKENS="tok-acc3"
q acc1 100 50 72 5000; q acc2 100 50 72 5000; q acc3 100 99 72 5000
eq "an account that turns out to be used up is skipped" "acc2" "$("$ACCT" next 2>/dev/null)"
unset FAKE_ZERO_TOKENS

setup
export FAKE_DEAD_TOKENS="tok-acc3"
q acc1 100 50 72 5000; q acc2 100 50 72 5000; q acc3 100 99 72 5000
out="$("$ACCT" next 2>"$T/err")"; rc=$?
eq "an account that cannot be measured comes last (exit 0)" "0 acc2" "$rc $out"
has "... it is named" "could not measure: acc3" "$(cat "$T/err")"
: >"$FAKE_ARGS_LOG"
"$ACCT" next >/dev/null 2>&1; eq "... and not measured again right away" "0" "$(usage_calls)"
unset FAKE_DEAD_TOKENS
"$ACCT" list >/dev/null 2>&1
AGY_NOW=$((AGY_NOW + 1)); "$ACCT" list >/dev/null 2>&1
eq "... until 'agyr list' can measure it again" "acc3" "$("$ACCT" next)"
export AGY_NOW=1000000

setup
export AGYR_MAX_AGE=900
: >"$FAKE_ARGS_LOG"
for i in 1 2 3 4 5 6; do "$ACCT" next >"$T/n.$i" 2>/dev/null & done; wait
eq "6 parallel 'next': the pool is measured once (3 calls)" "3" "$(usage_calls)"
eq "... all choose the same account" "acc3" "$(cat "$T"/n.* | sort -u)"
eq "... no measurement lock is left" "no" "$([ -e "$AGY_HOME/accounts/.measure.lock" ] && echo yes || echo no)"
echo 999999 >"$AGY_HOME/accounts/.measure.lock"; q acc2 100 50 72 5000
"$ACCT" next >/dev/null 2>&1; eq "a measurement lock of a dead process is cleared" "60" "$(jq -r .quota.acc2.gw "$(ST)")"
"$ACCT" rotate 1h >/dev/null 2>&1; eq "rotate chooses by pace too" "acc3" "$("$ACCT" active)"
AGYR_MAX_AGE=abc "$ACCT" next >/dev/null 2>&1; eq "invalid AGYR_MAX_AGE -> exit 2" "2" "$?"
export AGYR_MAX_AGE=off

echo "== agy-run chooses the account before it starts"
setup
q acc1 100 40 72; q acc2 100 50 72; q acc3 100 90 72
runit; rc=$?
eq "clearly better account: exit 0" "0" "$rc"
has "... the first and only run is on acc3" "tok-acc3|" "$(cat "$FAKE_ARGS_LOG")"
eq "... one run" "1" "$(lines)"
has "... the log says so" "switched from 'acc1' to 'acc3' before the run" "$(cat "$T/run.err")"
eq "... no cooldown for acc1" "0" "$(cd_of acc1)"
eq "... no marker is left" "0" "$(ls -A "$AGY_HOME/accounts" | grep -c '^\.starting' || true)"
"$ACCT" use acc1 >/dev/null; : >"$FAKE_ARGS_LOG"
AGY_RUN_REPICK=0 runit
has "AGY_RUN_REPICK=0: stays on the account in use" "tok-acc1|" "$(cat "$FAKE_ARGS_LOG")"
"$ACCT" lock acc1 >/dev/null; : >"$FAKE_ARGS_LOG"
AGY_RUN_REPICK=0 runit
has "AGY_RUN_REPICK=0: a locked account is left all the same" "tok-acc3|" "$(cat "$FAKE_ARGS_LOG")"

setup
for a in acc1 acc2 acc3; do "$ACCT" cooldown "$a" 1h >/dev/null; done
runit; rc=$?
eq "everything on cooldown at the start: still tries the account in use (a cooldown can be out of date)" "0 1" "$rc $(lines)"

# a 429 while another run has already moved on
setup
q acc1 100 60 72; q acc2 100 60 72; q acc3 100 65 72
export FAKE_QUOTA_TOKENS="tok-acc1"
runit
has "after a 429 the best remaining account is used" "tok-acc3|" "$(sed -n 2p "$FAKE_ARGS_LOG")"
unset FAKE_QUOTA_TOKENS
"$ACCT" clear acc1 >/dev/null; "$ACCT" use acc2 >/dev/null; "$ACCT" cooldown acc1 1h >/dev/null
eq "claim: joins the account another run has switched to (acc2, about as good as acc3)" "acc2" "$("$ACCT" claim $$ 2>/dev/null)"
rm -f "$AGY_HOME/accounts/.starting.$$"

echo "== no switch while another run is starting"
setup
q acc1 100 40 72; q acc2 100 50 72; q acc3 100 90 72
sleep 30 & other=$!
: >"$AGY_HOME/accounts/.starting.$other"
eq "another run is starting: stays on the account in use" "acc1" "$("$ACCT" claim $$ 2>/dev/null)"
[ -e "$AGY_HOME/accounts/.starting.$$" ] && pass "claim leaves the caller's marker" || fail "claim leaves the caller's marker"
eq "the login did not change" "tok-acc1" "$(cat "$AGY_HOME/antigravity-oauth-token")"
"$ACCT" cooldown acc1 1h >/dev/null
( sleep 1.5; rm -f "$AGY_HOME/accounts/.starting.$other" ) &
start="$(date +%s%N)"
eq "the account in use is out of quota: switches once the other run has started" "acc3" "$("$ACCT" claim $$ 2>/dev/null)"
ms=$((($(date +%s%N) - start) / 1000000))
[ "$ms" -ge 1000 ] && pass "... it did wait (${ms} ms)" || fail "... it did wait" "only ${ms} ms"
"$ACCT" clear acc1 >/dev/null; "$ACCT" use acc1 >/dev/null
touch -d '2 minutes ago' "$AGY_HOME/accounts/.starting.$other"
eq "a marker older than a minute is void" "acc3" "$("$ACCT" claim $$ 2>/dev/null)"
"$ACCT" use acc1 >/dev/null; : >"$AGY_HOME/accounts/.starting.$other"
kill "$other"; wait "$other" 2>/dev/null
eq "a marker of a dead process is void" "acc3" "$("$ACCT" claim $$ 2>/dev/null)"
eq "... and removed" "no" "$([ -e "$AGY_HOME/accounts/.starting.$other" ] && echo yes || echo no)"
rm -f "$AGY_HOME/accounts/.starting.$$"
"$ACCT" claim x >/dev/null 2>&1; eq "claim: bad pid -> exit 2" "2" "$?"

# many runs at once: each run must use the account it reports, and an exhausted one gets the cooldown itself
setup
q acc1 100 40 72; q acc2 100 60 72; q acc3 100 90 72
export FAKE_QUOTA_TOKENS="tok-acc3"
for i in 1 2 3 4 5 6 7 8; do
  "$RUN" --prompt "$T/prompt.txt" --add-dir "$T/work" --log "$T/p$i.jsonl" 2>"$T/p$i.err" & 
done; wait
eq "8 parallel runs: all finish" "8" "$(grep -l "done (account" "$T"/p?.err | wc -l | tr -d ' ')"
[ "$(cd_of acc3)" -gt 0 ] && pass "8 parallel runs: the exhausted acc3 is on cooldown" || fail "8 parallel runs: the exhausted acc3 is on cooldown"
eq "8 parallel runs: no healthy account got a cooldown" "0 0" "$(cd_of acc1) $(cd_of acc2)"
eq "8 parallel runs: what the runs report is what agy ran on" \
  "$(grep -h -o "running on account '[a-z0-9]*'" "$T"/p?.err | sed "s/.*'\(.*\)'/tok-\1/" | sort | uniq -c)" \
  "$(grep -v 'usage' "$FAKE_ARGS_LOG" | cut -d'|' -f1 | sort | uniq -c)"
eq "8 parallel runs: no marker is left" "0" "$(ls -A "$AGY_HOME/accounts" | grep -c '^\.starting' || true)"
unset FAKE_QUOTA_TOKENS

exit 0
