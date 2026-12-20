#!/usr/bin/env python3
"""Read G2 charging case diagnostics on macOS."""
import fcntl
import os
import plistlib
import re
import select
import struct
import subprocess
import termios as tty
import time


def case_port():
    tree = plistlib.loads(subprocess.check_output(["ioreg", "-a", "-l", "-r", "-c", "IOUSBHostDevice"]))
    def ports(node):
        if "IOCalloutDevice" in node:
            yield node["IOCalloutDevice"]
        for child in node.get("IORegistryEntryChildren", []):
            yield from ports(child)
    matches = {port for dev in tree
               if (dev.get("idVendor"), dev.get("idProduct")) == (0x1a86, 0x7523)
               for port in ports(dev)}
    if len(matches) != 1:
        raise SystemExit("Connect one G2 case and disconnect other CH340 adapters.")
    return matches.pop()


def listen(fd, seconds):
    end = time.monotonic() + seconds
    data = bytearray()
    while time.monotonic() < end:
        if select.select([fd], [], [], 0.1)[0]:
            block = os.read(fd, 8192)
            if not block:
                break
            data.extend(block)
    return data.decode("ascii", errors="replace")


def read_case():
    fd = os.open(case_port(), os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    try:
        old = tty.tcgetattr(fd)
        try:
            mode = tty.tcgetattr(fd)
            mode[0] = mode[1] = mode[3] = 0
            mode[2] = tty.CS8 | tty.CREAD | tty.CLOCAL
            mode[4] = mode[5] = tty.B115200
            tty.tcsetattr(fd, tty.TCSANOW, mode)
            # macOS IOSSIOSPEED, followed by normal application mode.
            fcntl.ioctl(fd, 0x80045402, struct.pack("I", 1000000))
            fcntl.ioctl(fd, tty.TIOCMBIS, struct.pack("I", tty.TIOCM_DTR))
            fcntl.ioctl(fd, tty.TIOCMBIC, struct.pack("I", tty.TIOCM_RTS))
            data = listen(fd, 2.6)
            if "B200 " not in data:
                raise SystemExit("No B200 case signature. No query sent.")
            os.write(fd, b"DEA3\n")
            return data + listen(fd, 1.5)
        finally:
            tty.tcsetattr(fd, tty.TCSANOW, old)
    finally:
        os.close(fd)


def report(data):
    case = re.findall(r"B200 vol:\d+ pct:(\d+).*?usb:([01]).*?GLS_L:([01]), GLS_R:([01])", data)
    if not case:
        raise SystemExit("Missing case status. Check the cable and retry.")
    pct, usb, left, right = case[-1]
    print("Case  " + pct + "%   USB power " + ("connected" if usb == "1" else "absent"))
    for side, label, seated in [("L", "Left", left), ("R", "Right", right)]:
        rows = re.findall(side + r" charging:([01]), done:([01]), vol:\d+mv, bat:(\d+),", data)
        if seated == "0":
            status = "not seated"
        elif not rows or int(rows[-1][2]) > 100:
            status = "battery unavailable"
        else:
            charging, done, level = rows[-1]
            state = "complete" if done == "1" else "charging" if charging == "1" else "not charging"
            status = level + "%   " + state
        print(f"{label:5} {status}")


if __name__ == "__main__":
    report(read_case())
