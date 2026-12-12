from __future__ import annotations

import pytest

URL = "/api/plugins/iris/usage"
T0 = 1_800_000_000.0


def _reading(provider, name, label, used, resets_at, **account):
    from hermes_iris.usage.forecast import Reading

    return Reading(provider=provider, provider_name=name, window_label=label, used_percent=used, resets_at=resets_at,
                   **account)


@pytest.fixture
def sampled(client, hermes_home):
    """Four samples five minutes apart: Codex's session climbs steadily, its week and Claude's week stay put."""
    from hermes_iris.genui.store import Store
    from hermes_iris.usage import sampler

    root = hermes_home / "iris"
    Store(root).profile("default").push_dir.mkdir(parents=True)
    for i, used in enumerate([50, 55, 60, 65]):
        readings = [
            _reading("openai-codex", "OpenAI Codex", "Session", used, T0 + 7200),
            _reading("openai-codex", "OpenAI Codex", "Weekly", 24, T0 + 5 * 86400),
            _reading("anthropic", "Anthropic", "Current week", 80, None, account_id="a1", account_label="Work",
                     account_state="ready"),
        ]
        sampler.run_once(root, T0 + 300 * i, lambda profile, r=readings: r)
    return client


def test_route_shape(sampled, monkeypatch):
    from hermes_iris.usage import sampler

    monkeypatch.setattr(sampler.time, "time", lambda: T0 + 950)
    body = sampled.get(URL).json()
    assert body["sampled_at"] == "2027-01-15T08:15:00Z"
    assert [p["slug"] for p in body["providers"]] == ["openai-codex", "anthropic"]
    codex, claude = body["providers"]
    assert codex["name"] == "OpenAI Codex"
    session, weekly = codex["windows"]
    assert session["label"] == "Session" and session["used_percent"] == 65
    assert session["resets_at"] == "2027-01-15T10:00:00Z"
    assert session["forecast_active"] is True
    assert session["runs_out_at"] == "2027-01-15T08:50:00Z"  # 35 % left at 5 % per 5 min
    assert "account_label" not in session
    assert weekly == {"label": "Weekly", "used_percent": 24, "resets_at": "2027-01-20T08:00:00Z",
                      "forecast_active": False}
    assert claude["windows"] == [{"label": "Current week", "account_label": "Work", "used_percent": 80,
                                  "forecast_active": False}]


def test_route_empty_before_first_sample(client):
    assert client.get(URL).json() == {"sampled_at": None, "providers": []}
    assert client.get(URL, params={"profile": "work"}).json() == {"sampled_at": None, "providers": []}


def test_route_refuses_an_unsafe_profile(client):
    assert client.get(URL, params={"profile": "../x"}).status_code == 400


def test_capabilities_list_usage(client):
    assert "usage" in client.get("/api/plugins/iris/capabilities").json()["features"]
