#!/usr/bin/env python3
"""Keyglass v2 System Volume & Mute HUD Publisher (`host-volume-osd`).

Reads the default output device volume & mute directly via native OS audio APIs using
zero-dependency `ctypes` (CoreAudio on macOS, CoreAudio COM `IAudioEndpointVolume` on Windows)
and publishes meter toasts onto `ui/toast` whenever volume or mute changes!
"""
import ctypes
import json
import os
import ssl
import sys
import time
import urllib.request
import uuid

BUS_URL = os.environ.get("OPENFLUX_BUS_URL", "http://127.0.0.1:52324").rstrip("/")
BUS_TOKEN = os.environ.get("OPENFLUX_BUS_TOKEN", "").strip()
CFG = json.loads(os.environ.get("OPENFLUX_CONFIG_JSON", "{}") or "{}")
SSL_CTX = ssl._create_unverified_context() if BUS_URL.startswith("https://") else None


def bus_pub(topic: str, payload: dict, retain: bool = False):
    data = json.dumps({"topic": topic, "payload": payload, "retain": retain}).encode("utf-8")
    headers = {"Content-Type": "application/json"}
    if BUS_TOKEN:
        headers["Authorization"] = f"Bearer {BUS_TOKEN}"
    req = urllib.request.Request(
        f"{BUS_URL}/v2/bus/pub",
        data=data,
        headers=headers,
        method="POST",
    )
    try:
        if SSL_CTX is not None:
            with urllib.request.urlopen(req, context=SSL_CTX, timeout=2.0):
                pass
        else:
            with urllib.request.urlopen(req, timeout=2.0):
                pass
    except Exception:
        pass


def make_macos_reader():
    class AudioObjectPropertyAddress(ctypes.Structure):
        _fields_ = [
            ("mSelector", ctypes.c_uint32),
            ("mScope", ctypes.c_uint32),
            ("mElement", ctypes.c_uint32),
        ]

    def fourcc(s: str) -> int:
        return int.from_bytes(s.encode("ascii"), "big")

    ca = ctypes.CDLL("/System/Library/Frameworks/CoreAudio.framework/CoreAudio")
    kSystem = 1
    kDefaultOut = fourcc("dOut")
    kScopeGlobal = fourcc("glob")
    kScopeOut = fourcc("outp")
    kVolScalar = fourcc("volm")
    kVirtualMainVol = fourcc("vmvc")
    kMute = fourcc("mute")

    addr_out = AudioObjectPropertyAddress(kDefaultOut, kScopeGlobal, 0)
    dev_buf = ctypes.c_uint32(0)
    dev_sz = ctypes.c_uint32(ctypes.sizeof(dev_buf))
    vol_buf = ctypes.c_float(0.0)
    vol_sz = ctypes.c_uint32(ctypes.sizeof(vol_buf))
    mute_buf = ctypes.c_uint32(0)
    mute_sz = ctypes.c_uint32(ctypes.sizeof(mute_buf))

    def read_audio():
        dev_sz.value = ctypes.sizeof(dev_buf)
        if ca.AudioObjectGetPropertyData(kSystem, ctypes.byref(addr_out), 0, None, ctypes.byref(dev_sz), ctypes.byref(dev_buf)) != 0:
            return None, False
        dev = dev_buf.value
        if not dev:
            return None, False
        got_vol = False
        for sel, elem in ((kVirtualMainVol, 0), (kVolScalar, 0), (kVolScalar, 1)):
            a = AudioObjectPropertyAddress(sel, kScopeOut, elem)
            if ca.AudioObjectHasProperty(dev, ctypes.byref(a)):
                vol_sz.value = ctypes.sizeof(vol_buf)
                if ca.AudioObjectGetPropertyData(dev, ctypes.byref(a), 0, None, ctypes.byref(vol_sz), ctypes.byref(vol_buf)) == 0:
                    got_vol = True
                    break
        muted = False
        for elem in (0, 1):
            a = AudioObjectPropertyAddress(kMute, kScopeOut, elem)
            if ca.AudioObjectHasProperty(dev, ctypes.byref(a)):
                mute_sz.value = ctypes.sizeof(mute_buf)
                if ca.AudioObjectGetPropertyData(dev, ctypes.byref(a), 0, None, ctypes.byref(mute_sz), ctypes.byref(mute_buf)) == 0:
                    muted = mute_buf.value != 0
                    break
        return (round(float(vol_buf.value), 3) if got_vol else None), muted

    return read_audio


def make_windows_reader():
    from ctypes import wintypes

    ole32 = ctypes.oledll.ole32
    CLSCTX_ALL = 23

    class GUID(ctypes.Structure):
        _fields_ = [
            ("Data1", wintypes.DWORD),
            ("Data2", wintypes.WORD),
            ("Data3", wintypes.WORD),
            ("Data4", ctypes.c_ubyte * 8),
        ]

        def __init__(self, s: str):
            u = uuid.UUID(s)
            super().__init__(
                u.time_low,
                u.time_mid,
                u.time_hi_version,
                (ctypes.c_ubyte * 8)(*u.bytes[8:]),
            )

    CLSID_MMDeviceEnumerator = GUID("{BCDE0395-E52F-467C-8E3D-C4579291692E}")
    IID_IMMDeviceEnumerator = GUID("{A95664D2-9614-4F35-A746-DE8DB63617E6}")
    IID_IAudioEndpointVolume = GUID("{5CDF2C82-841E-4546-9722-0CF74078229A}")

    def com_call(ptr, vtbl_index, restype, *argtypes_and_vals):
        vtbl = ctypes.cast(ptr, ctypes.POINTER(ctypes.POINTER(ctypes.c_void_p)))[0]
        fn_addr = vtbl[vtbl_index]
        argtypes = [ctypes.c_void_p] + [a[0] for a in argtypes_and_vals]
        vals = [ptr] + [a[1] for a in argtypes_and_vals]
        return ctypes.WINFUNCTYPE(restype, *argtypes)(fn_addr)(*vals)

    def com_release(ptr):
        if ptr and ptr.value:
            try:
                com_call(ptr, 2, ctypes.c_ulong)
            except Exception:
                pass

    ole32.CoInitialize(None)
    enum_ptr = ctypes.c_void_p()
    hr = ole32.CoCreateInstance(
        ctypes.byref(CLSID_MMDeviceEnumerator),
        None,
        CLSCTX_ALL,
        ctypes.byref(IID_IMMDeviceEnumerator),
        ctypes.byref(enum_ptr),
    )
    if hr != 0 or not enum_ptr.value:
        return None

    level = ctypes.c_float(0.0)
    muted = wintypes.BOOL(0)

    def read_audio():
        # Re-query default audio endpoint each poll so switching headphones/speakers stays live.
        dev_ptr = ctypes.c_void_p()
        vol_ptr = ctypes.c_void_p()
        try:
            hr1 = com_call(
                enum_ptr, 4, ctypes.c_long,
                (ctypes.c_int, 0),  # eRender
                (ctypes.c_int, 1),  # eMultimedia
                (ctypes.POINTER(ctypes.c_void_p), ctypes.byref(dev_ptr)),
            )
            if hr1 != 0 or not dev_ptr.value:
                return None, False
            hr2 = com_call(
                dev_ptr, 3, ctypes.c_long,
                (ctypes.POINTER(GUID), ctypes.byref(IID_IAudioEndpointVolume)),
                (wintypes.DWORD, CLSCTX_ALL),
                (ctypes.c_void_p, None),
                (ctypes.POINTER(ctypes.c_void_p), ctypes.byref(vol_ptr)),
            )
            if hr2 != 0 or not vol_ptr.value:
                return None, False
            hr3 = com_call(vol_ptr, 9, ctypes.c_long, (ctypes.POINTER(ctypes.c_float), ctypes.byref(level)))
            hr4 = com_call(vol_ptr, 15, ctypes.c_long, (ctypes.POINTER(wintypes.BOOL), ctypes.byref(muted)))
            if hr3 != 0:
                return None, False
            return round(max(0.0, min(1.0, float(level.value))), 3), (bool(muted.value) if hr4 == 0 else False)
        except Exception:
            return None, False
        finally:
            com_release(vol_ptr)
            com_release(dev_ptr)

    return read_audio


def main():
    if sys.platform == "darwin":
        read_audio = make_macos_reader()
        backend = "macOS CoreAudio"
    elif sys.platform == "win32":
        read_audio = make_windows_reader()
        backend = "Windows CoreAudio"
    else:
        read_audio = None
        backend = None

    if read_audio is None:
        print(f"[volume-osd] unsupported platform ({sys.platform}); idling cleanly", flush=True)
        while True:
            time.sleep(30)

    accent = str(CFG.get("accent") or "#5ce1ff")
    dur_ms = int(float(CFG.get("duration_ms") or 1400))

    last_vol, last_mute = read_audio()
    if last_vol is not None:
        bus_pub("host/audio/volume", {"level": last_vol, "muted": last_mute}, retain=True)
    print(f"[volume-osd] watching {backend} output (initial={last_vol}, muted={last_mute})", flush=True)

    while True:
        time.sleep(0.06)
        vol, muted = read_audio()
        if vol is None:
            continue
        changed = (last_vol is None) or (abs(vol - last_vol) >= 0.005) or (muted != last_mute)
        if changed:
            last_vol, last_mute = vol, muted
            bus_pub("host/audio/volume", {"level": vol, "muted": muted}, retain=True)
            is_muted = muted or vol <= 0.001
            pct = int(round(vol * 100))
            bus_pub(
                "ui/toast",
                {
                    "id": "volume",
                    "icon": "mute" if is_muted else "volume",
                    "title": "Volume",
                    "level": 0.0 if is_muted else vol,
                    "value_text": "Muted" if is_muted else f"{pct}%",
                    "color": "#ff6b74" if is_muted else accent,
                    "duration_ms": dur_ms,
                },
                retain=False,
            )


if __name__ == "__main__":
    main()
