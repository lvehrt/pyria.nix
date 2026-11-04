#!/usr/bin/env bash
# eval matrix + must-fail checks; --vm also runs the nixos vm tests.
# run from anywhere; uses the working tree of the pyria repo.
set -uo pipefail
cd "$(dirname "$0")"
fail=0
attrs() { nix eval --json ".#$1" --apply builtins.attrNames | jq -r '.[]'; }

for c in $(attrs nixosConfigurations); do
  if nix eval --raw ".#nixosConfigurations.$c.config.system.build.toplevel.drvPath" >/dev/null 2>err.log; then
    echo "eval   ok    $c"
  else
    echo "eval   FAIL  $c"; tail -5 err.log; fail=1
  fi
done

for c in $(attrs mustFail); do
  if nix eval --raw ".#mustFail.$c.config.system.build.toplevel.drvPath" >/dev/null 2>err.log; then
    echo "refuse FAIL  $c (evaluated, should have been refused)"; fail=1
  elif grep -q 'Failed assertions' err.log; then
    echo "refuse ok    $c"
  else
    echo "refuse FAIL  $c (failed, but not on an assertion)"; tail -5 err.log; fail=1
  fi
done

for c in $(attrs mustFailBuild); do
  checks=$(nix eval --json ".#mustFailBuild.$c.config.system.checks" --apply 'map (d: d.drvPath)' | jq -r '.[]')
  if nix build --no-link $(printf '%s^* ' $checks) >/dev/null 2>err.log; then
    echo "check  FAIL  $c (built, should have failed)"; fail=1
  else
    echo "check  ok    $c"
  fi
done
rm -f err.log

if [[ "${1:-}" == "--vm" ]]; then
  for t in $(attrs checks.x86_64-linux); do
    if nix build --no-link -L ".#checks.x86_64-linux.$t" >"vm-$t.log" 2>&1; then
      echo "vm     ok    $t"
    else
      echo "vm     FAIL  $t (see tests/vm-$t.log)"; tail -15 "vm-$t.log"; fail=1
    fi
  done
fi
exit $fail
