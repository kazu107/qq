from datetime import datetime, timezone
from io import BytesIO
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.error import URLError

import external
import notify
import vps


class MonitorTest(unittest.TestCase):
    def test_transition_rules(self):
        self.assertEqual(list(notify.transitions({}, {"disk": (True, "ok")})), [])
        self.assertEqual(list(notify.transitions({}, {"disk": (False, "full")})), ["障害: full"])
        self.assertEqual(list(notify.transitions({"disk": False}, {"disk": (False, "full")})), [])
        self.assertEqual(list(notify.transitions({"disk": False}, {"disk": (True, "ok")})), ["復旧: ok"])

    def test_external_probe_retries_before_reporting_down(self):
        with patch.object(external, "build_opener") as opener:
            opener.return_value.open.side_effect = [URLError("timeout"), TimeoutError(), URLError("unreachable")]
            self.assertEqual(external.probe(delay=0), "down")
            self.assertEqual(opener.return_value.open.call_count, 3)
            self.assertEqual(opener.return_value.open.call_args.args[0].get_header("User-agent"), "QueueQuest-Monitor/1.0")

    def test_external_delivers_only_changed_state_or_explicit_test(self):
        with patch.object(external, "send") as sender:
            external.deliver_status("down", "down")
            sender.assert_not_called()
            external.deliver_status("up", "down")
            self.assertIn("復旧", sender.call_args.args[1])
            sender.reset_mock()
            external.deliver_status("up", "up", test=True)
            self.assertIn("通知テスト", sender.call_args.args[1])

    def test_ci_rejects_fork_and_success(self):
        run = {"id": 42, "name": "Publish Web PCK to R2", "head_branch": "main", "conclusion": "failure",
               "head_repository": {"full_name": "kazu107/qq"}}
        with patch.object(external, "send") as sender:
            external.deliver_ci({"workflow_run": {**run, "head_repository": {"full_name": "fork/qq"}}})
            external.deliver_ci({"workflow_run": {**run, "conclusion": "success"}})
            sender.assert_not_called()
            external.deliver_ci({"workflow_run": run})
            self.assertIn("/actions/runs/42", sender.call_args.args[1])

    def test_github_history_uses_only_successful_status_jobs(self):
        with patch.object(external, "github", side_effect=[{"workflow_runs": [
            {"id": 4, "event": "schedule"}, {"id": 3, "event": "workflow_run"}, {"id": 2, "event": "schedule"},
        ]}, {"jobs": [{"name": "Discord status / down", "conclusion": "success"}]}]) as api:
            self.assertEqual(external.previous_status(4), "down")
            self.assertTrue(api.call_args.args[0].endswith("/2/jobs"))

    def test_backup_ignores_incomplete_files_and_invalid_dates(self):
        with tempfile.TemporaryDirectory() as path:
            root = Path(path)
            (root / "qq-db-20261210T000000Z-01234567.cms").write_bytes(b"opaque ciphertext")
            (root / "qq-db-20269999T000000Z-01234567.cms").write_bytes(b"invalid date")
            (root / "qq-db-20261211T000000Z-01234567.cms.part").write_bytes(b"partial")
            (root / "qq-db-20261212T000000Z-01234567.cms").touch()
            self.assertEqual(vps.newest_backup(root), datetime(2026, 12, 10, tzinfo=timezone.utc))

    def test_disk_recovery_requires_less_than_80_percent(self):
        stat = Mock(f_blocks=100, f_bfree=17, f_bavail=17)
        with patch.object(vps.os, "statvfs", return_value=stat, create=True):
            self.assertTrue(vps.disk_status(True)[0])
            self.assertFalse(vps.disk_status(False)[0])

    def test_discord_no_mentions_or_token_in_connection_error(self):
        url = "https://discord.com/api/webhooks/" + "1" * 18 + "/" + "A" * 64
        with patch.object(notify, "build_opener") as opener:
            response = BytesIO(b'{"id":"123"}')
            response.status = 200
            opener.return_value.open.return_value = response
            notify.send(url, "Test @everyone")
            req = opener.return_value.open.call_args.args[0]
            self.assertEqual(json.loads(req.data)["allowed_mentions"], {"parse": []})
            opener.return_value.open.side_effect = URLError(url)
            with self.assertRaisesRegex(RuntimeError, r"^Discord delivery failed \(connection or invalid response\)$"):
                notify.send(url, "Test")


if __name__ == "__main__":
    unittest.main()
