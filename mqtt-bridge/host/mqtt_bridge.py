#!/usr/bin/env python3
"""Keyglass MQTT Buttons & Status (`mqtt-bridge`) host helper.

Bridges the Keyglass bus and an MQTT broker:

- Each configured button is declared to Keyglass as a key action (bindable on any key/layer).
  Pressing it publishes `{"event_type": "press"|"release"}` on `<base>/<node>/button/<id>`, and
  optionally a command payload on a topic you choose (e.g. `zigbee2mqtt/office/set`).
- A button's `state_topic` drives how its keycap looks: active color + LED from the observed
  value, a "pending" mark between a press and the next observed update, optional value text.
- With Home Assistant discovery on, the keyboard appears in HA as a device with one `event`
  entity per button, so HA automations (on stable entity ids) decide what a press means.

Nothing this helper publishes for presses or commands is retained: a retained command would
fire again whenever a client reconnects. Only discovery configs and availability are retained.

Everything it knows is published on retained Keyglass topics, so Studio, the keyboard, the CLI
(`fluxctl bus sub "modules/mqtt-bridge/#"`) and agents all see the same state:
`modules/mqtt-bridge/status` (connection, errors, per-button detail) and `modules/mqtt-bridge/faces`.
"""

import json
import os
import re
import socket
import ssl
import sys
import threading
import time
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mqtt_client import MqttClient, topic_matches  # noqa: E402

MODULE_ID = os.environ.get("OPENFLUX_MODULE_ID", "mqtt-bridge")
BUS_URL = os.environ.get("OPENFLUX_BUS_URL", "http://127.0.0.1:52324").rstrip("/")
BUS_TOKEN = os.environ.get("OPENFLUX_BUS_TOKEN", "").strip()
SSL_CTX = ssl._create_unverified_context() if BUS_URL.startswith("https://") else None

KEY_TOPIC = "modules/mqtt-bridge/key"
FACES_TOPIC = "modules/mqtt-bridge/faces"
STATUS_TOPIC = "modules/mqtt-bridge/status"
DECLARE_TOPIC = f"system/actions/declared/{MODULE_ID}"
# How long a press shows as "pending" if no observed update arrives (HA recalls take ~2.5 s).
PENDING_TIMEOUT_S = 6.0


def log(msg):
    print(msg, flush=True)


# ---- Keyglass bus ----


def _bus_request(path, payload=None, timeout=5.0):
    headers = {"Content-Type": "application/json"}
    if BUS_TOKEN:
        headers["Authorization"] = f"Bearer {BUS_TOKEN}"
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(f"{BUS_URL}{path}", data=data, headers=headers, method="POST" if data else "GET")
    kwargs = {"timeout": timeout}
    if SSL_CTX is not None:
        kwargs["context"] = SSL_CTX
    with urllib.request.urlopen(req, **kwargs) as r:
        return json.loads(r.read().decode("utf-8"))


def bus_pub(topic, payload, retain=False):
    try:
        _bus_request("/v2/bus/pub", {"topic": topic, "payload": payload, "retain": retain})
        return True
    except Exception as e:
        log(f"[mqtt-bridge] bus publish {topic} failed: {e}")
        return False


def bus_poll(pattern, since_seq, wait_ms):
    q = urllib.parse.urlencode({"pattern": pattern, "since_seq": since_seq, "wait_ms": wait_ms})
    return _bus_request(f"/v2/bus/events?{q}", timeout=wait_ms / 1000 + 5)


# ---- configuration ----


def slug(s):
    return re.sub(r"[^a-z0-9_-]+", "_", str(s).strip().lower()).strip("_")


def as_bool(v, default=False):
    if isinstance(v, bool):
        return v
    if isinstance(v, str):
        return v.strip().lower() in ("1", "true", "yes", "on")
    return default if v is None else bool(v)


def load_config():
    try:
        cfg = json.loads(os.environ.get("OPENFLUX_CONFIG_JSON") or "{}")
    except ValueError:
        cfg = {}
    host_slug = slug(socket.gethostname().split(".")[0]) or "host"
    node = slug(cfg.get("node_id") or "") or f"keyglass_{host_slug}"
    buttons, problems, seen = [], [], set()
    raw = cfg.get("buttons")
    if isinstance(raw, str):  # tolerate JSON typed into a plain text field
        try:
            raw = json.loads(raw)
        except ValueError:
            problems.append("buttons is not valid JSON")
            raw = []
    for i, row in enumerate(raw if isinstance(raw, list) else []):
        if not isinstance(row, dict):
            continue
        label = str(row.get("label") or "").strip()
        bid = slug(row.get("id") or "") or slug(label)
        if not bid:
            problems.append(f"button {i + 1} has no id or label")
            continue
        if bid in seen:
            problems.append(f"button id {bid!r} is used twice; only the first is active")
            continue
        seen.add(bid)
        buttons.append(
            {
                "id": bid,
                "label": label or bid,
                "short_label": str(row.get("short_label") or "").strip(),
                "icon": str(row.get("icon") or "").strip(),
                "color": str(row.get("color") or "").strip() or "#5ce1ff",
                "command_topic": str(row.get("command_topic") or "").strip(),
                "command_payload": "" if row.get("command_payload") is None else str(row.get("command_payload")),
                "release_payload": "" if row.get("release_payload") is None else str(row.get("release_payload")),
                "state_topic": str(row.get("state_topic") or "").strip(),
                "state_path": str(row.get("state_path") or "").strip(),
                "active_value": "" if row.get("active_value") is None else str(row.get("active_value")),
                "active_color": str(row.get("active_color") or "").strip() or "#ffd166",
                "show_value": as_bool(row.get("show_value")),
                "unit": str(row.get("unit") or ""),
            }
        )
    return {
        "host": str(cfg.get("broker_host") or "").strip(),
        "port": int(cfg.get("broker_port") or 1883),
        "tls": as_bool(cfg.get("tls")),
        "tls_insecure": as_bool(cfg.get("tls_insecure")),
        "username": str(cfg.get("username") or ""),
        "password": str(cfg.get("password") or ""),
        "client_id": str(cfg.get("client_id") or "").strip() or f"{node}_{os.getpid()}",
        "base": (str(cfg.get("base_topic") or "keyglass").strip().strip("/")) or "keyglass",
        "node": node,
        "device_name": str(cfg.get("device_name") or "").strip() or "Keyglass",
        "ha_discovery": as_bool(cfg.get("ha_discovery"), True),
        "ha_prefix": (str(cfg.get("ha_prefix") or "homeassistant").strip().strip("/")) or "homeassistant",
        "toast_on_press": as_bool(cfg.get("toast_on_press")),
        "buttons": buttons,
        "problems": problems,
    }


def extract(payload_bytes, path):
    """Return a display string for a state message: the raw text, or `path` inside JSON."""
    text = payload_bytes.decode("utf-8", "replace").strip()
    if not path:
        return text
    try:
        node = json.loads(text)
    except ValueError:
        return None
    for part in path.split("."):
        if isinstance(node, dict) and part in node:
            node = node[part]
        elif isinstance(node, list) and part.isdigit() and int(part) < len(node):
            node = node[int(part)]
        else:
            return None
    if isinstance(node, bool):
        return "true" if node else "false"
    if isinstance(node, float):
        return f"{node:g}"
    return node if isinstance(node, str) else json.dumps(node)


# ---- bridge ----


class Bridge:
    def __init__(self, cfg):
        self.cfg = cfg
        self.base = f"{cfg['base']}/{cfg['node']}"
        self.availability = f"{self.base}/status"
        self.values = {}  # button id -> latest extracted value (str or None)
        self.updated_ms = {}
        self.lock = threading.Lock()
        self.dirty = threading.Event()
        self.pending = {}  # button id -> monotonic deadline; a press awaiting an observed update
        self.mqtt = None
        self.declared = False
        if cfg["host"]:
            self.mqtt = MqttClient(
                cfg["host"],
                cfg["port"],
                client_id=cfg["client_id"],
                username=cfg["username"],
                password=cfg["password"],
                tls=cfg["tls"],
                tls_insecure=cfg["tls_insecure"],
                will=(self.availability, b"offline", True),
                on_message=self.on_mqtt_message,
                on_connect=self.on_mqtt_connect,
                on_disconnect=lambda reason: self.dirty.set(),
                log=log,
            )
            for b in cfg["buttons"]:
                if b["state_topic"]:
                    self.mqtt.subscribe(b["state_topic"])
            if cfg["ha_discovery"]:
                # Our own retained event configs from earlier runs; any not current get cleared.
                self.mqtt.subscribe(self.discovery_pattern())
                # HA's birth message: re-announce after HA restarts.
                self.mqtt.subscribe(f"{cfg['ha_prefix']}/status")

    # -- actions --

    def declare_actions(self):
        actions = []
        for b in self.cfg["buttons"]:
            act = {
                "id": b["id"],
                "label": b["label"],
                "topic": KEY_TOPIC,
                "payload": {"button_id": b["id"], "pressed": True},
                "release_payload": {"button_id": b["id"], "pressed": False},
                "mode": "hold",  # always deliver releases; each button decides what to do with them
                "accent": b["color"],
            }
            if b["short_label"]:
                act["short_label"] = b["short_label"][:10]
            if b["icon"]:
                act["icon"] = b["icon"]
            actions.append(act)
        self.declared = bus_pub(DECLARE_TOPIC, {"actions": actions}, retain=True)

    def handle_key(self, bid, pressed):
        b = next((x for x in self.cfg["buttons"] if x["id"] == bid), None)
        if b is None:
            return
        kind = "press" if pressed else "release"
        published = []
        if self.mqtt and self.mqtt.publish(f"{self.base}/button/{bid}", json.dumps({"event_type": kind})):
            published.append(f"{self.base}/button/{bid}")
        payload = b["command_payload"] if pressed else b["release_payload"]
        if b["command_topic"] and (pressed or payload):
            if self.mqtt and self.mqtt.publish(b["command_topic"], payload):
                published.append(b["command_topic"])
                if pressed and b["state_topic"]:
                    with self.lock:
                        self.pending[bid] = time.monotonic() + PENDING_TIMEOUT_S
        connected = bool(self.mqtt and self.mqtt.status()["connected"])
        if pressed and self.cfg["toast_on_press"]:
            bus_pub(
                "ui/toast",
                {
                    "id": f"mqtt-bridge-{bid}",
                    "title": b["label"],
                    "message": None if connected else "MQTT broker not connected",
                    "level": "info" if connected else "warn",
                    "duration_ms": 1200,
                },
            )
        if pressed and not connected:
            log(f"[mqtt-bridge] {bid} pressed while disconnected; nothing sent")
        with self.lock:
            self.last_press = {"button_id": bid, "kind": kind, "published": published, "ts_ms": int(time.time() * 1000)}
        self.dirty.set()

    # -- mqtt --

    def on_mqtt_connect(self):
        log(f"[mqtt-bridge] connected to {self.cfg['host']}:{self.cfg['port']}")
        self.mqtt.publish(self.availability, "online", retain=True)
        if self.cfg["ha_discovery"]:
            self.publish_discovery()
        self.dirty.set()

    def on_mqtt_message(self, topic, payload, retain):
        cfg = self.cfg
        if cfg["ha_discovery"] and topic == f"{cfg['ha_prefix']}/status":
            if payload.strip() == b"online":
                self.publish_discovery()
            return
        if cfg["ha_discovery"] and topic_matches(self.discovery_pattern(), topic):
            if payload and topic not in self.current_discovery_topics():
                # One of our own event entities that is no longer configured: remove it from HA.
                self.mqtt.publish(topic, b"", retain=True)
            return
        if topic.startswith(cfg["ha_prefix"] + "/"):
            return  # never treat anything else under the discovery prefix as button state
        changed = False
        with self.lock:
            for b in cfg["buttons"]:
                if b["state_topic"] and topic_matches(b["state_topic"], topic):
                    self.values[b["id"]] = extract(payload, b["state_path"])
                    self.updated_ms[b["id"]] = int(time.time() * 1000)
                    self.pending.pop(b["id"], None)
                    changed = True
        if changed:
            self.dirty.set()

    def device(self):
        return {
            "identifiers": [self.cfg["node"]],
            "name": self.cfg["device_name"],
            "manufacturer": "Keyglass",
            "model": "Flux keyboard (mqtt-bridge)",
        }

    def discovery_entries(self):
        cfg, out = self.cfg, []
        for b in cfg["buttons"]:
            out.append(
                (
                    f"{cfg['ha_prefix']}/event/{cfg['node']}/{b['id']}/config",
                    {
                        "name": b["label"],
                        "unique_id": f"{cfg['node']}_{b['id']}",
                        # Suggested entity id on first registration (HA ignores unique_id for this).
                        "default_entity_id": f"event.{cfg['node']}_{b['id']}",
                        "state_topic": f"{self.base}/button/{b['id']}",
                        "event_types": ["press", "release"],
                        "availability_topic": self.availability,
                        "device_class": "button",
                        "icon": "mdi:keyboard",
                        "device": self.device(),
                    },
                )
            )
        return out

    def discovery_pattern(self):
        """Only ever our own event entities: <prefix>/event/<node>/<id>/config."""
        return f"{self.cfg['ha_prefix']}/event/{self.cfg['node']}/+/config"

    def current_discovery_topics(self):
        return {t for t, _ in self.discovery_entries()}

    def publish_discovery(self):
        for topic, cfg in self.discovery_entries():
            self.mqtt.publish(topic, json.dumps(cfg), retain=True)

    # -- faces & status --

    def snapshot(self):
        mq = self.mqtt.status() if self.mqtt else {"connected": False, "server": None, "last_error": None}
        problems = list(self.cfg["problems"])
        if not self.cfg["host"]:
            problems.insert(0, "Set the broker host to connect")
        buttons, faces = [], {}
        now = time.monotonic()
        with self.lock:
            for bid, deadline in list(self.pending.items()):
                if now >= deadline:
                    del self.pending[bid]
            for b in self.cfg["buttons"]:
                value = self.values.get(b["id"])
                pending = b["id"] in self.pending
                has_state = bool(b["state_topic"])
                active = None
                if has_state and b["active_value"] != "":
                    active = value is not None and str(value).strip().lower() == b["active_value"].strip().lower()
                face = {
                    "label": b["short_label"] or b["label"],
                    "color": b["active_color"] if active else b["color"],
                    "icon": b["icon"] or None,
                    "connected": mq["connected"],
                }
                if active is not None:
                    face["active"] = active
                if pending:
                    face["pending"] = True
                if b["show_value"] and value is not None:
                    face["value_text"] = f"{value}{b['unit']}"
                faces[b["id"]] = face
                buttons.append(
                    {
                        "id": b["id"],
                        "label": b["label"],
                        "action_id": f"{MODULE_ID}.{b['id']}",
                        "state_topic": b["state_topic"] or None,
                        "value": value,
                        "active": active,
                        "pending": pending,
                        "value_updated_ms": self.updated_ms.get(b["id"]),
                        "command_topic": b["command_topic"] or None,
                        "event_topic": f"{self.base}/button/{b['id']}",
                    }
                )
            last_press = getattr(self, "last_press", None)
        status = {
            "connected": mq["connected"],
            "server": mq.get("server"),
            "last_error": mq.get("last_error"),
            "problems": problems,
            "node_id": self.cfg["node"],
            "availability_topic": self.availability,
            "ha_discovery": self.cfg["ha_discovery"],
            "buttons": buttons,
            "last_press": last_press,
        }
        order = [b["id"] for b in self.cfg["buttons"]]
        return status, {"connected": mq["connected"], "error": mq.get("last_error"), "order": order, "buttons": faces}

    def publish_loop(self):
        last = None
        while True:
            self.dirty.wait(1.0 if self.pending else 5.0)
            self.dirty.clear()
            if not self.declared:
                self.declare_actions()  # the bus wasn't reachable earlier
            status, faces = self.snapshot()
            key = json.dumps([status, faces], sort_keys=True, default=str)
            if key != last and bus_pub(FACES_TOPIC, faces, retain=True) and bus_pub(STATUS_TOPIC, status, retain=True):
                last = key
            time.sleep(0.05)  # coalesce bursts of state updates


def main():
    cfg = load_config()
    bridge = Bridge(cfg)
    log(
        f"[mqtt-bridge] {len(cfg['buttons'])} button(s); broker "
        + (f"{cfg['host']}:{cfg['port']}" if cfg["host"] else "not configured")
        + f"; node {cfg['node']}"
    )
    for p in cfg["problems"]:
        log(f"[mqtt-bridge] config: {p}")

    # The daemon may still be starting; wait for its bus before declaring.
    for _ in range(60):
        try:
            _bus_request("/v2/bus/retained?pattern=system/actions")
            break
        except Exception:
            time.sleep(1.0)
    bridge.declare_actions()
    threading.Thread(target=bridge.publish_loop, name="publish", daemon=True).start()
    bridge.dirty.set()
    if bridge.mqtt:
        bridge.mqtt.start()

    # Start from "now": earlier key events in the bus history are not ours to replay.
    seq = 0
    while True:
        try:
            seq = int(bus_poll(KEY_TOPIC, 0, 0).get("latest_seq", 0))
            break
        except Exception:
            time.sleep(1.0)
    while True:
        try:
            res = bus_poll(KEY_TOPIC, seq, 10000)
        except Exception as e:
            log(f"[mqtt-bridge] bus poll failed: {e}")
            time.sleep(1.0)
            continue
        seq = int(res.get("latest_seq", seq))
        for ev in res.get("events", []):
            p = ev.get("payload") or {}
            if ev.get("topic") == KEY_TOPIC and p.get("button_id"):
                bridge.handle_key(str(p["button_id"]), bool(p.get("pressed")))


if __name__ == "__main__":
    main()
