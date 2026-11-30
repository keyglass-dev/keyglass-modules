#!/usr/bin/env python3
"""Live Stream Background host helper (`bg-stream`).

Turns a YouTube/Twitch page (through yt-dlp) or any URL/file FFmpeg can read (HLS, RTSP, RTMP,
MP4...) into a low-latency H.264 stream and pushes it to Keyglass with
`POST /v2/streams/bg-stream`. The keyboard decodes it in hardware; the module's Lua side shows
it as the background only while the stream is live, so the normal background shows otherwise.

Everything it needs comes from keyglassd's environment (see "Recipe D" in making-modules.md):
KEYGLASS_BUS_URL / KEYGLASS_BUS_TOKEN for the bus, KEYGLASS_CONFIG_JSON for settings,
KEYGLASS_FFMPEG for the FFmpeg bundled with Keyglass, and PATH for yt-dlp.

The module's Stop / Reconnect key actions arrive on `modules/bg-stream/command`; the helper
reports what it is doing on retained `modules/bg-stream/state`.
"""
import http.client
import json
import os
import shutil
import ssl
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request

MODULE_ID = os.environ.get("KEYGLASS_MODULE_ID", "bg-stream")
BUS_URL = os.environ.get("KEYGLASS_BUS_URL", "http://127.0.0.1:52324").rstrip("/")
BUS_TOKEN = os.environ.get("KEYGLASS_BUS_TOKEN", "").strip()
STREAM_NAME = "bg-stream"
COMMAND_TOPIC = f"modules/{MODULE_ID}/command"
STATE_TOPIC = f"modules/{MODULE_ID}/state"
_BUS = urllib.parse.urlparse(BUS_URL)
# keyglassd's HTTPS listener (if used) has a self-signed certificate for 127.0.0.1.
SSL_CTX = ssl._create_unverified_context() if _BUS.scheme == "https" else None


def log(msg: str):
    print(f"[bg-stream] {msg}", flush=True)


def load_config() -> dict:
    try:
        cfg = json.loads(os.environ.get("KEYGLASS_CONFIG_JSON") or "{}")
        return cfg if isinstance(cfg, dict) else {}
    except ValueError:
        return {}


def auth_headers(extra=None) -> dict:
    h = dict(extra or {})
    if BUS_TOKEN:
        h["Authorization"] = f"Bearer {BUS_TOKEN}"
    return h


def bus_request(method: str, path: str, body=None, timeout: float = 5.0):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(
        f"{BUS_URL}{path}",
        data=data,
        method=method,
        headers=auth_headers({"Content-Type": "application/json"} if data else None),
    )
    with urllib.request.urlopen(req, context=SSL_CTX, timeout=timeout) as r:
        raw = r.read()
    return json.loads(raw.decode("utf-8")) if raw else None


def publish_state(state: str, **detail):
    try:
        bus_request(
            "POST",
            "/v2/bus/pub",
            {"topic": STATE_TOPIC, "retain": True, "payload": {"state": state, **detail}},
        )
    except Exception as e:  # The bus may not be up yet; state is best-effort.
        log(f"could not publish state: {e}")


def close_remote_stream():
    try:
        bus_request("DELETE", f"/v2/streams/{STREAM_NAME}", timeout=3)
    except Exception:
        pass


def find_ffmpeg():
    bundled = os.environ.get("KEYGLASS_FFMPEG", "").strip()
    if bundled and os.path.isfile(bundled) and os.access(bundled, os.X_OK):
        return bundled
    return shutil.which("ffmpeg")


def is_direct_stream(raw_url: str) -> bool:
    """True for inputs FFmpeg reads itself; everything else goes through yt-dlp."""
    low = raw_url.strip().lower()
    path = urllib.parse.urlparse(low).path
    return (
        low.startswith(("rtsp://", "rtmp://", "udp://", "srt://"))
        or path.endswith((".m3u8", ".mp4", ".mkv", ".webm", ".mov", ".ts"))
        or os.path.isfile(raw_url.strip())
    )


def encoder_args(fps: int) -> list:
    common = ["-bf", "0", "-g", str(fps)]  # no B-frames: frames decode in arrival order
    if sys.platform == "darwin":
        # Apple VideoToolbox hardware encoder.
        return ["-c:v", "h264_videotoolbox", "-realtime", "true", "-b:v", "2800k",
                "-maxrate", "3500k", "-bufsize", "5000k", *common]
    return ["-c:v", "libx264", "-preset", "ultrafast", "-tune", "zerolatency",
            "-b:v", "2800k", *common]


class Commands:
    """Follows `modules/bg-stream/command` with the bus's long-poll endpoint."""

    def __init__(self):
        self.stopped = threading.Event()  # set by "stop", cleared by "reconnect"
        self.restart = threading.Event()  # interrupts the current stream
        self._seq = None

    def run(self):
        pattern = urllib.parse.quote(COMMAND_TOPIC, safe="")
        while True:
            try:
                since = 0 if self._seq is None else self._seq
                wait = 0 if self._seq is None else 10_000
                res = bus_request(
                    "GET",
                    f"/v2/bus/events?pattern={pattern}&since_seq={since}&wait_ms={wait}",
                    timeout=15,
                )
                first = self._seq is None
                self._seq = int(res.get("latest_seq", since))
                if first:
                    continue  # Only react to commands sent after we started.
                for ev in res.get("events", []):
                    action = (ev.get("payload") or {}).get("action")
                    if action == "stop":
                        log("stop requested")
                        self.stopped.set()
                        self.restart.set()
                    elif action == "reconnect":
                        log("reconnect requested")
                        self.stopped.clear()
                        self.restart.set()
            except Exception:
                time.sleep(2)


def stream_once(raw_url: str, fps: int, ffmpeg: str, ytdlp, commands: Commands) -> int:
    """Runs one FFmpeg (and maybe yt-dlp) pipeline until it ends or is interrupted."""
    direct = is_direct_stream(raw_url)
    cmd = [ffmpeg, "-hide_banner", "-loglevel", "warning"]
    yt_proc = None
    if direct:
        low = raw_url.lower()
        if low.startswith("rtsp://"):
            cmd += ["-rtsp_transport", "tcp"]
        elif low.startswith(("http://", "https://")):
            cmd += ["-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "5"]
        if os.path.isfile(raw_url):
            cmd += ["-re", "-stream_loop", "-1"]  # play local files at real time, looping
        cmd += ["-i", raw_url]
        how = "direct"
    else:
        # Piping yt-dlp's output into FFmpeg keeps the site's own headers and auth on its requests.
        yt_cmd = [
            ytdlp, "--quiet", "--no-warnings", "--no-progress", "--no-playlist",
            "-f", "bv*[height<=1080][vcodec^=avc1]/bv*[height<=1080]/best[height<=1080][vcodec!=none]/best",
            "-o", "-", raw_url,
        ]
        yt_proc = subprocess.Popen(yt_cmd, stdout=subprocess.PIPE)  # stderr -> module log
        cmd += ["-re", "-i", "pipe:0"]
        how = "yt-dlp"

    cmd += [
        "-an",
        "-vf", f"fps={fps},scale=1280:720:force_original_aspect_ratio=increase,crop=1280:720,format=yuv420p",
        *encoder_args(fps),
        "-flush_packets", "1",
        "-f", "h264", "pipe:1",
    ]
    # FFmpeg's warnings go straight to the module log (stderr inherited), so a long-running
    # stream can never stall on a full stderr pipe.
    proc = subprocess.Popen(
        cmd,
        stdin=yt_proc.stdout if yt_proc else subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        bufsize=0,
    )
    if yt_proc and yt_proc.stdout:
        yt_proc.stdout.close()

    done = threading.Event()

    def stop_on_command():
        while not done.is_set():
            if commands.restart.wait(timeout=0.5):
                for p in (proc, yt_proc):
                    if p and p.poll() is None:
                        p.terminate()
                return

    threading.Thread(target=stop_on_command, daemon=True).start()

    log(f"streaming 720p@{fps} H.264 ({how}) -> /v2/streams/{STREAM_NAME}")
    publish_state("streaming", url=raw_url, via=how, fps=fps)
    sent = 0
    conn = None
    try:
        host, port = _BUS.hostname, _BUS.port
        conn = (
            http.client.HTTPSConnection(host, port, context=SSL_CTX, timeout=15)
            if _BUS.scheme == "https"
            else http.client.HTTPConnection(host, port, timeout=15)
        )
        conn.putrequest("POST", f"/v2/streams/{STREAM_NAME}")
        conn.putheader("Content-Type", "video/h264")
        conn.putheader("Transfer-Encoding", "chunked")
        if BUS_TOKEN:
            conn.putheader("Authorization", f"Bearer {BUS_TOKEN}")
        conn.endheaders()
        # os.read returns whatever FFmpeg flushed, so each frame is sent as soon as it exists.
        out_fd = proc.stdout.fileno()
        while True:
            chunk = os.read(out_fd, 16384)
            if not chunk:
                break
            sent += len(chunk)
            conn.send(f"{len(chunk):x}\r\n".encode("ascii") + chunk + b"\r\n")
        conn.send(b"0\r\n\r\n")
        try:
            conn.getresponse().read()
        except Exception:
            pass
    except Exception as e:
        log(f"stream ended after {sent} bytes: {e}")
    finally:
        done.set()
        if conn is not None:
            conn.close()
        for p in (proc, yt_proc):
            if p is None:
                continue
            try:
                p.terminate()
                p.wait(timeout=2)
            except Exception:
                p.kill()
        close_remote_stream()
    return sent


def wait_for_bus(max_s: float = 60.0):
    """keyglassd may start helpers just before its HTTP API is listening."""
    deadline = time.monotonic() + max_s
    while time.monotonic() < deadline:
        try:
            bus_request("GET", "/v2/bus/retained?pattern=" + urllib.parse.quote(STATE_TOPIC, safe=""), timeout=2)
            return
        except Exception:
            time.sleep(0.5)


def idle_forever(reason: str):
    """Nothing to do until settings change (keyglassd restarts the helper then)."""
    log(reason)
    while True:
        time.sleep(3600)


def main():
    wait_for_bus()
    cfg = load_config()
    raw_url = str(cfg.get("stream_url") or "").strip()
    active = cfg.get("active", True) is not False
    try:
        fps = max(10, min(60, int(float(cfg.get("fps") or 30))))
    except (TypeError, ValueError):
        fps = 30

    close_remote_stream()
    if not active or not raw_url:
        publish_state("idle", reason="disabled" if not active else "no stream URL")
        idle_forever("idle: no stream URL set or stream disabled")

    ffmpeg = find_ffmpeg()
    if not ffmpeg:
        publish_state("error", error="FFmpeg not found")
        idle_forever(
            "FFmpeg not found: this Keyglass build has none bundled and none is on PATH "
            f"({os.environ.get('PATH', '')}). Install FFmpeg (e.g. `brew install ffmpeg`, "
            "`winget install ffmpeg`, or your Linux package manager)."
        )
    ytdlp = shutil.which("yt-dlp")
    if not is_direct_stream(raw_url) and not ytdlp:
        publish_state("error", error="yt-dlp not found")
        idle_forever(
            "yt-dlp not found on PATH; it's needed for YouTube/Twitch pages. Install it "
            "(e.g. `brew install yt-dlp`, `pipx install yt-dlp`, or `winget install yt-dlp`), "
            "or use a direct HLS/RTSP URL."
        )

    commands = Commands()
    threading.Thread(target=commands.run, daemon=True).start()
    while True:
        if commands.stopped.is_set():
            publish_state("stopped")
            while commands.stopped.is_set():
                time.sleep(0.5)
        commands.restart.clear()
        sent = stream_once(raw_url, fps, ffmpeg, ytdlp, commands)
        if commands.restart.is_set():
            continue
        publish_state("offline", bytes_sent=sent)
        log(f"stream closed ({sent} bytes sent); retrying shortly")
        commands.restart.wait(timeout=5)


if __name__ == "__main__":
    main()
