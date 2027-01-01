#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Files from the PC into the ZedBoard's DDR over Ethernet, to ps7_net.elf on its ARM (README.md).

  ps7_net.py hello                        is the loader there, and what has it counted
  ps7_net.py send FILE@ADDRESS [...]      hold the console in reset, write, check by CRC-32, let the console start
  ps7_net.py run                          reset the console and let it start
      --board ADDRESS[:PORT]              192.168.77.2:18258 unless given
      --stay                              with send: leave the console in reset
      --patience SECONDS                  how long to wait for an answer, 5 unless given"""
import argparse, mmap, os, random, select, socket, struct, sys, time, zlib

MAGIC, VERSION, PORT = 0x4C4B5247, 1, 18258
HELLO, BEGIN, DATA, CHECK, RUN, ANSWER = 1, 2, 3, 4, 5, 0x80
GOOD, WORKS, NO_SESSION, BAD_RANGE, NOT_ALL, DAMAGED, NOT_CHECKED = range(7)
SAYS = {NO_SESSION: "the loader was started again, or another PC has begun to send", BAD_RANGE: "an address outside what may be written",
        NOT_ALL: "parts are missing", DAMAGED: "the CRC of what is in the DDR is wrong", NOT_CHECKED: "what is in the DDR is incomplete or damaged, so the console stays in reset"}
ASK_EVERY, LATE = 32, 8             # An answer every so many packets; one is lost if it is missing and was sent this many before one that came

class Error(Exception): pass

class Board:
    def __init__(self, where="192.168.77.2", patience=5.0, most=1 << 20):
        host, _, port = where.partition(":")
        self.s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        for o in (socket.SO_SNDBUF, socket.SO_RCVBUF): self.s.setsockopt(socket.SOL_SOCKET, o, 1 << 20)
        self.s.connect((host, int(port or PORT))); self.where, self.patience, self.most, self.again = where, patience, most, 0     # most: packets on their way at once

    def answer(self, kind, session, wait):
        """The next answer of this kind to this session: (word, rest), or None"""
        end = time.monotonic() + wait
        while True:
            if not select.select((self.s,), (), (), max(end - time.monotonic(), 0))[0]: return None
            try: d = self.s.recv(2048, socket.MSG_DONTWAIT)
            except BlockingIOError: d = b""
            except ConnectionRefusedError: time.sleep(min(.05, wait)); d = b""      # Nothing listens there (yet)
            if len(d) >= 16:
                m, k, n, w = struct.unpack_from("<4I", d)
                if (m, k, n) == (MAGIC, kind | ANSWER, session): return w, d[16:]
            if time.monotonic() > end: return None

    def ask(self, kind, session, more=b""):
        end, wait, n = time.monotonic() + self.patience, .05, 0
        while True:
            try: n += 1; self.s.send(struct.pack("<4I", MAGIC, kind, session, n) + more)       # n: another UDP sum each time (README.md)
            except ConnectionRefusedError: pass
            a = self.answer(kind, session, wait)
            if a: return a
            if time.monotonic() > end: raise Error(f"no answer from {self.where}: is the cable in, and the loader running?")
            wait = min(wait * 2, .5)

    def hello(self):
        _, d = self.ask(HELLO, random.getrandbits(32))
        names = "version window chunk low size state unsafe link frames bad_sum refused no_room rx_lost restarts no_sum".split()
        h = dict(zip(names, struct.unpack_from("<15I", d)))
        if h["version"] != VERSION: raise Error(f"the loader speaks version {h['version']}, this is {VERSION}")
        return h

    def run(self):
        w, _ = self.ask(RUN, random.getrandbits(32))
        if w != GOOD: raise Error(SAYS.get(w, w))

    def send(self, data, at, tries=3):
        """data into the DDR, checked there. The seconds for sending and for the check"""
        h = self.hello(); crc = zlib.crc32(data)
        for left in reversed(range(tries)):
            session, t0 = random.getrandbits(32), time.monotonic()
            w, _ = self.ask(BEGIN, session, struct.pack("<3I", at, len(data), crc))
            if w != GOOD: raise Error(f"{at:#x}, {len(data)} bytes: {SAYS.get(w, w)}")
            self.chunks(data, session, h["chunk"], min(h["window"], self.most)); t1 = time.monotonic()
            while True:
                w, _ = self.ask(CHECK, session)
                if w != WORKS: break
                time.sleep(.005)
            if w == GOOD: return t1 - t0, time.monotonic() - t1
            if w != DAMAGED or not left: raise Error(SAYS.get(w, w))
            print("the CRC is wrong, so once more", file=sys.stderr)

    def chunks(self, data, session, size, window):
        with memoryview(data) as view: self.chunks_of(view, session, size, window)

    def chunks_of(self, view, session, size, window):
        total = (len(view) + size - 1) // size
        out, lost = {}, []              # Sent but not answered for: chunk -> the packet's number, in the order sent
        base = new = number = 0; heard = time.monotonic(); asked = False; head = struct.Struct("<5I").pack
        while base < total:
            # As many as the loader has room for
            while len(out) < window and (lost or (new < total and new < base + window)):
                if lost: k = lost.pop(); self.again += 1
                else: k = new; new += 1
                number += 1
                ask = number % ASK_EVERY == 0 or len(out) + 1 >= window or not (lost or (new < total and new < base + window))
                self.packet(head(MAGIC, DATA, session, number, k | ask << 31), view[k * size:(k + 1) * size]); out[k] = number
                if ask: break
            # What has come: without waiting while there is more to send
            room = len(out) < window and (lost or (new < total and new < base + window))
            a = self.answer(DATA, session, 0 if room else .02)
            if a is None:
                if room: continue
                if time.monotonic() - heard > self.patience: raise Error("the board doesn't answer any more")
                if out: k = min(out); del out[k]; lost.append(k)          # The oldest again, which asks
                continue
            heard = time.monotonic(); came, d = a; result, base = struct.unpack_from("<2I", d); there = int.from_bytes(d[8:], "little")
            if result != GOOD: raise Error(SAYS.get(result, result))
            gone = [k for k in out if k < base or there >> (k - base) & 1]
            for k in gone: del out[k]
            late = [k for k, n in out.items() if n < came - LATE]
            for k in late: del out[k]
            lost = sorted({k for k in lost if k >= base and not there >> (k - base) & 1} | set(late), reverse=True)

    def packet(self, head, data):
        try: self.s.sendmsg((head, data))               # Waits while the PC's own buffer is full
        except ConnectionRefusedError: pass             # Counts as lost

def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("hello", "send", "run")); p.add_argument("files", nargs="*", metavar="FILE@ADDRESS")
    p.add_argument("--board", default="192.168.77.2"); p.add_argument("--stay", action="store_true"); p.add_argument("--patience", type=float, default=5); a = p.parse_args()
    if (a.what == "send") != bool(a.files): p.error("send takes files, the others none")
    try:
        b = Board(a.board, a.patience)
        if a.what == "hello":
            h = b.hello(); print(f"the loader at {a.board}: link {h['link']} Mbit/s, {h['frames']} frames, {h['bad_sum']} damaged, {h['no_sum']} without a sum, {h['rx_lost']} lost for want of room, "
                                 f"{h['refused']} refused; it writes {h['low']:08X}h to {h['low'] + h['size'] - 1:08X}h" + ("; what is there is incomplete" if h["unsafe"] else ""))
        files = []
        for f in a.files:
            name, _, at = f.rpartition("@")
            try: files.append((name, int(at, 16), os.path.getsize(name)))
            except (ValueError, OSError) as e: raise Error(f"{f}: {e}")
            if not files[-1][2]: raise Error(f"{name} is empty")
        for name, at, size in files:
            with open(name, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m:
                before = b.again; sent, checked = b.send(m, at)
                print(f"{name}: {size} bytes to {at:08X}h in {sent:.2f} s ({size / sent / 1e6:.0f} MB/s), CRC right after {checked:.2f} s, {b.again - before} packets sent again")
        if a.what == "run" or (files and not a.stay): b.run(); print("the console starts")
    except Error as e: sys.exit(f"ps7_net: {e}")

if __name__ == "__main__": main()
