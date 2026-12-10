"""The usage sampler: a daemon thread in the dashboard process that reads provider usage every five minutes.

For each profile with a ``push`` directory it reads the readings (``source.read_usage``), steps every window's track
(``forecast.step``), keeps the result in ``<root>/<profile>/usage/history.json`` and appends each alert to that
profile's push outbox, from where the Android stream and the APNs worker deliver it like any other notice.

A read that fails changes nothing: no alert, the history and its last sample stay as they were, and the route keeps
answering with them. Errors are logged by type only.
"""

from __future__ import annotations

import hashlib
import logging
import threading
import time
from dataclasses import asdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Optional

from ..genui.store import _NAME, Store, _atomic_write, _dump, _load
from ..push import outbox
from . import forecast as fc
from .forecast import Reading, Track

_log = logging.getLogger("hermes_iris")

SAMPLE_S = 300.0

Read = Callable[[str], Optional[list[Reading]]]

_thread: threading.Thread | None = None
_start_lock = threading.Lock()


def _iso(epoch: Optional[float]) -> Optional[str]:
    if epoch is None:
        return None
    return datetime.fromtimestamp(epoch, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _history_path(root: Path, profile: str) -> Path:
    return Store(root).profile(profile).dir / "usage" / "history.json"


def _profiles(root: Path) -> list[str]:
    """Profiles under ``root`` with a real ``push`` directory, in name order (only they can receive alerts)."""
    store = Store(root)
    try:
        names = sorted(p.name for p in Path(root).iterdir() if p.is_dir() and _NAME.fullmatch(p.name))
    except OSError:
        return []
    out = []
    for name in names:
        try:
            push_dir = store.profile(name).push_dir
        except Exception:  # noqa: BLE001 - a link out of the store, or an odd name
            continue
        if push_dir.is_dir() and not push_dir.is_symlink():
            out.append(name)
    return out


def _event(alert: fc.Alert) -> dict[str, Any]:
    r = alert.reading
    event: dict[str, Any] = {
        "kind": "usage",
        "session_id": "",
        "alert": alert.alert,
        "provider": r.provider,
        "provider_name": r.provider_name,
        "window_label": r.window_label,
        "used_percent": r.used_percent,
        # The key holds Hermes's account id, which is not a label: send only a digest that still collapses.
        "collapse": f"usage-{alert.alert}-" + hashlib.sha256(r.key.encode("utf-8")).hexdigest()[:16],
    }
    if r.account_label:
        event["account_label"] = r.account_label
    if r.account_state:
        event["account_state"] = r.account_state
    if r.resets_at is not None:
        event["resets_at"] = r.resets_at
    if alert.runs_out_at is not None:
        event["runs_out_at"] = alert.runs_out_at
    return event


def _sample(root: Path, profile: str, now: float, readings: list[Reading]) -> int:
    path = _history_path(root, profile)
    old = _load(path) or {}
    tracks = {k: Track.from_json(v) for k, v in (old.get("tracks") or {}).items() if isinstance(v, dict)}
    alerts: list[fc.Alert] = []
    rows = []
    for reading in readings:
        track, raised = fc.step(tracks.get(reading.key), reading, now)
        tracks[reading.key] = track
        alerts += raised
        runs_out_at = fc.forecast(track.samples, reading.used_percent, reading.resets_at, now)
        rows.append({**asdict(reading), "runs_out_at": runs_out_at})
    # A window that stopped being reported keeps its track until its newest sample is older than the history.
    tracks = {k: t for k, t in tracks.items() if t.samples and now - t.samples[-1][0] <= fc.KEEP_S}
    _atomic_write(path, _dump({"sampled_at": now, "readings": rows,
                               "tracks": {k: t.to_json() for k, t in tracks.items()}}))
    push_dir = Store(root).profile(profile).push_dir
    for alert in alerts:
        outbox.append(push_dir, _event(alert), now)
    return len(alerts)


def run_once(root: Path, now: float, read: Read) -> int:
    """One pass over every profile. Returns how many alerts were appended."""
    sent = 0
    for profile in _profiles(root):
        try:
            readings = read(profile)
        except Exception as e:  # noqa: BLE001 - a failed read sends nothing and keeps the history
            _log.warning("hermes-iris: usage read failed (%s)", type(e).__name__)
            continue
        if readings is None:
            continue
        try:
            sent += _sample(root, profile, now, readings)
        except Exception as e:  # noqa: BLE001 - a broken profile must not stop the rest
            _log.warning("hermes-iris: usage sample for a profile failed (%s)", type(e).__name__)
    return sent


def report(root: Path, profile: str, now: float) -> dict[str, Any]:
    """The ``GET usage`` body: the last sample per provider and window, in Hermes's order."""
    history = _load(_history_path(root, profile))
    if not history or not isinstance(history.get("sampled_at"), (int, float)):
        return {"sampled_at": None, "providers": []}
    providers: dict[str, dict[str, Any]] = {}
    for row in history.get("readings") or []:
        if not isinstance(row, dict) or not isinstance(row.get("provider"), str):
            continue
        provider = providers.setdefault(row["provider"], {
            "slug": row["provider"], "name": row.get("provider_name") or row["provider"], "windows": [],
        })
        runs_out_at = row.get("runs_out_at")
        active = isinstance(runs_out_at, (int, float)) and runs_out_at > now
        window: dict[str, Any] = {"label": row.get("window_label")}
        if row.get("account_label"):
            window["account_label"] = row["account_label"]
        window["used_percent"] = row.get("used_percent")
        if isinstance(row.get("resets_at"), (int, float)):
            window["resets_at"] = _iso(row["resets_at"])
        if active:
            window["runs_out_at"] = _iso(runs_out_at)
        window["forecast_active"] = active
        provider["windows"].append(window)
    return {"sampled_at": _iso(history["sampled_at"]), "providers": list(providers.values())}


def _loop(root: Path) -> None:
    from .source import read_usage

    while True:
        try:
            run_once(root, time.time(), read_usage)
        except Exception as e:  # noqa: BLE001 - the thread must outlive any one bad pass
            _log.warning("hermes-iris: usage sampler pass failed (%s)", type(e).__name__)
        time.sleep(SAMPLE_S)


def start(root: Path) -> threading.Thread:
    """Starts the sampler thread once per process and returns it."""
    global _thread
    with _start_lock:
        if _thread is None:
            _thread = threading.Thread(target=_loop, args=(Path(root),), name="hermes-iris-usage", daemon=True)
            _thread.start()
        return _thread


__all__ = ["SAMPLE_S", "report", "run_once", "start"]
