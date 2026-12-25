#!/bin/bash
# Isolated end-to-end test. Neither process can access the production socket.
set -euo pipefail
cd "$(dirname "$0")/.."
D=$(mktemp -d /tmp/guard-mock.XXXXXXXX)
trap 'rm -rf "$D"' EXIT
export GUARD_TEST_DIR="$D"
export GUARD_TEST_FULL_MINUTE="${GUARD_TEST_FULL_MINUTE:-no}"
swiftc -DCLI_ONLY -DGUARD_DEMO plugin/Sources/{Language,Policy,Client,History,Monitor,Control,Service}.swift tests/Demo.swift -o "$D/codex-guardd"
sed 's#^SOCKET = .*#SOCKET = HERE / "control.sock"#' plugin/codex-guard > "$D/codex-guard"
grep -q '^SOCKET = HERE' "$D/codex-guard"
chmod +x "$D/codex-guard"
python3 - <<'PY'
import json, os, subprocess, time
from pathlib import Path
here = Path(os.environ["GUARD_TEST_DIR"])
def call(*args, error=None):
    p = subprocess.run([str(here / "codex-guard"),*args],stdin=subprocess.DEVNULL,capture_output=True,text=True)
    state = json.loads(p.stdout)
    assert state.get("error") == error and state["ok"] == (error is None), (args,state)
    return state
try:
    assert not call("status")["online"]
    s=call("refresh")
    assert s["headless"] and not s["visible"] and not s["uiAvailable"] and s["accountSuffix"]=="123456"
    call("show", error="ui_unavailable")
    call("configure","--threshold","1",error="invalid_settings")
    call("configure","--duration","0d",error="invalid_duration")
    assert s["maxSelectable"]==1 and s["maximum"]==1
    call("configure","--max","2",error="invalid_maximum")
    call("start","--threshold","3","--max","2","--allow-reset",error="invalid_maximum")
    start=("start","--threshold","3","--max","1","--account-suffix","123456")
    # The account changed after the last refresh. No cached count can authorize a start.
    empty=here/"empty-inventory"
    empty.touch()
    blocked=call(*start,"--allow-reset","--allow-immediate",error="no_resets")
    assert blocked["resets"]==blocked["maximum"]==blocked["maxSelectable"]==0
    assert not blocked["canStart"] and not blocked["running"] and not blocked["immediate"]
    call("configure","--max","1",error="no_resets")
    assert not (here/"events.jsonl").exists()
    empty.unlink()
    assert call("refresh")["maximum"]==1
    call(*start,error="authorization_required")
    call(*start,"--allow-reset","--account-ref","wrong",error="account_changed")
    start=(*start,"--account-ref",s["accountRef"])
    call("start","--threshold","10","--max","1","--allow-reset",error="immediate_confirmation_required")
    s=call(*start,"--allow-reset")
    assert s["sessionDuration"]=="8h" and s["sessionExpiresAt"]-s["startedAt"]==28800
    for _ in range(50):
        if call("status").get("lastPollSucceeded"): break
        time.sleep(.1)
    else: raise AssertionError("First mock poll did not complete")
    call("configure","--max","3",error="already_running")
    call("shutdown",error="not_idle_headless")
    assert not call("stop")["running"]
    s=call(*start,"--duration","forever","--allow-reset")
    assert s["running"] and "sessionExpiresAt" not in s and "remainingSeconds" not in s
    call("stop")
    s=call(*start,"--duration","1m","--allow-reset","--interval","300")
    assert s["sessionDuration"]=="1m" and s["remainingSeconds"] in (59,60) and s["remainingBudget"]==1
    if os.environ["GUARD_TEST_FULL_MINUTE"]=="yes":
        time.sleep(60)
        # Check the receipt before querying status, since status also checks expiry.
        for _ in range(50):
            events=[json.loads(t) for t in (here/"events.jsonl").read_text().splitlines()]
            if events[-1]["event"]=="finished": break
            time.sleep(.1)
        assert events[-1]["event"]=="finished" and events[-1]["used"]==0
        assert not call("status")["running"]
    else: call("stop")
    assert call("history")["totalEntries"]==0
    call("shutdown")
    time.sleep(.6)
    assert not call("status")["online"]
    print("PASS — standalone CLI, no UI, consent, immutable cap, 8h, forever, 1m, receipts, shutdown")
finally:
    if (here/"control.sock").exists():
        call("stop")
        call("shutdown")
PY
