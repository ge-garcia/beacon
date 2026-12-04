"""Check the actual ambient-light programs with bounded process waits."""

import os
from pathlib import Path
import re
import secrets
import selectors
import socket
import subprocess
import tempfile
import time


TESTS = Path(__file__).resolve().parent
BIN = TESTS.parent / "showcase" / "bin"
DEFAULT_GROUP = "239.255.0.1"
DEFAULT_PORT = 5000
WAIT_SECONDS = 4
MAX_OUTPUT = 65536
READING = re.compile(rb"AmbientLight:\s+([0-9.+Ee-]+) lux")


class Program:
    """Capture bounded output and terminate the process when its scope ends."""

    def __init__(self, name, args=(), stdout=subprocess.PIPE):
        self.name = name
        self.process = subprocess.Popen(
            [str(BIN / name), *map(str, args)],
            stdin=subprocess.DEVNULL,
            stdout=stdout,
            stderr=subprocess.PIPE,
        )
        self.selector = selectors.DefaultSelector()
        self.output = {"stdout": b"", "stderr": b""}
        self.pending = {"stdout": b"", "stderr": b""}
        self.lines = {"stdout": [], "stderr": []}
        for stream in self.output:
            pipe = getattr(self.process, stream)
            if pipe is not None:
                os.set_blocking(pipe.fileno(), False)
                self.selector.register(pipe, selectors.EVENT_READ, stream)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        if self.process.poll() is None:
            self.process.terminate()
        try:
            tail = self.process.communicate(timeout=2)
        except subprocess.TimeoutExpired:
            self.process.kill()
            tail = self.process.communicate(timeout=2)
        finally:
            self.selector.close()
        for stream, data in zip(("stdout", "stderr"), tail):
            if data:
                self.output[stream] += data

    def diagnostic(self):
        return (
            f"{self.name} (exit {self.process.poll()})\n"
            f"stdout: {self.output['stdout']!r}\n"
            f"stderr: {self.output['stderr']!r}"
        )

    def pump(self, timeout):
        for key, _ in self.selector.select(timeout):
            data = os.read(key.fd, MAX_OUTPUT)
            if not data:
                self.selector.unregister(key.fileobj)
                continue
            stream = key.data
            self.output[stream] += data
            if len(self.output[stream]) > MAX_OUTPUT:
                raise AssertionError(f"excessive output: {self.diagnostic()}")
            parts = (self.pending[stream] + data).split(b"\n")
            self.pending[stream] = parts.pop()
            self.lines[stream].extend(parts)

    def assert_running(self):
        self.pump(0)
        assert self.process.poll() is None, self.diagnostic()

    def wait_line(self, stream, predicate):
        deadline = time.monotonic() + WAIT_SECONDS
        while True:
            while self.lines[stream]:
                line = self.lines[stream].pop(0)
                if predicate(line):
                    return line
                raise AssertionError(f"unexpected {stream} line {line!r}: {self.diagnostic()}")
            self.assert_running()
            if self.lines[stream]:
                continue
            remaining = deadline - time.monotonic()
            assert remaining > 0, f"timed out waiting for {stream}: {self.diagnostic()}"
            self.pump(remaining)

    def wait_failure(self):
        deadline = time.monotonic() + WAIT_SECONDS
        while self.process.poll() is None:
            remaining = deadline - time.monotonic()
            assert remaining > 0, f"process did not exit promptly: {self.diagnostic()}"
            self.pump(min(remaining, 0.1))
        self.pump(0)
        assert self.process.returncode > 0, self.diagnostic()
        assert self.output["stderr"], f"missing failure diagnostic: {self.diagnostic()}"
        assert not self.output["stdout"], f"unexpected stdout: {self.diagnostic()}"

    def wait_listening(self, group, port):
        line = self.wait_line(
            "stderr", lambda value: value.startswith(b"ambient_light_subscriber: listening on ")
        )
        assert group.encode() in line, self.diagnostic()
        assert re.search(rb"\b" + str(port).encode() + rb"\b", line), self.diagnostic()

    def wait_lux(self, expected):
        line = self.wait_line("stdout", lambda value: READING.fullmatch(value) is not None)
        assert float(READING.fullmatch(line).group(1)) == expected, self.diagnostic()

    def expect_silence(self, seconds):
        """Observe suppressed readings; this interval is not a readiness delay."""
        deadline = time.monotonic() + seconds
        while True:
            self.assert_running()
            assert not self.lines["stdout"] and not self.pending["stdout"], self.diagnostic()
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return
            self.pump(remaining)


def write_attribute(device, attribute, value):
    """Replace one fixture file without exposing a partial sensor reading."""
    path = device / f"in_illuminance_{attribute}"
    staging = path.with_suffix(".next")
    staging.write_text(value + "\n", encoding="ascii")
    staging.replace(path)


def prepare_device(device):
    for attribute, value in (("raw", "40.5"), ("scale", "2.5"), ("offset", "-0.5")):
        write_attribute(device, attribute, value)


def custom_endpoint():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as port_socket:
        port_socket.bind(("", 0))
        port = port_socket.getsockname()[1]
    return f"239.255.42.{secrets.randbelow(254) + 1}", port


def check_network(device, endpoint=None):
    prepare_device(device)
    group, port = endpoint or (DEFAULT_GROUP, DEFAULT_PORT)
    args = () if endpoint is None else (group, port)
    with Program("ambient_light_subscriber", args) as subscriber:
        subscriber.wait_listening(group, port)
        with Program("ambient_light_sensor", (device, *args)) as sensor:
            subscriber.wait_lux(100.0)
            sensor.assert_running()

            write_attribute(device, "raw", "41.7")
            subscriber.expect_silence(1.2)
            sensor.assert_running()
            write_attribute(device, "raw", "42.1")
            subscriber.wait_lux(104.0)

            # A received reading proves that the sensor's bridge has started.
            if endpoint is None:
                write_attribute(device, "raw", "invalid")
            else:
                (device / "in_illuminance_offset").unlink()
            sensor.wait_failure()
            assert b"ambient_light_sensor:" in sensor.output["stderr"], sensor.diagnostic()
            subscriber.assert_running()
            assert not subscriber.lines["stdout"], subscriber.diagnostic()
            assert not subscriber.pending["stdout"], subscriber.diagnostic()
        assert not sensor.output["stdout"], sensor.diagnostic()
    print(f"  ok    network readings and sensor error cleanup on {group}:{port}")


def check_invalid_cli(device):
    group = DEFAULT_GROUP
    invalid_endpoints = [
        ("",),
        ("127.0.0.1",),
        ("0.0.0.0",),
        ("localhost",),
        ("239.255.0.256",),
        ("ff02::1",),
        (group, ""),
        (group, "0"),
        (group, "-1"),
        (group, "65536"),
        (group, "invalid"),
    ]
    for name, prefix in (
        ("ambient_light_subscriber", ()),
        ("ambient_light_sensor", (device,)),
    ):
        for args in [*invalid_endpoints, (group, "5000", "extra")]:
            with Program(name, (*prefix, *args)) as program:
                program.wait_failure()
    with Program("ambient_light_sensor", ("",)) as program:
        program.wait_failure()
    print("  ok    invalid CLI arguments fail promptly without stdout")


def check_subscriber_error(device):
    prepare_device(device)
    group, port = custom_endpoint()
    # /dev/full makes Flush fail after ingress has delivered a real reading.
    with open("/dev/full", "wb") as full:
        with Program("ambient_light_subscriber", (group, port), stdout=full) as subscriber:
            subscriber.wait_listening(group, port)
            with Program("ambient_light_sensor", (device, group, port)) as sensor:
                subscriber.wait_failure()
                errors = subscriber.output["stderr"].splitlines()
                assert any(
                    line.startswith(b"ambient_light_subscriber:")
                    and b"listening on " not in line
                    for line in errors
                ), subscriber.diagnostic()
                sensor.assert_running()
            assert not sensor.output["stdout"], sensor.diagnostic()
    print("  ok    subscriber output error exits promptly after bridge startup")


def main():
    with tempfile.TemporaryDirectory(prefix="ambient-light-network-", dir=TESTS / "obj") as path:
        device = Path(path)
        check_invalid_cli(device)
        check_network(device)
        check_network(device, custom_endpoint())
        check_subscriber_error(device)
    print("ambient_light_network_tests ok")


if __name__ == "__main__":
    main()
