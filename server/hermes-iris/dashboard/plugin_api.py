"""hermes-iris dashboard routes, mounted by Hermes at ``/api/plugins/iris/``.

Hermes imports this file on its own (``spec_from_file_location``), outside any package, so it loads the plugin
directory as a package itself to reach the shared modules. Every route sits behind the dashboard's own login (measured
in Phase 0.2), so none checks credentials, and every one takes ``?profile=``.
"""

from __future__ import annotations

import importlib.util
import os
import sys
import time
from pathlib import Path

from fastapi import APIRouter, HTTPException, Request
from fastapi.responses import JSONResponse, StreamingResponse

_PACKAGE = "hermes_iris"
_ROOT = Path(__file__).resolve().parent.parent


def _core():
    """The plugin package, loaded once per process under a fixed private name."""
    mod = sys.modules.get(_PACKAGE)
    if mod is None:
        spec = importlib.util.spec_from_file_location(
            _PACKAGE, _ROOT / "__init__.py", submodule_search_locations=[str(_ROOT)]
        )
        assert spec and spec.loader
        mod = importlib.util.module_from_spec(spec)
        sys.modules[_PACKAGE] = mod
        try:
            spec.loader.exec_module(mod)
        except Exception:
            sys.modules.pop(_PACKAGE, None)
            raise
    return mod


core = _core()
catalog = importlib.import_module(f"{_PACKAGE}.genui.catalog")
store_mod = importlib.import_module(f"{_PACKAGE}.genui.store")
paths = importlib.import_module(f"{_PACKAGE}.genui.paths")
personal = importlib.import_module(f"{_PACKAGE}.genui.personal")
feedback = importlib.import_module(f"{_PACKAGE}.genui.feedback")
devices_mod = importlib.import_module(f"{_PACKAGE}.push.devices")
active_mod = importlib.import_module(f"{_PACKAGE}.push.active")
stream_mod = importlib.import_module(f"{_PACKAGE}.push.stream")
apns_mod = importlib.import_module(f"{_PACKAGE}.push.apns")
worker_mod = importlib.import_module(f"{_PACKAGE}.push.worker")
sampler_mod = importlib.import_module(f"{_PACKAGE}.usage.sampler")
router = APIRouter()

# The APNs sender and the usage sampler run in this (dashboard) process, once: the sampler reads the usage cache that
# lives here. Tests turn both off with HERMES_IRIS_PUSH_WORKER=0.
if os.environ.get("HERMES_IRIS_PUSH_WORKER", "1") != "0":
    worker_mod.start(paths.iris_root())
    sampler_mod.start(paths.iris_root())


def _profile_store(profile: str | None):
    """The caller's profile store. A missing ``?profile=`` is the default profile; an unsafe one is a 400."""
    try:
        return store_mod.Store(paths.iris_root()).profile("default" if profile is None else profile)
    except store_mod.InvalidName as e:
        raise HTTPException(status_code=400, detail=f"profile: {e}") from None


#: Names of the features this build offers; Iris reads them to decide what to show. Appended to as tasks land.
FEATURES: list[str] = ["capabilities", "session-flag", "surfaces", "profile", "templates", "feedback", "refine", "push",
                       "usage"]


@router.get("/capabilities")
def capabilities(profile: str | None = None):
    return {
        "version": core.__version__,
        "openui": core.OPENUI_VERSION,
        "library_ids": catalog.library_ids(),
        "features": FEATURES,
    }


# ---- sessions: switching generated UI on (D3) -----------------------------------------------------------------------


def _session_flag(session_id: str, profile: str | None, action: str):
    p = _profile_store(profile)
    try:
        if action == "set":
            p.flag_session(session_id)
        elif action == "clear":
            p.unflag_session(session_id)
        flagged = p.is_flagged(session_id)
    except store_mod.InvalidName as e:
        raise HTTPException(status_code=400, detail=f"session: {e}") from None
    return {"ok": True, "session": session_id, "flagged": flagged}


@router.post("/sessions/{session_id}/genui")
def flag_session(session_id: str, profile: str | None = None):
    """Flags a session by its *stored* id (the only id hooks see; Phase 0.5). Iris re-sends it after every reconnect."""
    return _session_flag(session_id, profile, "set")


@router.get("/sessions/{session_id}/genui")
def get_session_flag(session_id: str, profile: str | None = None):
    return _session_flag(session_id, profile, "get")


@router.delete("/sessions/{session_id}/genui")
def unflag_session(session_id: str, profile: str | None = None):
    return _session_flag(session_id, profile, "clear")


# ---- surfaces: what the agent showed, for the app to render ---------------------------------------------------------


@router.get("/surfaces/{session_id}")
def list_surfaces(session_id: str, profile: str | None = None):
    """A summary of every surface in a session (no programs; fetch one for its code)."""
    p = _profile_store(profile)
    try:
        ids = p.list_surfaces(session_id)
    except store_mod.InvalidName as e:
        raise HTTPException(status_code=400, detail=f"session: {e}") from None
    out = []
    for surface_id in ids:
        s = p.get_surface(session_id, surface_id)
        if s is None:
            continue
        out.append({k: s.get(k) for k in ("surface_id", "rev", "placement", "template", "updated")})
    return {"ok": True, "session": session_id, "surfaces": out}


@router.get("/surfaces/{session_id}/{surface_id}")
def get_surface(session_id: str, surface_id: str, profile: str | None = None):
    p = _profile_store(profile)
    try:
        s = p.get_surface(session_id, surface_id)
    except store_mod.InvalidName as e:
        raise HTTPException(status_code=400, detail=str(e)) from None
    if s is None:
        raise HTTPException(status_code=404, detail="no such surface")
    return {"ok": True, "surface": s}


# ---- the person's profile and templates (Phase 5): the agent proposes, the person decides here ------------------------


async def _json_body(request: Request):
    try:
        return await request.json()
    except ValueError:
        return None


def _answer(result: dict):
    """A service result as a response: 422 with ``{ok: false, errors}`` when it was refused, otherwise the result."""
    if result.get("ok") is False:
        return JSONResponse(result, status_code=422)
    return result


@router.get("/profile")
def get_profile(profile: str | None = None):
    return personal.get_profile(_profile_store(profile))


@router.put("/profile")
async def put_profile(request: Request, profile: str | None = None):
    return _answer(personal.put_profile(_profile_store(profile), await _json_body(request)))


@router.get("/templates")
def list_templates(profile: str | None = None, status: str | None = None):
    """Every template with its program and sample, for the review and Displays screens."""
    if status is not None and status not in personal.STATUSES:
        raise HTTPException(status_code=400, detail=f"status must be one of {', '.join(personal.STATUSES)}")
    return {"ok": True, "templates": personal.list_templates(_profile_store(profile), status)}


def _template_id(template_id: str) -> str:
    try:
        return store_mod.safe_component(template_id)
    except store_mod.InvalidName as e:
        raise HTTPException(status_code=400, detail=f"template: {e}") from None


@router.get("/templates/{template_id}")
def get_template(template_id: str, profile: str | None = None):
    t = _profile_store(profile).get_template(_template_id(template_id))
    if t is None:
        raise HTTPException(status_code=404, detail="no such template")
    return {"ok": True, "template": t}


@router.put("/templates/{template_id}")
async def put_template(template_id: str, request: Request, profile: str | None = None):
    """The person's edit or approval. Sent fields are merged onto the stored template and the result is validated."""
    p = _profile_store(profile)
    return _answer(personal.put_template(p, catalog.v1(), _template_id(template_id), await _json_body(request)))


@router.delete("/templates/{template_id}")
def delete_template(template_id: str, profile: str | None = None):
    tid = _template_id(template_id)
    return {"ok": True, "id": tid, "deleted": _profile_store(profile).delete_template(tid)}


@router.post("/feedback")
async def post_feedback(request: Request, profile: str | None = None):
    """Signals about displays the app drew (used, expanded, dismissed, not useful). Best effort on the app's side."""
    return _answer(feedback.record(_profile_store(profile), await _json_body(request)))


# ---- push notifications: devices and their settings ------------------------------------------------------------------


def _devices(profile: str | None):
    return devices_mod.Devices(_profile_store(profile).push_dir)


def _device_id(device_id: str) -> str:
    try:
        return store_mod.safe_component(device_id)
    except store_mod.InvalidName as e:
        raise HTTPException(status_code=400, detail=f"device: {e}") from None


@router.put("/push/devices/{device_id}")
async def put_push_device(device_id: str, request: Request, profile: str | None = None):
    """Registers (or refreshes) one Iris install. The response never carries the APNs token."""
    body = await _json_body(request)
    if not isinstance(body, dict):
        raise HTTPException(status_code=400, detail="body must be a JSON object")
    try:
        _devices(profile).register(
            _device_id(device_id),
            body.get("platform"),
            body.get("apns_token"),
            body.get("app_version"),
            body.get("settings"),
        )
    except devices_mod.InvalidDevice as e:
        raise HTTPException(status_code=400, detail=str(e)) from None
    return {"ok": True}


@router.patch("/push/devices/{device_id}/settings")
async def patch_push_settings(device_id: str, request: Request, profile: str | None = None):
    record = _devices(profile).update_settings(_device_id(device_id), await _json_body(request))
    if record is None:
        raise HTTPException(status_code=404, detail="no such device")
    return {"ok": True, "settings": record["settings"]}


@router.delete("/push/devices/{device_id}")
def delete_push_device(device_id: str, profile: str | None = None):
    return {"ok": True, "deleted": _devices(profile).remove(_device_id(device_id))}


@router.post("/push/active/{session_id}")
def mark_chat_active(session_id: str, profile: str | None = None):
    """Iris calls this when the person sends to a chat: the next finished turn there is worth a notification."""
    try:
        active_mod.mark(_profile_store(profile).push_dir, session_id)
    except store_mod.InvalidName as e:
        raise HTTPException(status_code=400, detail=f"session: {e}") from None
    return {"ok": True}


@router.get("/push/stream")
async def push_stream(device_id: str, after: str | None = None, profile: str | None = None):
    """Server-Sent Events for one Android device: its notices as they happen, with a short replay after ``after``."""
    p = _profile_store(profile)
    device = devices_mod.Devices(p.push_dir).get(_device_id(device_id))
    if device is None or device.get("platform") != "android":
        raise HTTPException(status_code=404, detail="no such Android device")
    return StreamingResponse(
        stream_mod.frames(p.push_dir, device["device_id"], after),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )


@router.get("/push/status")
def push_status(profile: str | None = None):
    configured = apns_mod.load_config(paths.iris_root()) is not None and apns_mod.available()
    return {"ok": True, "apns_configured": configured, "devices": len(_devices(profile).all())}


@router.post("/push/test/{device_id}")
def push_test(device_id: str, profile: str | None = None):
    """Sends one test notification, titled with the device's own reply text, to a registered iPhone."""
    device = _devices(profile).get(_device_id(device_id))
    if device is None or device.get("platform") != "ios" or not device.get("apns_token"):
        raise HTTPException(status_code=404, detail="no such iOS device")
    cfg = apns_mod.load_config(paths.iris_root())
    if cfg is None:
        raise HTTPException(status_code=503, detail="APNs is not configured on this server")
    text = ((device.get("settings") or {}).get("reply") or {}).get("text") or devices_mod.DEFAULT_TEXT
    notice = {"event_id": "test", "kind": "test", "session_id": None, "title": text,
              "body": "Test notification from Iris", "category": None, "collapse": "test"}
    result = apns_mod.send(cfg, device["apns_token"], notice)
    return {"ok": result == "ok", "result": result}


# ---- usage: the sampler's latest numbers and forecasts ---------------------------------------------------------------


@router.get("/usage")
def get_usage(profile: str | None = None):
    """The last usage sample with each window's forecast. ``sampled_at`` is null until the first sample."""
    p = _profile_store(profile)
    return sampler_mod.report(paths.iris_root(), p.name, time.time())
