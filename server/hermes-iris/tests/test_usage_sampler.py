from __future__ import annotations

import hashlib
import importlib
import re

import pytest

T0 = 1_800_000_000.0
KEY = "openai-codex/-/Session"


@pytest.fixture
def root(plugin, hermes_home):
    from hermes_iris.genui.store import Store

    r = hermes_home / "iris"
    Store(r).profile("default").push_dir.mkdir(parents=True)
    return r


@pytest.fixture
def push_dir(root):
    from hermes_iris.genui.store import Store

    return Store(root).profile("default").push_dir


def _codex(used: float, resets_at: float | None = T0 + 7200):
    from hermes_iris.usage.forecast import Reading

    return Reading(provider="openai-codex", provider_name="OpenAI Codex", window_label="Session",
                   used_percent=used, resets_at=resets_at)


def _events(push_dir):
    from hermes_iris.push import outbox

    return outbox.read_after(push_dir, None, float("inf"), now=T0 + 10 ** 6)


def _climb(root, values, *, start=T0, every=300.0):
    from hermes_iris.usage import sampler

    sent = 0
    now = start
    for used in values:
        sent += sampler.run_once(root, now, lambda profile, u=used: [_codex(u)])
        now += every
    return sent, now


def test_alert_reaches_outbox_with_collapse(root, push_dir):
    sent, _ = _climb(root, [50, 55, 60, 65])
    assert sent == 1
    events = _events(push_dir)
    assert len(events) == 1
    e = events[0]
    assert e["kind"] == "usage" and e["session_id"] == "" and e["alert"] == "forecast"
    assert e["provider"] == "openai-codex" and e["provider_name"] == "OpenAI Codex"
    assert e["window_label"] == "Session" and e["used_percent"] == 60
    assert e["resets_at"] == T0 + 7200
    assert e["runs_out_at"] == pytest.approx(T0 + 600 + 40 / (5 / 300), abs=1)
    assert e["collapse"] == "usage-forecast-" + hashlib.sha256(KEY.encode()).hexdigest()[:16]
    assert "account_label" not in e
    assert e["ts"] == T0 + 600


def test_history_survives_restart(root, push_dir):
    from hermes_iris.usage import sampler

    _climb(root, [50, 55])
    importlib.reload(sampler)
    sent, _ = _climb(root, [60], start=T0 + 600)
    assert sent == 1
    assert len(_events(push_dir)) == 1


def test_a_failed_read_keeps_the_last_sample_and_sends_nothing(root, push_dir):
    from hermes_iris.usage import sampler

    _climb(root, [50, 55, 60])
    history = root / "default" / "usage" / "history.json"
    before = history.read_bytes()
    events_before = _events(push_dir)

    assert sampler.run_once(root, T0 + 900, lambda profile: None) == 0

    def boom(profile):
        raise RuntimeError("provider signed out")

    assert sampler.run_once(root, T0 + 1200, boom) == 0
    assert history.read_bytes() == before
    assert _events(push_dir) == events_before
    report = sampler.report(root, "default", T0 + 1300)
    assert report["sampled_at"] == "2027-01-15T08:10:00Z"  # T0 + 600
    assert report["providers"][0]["windows"][0]["used_percent"] == 60


def test_only_profiles_with_push_dir_are_sampled(root):
    from hermes_iris.usage import sampler

    (root / "other").mkdir()
    (root / "bad name").mkdir()
    seen = []
    sampler.run_once(root, T0, lambda profile: seen.append(profile) or [])
    assert seen == ["default"]


def test_account_readings_keep_their_label_and_state(root, push_dir):
    from hermes_iris.usage import sampler
    from hermes_iris.usage.forecast import Reading

    limited = Reading(provider="openai-codex", provider_name="OpenAI Codex", window_label="Weekly", used_percent=70,
                      resets_at=T0 + 86400, account_id="codex:a", account_label="Work", account_state="limited")
    assert sampler.run_once(root, T0, lambda profile: [limited]) == 1
    e = _events(push_dir)[0]
    assert e["alert"] == "limit" and e["account_label"] == "Work" and e["account_state"] == "limited"
    # The account's id is Hermes's, not a label: it never leaves the server, not even inside the collapse tag.
    assert "codex:a" not in str(e)
    assert re.fullmatch(r"usage-limit-[0-9a-f]{16}", e["collapse"])
    assert "runs_out_at" not in e


def test_tracks_for_windows_no_longer_reported_are_dropped_after_six_hours(root):
    import json

    from hermes_iris.usage import sampler

    _climb(root, [50])
    sampler.run_once(root, T0 + 3600, lambda profile: [])
    data = json.loads((root / "default" / "usage" / "history.json").read_text("utf-8"))
    assert KEY in data["tracks"]
    sampler.run_once(root, T0 + 6 * 3600 + 1, lambda profile: [])
    data = json.loads((root / "default" / "usage" / "history.json").read_text("utf-8"))
    assert KEY not in data["tracks"]


def test_report_hides_a_run_out_time_that_has_passed(root):
    from hermes_iris.usage import sampler

    _climb(root, [50, 55, 60, 65])
    live = sampler.report(root, "default", T0 + 950)["providers"][0]["windows"][0]
    assert live["forecast_active"] is True and live["runs_out_at"].endswith("Z")
    gone = sampler.report(root, "default", T0 + 10 * 3600)["providers"][0]["windows"][0]
    assert gone["forecast_active"] is False and "runs_out_at" not in gone


def test_read_usage_turns_model_options_rows_into_readings(plugin):
    from hermes_iris.usage import source

    rows = [
        {"slug": "openai-codex", "name": "OpenAI Codex", "usage": {"windows": [
            {"label": "Session", "used_percent": 1.0, "resets_at": "2026-12-10T13:00:59+00:00", "scope": "account"},
            {"label": "Weekly", "used_percent": 24.0, "resets_at": None, "scope": "account"},
        ]}},
        {"slug": "openrouter", "name": "OpenRouter"},
        {"slug": "gemini", "name": "Google Gemini", "usage": {"accounts": [
            {"id": "fp:1", "label": "Main", "state": "ready", "resets_at": None,
             "windows": [{"label": "Daily", "used_percent": 55.5, "resets_at": "2026-12-11T00:00:00Z"}]},
            {"id": "fp:2", "label": "", "state": "unknown", "resets_at": None, "windows": []},
        ]}},
    ]
    got = source.readings_from_rows(rows)
    assert [(r.provider, r.window_label, r.used_percent, r.account_id, r.account_label, r.account_state)
            for r in got] == [
        ("openai-codex", "Session", 1.0, None, None, None),
        ("openai-codex", "Weekly", 24.0, None, None, None),
        ("gemini", "Daily", 55.5, "fp:1", "Main", "ready"),
    ]
    assert got[0].resets_at == 1_796_907_659.0
    assert got[1].resets_at is None
    assert got[0].provider_name == "OpenAI Codex"


def test_read_usage_failure_is_none(plugin, monkeypatch):
    from hermes_iris.usage import source

    def broken(profile):
        raise ImportError("no hermes here")

    monkeypatch.setattr(source, "_model_options_rows", broken)
    assert source.read_usage("default") is None


def test_profile_scope_uses_the_server_bound_helper(plugin, monkeypatch):
    """Hermes rebinds ``model_switch`` bodies onto ``tui_gateway.server``'s globals; the originals left on
    ``model_switch`` raise ``NameError`` (seen live: ``_TurnScopes``), so only the server's copy works."""
    import contextlib
    import sys
    import types

    from hermes_iris.usage import source

    bound = []

    @contextlib.contextmanager
    def server_scope(session):
        bound.append(session)
        yield

    def unbound_scope(session):
        raise NameError("name '_TurnScopes' is not defined")

    package = types.ModuleType("tui_gateway")
    server = types.ModuleType("tui_gateway.server")
    server._session_profile_runtime_scope = server_scope
    server._profile_home = lambda name: f"/profiles/{name}"
    model_switch = types.ModuleType("tui_gateway.model_switch")
    model_switch._session_profile_runtime_scope = unbound_scope
    package.server, package.model_switch = server, model_switch
    for name, module in (("tui_gateway", package), ("tui_gateway.server", server),
                         ("tui_gateway.model_switch", model_switch)):
        monkeypatch.setitem(sys.modules, name, module)

    with source._profile_scope("default"):
        pass
    with source._profile_scope("sully"):
        pass
    assert bound == [{"profile_home": None}, {"profile_home": "/profiles/sully"}]
