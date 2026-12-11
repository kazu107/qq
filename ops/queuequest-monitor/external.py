import argparse
from http.client import HTTPException
import json
import os
from pathlib import Path
import sys
import time
from urllib.error import URLError
from urllib.request import Request, build_opener

from notify import NoRedirect, send, transitions


ORIGIN = "https://masterqueue.kazu107.xyz"
GITHUB = "https://api.github.com/repos/kazu107/qq"
WORKFLOW = "queuequest-uptime.yml"
CI_WORKFLOWS = {"Account and signaling tests", "Publish Web PCK to R2"}
STATUS_JOB = {"Discord status / up": "up", "Discord status / down": "down"}


def probe(attempts=3, delay=5):
    request = Request(ORIGIN + "/health", headers={"User-Agent": "QueueQuest-Monitor/1.0", "Accept": "application/json"})
    for attempt in range(attempts):
        try:
            with build_opener(NoRedirect()).open(request, timeout=8) as response:
                body = json.loads(response.read(4096))
                if response.status == 200 and isinstance(body, dict) and body.get("ok") is True:
                    return "up"
        except (URLError, OSError, HTTPException, ValueError):
            pass
        if attempt + 1 < attempts:
            time.sleep(delay)
    return "down"


def github(path):
    req = Request(GITHUB + path, headers={
        "Authorization": "Bearer " + os.environ["GITHUB_TOKEN"],
        "Accept": "application/vnd.github+json", "User-Agent": "QueueQuest-Monitor/1.0",
        "X-GitHub-Api-Version": "2022-11-28",
    })
    try:
        with build_opener(NoRedirect()).open(req, timeout=12) as response:
            return json.loads(response.read(2000000))
    except (URLError, OSError, HTTPException, ValueError):
        raise RuntimeError("Could not read GitHub monitor history") from None


def previous_status(run_id):
    runs = github(f"/actions/workflows/{WORKFLOW}/runs?branch=main&status=success&per_page=20")
    for run in runs["workflow_runs"]:
        if run["id"] == run_id or run["event"] not in ("schedule", "workflow_dispatch"):
            continue
        jobs = github(f"/actions/runs/{int(run['id'])}/jobs")
        for job in jobs["jobs"]:
            if job["conclusion"] == "success" and job["name"] in STATUS_JOB:
                return STATUS_JOB[job["name"]]
    return None


def deliver_status(status, before, test=False):
    current = {"site": (status == "up", f"公開URL {ORIGIN} のヘルスチェックが{'正常です。' if status == 'up' else '3回連続で失敗しました。'}")}
    prior = {} if before is None else {"site": before == "up"}
    messages = list(transitions(prior, current))
    if test:
        messages.append(f"通知テスト: GitHub ActionsからDiscordへ送信。公開URLの判定は {'正常' if status == 'up' else '異常'} です。")
    if messages:
        send(os.environ.get("QQ_DISCORD_WEBHOOK", ""), "[QueueQuest / 外部監視]\n" + "\n".join(messages))
    print(f"QUEUEQUEST_EXTERNAL_MONITOR status={status} sent={bool(messages)}")


def deliver_ci(event):
    run = event["workflow_run"]
    if (run.get("name") not in CI_WORKFLOWS or run.get("head_branch") != "main"
            or (run.get("head_repository") or {}).get("full_name") != "kazu107/qq"
            or run.get("conclusion") not in ("failure", "timed_out")):
        return
    url = f"https://github.com/kazu107/qq/actions/runs/{int(run['id'])}"
    send(os.environ.get("QQ_DISCORD_WEBHOOK", ""),
         f"[QueueQuest / CI] デプロイ前の {run['name']} が失敗しました。現行版は維持されます。 {url}")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("probe")
    notify = sub.add_parser("notify")
    notify.add_argument("status", choices=("up", "down"))
    notify.add_argument("--test", action="store_true")
    sub.add_parser("ci")
    args = parser.parse_args()
    if args.command == "probe":
        status = probe()
        if "GITHUB_OUTPUT" in os.environ:
            with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
                output.write(f"status={status}\n")
        print(f"QUEUEQUEST_EXTERNAL_PROBE status={status}")
    elif args.command == "notify":
        deliver_status(args.status, previous_status(int(os.environ["GITHUB_RUN_ID"])), args.test)
    else:
        deliver_ci(json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text()))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError, KeyError) as exc:
        print(f"QueueQuest external monitor failed: {exc}", file=sys.stderr)
        raise SystemExit(1) from None
