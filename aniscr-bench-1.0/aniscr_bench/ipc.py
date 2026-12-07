"""A bounded, single-client connection to the tool's private mpv socket."""

import json
import socket
import time

from .engine import BenchError


class IPCDisconnected(Exception):
    pass


class IPC:
    def __init__(self, path, child, checkpoint, on_event):
        self.socket = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.checkpoint = checkpoint
        self.on_event = on_event
        self.sequence = 0
        self.buffer = bytearray()
        deadline = time.monotonic() + 10
        try:
            while True:
                checkpoint()
                try:
                    self.socket.settimeout(0.2)
                    self.socket.connect(str(path))
                    break
                except (FileNotFoundError, ConnectionRefusedError, TimeoutError):
                    if child.poll() is not None:
                        raise BenchError("player_exit", f"mpv exited before IPC connection ({child.returncode}).")
                    if time.monotonic() >= deadline:
                        raise BenchError("ipc_timeout", "Timed out connecting to the mpv IPC socket.")
                    time.sleep(0.03)
        except BaseException:
            self.socket.close()
            raise

    def close(self):
        self.socket.close()

    def send(self, commands):
        pending = {}
        messages = []
        for label, command in commands.items():
            self.sequence += 1
            pending[self.sequence] = label
            messages.append(json.dumps({"command": command, "request_id": self.sequence}))
        data = ("\n".join(messages) + "\n").encode()
        try:
            self.socket.settimeout(0.25)
            self.socket.sendall(data)
        except OSError as exc:
            raise IPCDisconnected(str(exc)) from exc
        return pending

    def receive(self, timeout):
        deadline = time.monotonic() + timeout
        while True:
            self.checkpoint()
            line_end = self.buffer.find(b"\n")
            if line_end >= 0:
                line = self.buffer[:line_end]
                del self.buffer[:line_end + 1]
                try:
                    return json.loads(line)
                except (UnicodeError, ValueError) as exc:
                    raise BenchError("ipc_protocol_error", "Invalid JSON returned by mpv IPC.") from exc
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return None
            self.socket.settimeout(remaining)
            try:
                chunk = self.socket.recv(65536)
            except TimeoutError:
                return None
            except OSError as exc:
                raise IPCDisconnected(str(exc)) from exc
            if not chunk:
                raise IPCDisconnected("mpv closed the IPC socket.")
            self.buffer.extend(chunk)
            if len(self.buffer) > 4 * 1024 * 1024:
                raise BenchError("ipc_protocol_error", "mpv IPC message exceeded 4 MiB.")

    def request(self, commands, timeout=2):
        pending = self.send(commands)
        results = {}
        deadline = time.monotonic() + timeout
        while pending and time.monotonic() < deadline:
            message = self.receive(min(0.10, max(0, deadline - time.monotonic())))
            if message is None:
                continue
            if "event" in message:
                self.on_event(message)
            request_id = message.get("request_id")
            if request_id in pending:
                results[pending.pop(request_id)] = message
        if pending:
            raise BenchError("ipc_timeout", f"mpv IPC response timed out for {', '.join(pending.values())}.")
        return results

    def dispatch(self, timeout):
        message = self.receive(timeout)
        if message and "event" in message:
            self.on_event(message)
