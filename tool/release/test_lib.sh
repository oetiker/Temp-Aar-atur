#!/usr/bin/env bash
# Tests for tool/release/lib.sh. Run: bash tool/release/test_lib.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

failures=0
fail() { echo "FAIL: $*"; failures=$((failures + 1)); }

expect_out() { # expected, command...
  local want=$1; shift
  local got
  got=$("$@" 2>/dev/null) || { fail "$* exited non-zero"; return; }
  [ "$got" = "$want" ] || fail "$*: want '$want', got '$got'"
}
expect_fail() { # command...
  if ("$@") >/dev/null 2>&1; then fail "$* should have failed"; fi
}

expect_out 10900 build_number 1.9.0
expect_out 20013 build_number 2.0.13
expect_out 10800 build_number 1.8.0
expect_fail build_number 1.100.0
expect_fail build_number 1.9.100
expect_fail build_number 1.9
expect_fail build_number v1.9.0
expect_fail build_number ''

err=$( (FOO='' require_env FOO) 2>&1 >/dev/null ) && fail "require_env with empty FOO should fail"
case "$err" in *FOO*) ;; *) fail "require_env stderr should name FOO, got '$err'" ;; esac
err=$( (unset FOO; require_env FOO) 2>&1 >/dev/null ) && fail "require_env with unset FOO should fail"
(FOO=x BAR=y require_env FOO BAR) || fail "require_env with FOO and BAR set should pass"
err=$( (FOO=x BAR='' require_env FOO BAR) 2>&1 >/dev/null ) && fail "require_env should fail on empty BAR"
case "$err" in *BAR*) ;; *) fail "require_env stderr should name BAR, got '$err'" ;; esac

if [ "$failures" -eq 0 ]; then echo "lib.sh: all tests passed"; else echo "lib.sh: $failures failed"; exit 1; fi
