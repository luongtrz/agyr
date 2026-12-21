#!/usr/bin/env bash
# Independent core test section: unified login file (antigravity-oauth-token-unified) from agy >= 1.6.1.
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$TEST_DIR/lib.sh"

echo "== unified login file (antigravity-oauth-token-unified)"

utok() {
  printf '{"token":{"access_token":"%s","token_type":"Bearer","refresh_token":"rt-%s","expiry":"2026-12-31T00:00:00Z"},"auth_method":"oauth","unified":true,"id_token_email":"%s@example.test"}\n' "$2" "$1" "$1"
}

exists() { [ -e "$1" ] && echo yes || echo no; }

# 1. Only the unified file exists: agyr save new1 succeeds, slot holds unified content, agyr active reports it
setup
old="$AGY_HOME/antigravity-oauth-token"
uni="$AGY_HOME/antigravity-oauth-token-unified"
rm -f "$old" "$uni"
utok new1 "at-new1" >"$uni"
out="$("$ACCT" save new1 2>&1)"; rc=$?
eq "only unified: save new1 exit 0" "0" "$rc"
eq "only unified: slot holds unified content" "$(cat "$uni")" "$(cat "$AGY_HOME/accounts/new1.token")"
eq "only unified: agyr active reports new1" "new1" "$("$ACCT" active)"
eq "only unified: save did not create old-name file" "no" "$(exists "$old")"

# 2. Both exist: mtime comparison decides which file is LIVE (using touch -t, no sleeps)
setup
old="$AGY_HOME/antigravity-oauth-token"
uni="$AGY_HOME/antigravity-oauth-token-unified"
utok oldwin "at-old-win" >"$old"
utok uniwin "at-uni-win" >"$uni"

# 2a. unified newer -> save uses unified content
touch -t 202601011200 "$old"
touch -t 202601011205 "$uni"
out="$("$ACCT" save pick-uni 2>&1)"; rc=$?
eq "both exist (unified newer): save exit 0" "0" "$rc"
eq "both exist (unified newer): slot holds unified content" "$(cat "$uni")" "$(cat "$AGY_HOME/accounts/pick-uni.token")"

# 2b. old name newer -> save uses old name's content
touch -t 202601011210 "$old"
touch -t 202601011205 "$uni"
out="$("$ACCT" save pick-old 2>&1)"; rc=$?
eq "both exist (old newer): save exit 0" "0" "$rc"
eq "both exist (old newer): slot holds old content" "$(cat "$old")" "$(cat "$AGY_HOME/accounts/pick-old.token")"

# 2c. same mtime -> old name wins
touch -t 202601011215 "$old" "$uni"
out="$("$ACCT" save pick-tie 2>&1)"; rc=$?
eq "both exist (same mtime): save exit 0" "0" "$rc"
eq "both exist (same mtime): slot holds old content" "$(cat "$old")" "$(cat "$AGY_HOME/accounts/pick-tie.token")"

# 3. agyr use <slot> with both files present: both names end up with the slot's content
setup
old="$AGY_HOME/antigravity-oauth-token"
uni="$AGY_HOME/antigravity-oauth-token-unified"
utok acc1 "at-acc1-old" >"$old"
utok acc2 "at-acc2-uni" >"$uni"
touch -t 202601011200 "$old"
touch -t 202601011205 "$uni"
out="$("$ACCT" use acc3 2>&1)"; rc=$?
eq "use with both files: exit 0" "0" "$rc"
eq "use with both files: old name has acc3 content" "$(cat "$AGY_HOME/accounts/acc3.token")" "$(cat "$old")"
eq "use with both files: unified file has acc3 content too" "$(cat "$AGY_HOME/accounts/acc3.token")" "$(cat "$uni")"

# 4. agyr use with unified file: refreshed token writes back to its own slot; unknown token overwrites no slot and is backed up
setup
old="$AGY_HOME/antigravity-oauth-token"
uni="$AGY_HOME/antigravity-oauth-token-unified"
for a in acc1 acc2 acc3; do
  jtok "$a" "at-$a" >"$old"
  "$ACCT" save "$a" >/dev/null
done
"$ACCT" use acc1 >/dev/null
rm -f "$old"
utok acc2 "at-acc2-refreshed" >"$uni"
"$ACCT" use acc3 >/dev/null
eq "use (unified refresh): acc2 slot updated with refreshed access_token" "at-acc2-refreshed" "$(jq -r .token.access_token "$AGY_HOME/accounts/acc2.token")"
eq "use (unified refresh): acc1 slot untouched" "at-acc1" "$(jq -r .token.access_token "$AGY_HOME/accounts/acc1.token")"
eq "use (unified refresh): unified file has acc3 content" "$(cat "$AGY_HOME/accounts/acc3.token")" "$(cat "$uni")"
eq "use (unified refresh): old name has acc3 content" "$(cat "$AGY_HOME/accounts/acc3.token")" "$(cat "$old")"

rm -f "$old"
utok brandnew "at-brandnew" >"$uni"
"$ACCT" use acc2 >/dev/null
eq "use (unified unknown): acc1 slot untouched" "at-acc1" "$(jq -r .token.access_token "$AGY_HOME/accounts/acc1.token")"
eq "use (unified unknown): acc3 slot untouched" "at-acc3" "$(jq -r .token.access_token "$AGY_HOME/accounts/acc3.token")"
eq "use (unified unknown): acc2 slot untouched" "rt-acc2" "$(jq -r .token.refresh_token "$AGY_HOME/accounts/acc2.token")"
eq "use (unified unknown): unknown token backed up to .last-token.bak" "at-brandnew" "$(jq -r .token.access_token "$AGY_HOME/accounts/.last-token.bak")"
eq "use (unified unknown): unified file has acc2 content" "$(cat "$AGY_HOME/accounts/acc2.token")" "$(cat "$uni")"
eq "use (unified unknown): old name has acc2 content" "$(cat "$AGY_HOME/accounts/acc2.token")" "$(cat "$old")"

# 5a. agyr del of active account leaves neither file (both present, unified newer and matching active)
setup
old="$AGY_HOME/antigravity-oauth-token"
uni="$AGY_HOME/antigravity-oauth-token-unified"
for a in acc1 acc2 acc3; do
  jtok "$a" "at-$a" >"$old"
  "$ACCT" save "$a" >/dev/null
done
"$ACCT" use acc1 >/dev/null
utok acc2 "at-acc2-live" >"$uni"
touch -t 202601011200 "$old"
touch -t 202601011205 "$uni"
out="$("$ACCT" del acc2 2>&1)"; rc=$?
eq "del active (unified newer): exit 0" "0" "$rc"
has "del active (unified newer): reports cleared active login" "cleared active login" "$out"
eq "del active (unified newer): old name removed" "no" "$(exists "$old")"
eq "del active (unified newer): unified file removed" "no" "$(exists "$uni")"

# 5b. agyr forget of active account leaves neither file (both present, unified newer)
setup
old="$AGY_HOME/antigravity-oauth-token"
uni="$AGY_HOME/antigravity-oauth-token-unified"
for a in acc1 acc2 acc3; do
  jtok "$a" "at-$a" >"$old"
  "$ACCT" save "$a" >/dev/null
done
"$ACCT" use acc1 >/dev/null
utok acc1 "at-acc1-uni" >"$uni"
touch -t 202601011200 "$old"
touch -t 202601011205 "$uni"
out="$("$ACCT" forget 2>&1)"; rc=$?
eq "forget active (both files): exit 0" "0" "$rc"
eq "forget active (both files): old name removed" "no" "$(exists "$old")"
eq "forget active (both files): unified file removed" "no" "$(exists "$uni")"
eq "forget active (both files): slot kept refreshed copy" "at-acc1-uni" "$(jq -r .token.access_token "$AGY_HOME/accounts/acc1.token")"

# 6. No file at all: save fails with "no login yet" naming both files
setup
old="$AGY_HOME/antigravity-oauth-token"
uni="$AGY_HOME/antigravity-oauth-token-unified"
rm -f "$old" "$uni"
out="$("$ACCT" save missing 2>&1)"; rc=$?
eq "no login file: save exit 1" "1" "$rc"
has "no login file: error says no login yet" "no login yet" "$out"
has "no login file: error names old file" "antigravity-oauth-token" "$out"
has "no login file: error names unified file" "antigravity-oauth-token-unified" "$out"

# 7. agyr list, agyr list -c, and agyr active when only the unified file exists
setup
old="$AGY_HOME/antigravity-oauth-token"
uni="$AGY_HOME/antigravity-oauth-token-unified"
for a in acc1 acc2 acc3; do
  jtok "$a" "at-$a" >"$old"
  "$ACCT" save "$a" >/dev/null
done
"$ACCT" use acc1 >/dev/null
rm -f "$old"
utok acc2 "at-acc2-unified" >"$uni"
eq "only unified: agyr active detects acc2" "acc2" "$("$ACCT" active)"
out="$("$ACCT" list 2>&1)"; rc=$?
eq "only unified: agyr list exit 0" "0" "$rc"
has "only unified: agyr list marks * acc2" "* acc2" "$out"
hasnt "only unified: agyr list does not mark * acc1" "* acc1" "$out"
has "only unified: acc2 measured from unified LIVE snapshot" "at-acc2-unified" "$(cat "$FAKE_ARGS_LOG")"
eq "only unified: acc1 quota measured (60%)" "60" "$(jq -r .quota.acc1.g5 "$AGY_HOME/accounts/state.json")"
eq "only unified: acc2 quota measured (70%)" "70" "$(jq -r .quota.acc2.g5 "$AGY_HOME/accounts/state.json")"
eq "only unified: agyr list left old-name file absent" "no" "$(exists "$old")"
eq "only unified: agyr list left unified file intact" "yes" "$(exists "$uni")"

out_c="$("$ACCT" list -c 2>&1)"; rc=$?
eq "only unified: agyr list -c exit 0" "0" "$rc"
has "only unified: agyr list -c marks * acc2" "* acc2" "$out_c"

# Unsaved unified login: agyr list warns that it matches no slot
rm -f "$old"
utok unsaved1 "at-unsaved1" >"$uni"
out_u="$("$ACCT" list -c 2>&1)"; rc=$?
eq "only unified (unsaved): agyr list -c exit 0" "0" "$rc"
hasnt "only unified (unsaved): no * on saved accounts" "* acc" "$out_u"
has "only unified (unsaved): warns that login matches no slot" "matches no slot" "$out_u"

# 7b. agyr use with only the old name (and the unified-session marker): the unified file is created with the same content,
# the marker is left alone; and then the unified file is what agyr sees as live (agy ignores the old name once the marker exists)
setup
old="$AGY_HOME/antigravity-oauth-token"
uni="$AGY_HOME/antigravity-oauth-token-unified"
mark="$AGY_HOME/antigravity-oauth-token-unified-session"
rm -f "$old" "$uni"; : >"$mark"
"$ACCT" use acc2 >/dev/null
eq "use (marker, no unified yet): old name has acc2 content" "$(cat "$AGY_HOME/accounts/acc2.token")" "$(cat "$old")"
eq "use (marker, no unified yet): unified file created with acc2 content" "$(cat "$AGY_HOME/accounts/acc2.token")" "$(cat "$uni")"
eq "use (marker, no unified yet): marker untouched" "yes" "$(exists "$mark")"
"$ACCT" use acc3 >/dev/null
eq "use again: both names switch to acc3" "$(cat "$AGY_HOME/accounts/acc3.token")|$(cat "$AGY_HOME/accounts/acc3.token")" "$(cat "$old")|$(cat "$uni")"
eq "use again: agyr active reports acc3" "acc3" "$("$ACCT" active)"

# 8. Help text mentions the unified file
has "agyr help mentions unified file" "antigravity-oauth-token-unified" "$("$ACCT" help)"
has "agyr help save mentions unified file" "antigravity-oauth-token-unified" "$("$ACCT" help save)"

exit 0
