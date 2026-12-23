"""Exercise reservation observation using isolated records and mock commands."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from harness.binaries import require_binary


GH = r'''#!/usr/bin/env python3
import json, sys
args = sys.argv[1:]
if args == ["auth", "status", "--active", "--hostname", "github.com", "--no-refresh", "--json", "hosts"]:
    print(json.dumps({"hosts":{"github.com":[{"host":"github.com","active":True,"state":"success","login":"owner"}]}}))
elif args == ["pr", "list", "--repo", "org/repo", "--state", "open", "--limit", "101", "--json", "url,title,body,state,closingIssuesReferences"]:
    print("[]")
else:
    raise SystemExit(2)
'''

LOUPE = r'''#!/usr/bin/env python3
import json, sys
args = sys.argv[1:]
if args == ["issue", "overview", "https://github.com/org/repo/issues/7"]:
    print(json.dumps({"data":{"issue":{"url":args[2],"state":"OPEN","assignees":["owner"]}}}))
elif args == ["issue", "relations", "https://github.com/org/repo/issues/7", "--limit", "100"]:
    print(json.dumps({"data":{"blockedBy":{"items":[],"totalCount":0,"truncated":False}}}))
else:
    raise SystemExit(2)
'''

HOST = r'''#!/usr/bin/env python3
import sys
if sys.argv[1:] != ["autonomy", "list"]:
    raise SystemExit(2)
print("[]")
'''


class ReservationObserveTest(unittest.TestCase):
    def test_isolated_candidate_preflight_and_missing_policy(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            home = root / "home"
            desk = home / "agent-desk"
            (desk / "items").mkdir(parents=True)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            for name, script in (("gh", GH), ("gh-loupe", LOUPE), ("harnexus", HOST)):
                file = bin_dir / name
                file.write_text(script)
                file.chmod(0o755)
            policy = {"slots":[{"id":"morning","startsAt":"2026-12-24T05:00:00+09:00","endsAt":"2026-12-24T06:00:00+09:00","slotLimit":1,"continuationLimit":2}],"candidates":[{"taskId":"org/repo#7","identities":["gh:org/repo#7","manual:example"],"repositories":["org/repo"],"issues":["org/repo#7"],"operations":["research"],"slots":["morning"]}]}
            config = {"limits":{"max_waiting_reviews":1,"max_continues":2},"sources":[{"name":"main","add":["org/repo#7"]}]}
            item = {"key":"gh:org/repo#7","source":"main","status":"ready","worker_thread":""}
            (desk / "reservation-policy.yaml").write_text(json.dumps(policy))
            (desk / "config.yaml").write_text(json.dumps(config))
            (desk / "items" / "item.yaml").write_text(json.dumps(item))
            env = {**os.environ, "HOME":str(home), "XDG_STATE_HOME":str(root / "state"), "PATH":str(bin_dir) + os.pathsep + os.environ["PATH"]}
            binary = require_binary("HARNEXUS_CREW_NATIVE")
            def invoke(request):
                return subprocess.run([binary, "reservation-observe"], input=json.dumps(request), text=True, capture_output=True, env=env)
            candidate = invoke({"kind":"candidate","taskId":"org/repo#7","slotId":"morning"})
            self.assertEqual(candidate.returncode, 0, candidate.stderr)
            self.assertEqual(json.loads(candidate.stdout)["candidate"]["identities"], policy["candidates"][0]["identities"])
            result = invoke({"kind":"preflight","taskId":"org/repo#7","slotId":"morning","reservationId":"r1","revision":"v1"})
            self.assertEqual(result.returncode, 0, result.stderr)
            observed = json.loads(result.stdout)
            self.assertTrue(observed["clear"])
            self.assertEqual(observed["validUntil"] - observed["observedAt"], 15000)
            self.assertEqual(json.loads((desk / "items" / "item.yaml").read_text()), item)
            injected = invoke({"kind":"candidate","taskId":"org/repo#7","slotId":"morning","path":"/tmp/other"})
            self.assertNotEqual(injected.returncode, 0)
            duplicate = subprocess.run([binary, "reservation-observe"], input='{"kind":"candidate","kind":"candidate","taskId":"org/repo#7","slotId":"morning"}', text=True, capture_output=True, env=env)
            self.assertNotEqual(duplicate.returncode, 0)
            (desk / "config.yaml").write_text('{"limits":{"max_waiting_reviews":1,"max_continues":2},"limits":{"max_waiting_reviews":1,"max_continues":2},"sources":[{"name":"main","add":["org/repo#7"]}]}')
            self.assertNotEqual(invoke({"kind":"candidate","taskId":"org/repo#7","slotId":"morning"}).returncode, 0)
            (desk / "config.yaml").write_text(json.dumps(config))
            (desk / "items" / "item.yaml").unlink()
            (desk / "items" / "item.yaml").symlink_to(desk / "config.yaml")
            self.assertNotEqual(invoke({"kind":"candidate","taskId":"org/repo#7","slotId":"morning"}).returncode, 0)
            (desk / "reservation-policy.yaml").unlink()
            self.assertNotEqual(invoke({"kind":"candidate","taskId":"org/repo#7","slotId":"morning"}).returncode, 0)
