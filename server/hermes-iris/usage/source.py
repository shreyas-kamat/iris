"""Reads provider usage the way Hermes's model picker does (WB1 Task 1 probe, Hermes ``0e427d788d``).

``hermes_cli.inventory.build_model_options_payload`` attaches each provider row's ``usage`` from Hermes's in-memory
cache and asks for a throttled background refresh (at most one usage request per provider every 120 s). That cache
lives in the dashboard process, which is where the sampler runs, so one call per profile per sample both reads the
last fetch and keeps the next one coming. Usage requests spend no model tokens.

The profile scope is what ``model.options`` binds for ``?profile=``: the profile's home and secrets. Its helpers are
private to Hermes, so every import is guarded; anything that fails makes the read ``None`` and is logged by type only.
"""

from __future__ import annotations

import contextlib
import logging
from datetime import datetime
from typing import Any, Iterator, Optional

from .forecast import Reading

_log = logging.getLogger("hermes_iris")


def _epoch(value: Any) -> Optional[float]:
    if not isinstance(value, str) or not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp()
    except ValueError:
        return None


def _percent(value: Any) -> Optional[float]:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return float(value)


def _text(value: Any) -> Optional[str]:
    return value.strip() or None if isinstance(value, str) else None


def readings_from_rows(rows: list[dict]) -> list[Reading]:
    """``model.options`` provider rows as readings, in Hermes's order. Rows without numeric windows give none."""
    out: list[Reading] = []
    for row in rows:
        if not isinstance(row, dict):
            continue
        slug = _text(row.get("slug"))
        usage = row.get("usage")
        if slug is None or not isinstance(usage, dict):
            continue
        name = _text(row.get("name")) or slug
        groups: list[tuple[dict, list]] = [({}, usage.get("windows") or [])]
        for account in usage.get("accounts") or []:
            if isinstance(account, dict):
                groups.append((account, account.get("windows") or []))
        for account, windows in groups:
            for window in windows:
                if not isinstance(window, dict):
                    continue
                used = _percent(window.get("used_percent"))
                if used is None:
                    continue
                out.append(Reading(
                    provider=slug,
                    provider_name=name,
                    window_label=_text(window.get("label")) or "Usage",
                    used_percent=used,
                    resets_at=_epoch(window.get("resets_at")),
                    account_id=_text(account.get("id")),
                    account_label=_text(account.get("label")),
                    account_state=_text(account.get("state")),
                ))
    return out


@contextlib.contextmanager
def _profile_scope(profile: str) -> Iterator[None]:
    """Binds ``profile`` the way ``model.options?profile=`` does. ``default`` is the dashboard's own profile.

    The helper must come from ``tui_gateway.server``: Hermes rebinds it onto that module's globals, and the copy
    left on ``tui_gateway.model_switch`` raises ``NameError`` when called.
    """
    home = None
    if profile != "default":
        from tui_gateway.server import _profile_home  # raises when the profile does not exist

        home = _profile_home(profile)
    try:
        from tui_gateway.server import _session_profile_runtime_scope
    except ImportError:
        _session_profile_runtime_scope = None
    if _session_profile_runtime_scope is not None:
        with _session_profile_runtime_scope({"profile_home": str(home) if home else None}):
            yield
        return
    if home is None:
        yield
        return
    from hermes_constants import reset_hermes_home_override, set_hermes_home_override

    token = set_hermes_home_override(str(home))
    try:
        yield
    finally:
        reset_hermes_home_override(token)


def _model_options_rows(profile: str) -> list[dict]:
    from hermes_cli.inventory import build_model_options_payload, load_picker_context

    with _profile_scope(profile):
        return list(build_model_options_payload(load_picker_context()).get("providers") or [])


def read_usage(profile: str) -> list[Reading] | None:
    """The profile's usage readings now, or ``None`` when they could not be read."""
    try:
        return readings_from_rows(_model_options_rows(profile))
    except Exception as e:  # noqa: BLE001 - a read must never take the sampler down
        _log.warning("hermes-iris: usage read failed (%s)", type(e).__name__)
        return None


__all__ = ["read_usage", "readings_from_rows"]
