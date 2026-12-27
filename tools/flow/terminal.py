"""Byte-transparent UART terminal for the Linux development host."""
from concurrent.futures import ThreadPoolExecutor
import os
from select import select
import sys
import termios
from threading import Event
import tty


def _pyserial():
    try:
        import serial
        from serial.tools import list_ports
    except ImportError as error:
        raise ValueError("Install pyserial for the Python interpreter used by Make") from error
    return serial, list_ports


def devices():
    """List CH340 serial device paths."""
    _, list_ports = _pyserial()
    ch340 = {(0x1A86, 0x7523), (0x1A86, 0x5523)}
    return sorted(port.device for port in list_ports.comports()
                  if (port.vid, port.pid) in ch340)


def _capture_start(port, start, received=None):
    """Drain the serial driver while the launcher owns the host console."""
    done = Event()
    if received is None:
        received = bytearray()

    def capture():
        while not done.is_set():
            received.extend(port.read(port.in_waiting or 1))
        return received

    with ThreadPoolExecutor(max_workers=1) as executor:
        reader = executor.submit(capture)
        try:
            start()
        finally:
            done.set()
        return reader.result()


def _relay(port, console, output):
    while True:
        ready, _, _ = select([port, console], [], [])
        if port in ready:
            output.write(port.read(port.in_waiting or 1))
            output.flush()
        if console in ready:
            keys = os.read(console, 4096)
            data, exit_key, _ = keys.partition(b"\x1d")
            if data:
                port.write(data)
            if exit_key or not keys:
                return


def open_port():
    """Prepare an exclusive serial port with handshake lines disabled."""
    serial, _ = _pyserial()
    name = os.getenv("PORT") or "auto"
    if name == "auto":
        ports = devices()
        if len(ports) != 1:
            found = ", ".join(ports) or "none"
            raise ValueError(f"Expected one CH340 serial port, found {found}. Set PORT explicitly.")
        name = ports[0]

    try:
        baud = int(os.getenv("BAUD") or "115200")
    except ValueError:
        raise ValueError("BAUD must be a positive integer") from None
    if baud <= 0:
        raise ValueError("BAUD must be a positive integer")
    port = serial.Serial(baudrate=baud, timeout=0.05, write_timeout=1, exclusive=True)
    port.port = name
    port.dtr = False
    port.rts = False
    return port


def monitor(start=None):
    """Open PORT and optionally launch an application before taking over the TTY."""
    port = open_port()
    if not sys.stdin.isatty():
        raise ValueError("UART monitor requires an interactive terminal on stdin")
    console = sys.stdin.fileno()
    settings = termios.tcgetattr(console)
    with port:
        print(f"UART {port.port} at {port.baudrate} baud. Ctrl+] exits.", file=sys.stderr, flush=True)
        startup = _capture_start(port, start) if start is not None else b""
        sys.stdout.flush()
        output = sys.stdout.buffer
        try:
            tty.setraw(console, termios.TCSANOW)
            output.write(startup)
            output.flush()
            _relay(port, console, output)
        finally:
            termios.tcsetattr(console, termios.TCSANOW, settings)
