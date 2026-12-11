#!/usr/bin/env bash
# Independent core test section: temp dir low-space warnings and post-run diagnostics.
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$TEST_DIR/lib.sh"

echo "== tmp space warnings (agyr list & agyr test)"

# 1. Low temp space on agyr list: early warning printed once to stderr, measurement still runs and succeeds
setup
mkdir -p "$T/tmp"
out="$(TMPDIR="$T/tmp" AGYR_TMP_FREE_KB=5000 "$ACCT" list 2>"$T/list-low.err")"; rc=$?
err="$(cat "$T/list-low.err")"
eq "list low space: exit 0" "0" "$rc"
has "list low space: warning names temp dir" "temp dir $T/tmp" "$err"
has "list low space: warning states free MB" "4 MB free" "$err"
has "list low space: warning states needed MB (9)" "9 MB" "$err"
has "list low space: warning includes TMPDIR hint" "TMPDIR=" "$err"
has "list low space: warning names list command" "agyr list" "$err"
eq "list low space: warning printed once" "1" "$(grep -c 'the temp dir' <<<"$err")"
has "list low space: table still printed" "ACCOUNT" "$out"
eq "list low space: all 3 accounts measured (acc3 g5=80)" "80" "$(jq -r '.quota.acc3.g5' "$AGY_HOME/accounts/state.json")"
eq "list low space: no temp HOME left behind" "0" "$(ls -A "$T/tmp" | wc -l | tr -d ' ')"

# 2. Plenty of free space on agyr list: silent on stderr
setup
mkdir -p "$T/tmp"
out="$(TMPDIR="$T/tmp" AGYR_TMP_FREE_KB=9999999 "$ACCT" list 2>"$T/list-ok.err")"; rc=$?
err="$(cat "$T/list-ok.err")"
eq "list plenty space: exit 0" "0" "$rc"
hasnt "list plenty space: no temp dir warning" "temp dir" "$err"

# 3. FAKE_NOSPACE_TOKENS with plenty of space: exit 1, precise post-run note, other accounts still measured
setup
mkdir -p "$T/tmp"
out="$(TMPDIR="$T/tmp" AGYR_TMP_FREE_KB=9999999 FAKE_NOSPACE_TOKENS="tok-acc2" "$ACCT" list 2>"$T/list-nospace.err")"; rc=$?
err="$(cat "$T/list-nospace.err")"
eq "list nospace: exit 1" "1" "$rc"
hasnt "list nospace: no early warning when space is plenty" "will probably fail" "$err"
has "list nospace: precise note reports 1 of 3" "1 of 3" "$err"
has "list nospace: precise note mentions no space left" "no space left" "$err"
has "list nospace: precise note says not a token problem" "not a token problem" "$err"
has "list nospace: precise note names temp dir" "$T/tmp" "$err"
has "list nospace: precise note includes TMPDIR hint" "TMPDIR=" "$err"
eq "list nospace: acc1 still measured (g5=60)" "60" "$(jq -r '.quota.acc1.g5' "$AGY_HOME/accounts/state.json")"
eq "list nospace: acc3 still measured (g5=80)" "80" "$(jq -r '.quota.acc3.g5' "$AGY_HOME/accounts/state.json")"
has "list nospace: acc2 row still says measure failed" "measure failed" "$(grep '  acc2 ' <<<"$out")"
eq "list nospace: no temp HOME or marker left behind" "0" "$(ls -A "$T/tmp" | wc -l | tr -d ' ')"

# 4. FAKE_DEAD_TOKENS with plenty of space: exit 1, NO temp-dir note
setup
mkdir -p "$T/tmp"
out="$(TMPDIR="$T/tmp" AGYR_TMP_FREE_KB=9999999 FAKE_DEAD_TOKENS="tok-acc2" "$ACCT" list 2>"$T/list-dead.err")"; rc=$?
err="$(cat "$T/list-dead.err")"
eq "list dead token: exit 1" "1" "$rc"
hasnt "list dead token: no temp dir note" "temp dir" "$err"
hasnt "list dead token: no nospace note" "no space left" "$err"

# 5. FAKE_DEAD_TOKENS with low space (no nospace log marker): softer likely-cause note
setup
mkdir -p "$T/tmp"
out="$(TMPDIR="$T/tmp" AGYR_TMP_FREE_KB=5000 FAKE_DEAD_TOKENS="tok-acc2" "$ACCT" list 2>"$T/list-dead-low.err")"; rc=$?
err="$(cat "$T/list-dead-low.err")"
eq "list dead token + low space: exit 1" "1" "$rc"
has "list dead token + low space: softer likely-cause note" "likely cause" "$err"

# 6. agyr test: early warning with low AGYR_TMP_FREE_KB and precise note with FAKE_NOSPACE_TOKENS
setup
mkdir -p "$T/tmp"
out="$(TMPDIR="$T/tmp" AGYR_TMP_FREE_KB=5000 "$ACCT" test 2>"$T/test-low.err")"; rc=$?
err="$(cat "$T/test-low.err")"
eq "test low space: exit 0" "0" "$rc"
has "test low space: warning names temp dir" "temp dir $T/tmp" "$err"
has "test low space: warning states free MB" "4 MB free" "$err"
has "test low space: warning states needed MB (9)" "9 MB" "$err"
has "test low space: warning includes TMPDIR hint" "TMPDIR=" "$err"
has "test low space: warning names test command" "agyr test" "$err"
eq "test low space: all 3 answered" "3" "$(grep -c 'ok in' <<<"$out")"
eq "test low space: no temp dir left behind" "0" "$(ls -A "$T/tmp" | wc -l | tr -d ' ')"

setup
mkdir -p "$T/tmp"
out="$(TMPDIR="$T/tmp" AGYR_TMP_FREE_KB=9999999 FAKE_NOSPACE_TOKENS="tok-acc2" "$ACCT" test 2>"$T/test-nospace.err")"; rc=$?
err="$(cat "$T/test-nospace.err")"
eq "test nospace: exit 1" "1" "$rc"
has "test nospace: precise note reports 1 of 3" "1 of 3" "$err"
has "test nospace: precise note mentions no space left" "no space left" "$err"
has "test nospace: precise note says not a token problem" "not a token problem" "$err"
has "test nospace: precise note includes TMPDIR hint" "TMPDIR=" "$err"
eq "test nospace: no temp dir left behind" "0" "$(ls -A "$T/tmp" | wc -l | tr -d ' ')"

# 7. wincred backend: no early warning even when AGYR_TMP_FREE_KB is low
setup
export AGYR_BACKEND=wincred FAKE_CRED_FILE="$T/cred"
cp "$AGY_HOME/accounts/acc1.token" "$FAKE_CRED_FILE"
out="$(AGYR_TMP_FREE_KB=5000 "$ACCT" list 2>"$T/wincred.err")"; rc=$?
err="$(cat "$T/wincred.err")"
eq "wincred list low space: exit 0" "0" "$rc"
hasnt "wincred list low space: no temp dir warning" "temp dir" "$err"
export AGYR_BACKEND=file
unset FAKE_CRED_FILE

# 8. agyr list -c (cached): never warns even when AGYR_TMP_FREE_KB is low
setup
AGYR_TMP_FREE_KB=9999999 "$ACCT" list >/dev/null 2>&1
out="$(AGYR_TMP_FREE_KB=5000 "$ACCT" list -c 2>"$T/cached.err")"; rc=$?
err="$(cat "$T/cached.err")"
eq "list -c low space: exit 0" "0" "$rc"
hasnt "list -c low space: never warns" "temp dir" "$err"

# 9. Mixed failures (1 confirmed nospace + 1 unlogged failure): low space blames temp dir for all failed; plenty space counts only confirmed
setup
mkdir -p "$T/tmp"
out="$(TMPDIR="$T/tmp" AGYR_TMP_FREE_KB=5000 FAKE_NOSPACE_TOKENS="tok-acc2" FAKE_DEAD_TOKENS="tok-acc3" "$ACCT" list 2>"$T/mixed-low.err")"; rc=$?
err="$(cat "$T/mixed-low.err")"
eq "list mixed + low space: exit 1" "1" "$rc"
has "list mixed + low space: note reports 2 of 3 failed" "2 of 3" "$err"
has "list mixed + low space: note mentions 1 logged no space left on device" '1 of them logged "no space left on device"' "$err"
has "list mixed + low space: note says not a token problem" "not a token problem" "$err"
has "list mixed + low space: note includes TMPDIR hint" "TMPDIR=" "$err"

setup
mkdir -p "$T/tmp"
out="$(TMPDIR="$T/tmp" AGYR_TMP_FREE_KB=9999999 FAKE_NOSPACE_TOKENS="tok-acc2" FAKE_DEAD_TOKENS="tok-acc3" "$ACCT" list 2>"$T/mixed-ok.err")"; rc=$?
err="$(cat "$T/mixed-ok.err")"
eq "list mixed + plenty space: exit 1" "1" "$rc"
has "list mixed + plenty space: note counts only confirmed (1 of 3)" "1 of 3" "$err"
hasnt "list mixed + plenty space: note does not claim 2 of 3" "2 of 3" "$err"

exit 0
