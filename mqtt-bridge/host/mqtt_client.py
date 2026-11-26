"""Small MQTT 3.1.1 client using only the Python standard library.

Covers what a status/control bridge needs: TCP or TLS, username/password, a last-will,
QoS 0/1 publish and subscribe, retained messages, keepalive pings, and automatic
reconnect with backoff (subscriptions are restored on every connect).

    client = MqttClient(host, port, client_id=..., on_message=fn(topic, payload_bytes, retain))
    client.subscribe("zigbee2mqtt/+")          # remembered across reconnects
    client.start()                              # background thread, returns immediately
    client.publish("a/b", b"ON", retain=True)   # False while disconnected (nothing is queued)
    client.status()                             # {"connected", "last_error", "server", ...}
"""

import socket
import ssl
import struct
import threading
import time

CONNECT, CONNACK, PUBLISH, PUBACK = 1, 2, 3, 4
SUBSCRIBE, SUBACK, PINGREQ, PINGRESP, DISCONNECT = 8, 9, 12, 13, 14

CONNACK_REASONS = {
    1: "broker refused: unacceptable protocol version",
    2: "broker refused: client id rejected",
    3: "broker refused: server unavailable",
    4: "broker refused: bad username or password",
    5: "broker refused: not authorized",
}


def _enc_str(s):
    b = s.encode("utf-8") if isinstance(s, str) else bytes(s)
    return struct.pack("!H", len(b)) + b


def _enc_len(n):
    out = bytearray()
    while True:
        byte = n % 128
        n //= 128
        out.append(byte | (0x80 if n else 0))
        if not n:
            return bytes(out)


def _packet(ptype, flags, body):
    return bytes([(ptype << 4) | flags]) + _enc_len(len(body)) + body


def topic_matches(pattern, topic):
    """MQTT wildcard match (`+` one level, `#` the rest)."""
    p, t = pattern.split("/"), topic.split("/")
    for i, part in enumerate(p):
        if part == "#":
            return True
        if i >= len(t) or (part != "+" and part != t[i]):
            return False
    return len(p) == len(t)


class MqttClient:
    def __init__(
        self,
        host,
        port=1883,
        client_id="keyglass",
        username=None,
        password=None,
        tls=False,
        tls_insecure=False,
        keepalive=30,
        will=None,  # (topic, payload_bytes, retain)
        on_message=None,  # fn(topic, payload_bytes, retain)
        on_connect=None,  # fn() after CONNACK and resubscribe
        on_disconnect=None,  # fn(reason): connection lost or a connect attempt failed
        log=print,
    ):
        self.host, self.port = host, int(port)
        self.client_id = client_id
        self.username, self.password = username or None, password or None
        self.tls, self.tls_insecure = tls, tls_insecure
        self.keepalive = keepalive
        self.will = will
        self.on_message, self.on_connect, self.on_disconnect = on_message, on_connect, on_disconnect
        self.log = log

        self._subs = {}  # pattern -> qos
        self._sock = None
        self._send_lock = threading.Lock()
        self._state_lock = threading.Lock()
        self._next_id = 1
        self._stop = threading.Event()
        self._connected = threading.Event()
        self._last_error = None
        self._connected_since = None
        self._thread = None

    # ---- public API ----

    def start(self):
        self._thread = threading.Thread(target=self._run, name="mqtt", daemon=True)
        self._thread.start()

    def stop(self):
        self._stop.set()
        sock = self._sock
        if sock is not None and self._connected.is_set():
            try:
                self._send(_packet(DISCONNECT, 0, b""))
            except OSError:
                pass
        self._close()

    def wait_connected(self, timeout=None):
        return self._connected.wait(timeout)

    def status(self):
        with self._state_lock:
            return {
                "connected": self._connected.is_set(),
                "server": f"{self.host}:{self.port}",
                "tls": bool(self.tls),
                "last_error": self._last_error,
                "connected_since_ms": self._connected_since,
            }

    def subscribe(self, pattern, qos=0):
        self._subs[pattern] = qos
        if self._connected.is_set():
            self._send_subscribe([(pattern, qos)])

    def publish(self, topic, payload=b"", qos=0, retain=False):
        if not self._connected.is_set():
            return False
        if isinstance(payload, str):
            payload = payload.encode("utf-8")
        flags = (qos << 1) | (1 if retain else 0)
        body = _enc_str(topic)
        if qos:
            body += struct.pack("!H", self._packet_id())
        try:
            self._send(_packet(PUBLISH, flags, body + payload))
            return True
        except OSError as e:
            self._fail(f"publish failed: {e}")
            return False

    # ---- internals ----

    def _packet_id(self):
        with self._state_lock:
            pid = self._next_id
            self._next_id = pid % 65535 + 1
            return pid

    def _send(self, data):
        sock = self._sock
        if sock is None:
            raise OSError("not connected")
        with self._send_lock:
            sock.sendall(data)

    def _send_subscribe(self, items):
        body = struct.pack("!H", self._packet_id())
        for pattern, qos in items:
            body += _enc_str(pattern) + bytes([qos])
        self._send(_packet(SUBSCRIBE, 2, body))

    def _fail(self, reason):
        """A connection was lost, or an attempt failed; `on_disconnect` hears about both."""
        with self._state_lock:
            self._last_error = reason
        self._close()
        if self.on_disconnect:
            try:
                self.on_disconnect(reason)
            except Exception as e:  # never let a callback kill the loop
                self.log(f"[mqtt] on_disconnect error: {e}")

    def _close(self):
        self._connected.clear()
        sock, self._sock = self._sock, None
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass

    def _recv_exact(self, n):
        buf = bytearray()
        while len(buf) < n:
            chunk = self._sock.recv(n - len(buf))
            if not chunk:
                raise OSError("connection closed by broker")
            buf += chunk
        return bytes(buf)

    def _read_packet(self):
        first = self._recv_exact(1)[0]
        mult, length = 1, 0
        while True:
            b = self._recv_exact(1)[0]
            length += (b & 0x7F) * mult
            if not b & 0x80:
                break
            mult *= 128
        return first >> 4, first & 0x0F, self._recv_exact(length) if length else b""

    def _connect_once(self):
        raw = socket.create_connection((self.host, self.port), timeout=10)
        if self.tls:
            ctx = ssl.create_default_context()
            if self.tls_insecure:
                ctx.check_hostname = False
                ctx.verify_mode = ssl.CERT_NONE
            raw = ctx.wrap_socket(raw, server_hostname=self.host)
        self._sock = raw

        flags = 0x02  # clean session
        payload = _enc_str(self.client_id)
        if self.will:
            wtopic, wpayload, wretain = self.will
            flags |= 0x04 | (0x20 if wretain else 0)
            payload += _enc_str(wtopic) + _enc_str(wpayload)
        if self.username:
            flags |= 0x80
            payload += _enc_str(self.username)
            if self.password:
                flags |= 0x40
                payload += _enc_str(self.password)
        body = _enc_str("MQTT") + bytes([4, flags]) + struct.pack("!H", self.keepalive) + payload
        self._send(_packet(CONNECT, 0, body))

        ptype, _, resp = self._read_packet()
        if ptype != CONNACK or len(resp) < 2:
            raise OSError(f"expected CONNACK, got packet type {ptype}")
        if resp[1] != 0:
            raise PermissionError(CONNACK_REASONS.get(resp[1], f"broker refused: code {resp[1]}"))

        # A read timeout lets us send keepalive pings while idle.
        raw.settimeout(max(1.0, self.keepalive / 2))
        with self._state_lock:
            self._last_error = None
            self._connected_since = int(time.time() * 1000)
        self._connected.set()
        if self._subs:
            self._send_subscribe(list(self._subs.items()))
        if self.on_connect:
            self.on_connect()

    def _run(self):
        backoff = 1.0
        while not self._stop.is_set():
            try:
                self._connect_once()
                backoff = 1.0
                self._read_loop()
            except PermissionError as e:
                # Bad credentials won't fix themselves quickly; back off hard.
                self._fail(str(e))
                backoff = 30.0
            except (OSError, ssl.SSLError) as e:
                self._fail(f"{type(e).__name__}: {e}" if str(e) else type(e).__name__)
            except Exception as e:
                self._fail(f"unexpected: {e!r}")
            if self._stop.is_set():
                break
            self.log(f"[mqtt] disconnected ({self._last_error}); retrying in {backoff:.0f}s")
            self._stop.wait(backoff)
            backoff = min(backoff * 2, 30.0)

    def _read_loop(self):
        last_rx = time.monotonic()
        ping_outstanding = False
        while not self._stop.is_set():
            try:
                ptype, flags, body = self._read_packet()
            except socket.timeout:
                idle = time.monotonic() - last_rx
                if ping_outstanding and idle > self.keepalive * 1.5:
                    raise OSError("broker stopped answering pings")
                if not ping_outstanding:
                    self._send(_packet(PINGREQ, 0, b""))
                    ping_outstanding = True
                continue
            last_rx = time.monotonic()
            ping_outstanding = False
            if ptype == PUBLISH:
                tlen = struct.unpack("!H", body[:2])[0]
                topic = body[2 : 2 + tlen].decode("utf-8", "replace")
                pos = 2 + tlen
                qos = (flags >> 1) & 0x03
                if qos:
                    pid = body[pos : pos + 2]
                    pos += 2
                    if qos == 1:
                        self._send(_packet(PUBACK, 0, pid))
                if self.on_message:
                    try:
                        self.on_message(topic, body[pos:], bool(flags & 0x01))
                    except Exception as e:
                        self.log(f"[mqtt] on_message error for {topic}: {e!r}")
            elif ptype == SUBACK:
                if any(code == 0x80 for code in body[2:]):
                    with self._state_lock:
                        self._last_error = "broker rejected a subscription (check ACLs)"
            # PUBACK / PINGRESP need no action.
