"""Small MQTT 3.1.1 client using only the Python standard library.

Covers what a status/control bridge needs: TCP or TLS, username/password, a last-will,
QoS 0/1 publish and subscribe, retained messages, keepalive pings, and automatic
reconnect with backoff (subscriptions are restored on every connect).

    client = MqttClient(host, port, client_id=..., on_message=fn(topic, payload_bytes, retain))
    client.subscribe("zigbee2mqtt/+")          # remembered across reconnects
    client.start()                              # background thread, returns immediately
    client.publish("a/b", b"ON", retain=True)   # False while disconnected (nothing is queued)
    client.status()                             # {"connected", "last_error", "server", ...}

One background thread owns the socket: it reads, writes queued packets, and keeps the
connection alive. That keeps TLS safe (an SSL socket must not be read and written from two
threads at once), and lets packets arrive in any number of pieces.
"""

import collections
import selectors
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
        on_message=None,  # fn(topic, payload_bytes, retain), on the I/O thread
        on_connect=None,  # fn() after CONNACK and resubscribe, on the I/O thread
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
        self._lock = threading.Lock()
        self._outbox = collections.deque()  # whole packets, written only by the I/O thread
        self._wake_r, self._wake_w = socket.socketpair()
        self._wake_r.setblocking(False)
        self._next_id = 1
        self._stop = threading.Event()
        self._connected = threading.Event()
        self._generation = 0  # bumps per connection so stale queued packets are dropped
        self._last_error = None
        self._connected_since = None
        self._thread = None

    # ---- public API (any thread) ----

    def start(self):
        self._thread = threading.Thread(target=self._run, name="mqtt", daemon=True)
        self._thread.start()

    def stop(self):
        self._stop.set()
        if self._connected.is_set():
            self._enqueue(_packet(DISCONNECT, 0, b""))
        self._wake()
        if self._thread:
            self._thread.join(timeout=3)

    def wait_connected(self, timeout=None):
        return self._connected.wait(timeout)

    def status(self):
        with self._lock:
            return {
                "connected": self._connected.is_set(),
                "server": f"{self.host}:{self.port}",
                "tls": bool(self.tls),
                "last_error": self._last_error,
                "connected_since_ms": self._connected_since,
            }

    def subscribe(self, pattern, qos=0):
        with self._lock:
            self._subs[pattern] = qos
        if self._connected.is_set():
            self._enqueue(self._subscribe_packet([(pattern, qos)]))

    def publish(self, topic, payload=b"", qos=0, retain=False):
        """Queue a publish on the current connection. False (and nothing queued) if disconnected."""
        if not self._connected.is_set():
            return False
        if isinstance(payload, str):
            payload = payload.encode("utf-8")
        flags = (qos << 1) | (1 if retain else 0)
        body = _enc_str(topic)
        if qos:
            body += struct.pack("!H", self._packet_id())
        return self._enqueue(_packet(PUBLISH, flags, body + payload))

    # ---- internals ----

    def _packet_id(self):
        with self._lock:
            pid = self._next_id
            self._next_id = pid % 65535 + 1
            return pid

    def _subscribe_packet(self, items):
        body = struct.pack("!H", self._packet_id())
        for pattern, qos in items:
            body += _enc_str(pattern) + bytes([qos])
        return _packet(SUBSCRIBE, 2, body)

    def _enqueue(self, data):
        with self._lock:
            if not self._connected.is_set():
                return False
            self._outbox.append((self._generation, data))
        self._wake()
        return True

    def _wake(self):
        try:
            self._wake_w.send(b"x")
        except OSError:
            pass

    def _set_error(self, reason):
        with self._lock:
            self._last_error = reason

    def _run(self):
        backoff = 1.0
        while not self._stop.is_set():
            sock = None
            try:
                sock = self._connect_once()
                backoff = 1.0
                self._io_loop(sock)
            except PermissionError as e:
                # Bad credentials won't fix themselves quickly; back off hard.
                self._set_error(str(e))
                backoff = 30.0
            except (OSError, ssl.SSLError) as e:
                self._set_error(f"{type(e).__name__}: {e}" if str(e) else type(e).__name__)
            except Exception as e:
                self._set_error(f"unexpected: {e!r}")
            with self._lock:
                self._connected.clear()
                self._outbox.clear()
            if sock is not None:
                try:
                    sock.close()
                except OSError:
                    pass
            if self._stop.is_set():
                break
            if self.on_disconnect:
                try:
                    self.on_disconnect(self._last_error)
                except Exception as e:  # never let a callback kill the loop
                    self.log(f"[mqtt] on_disconnect error: {e!r}")
            self.log(f"[mqtt] disconnected ({self._last_error}); retrying in {backoff:.0f}s")
            self._stop.wait(backoff)
            backoff = min(backoff * 2, 30.0)

    def _connect_once(self):
        """Blocking connect + CONNACK, then hand back a non-blocking socket."""
        raw = socket.create_connection((self.host, self.port), timeout=10)
        sock = raw
        try:
            if self.tls:
                ctx = ssl.create_default_context()
                if self.tls_insecure:
                    ctx.check_hostname = False
                    ctx.verify_mode = ssl.CERT_NONE
                sock = ctx.wrap_socket(raw, server_hostname=self.host)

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
            sock.sendall(_packet(CONNECT, 0, body))

            buf = bytearray()
            while True:
                pkt = _take_packet(buf)
                if pkt:
                    break
                chunk = sock.recv(4096)
                if not chunk:
                    raise OSError("connection closed by broker during connect")
                buf += chunk
            ptype, _, resp = pkt
            if ptype != CONNACK or len(resp) < 2:
                raise OSError(f"expected CONNACK, got packet type {ptype}")
            if resp[1] != 0:
                raise PermissionError(CONNACK_REASONS.get(resp[1], f"broker refused: code {resp[1]}"))
        except BaseException:
            sock.close()
            raise

        sock.setblocking(False)
        self._inbuf = buf  # anything the broker sent right after CONNACK
        with self._lock:
            self._generation += 1
            self._last_error = None
            self._connected_since = int(time.time() * 1000)
            self._connected.set()
            subs = list(self._subs.items())
            self._outbox.clear()
        if subs:
            self._enqueue(self._subscribe_packet(subs))
        if self.on_connect:
            try:
                self.on_connect()
            except Exception as e:
                self.log(f"[mqtt] on_connect error: {e!r}")
        return sock

    def _io_loop(self, sock):
        sel = selectors.DefaultSelector()
        sel.register(sock, selectors.EVENT_READ)
        sel.register(self._wake_r, selectors.EVENT_READ)
        generation = self._generation
        pending_out = b""
        last_tx = time.monotonic()  # keepalive counts what *we* send (MQTT 3.1.1 3.1.2.10)
        ping_sent_at = None
        self._got_pingresp = False
        while True:  # packets that arrived together with CONNACK
            pkt = _take_packet(self._inbuf)
            if pkt is None:
                break
            self._handle_packet(*pkt)
        try:
            while not self._stop.is_set():
                # Move queued packets for this connection into the write buffer.
                with self._lock:
                    while self._outbox:
                        gen, data = self._outbox.popleft()
                        if gen == generation:
                            pending_out += data
                now = time.monotonic()
                if ping_sent_at is None and now - last_tx >= self.keepalive / 2:
                    pending_out += _packet(PINGREQ, 0, b"")
                    ping_sent_at = now
                if ping_sent_at is not None and now - ping_sent_at > self.keepalive:
                    raise OSError("broker stopped answering pings")

                if pending_out:
                    try:
                        n = sock.send(pending_out)
                        pending_out = pending_out[n:]
                        last_tx = time.monotonic()
                    except (BlockingIOError, ssl.SSLWantWriteError, ssl.SSLWantReadError):
                        pass

                events = (selectors.EVENT_READ | selectors.EVENT_WRITE) if pending_out else selectors.EVENT_READ
                sel.modify(sock, events)
                # TLS can hold already-decrypted bytes that select() can't see.
                ready = [] if (self.tls and sock.pending()) else sel.select(timeout=1.0)
                for key, _ in ready:
                    if key.fileobj is self._wake_r:
                        try:
                            while self._wake_r.recv(4096):
                                pass
                        except BlockingIOError:
                            pass
                if self.tls and sock.pending() or any(k.fileobj is sock for k, m in ready if m & selectors.EVENT_READ):
                    self._read_available(sock)
                    if self._got_pingresp:
                        ping_sent_at = None
        finally:
            sel.close()

    def _read_available(self, sock):
        self._got_pingresp = False
        while True:
            try:
                chunk = sock.recv(65536)
            except (BlockingIOError, ssl.SSLWantReadError, ssl.SSLWantWriteError):
                break
            if not chunk:
                raise OSError("connection closed by broker")
            self._inbuf += chunk
            if not (self.tls and sock.pending()):
                break
        while True:
            pkt = _take_packet(self._inbuf)
            if pkt is None:
                return
            self._handle_packet(*pkt)

    def _handle_packet(self, ptype, flags, body):
        if ptype == PUBLISH:
            tlen = struct.unpack("!H", body[:2])[0]
            topic = body[2 : 2 + tlen].decode("utf-8", "replace")
            pos = 2 + tlen
            qos = (flags >> 1) & 0x03
            if qos:
                pid = body[pos : pos + 2]
                pos += 2
                if qos == 1:
                    self._enqueue(_packet(PUBACK, 0, pid))
            if self.on_message:
                try:
                    self.on_message(topic, body[pos:], bool(flags & 0x01))
                except Exception as e:
                    self.log(f"[mqtt] on_message error for {topic}: {e!r}")
        elif ptype == PINGRESP:
            self._got_pingresp = True
        elif ptype == SUBACK:
            if any(code == 0x80 for code in body[2:]):
                self._set_error("broker rejected a subscription (check ACLs)")
        # PUBACK needs no action.


def _take_packet(buf):
    """Pop one complete packet `(type, flags, body)` off the front of `buf`, or None if incomplete."""
    if len(buf) < 2:
        return None
    length, mult, i = 0, 1, 1
    while True:
        if i >= len(buf):
            return None
        b = buf[i]
        length += (b & 0x7F) * mult
        i += 1
        if not b & 0x80:
            break
        mult *= 128
        if i > 4:
            raise OSError("malformed packet from broker (remaining length over 4 bytes)")
    if len(buf) < i + length:
        return None
    first = buf[0]
    body = bytes(buf[i : i + length])
    del buf[: i + length]
    return first >> 4, first & 0x0F, body
