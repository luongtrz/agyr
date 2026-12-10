#!/usr/bin/env bash
# Independent core test section: weekly-only tier (no Five Hour quota window reported).
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$TEST_DIR/lib.sh"

echo "== list: weekly-only tier (no 5-hour quota window)"
setup
export FAKE_WEEKLY_ONLY_TOKENS="tok-acc3"
export FAKE_WEEK_ORDER=1
out="$("$ACCT" list -w 2>&1)"; rc=$?
row3="$(grep '  acc3 ' <<<"$out")"
eq "weekly-only tier: exit 0, not a measuring failure" "0" "$rc"
hasnt "weekly-only tier: not reported as 'measure failed'" "measure failed" "$out"
has "weekly-only tier: status is ready" "ready" "$row3"
has "weekly-only tier: weekly column shows 70%" "70%" "$row3"
has "weekly-only tier: 5-hour column shows -" "   -  " "$row3"
eq "weekly-only tier: g5 stored as null in state.json" "null" "$(jq -r .quota.acc3.g5 "$AGY_HOME/accounts/state.json")"
tot_row="$(grep 'TOTAL (3)' <<<"$out")"
has "weekly-only tier: TOTAL (3) includes all 3 accounts" "TOTAL (3)" "$tot_row"
has "weekly-only tier: TOTAL GEMINI 5H sums only 2 accounts with 5H" "130%/200%" "$tot_row"
has "weekly-only tier: TOTAL GEMINI WEEK sums all 3 accounts" "180%/300%" "$tot_row"
eq "weekly-only tier: next picks acc3 when its weekly reset is soonest" "acc3" "$("$ACCT" next)"

# agyr test on weekly-only account shows - instead of ?>?
out_test="$("$ACCT" test acc3 2>/dev/null)"
hasnt "weekly-only tier: test does not show ?>?" "?>?" "$out_test"
has "weekly-only tier: test succeeds on Gemini" "ok in" "$(grep '  acc3 ' <<<"$out_test")"

exit 0
