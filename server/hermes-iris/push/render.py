"""Turns an outbox event into what one device is allowed to see.

The person's own words are the title. In ``text`` mode nothing else leaves the server for that device: the result
holds no ``preview``, ``command``, ``job_name`` or ``description``, only ids Iris needs to open the right chat.

A ``usage`` alert has no chat (``session_id`` is empty). Its content-mode copy names the provider, window and times; in
text mode it is the person's own words, with an opaque collapse tag.
"""

from __future__ import annotations

import hashlib
import time
from typing import Any


def _body(event: dict[str, Any], kind: str) -> str | None:
    title = event.get("title") or None
    if kind == "reply":
        if event.get("outcome") == "failed":
            return f"Reply failed: {title}" if title else "Reply failed"
        return event.get("preview") or title
    if kind == "approval":
        return event.get("command") or event.get("description") or None
    if kind == "job":
        name = event.get("job_name") or event.get("job_id") or "A scheduled job"
        if event.get("outcome") == "no_output":
            return f"{name} produced no output"
        if event.get("outcome") == "failed":
            return f"{name} failed"
        return f"{name} finished"
    return None


def _relative(seconds: float) -> str:
    """A rough duration for notification copy: 5-minute steps under an hour, whole hours under a day, then days."""
    if seconds < 3600:
        return f"{max(5, int(seconds / 300 + 0.5) * 5)} min"
    if seconds < 86400:
        return f"{max(1, int(seconds / 3600 + 0.5))} h"
    days = max(1, int(seconds / 86400 + 0.5))
    return "1 day" if days == 1 else f"{days} days"


def _usage_copy(event: dict[str, Any]) -> tuple[str, str]:
    """Title and body for a usage alert. Times are relative to when the sampler raised it (the event's ``ts``)."""
    now = event.get("ts") if isinstance(event.get("ts"), (int, float)) else time.time()
    name = event.get("provider_name") or event.get("provider") or "Provider"
    account = event.get("account_label") or None
    title = f"{name} usage ({account})" if account else f"{name} usage"
    resets_at = event.get("resets_at")
    resets = f" Resets in about {_relative(resets_at - now)}." if isinstance(resets_at, (int, float)) else ""
    if event.get("alert") == "forecast" and isinstance(event.get("runs_out_at"), (int, float)):
        body = f"At this pace it runs out in about {_relative(event['runs_out_at'] - now)}.{resets}"
    elif account and event.get("account_state") == "limited":
        body = f"{account} has hit its limit.{resets}"
    else:
        used = int(float(event.get("used_percent") or 0) + 0.5)
        body = f"{used}% of the {event.get('window_label') or 'usage'} window used.{resets}"
    return title, body


def _usage_notice(event: dict[str, Any], conf: dict[str, Any]) -> dict[str, Any] | None:
    if event.get("provider") in (conf.get("muted") or []):
        return None
    content = conf.get("mode") == "content"
    title, body = _usage_copy(event) if content else (conf.get("text"), None)
    collapse = event.get("collapse") or f"usage-{event.get('alert')}-{event.get('provider')}"
    if not content:
        # The key names the provider and window; a text-mode device gets an opaque tag that still collapses.
        collapse = "usage-" + hashlib.sha256(collapse.encode("utf-8")).hexdigest()[:16]
    return {
        "event_id": event.get("id"),
        "kind": "usage",
        "session_id": "",
        "title": title,
        "body": body,
        "category": None,
        "collapse": collapse,
    }


def notice(event: dict[str, Any], settings: dict[str, Any]) -> dict[str, Any] | None:
    """The notification for ``event`` under a device's ``settings``, or ``None`` when that kind is switched off."""
    kind = event.get("kind")
    session_id = event.get("session_id")
    event_id = event.get("id")
    if kind == "usage":
        conf = settings.get("usage")
        if not isinstance(conf, dict) or not conf.get("on"):
            return None
        return _usage_notice(event, conf)
    if kind == "approval_done":
        # Settings do not apply: this only withdraws a notification that was already shown.
        return {"event_id": event_id, "kind": "approval_done", "session_id": session_id,
                "collapse": f"approval-{session_id}"}
    if kind not in ("reply", "approval", "job"):
        return None
    conf = settings.get(kind)
    if not isinstance(conf, dict) or not conf.get("on"):
        return None
    return {
        "event_id": event_id,
        "kind": kind,
        "session_id": session_id,
        "title": conf.get("text"),
        "body": _body(event, kind) if conf.get("mode") == "content" else None,
        "category": "approval" if kind == "approval" else None,
        "collapse": f"{kind}-{session_id}",
    }
