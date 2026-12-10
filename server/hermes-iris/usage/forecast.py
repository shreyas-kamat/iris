"""Forecast and alert rules for provider usage windows. Pure: no I/O and no clock reads (``now`` is passed in).

A window is tracked per ``Reading.key``. Each sample is ``(epoch seconds, used percent)``. The forecast fits a
least-squares line through the recent samples and says when it reaches 100 %, if that is before the window resets.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Literal, Optional

PACE_S = 1800.0
LONG_PACE_S = 21600.0
LONG_RESET_S = 86400.0
MIN_SAMPLES = 3
MIN_SPAN_S = 600.0
FLOOR_PERCENT = 50.0
LIMIT_PERCENT = 95.0
REARM_S = 1800.0
RESET_MOVE_S = 60.0
DROP_POINTS = 5.0
KEEP_S = 21600.0


@dataclass(frozen=True)
class Reading:
    provider: str
    provider_name: str
    window_label: str
    used_percent: float
    resets_at: Optional[float]
    account_id: Optional[str] = None
    account_label: Optional[str] = None
    account_state: Optional[str] = None

    @property
    def key(self) -> str:
        return f"{self.provider}/{self.account_id or '-'}/{self.window_label}"


@dataclass
class Track:
    samples: list[tuple[float, float]] = field(default_factory=list)
    resets_at: Optional[float] = None
    forecast_sent: bool = False
    limit_sent: bool = False
    inactive_since: Optional[float] = None

    def to_json(self) -> dict:
        return {
            "samples": [[t, used] for t, used in self.samples],
            "resets_at": self.resets_at,
            "forecast_sent": self.forecast_sent,
            "limit_sent": self.limit_sent,
            "inactive_since": self.inactive_since,
        }

    @classmethod
    def from_json(cls, obj: dict) -> "Track":
        samples = []
        for pair in obj.get("samples") or []:
            try:
                samples.append((float(pair[0]), float(pair[1])))
            except (TypeError, ValueError, IndexError):
                continue
        return cls(
            samples=samples,
            resets_at=_num(obj.get("resets_at")),
            forecast_sent=bool(obj.get("forecast_sent")),
            limit_sent=bool(obj.get("limit_sent")),
            inactive_since=_num(obj.get("inactive_since")),
        )


@dataclass(frozen=True)
class Alert:
    alert: Literal["forecast", "limit"]
    reading: Reading
    runs_out_at: Optional[float]


def _num(value) -> Optional[float]:
    if value is None or isinstance(value, bool):
        return None
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def forecast(samples, used: float, resets_at: Optional[float], now: float) -> Optional[float]:
    """The run-out time (epoch seconds) when the forecast is active, else ``None``."""
    if resets_at is None or used < FLOOR_PERCENT:
        return None
    window = LONG_PACE_S if resets_at - now > LONG_RESET_S else PACE_S
    recent = [(t, u) for t, u in samples if now - window <= t <= now]
    if len(recent) < MIN_SAMPLES:
        return None
    times = [t for t, _ in recent]
    if max(times) - min(times) < MIN_SPAN_S:
        return None
    mean_t = sum(times) / len(recent)
    mean_u = sum(u for _, u in recent) / len(recent)
    sxx = sum((t - mean_t) ** 2 for t in times)
    if sxx <= 0:
        return None
    rate = sum((t - mean_t) * (u - mean_u) for t, u in recent) / sxx
    if rate <= 0:
        return None
    runs_out_at = now + (100.0 - used) / rate
    return runs_out_at if runs_out_at < resets_at else None


def _new_period(track: Track, reading: Reading) -> bool:
    if track.resets_at is not None and reading.resets_at is not None:
        if reading.resets_at - track.resets_at > RESET_MOVE_S:
            return True
    if track.samples and track.samples[-1][1] - reading.used_percent > DROP_POINTS:
        return True
    return False


def step(track: Optional[Track], reading: Reading, now: float) -> tuple[Track, list[Alert]]:
    """Add one reading to its window's track and decide which alerts it raises (at most one of each per period)."""
    track = Track() if track is None else Track.from_json(track.to_json())
    if _new_period(track, reading):
        track = Track()
    if reading.resets_at is not None:
        track.resets_at = reading.resets_at
    used = float(reading.used_percent)
    track.samples.append((now, used))
    track.samples = [(t, u) for t, u in track.samples if t >= now - KEEP_S]

    alerts: list[Alert] = []
    if not track.limit_sent and (used >= LIMIT_PERCENT or reading.account_state == "limited"):
        track.limit_sent = True
        alerts.append(Alert("limit", reading, None))

    runs_out_at = forecast(track.samples, used, reading.resets_at, now)
    if runs_out_at is None:
        if track.forecast_sent:
            if track.inactive_since is None:
                track.inactive_since = now
            elif now - track.inactive_since >= REARM_S:
                track.forecast_sent = False
                track.inactive_since = None
    else:
        track.inactive_since = None
        if not track.forecast_sent and not track.limit_sent and used < LIMIT_PERCENT:
            track.forecast_sent = True
            alerts.append(Alert("forecast", reading, runs_out_at))
    return track, alerts
