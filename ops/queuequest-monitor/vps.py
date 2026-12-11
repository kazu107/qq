import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import subprocess
import sys

from notify import send, transitions


ARCHIVE = re.compile(r"qq-db-([0-9]{8}T[0-9]{6}Z)-[0-9a-f]{8}\.cms")
BACKUP_DIRECTORY = Path("/var/lib/queuequest-backups")
FAILED_RELEASE = Path("/opt/queuequest-deploy/failed-commit")


def service_values(unit):
    result = subprocess.run(
        ["systemctl", "show", "-p", "LoadState,ActiveState,UnitFileState,Result", unit],
        capture_output=True, text=True, check=True, timeout=8,
    )
    return dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)


def timer_ok(unit):
    info = service_values(unit)
    return info.get("ActiveState") == "active" and info.get("UnitFileState") == "enabled"


def job_ok(unit):
    info = service_values(unit)
    return info.get("LoadState") == "loaded" and info.get("Result") == "success" and info.get("ActiveState") != "failed"


def newest_backup(directory):
    dates = []
    for item in directory.iterdir():
        match = ARCHIVE.fullmatch(item.name)
        if match and item.is_file() and not item.is_symlink() and item.stat().st_size > 0:
            try:
                dates.append(datetime.strptime(match[1], "%Y%m%dT%H%M%SZ").replace(tzinfo=timezone.utc))
            except ValueError:
                continue
    return max(dates, default=None)


def backup_status():
    if not timer_ok("queuequest-db-backup.timer"):
        return False, "DBバックアップのタイマーが停止しています。"
    if not job_ok("queuequest-db-backup.service"):
        return False, "DBバックアップの実行に失敗しました。"
    recent = newest_backup(BACKUP_DIRECTORY)
    age = (datetime.now(timezone.utc) - recent).total_seconds() if recent else float("inf")
    if not -300 <= age <= 36 * 3600:
        return False, "36時間以内の有効な暗号化DBバックアップがありません。"
    return True, "DBバックアップは正常です。"


def deploy_status():
    if not timer_ok("queuequest-autodeploy.timer"):
        return False, "自動デプロイのタイマーが停止しています。"
    if FAILED_RELEASE.is_file() or not job_ok("queuequest-autodeploy.service"):
        return False, "自動デプロイが失敗しました。VPSのデプロイログを確認してください。"
    return True, "自動デプロイは正常です。"


def disk_status(was_healthy):
    stat = os.statvfs("/")
    used = stat.f_blocks - stat.f_bfree
    percent = 100 * used / max(used + stat.f_bavail, 1)
    healthy = percent < (80 if was_healthy is False else 85)
    return healthy, f"VPSのディスク使用率は{percent:.1f}%です。"


def observe(previous):
    result = {}
    for name, check in (
        ("backup", backup_status), ("deploy", deploy_status),
        ("disk", lambda: disk_status(previous.get("disk"))),
    ):
        try:
            result[name] = check()
        except (OSError, subprocess.SubprocessError, ValueError):
            result[name] = False, f"VPS監視で {name} の状態を取得できませんでした。"
    return result


def main():
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="Print checks without sending or saving state")
    mode.add_argument("--test", action="store_true", help="Send a clearly labelled VPS test message only")
    args = parser.parse_args()
    if args.test:
        send(read_webhook(), "[QueueQuest] 通知テスト: VPSからDiscordへ接続できました。障害は発生していません。")
        print("QUEUEQUEST_VPS_DISCORD_TEST_OK")
        return
    state = Path(os.environ.get("STATE_DIRECTORY", "/var/lib/queuequest-monitor")) / "status.json"
    previous = json.loads(state.read_text()) if state.exists() else {}
    current = observe(previous)
    messages = list(transitions(previous, current))
    if not args.check:
        if messages:
            send(read_webhook(), "[QueueQuest / VPS]\n" + "\n".join(messages))
        # A failed delivery must leave the previous state intact so the alert is retried.
        temporary = state.with_suffix(".tmp")
        temporary.write_text(json.dumps({key: value[0] for key, value in current.items()}))
        temporary.replace(state)
    print("QUEUEQUEST_VPS_MONITOR", " ".join(f"{key}={'ok' if value[0] else 'failed'}" for key, value in current.items()))


def read_webhook():
    directory = os.environ.get("CREDENTIALS_DIRECTORY", "/etc/queuequest-monitor")
    name = "discord" if "CREDENTIALS_DIRECTORY" in os.environ else "discord.url"
    return (Path(directory) / name).read_text().strip()


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError) as exc:
        print(f"QueueQuest VPS monitor failed: {exc}", file=sys.stderr)
        raise SystemExit(1) from None
