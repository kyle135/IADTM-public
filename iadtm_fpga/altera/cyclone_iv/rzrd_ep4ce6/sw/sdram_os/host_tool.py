#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Host utility for EP4CE6 SDRAM monitor UART protocol.

Protocol commands:
- R + addr32 -> returns data32
- W + addr32 + data32 -> returns 'K'
- J + addr32 -> no response required
- L + addr32 + count32 + words[count] -> returns 'K'
"""

from __future__ import annotations

import argparse
from pathlib import Path

import serial


def w32(port: serial.Serial, value: int) -> None:
    port.write(value.to_bytes(4, "little", signed=False))


def r32(port: serial.Serial) -> int:
    data = port.read(4)
    if len(data) != 4:
        raise RuntimeError("timeout while reading 32-bit response")
    return int.from_bytes(data, "little", signed=False)


def expect_k(port: serial.Serial) -> None:
    x = port.read(1)
    if x != b"K":
        raise RuntimeError(f"expected K, got {x!r}")


def do_read(port: serial.Serial, addr: int) -> None:
    port.write(b"R")
    w32(port, addr)
    value = r32(port)
    print(f"0x{addr:08X} -> 0x{value:08X}")


def do_write(port: serial.Serial, addr: int, data: int) -> None:
    port.write(b"W")
    w32(port, addr)
    w32(port, data)
    expect_k(port)
    print(f"0x{addr:08X} <- 0x{data:08X}")


def do_jump(port: serial.Serial, addr: int) -> None:
    port.write(b"J")
    w32(port, addr)
    print(f"jumped to 0x{addr:08X}")


def do_load(port: serial.Serial, addr: int, words_file: Path) -> None:
    words = []
    for line in words_file.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if ":" in line:
            _, rhs = line.split(":", 1)
            line = rhs.strip()
        words.append(int(line, 16) & 0xFFFFFFFF)

    port.write(b"L")
    w32(port, addr)
    w32(port, len(words))
    for w in words:
        w32(port, w)
    expect_k(port)
    print(f"loaded {len(words)} words to 0x{addr:08X}")


def parse_int(x: str) -> int:
    return int(x, 0)


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="EP4CE6 SDRAM monitor host helper")
    p.add_argument("--port", required=True, help="serial port, e.g. /dev/ttyUSB0")
    p.add_argument("--baud", type=int, default=115200)

    sub = p.add_subparsers(dest="cmd", required=True)

    r = sub.add_parser("read")
    r.add_argument("addr", type=parse_int)

    w = sub.add_parser("write")
    w.add_argument("addr", type=parse_int)
    w.add_argument("data", type=parse_int)

    j = sub.add_parser("jump")
    j.add_argument("addr", type=parse_int)

    l = sub.add_parser("load")
    l.add_argument("addr", type=parse_int)
    l.add_argument("file", type=Path)

    return p.parse_args()


def main() -> None:
    args = parse_args()
    with serial.Serial(args.port, args.baud, timeout=1.0) as port:
        if args.cmd == "read":
            do_read(port, args.addr)
        elif args.cmd == "write":
            do_write(port, args.addr, args.data)
        elif args.cmd == "jump":
            do_jump(port, args.addr)
        elif args.cmd == "load":
            do_load(port, args.addr, args.file)
        else:
            raise RuntimeError(f"unknown cmd {args.cmd}")


if __name__ == "__main__":
    main()
