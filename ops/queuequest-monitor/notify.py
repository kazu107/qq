"""Shared Discord delivery. Never include a webhook URL in logs or errors."""

import json
from http.client import HTTPException
import re
from urllib.error import HTTPError, URLError
from urllib.request import HTTPRedirectHandler, Request, build_opener


WEBHOOK = re.compile(r"https://discord(?:app)?\.com/api/webhooks/[0-9]{15,25}/[A-Za-z0-9_.-]{20,150}")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def send(webhook, content):
    if not WEBHOOK.fullmatch(webhook):
        raise RuntimeError("Discord webhook is missing or invalid")
    if not content or len(content) > 1900:
        raise ValueError("Invalid Discord message length")
    payload = json.dumps({"content": content, "allowed_mentions": {"parse": []}}, ensure_ascii=False).encode()
    request = Request(webhook + "?wait=true", data=payload, method="POST", headers={
        "Content-Type": "application/json", "User-Agent": "QueueQuest-Monitor/1.0",
    })
    try:
        # wait=true requires confirmation that the message was created.
        with build_opener(NoRedirect()).open(request, timeout=12) as response:
            receipt = json.loads(response.read(65536))
            if response.status != 200 or not isinstance(receipt, dict) or not isinstance(receipt.get("id"), str):
                raise RuntimeError("Discord did not confirm delivery")
    except HTTPError as exc:
        raise RuntimeError(f"Discord delivery failed (HTTP {exc.code})") from None
    except (URLError, OSError, HTTPException, ValueError):
        raise RuntimeError("Discord delivery failed (connection or invalid response)") from None


def transitions(previous, current):
    """Do not alert on the initial healthy state or repeat an unchanged incident."""
    for key, (healthy, detail) in current.items():
        was_healthy = previous.get(key)
        if was_healthy != healthy and (not healthy or was_healthy is False):
            yield f"{'復旧' if healthy else '障害'}: {detail}"
