from __future__ import annotations

import json

import pytest

T0 = 1_800_000_000.0
HOUR = 3600.0


@pytest.fixture
def fc(plugin):
    from hermes_iris.usage import forecast

    return forecast


def _reading(fc, used: float, resets_at: float | None, *, state: str | None = None, account: str | None = None):
    return fc.Reading(
        provider="openai-codex", provider_name="OpenAI Codex", window_label="Session", used_percent=used,
        resets_at=resets_at, account_id=account, account_label=None, account_state=state,
    )


def _run(fc, values, resets_at, *, start=T0, every=300.0, track=None, state=None):
    """Step through ``values`` every ``every`` seconds; return (track, [(index, alert kind)], next start)."""
    alerts = []
    now = start
    for i, used in enumerate(values):
        r = resets_at(now) if callable(resets_at) else resets_at
        track, sent = fc.step(track, _reading(fc, used, r, state=state), now)
        alerts += [(i, a.alert) for a in sent]
        now += every
    return track, alerts, now


def test_reading_key(fc):
    assert _reading(fc, 1, None).key == "openai-codex/-/Session"
    assert _reading(fc, 1, None, account="acct1").key == "openai-codex/acct1/Session"


def test_steady_climb_forecasts_run_out(fc):
    now = T0
    samples = [(now - 900, 50.0), (now - 600, 55.0), (now - 300, 60.0), (now, 65.0)]
    out = fc.forecast(samples, 65.0, now + 7200, now)
    assert out == pytest.approx(now + 2100, abs=1)


def test_needs_three_samples_over_ten_minutes(fc):
    now = T0
    assert fc.forecast([(now - 600, 60.0), (now, 70.0)], 70.0, now + 7200, now) is None
    assert fc.forecast([(now - 400, 60.0), (now - 200, 62.0), (now, 64.0)], 64.0, now + 7200, now) is None


def test_below_fifty_percent_never_forecasts(fc):
    now = T0
    samples = [(now - 900, 30.0), (now - 600, 35.0), (now - 300, 40.0), (now, 45.0)]
    assert fc.forecast(samples, 45.0, now + 7200, now) is None


def test_run_out_after_reset_is_not_active(fc):
    now = T0
    samples = [(now - 900, 50.0), (now - 600, 55.0), (now - 300, 60.0), (now, 65.0)]
    assert fc.forecast(samples, 65.0, now + 600, now) is None


def test_unknown_reset_is_not_active(fc):
    now = T0
    samples = [(now - 900, 50.0), (now - 600, 55.0), (now - 300, 60.0), (now, 65.0)]
    assert fc.forecast(samples, 65.0, None, now) is None


def test_falling_or_flat_usage_never_forecasts(fc):
    now = T0
    flat = [(now - 900, 60.0), (now - 600, 60.0), (now - 300, 60.0), (now, 60.0)]
    assert fc.forecast(flat, 60.0, now + 7200, now) is None


def test_long_window_uses_six_hour_pace(fc):
    now = T0
    resets = now + 3 * 86400
    # 5 %/h from 5 h ago; a 7 h old outlier at 95 % would turn the slope negative if it counted.
    samples = [(now - 7 * HOUR, 95.0)] + [(now - h * HOUR, 75.0 - 5 * h) for h in (5, 4, 3, 2, 1)] + [(now, 75.0)]
    out = fc.forecast(samples, 75.0, resets, now)
    assert out == pytest.approx(now + 5 * HOUR, abs=1)
    # The 30 min pace would see a single sample here and say nothing.
    assert fc.forecast(samples, 75.0, now + 7200, now) is None


def test_forecast_alerts_once_per_period(fc):
    values = [50 + 3 * i for i in range(10)]  # 50 .. 77, 3 points per 5 min
    _, alerts, _ = _run(fc, values, T0 + 7200)
    assert [kind for _, kind in alerts] == ["forecast"]


def test_limit_at_95_and_no_forecast_after(fc):
    values = [80, 85, 90, 95, 97, 98, 99]
    _, alerts, _ = _run(fc, values, T0 + 7200)
    assert [kind for _, kind in alerts].count("limit") == 1
    limit_at = next(i for i, kind in alerts if kind == "limit")
    assert limit_at == 3
    assert not [i for i, kind in alerts if kind == "forecast" and i >= limit_at]


def test_no_forecast_at_or_above_95_without_one_earlier(fc):
    # Starts at the backstop: only the limit alert, never a forecast.
    _, alerts, _ = _run(fc, [95, 96, 97, 98], T0 + 7200)
    assert [kind for _, kind in alerts] == ["limit"]


def test_limited_account_sends_limit(fc):
    _, alerts, _ = _run(fc, [70], T0 + 7200, state="limited")
    assert [kind for _, kind in alerts] == ["limit"]


def test_new_period_rearms_both_alerts(fc):
    resets = T0 + 7200
    track, first, now = _run(fc, [80, 85, 90, 95], resets)
    assert sorted(kind for _, kind in first) == ["forecast", "limit"]
    # The window resets: the reset time moves forward 5 h and usage drops to 3 %.
    track, second, _ = _run(fc, [3, 50, 60, 70, 96], resets + 5 * HOUR, start=now, track=track)
    assert sorted(kind for _, kind in second) == ["forecast", "limit"]


def test_a_drop_in_usage_alone_starts_a_new_period(fc):
    resets = T0 + 7200
    track, first, now = _run(fc, [80, 85, 90, 95], resets)
    track, second, _ = _run(fc, [10], resets, start=now, track=track)
    assert track.samples == [(now, 10.0)]
    assert not track.forecast_sent and not track.limit_sent


def test_small_reset_jitter_is_the_same_period(fc):
    resets = T0 + 7200
    track, _, now = _run(fc, [80, 85, 90, 95], resets)
    track, again, _ = _run(fc, [96], resets + 30, start=now, track=track)
    assert again == []
    assert track.limit_sent and len(track.samples) == 5


def test_forecast_rearms_after_thirty_minutes_inactive(fc):
    resets = T0 + 6 * HOUR
    climb = [50, 55, 60, 65]
    # Flat long enough that the forecast has been inactive for at least 30 minutes, then climbing again.
    _, alerts, _ = _run(fc, climb + [65] * 14 + [70, 75, 80], resets)
    assert [kind for _, kind in alerts] == ["forecast", "forecast"]
    # Flat for only 20 minutes: no second alert.
    _, alerts, _ = _run(fc, climb + [65] * 4 + [70, 75, 80], resets)
    assert [kind for _, kind in alerts] == ["forecast"]


def test_samples_older_than_six_hours_are_dropped(fc):
    track, _, _ = _run(fc, [10.0] * 80, T0 + 2 * 86400)  # 80 samples over 6 h 35 min
    assert len(track.samples) == 73  # 21600 s / 300 s + 1
    assert track.samples[-1][0] - track.samples[0][0] == 21600


def test_track_round_trips_json(fc):
    track, _, _ = _run(fc, [80, 85, 90, 95], T0 + 7200)
    track.inactive_since = T0 + 42
    data = json.loads(json.dumps(track.to_json()))
    back = fc.Track.from_json(data)
    assert back == track
    assert fc.Track.from_json({}) == fc.Track(samples=[], resets_at=None, forecast_sent=False, limit_sent=False,
                                              inactive_since=None)
