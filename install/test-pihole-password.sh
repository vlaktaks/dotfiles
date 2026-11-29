#!/usr/bin/env bash
# Regression tests for install/pihole/pihole-password — run WITHOUT sudo,
# with PATH shims intercepting ssh/tee.
#   bash install/test-pihole-password.sh
# Covers: PTY allocation (-t and no stdin capture), exit-status propagation,
# success reported ONLY on exit 0, failure and cancellation never report
# success, and the absence of any plaintext record writing in the script.
set -uo pipefail

PW="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pihole/pihole-password"
[ -f "$PW" ] || { echo "missing $PW" >&2; exit 2; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
SHIM="$TMP/shim"; mkdir -p "$SHIM"
PASS=0; FAIL=0
ok()  { echo "  ok:   $*"; PASS=$((PASS+1)); }
bad() { echo "  FAIL: $*"; FAIL=$((FAIL+1)); }

make_ssh() { # exit-code to return; args are logged
  local rc="$1"
  cat > "$SHIM/ssh" <<EOF
#!/usr/bin/env bash
echo "ssh \$*" >> "$TMP/log"
exit $rc
EOF
  chmod 755 "$SHIM/ssh"
}
export PATH="$SHIM:$PATH"
unset SSH_HOST 2>/dev/null || true

# 1. the PTY must be allocated by the ACTUAL invocation (not a comment) and
#    stdin never captured
if grep -qE 'ssh -t "\$SSH_HOST"' "$PW" && ! grep -qE "<<|read -r? -s" "$PW"; then
  ok "PTY preserved: real ssh -t invocation, no heredoc/pipe/capture of stdin"
else
  bad "PTY preservation (script feeds stdin or lacks -t)"
fi

# 1b. the shim must actually receive -t (and the remote command) from the run
rm -f "$TMP/log"
make_ssh 0
bash "$PW" </dev/null >/dev/null 2>&1 || true
if grep -q -- "-t" "$TMP/log" && grep -q "pihole setpassword" "$TMP/log"; then
  ok "ssh invoked with -t and the native setpassword command"
else
  bad "ssh argv (log: $(cat "$TMP/log"))"
fi

# 1c. the record removal must be ordered AFTER the password change
if awk '/pihole setpassword/{seen=1} seen && /rm -f .opt.pihole.secrets.admin-password/{print "OK"; exit}' "$PW" | grep -q OK; then
  ok "record removal ordered after a successful setpassword"
else
  bad "ordering: record removal not after setpassword"
fi

# 2. remote success (rc 0) → success message, exit 0
rm -f "$TMP/log"
make_ssh 0
OUT="$(bash "$PW" </dev/null 2>&1)"; rc=$?
if [ "$rc" = 0 ] && printf '%s' "$OUT" | grep -q "password changed"; then
  ok "success path: success message only on exit 0"
else
  bad "success path (rc=$rc out: $OUT)"
fi

# 3. sudo failure (rc 1) → error message, exit 1, NO success message
rm -f "$TMP/log"
make_ssh 1
OUT="$(bash "$PW" </dev/null 2>&1)"; rc=$?
if [ "$rc" = 1 ] && printf '%s' "$OUT" | grep -q "failed or was cancelled" \
   && ! printf '%s' "$OUT" | grep -q "password changed"; then
  ok "failure path: error only, correct exit status, no false success"
else
  bad "failure path (rc=$rc out: $OUT)"
fi

# 4. cancellation (rc 130) → error, exit 130, no success message
rm -f "$TMP/log"
make_ssh 130
OUT="$(bash "$PW" </dev/null 2>&1)"; rc=$?
if [ "$rc" = 130 ] && ! printf '%s' "$OUT" | grep -q "password changed"; then
  ok "cancellation path: exit 130 propagated, no false success"
else
  bad "cancellation path (rc=$rc out: $OUT)"
fi

# 5. ssh connection failure (rc 255) → error, no success message
rm -f "$TMP/log"
make_ssh 255
OUT="$(bash "$PW" </dev/null 2>&1)"; rc=$?
if [ "$rc" = 255 ] && ! printf '%s' "$OUT" | grep -q "password changed"; then
  ok "ssh failure path: propagated, no false success"
else
  bad "ssh failure path (rc=$rc out: $OUT)"
fi

# 6. static: no record writing, no sudo -S, no password variables
if ! grep -qE "sudo -S|WEBPASSWORD=.*\$PW|secrets/admin-password.*printf|tee -a" "$PW"; then
  ok "no plaintext record writing, no sudo -S, no stored credentials"
else
  bad "record/credential handling in script"
fi

echo
echo "passed=$PASS failed=$FAIL"
exit "$FAIL"
