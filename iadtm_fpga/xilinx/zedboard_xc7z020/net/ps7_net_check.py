#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""ps7_net.elf in QEMU's Zynq, with ps7_net.py at the other end and a cable between them that is made here.

  ps7_net_check.py QEMU ELF [FILE [BITSTREAM]]        FILE: this one too, as a whole, over the good cable. ELF has the model of the PL's port

The cable turns the PC tool's packets into Ethernet frames for QEMU's port and back. It can lose, double, delay and damage
them, in both directions. What the DDR holds afterwards is read through QEMU's monitor and compared. QEMU has no caches and no real
PHY: those only the board can show. Its socket holds about 100 packets and drops the rest, so most runs have 48 on their way at once."""
import mmap, os, random, select, socket, struct, subprocess, sys, tempfile, threading, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ps7_net as net

PC_MAC, BOARD_MAC, PC, BOARD = b"\x02PC\0\0\1", b"\x02GRK"[:1] + b"\x47\x52\x4B\0\2", bytes((192, 168, 77, 1)), bytes((192, 168, 77, 2))

def total(b):
    b = bytes(b) + b"\0" * (len(b) & 1); s = sum(struct.unpack(f">{len(b) // 2}H", b))
    while s >> 16: s = (s & 65535) + (s >> 16)
    return s
def ip(protocol, body, to=BOARD, more=0):
    h = struct.pack(">BBHHHBBH4s4s", 0x45, 0, 20 + len(body), 1, more, 64, protocol, 0, PC, to); h = h[:10] + struct.pack(">H", ~total(h) & 65535) + h[12:]
    return BOARD_MAC + PC_MAC + b"\x08\0" + h + body
def udp(body, port=net.PORT, mine=4000, **k):
    h = struct.pack(">4H", mine, port, 8 + len(body), 0); s = ~total(PC + BOARD + struct.pack(">2H", 17, 8 + len(body)) + h + body) & 65535
    return ip(17, h[:6] + struct.pack(">H", s or 65535) + body, **k)
def udp_open(f):
    """What a good UDP frame from the board holds; None if it is anything else"""
    if f[:6] != PC_MAC or f[12:14] != b"\x08\0" or f[23] != 17: return None
    n = struct.unpack_from(">H", f, 16)[0]; f = f[:14 + n]
    if total(f[14:34]) != 65535 or total(f[26:34] + struct.pack(">2H", 17, n - 20) + f[34:]) != 65535: return None
    assert f[26:34] == BOARD + PC and f[34:36] == struct.pack(">H", net.PORT); return struct.unpack_from(">H", f, 36)[0], f[42:]

class Cable(threading.Thread):
    """To QEMU it is a UDP socket that carries frames; to the PC tool it is the board"""
    def __init__(self, to_qemu, from_qemu):
        super().__init__(daemon=True); self.q = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); self.q.bind(("127.0.0.1", from_qemu)); self.to = ("127.0.0.1", to_qemu)
        self.p = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); self.p.bind(("127.0.0.1", 0)); self.where = "127.0.0.1:%d" % self.p.getsockname()[1]
        for s in (self.q, self.p): s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1 << 21)
        self.bad, self.r, self.seen, self.raw, self.late, self.cut, self.blank, self.met = 0.0, random.Random(1), dict(lost=0, doubled=0, delayed=0, damaged=0), [], [], False, None, set(); self.start()
    def faults(self, f, go):
        x = self.r.random() / self.bad if self.bad else 9
        if self.cut: return
        if x < .25: self.seen["lost"] += 1
        elif x < .5: self.seen["doubled"] += 1; go(f); go(f)
        elif x < .75: self.seen["delayed"] += 1; self.late.append((time.monotonic() + self.r.random() * .01, f, go))
        elif x < 1:
            b = bytearray(f); i = self.r.randrange(14, len(b)); b[i] ^= 1 << self.r.randrange(8); self.seen["damaged"] += 1; go(bytes(b))
        else: go(f)
    def up(self, f): self.q.sendto(f, self.to)
    def down(self, f):
        u = udp_open(f)
        if u and u[0] != 4000: self.p.sendto(u[1], ("127.0.0.1", u[0]))
        elif f[:6] == PC_MAC and len(self.raw) < 1000: self.raw.append(f)
    def run(self):
        while True:
            for s in select.select((self.q, self.p), (), (), .002)[0]:
                for _ in range(64):
                    try: d, a = s.recvfrom(2048, socket.MSG_DONTWAIT)
                    except BlockingIOError: break
                    if s is self.q: self.faults(d, self.down)
                    else:
                        f = udp(d, mine=a[1])
                        if self.blank is not None and (d in self.blank or d[4:12] not in self.met): self.met.add(d[4:12]); self.blank.add(d); f = f[:40] + b"\0\0" + f[42:]
                        self.faults(f, self.up)
            t = time.monotonic(); due = [l for l in self.late if l[0] <= t]; self.late = [l for l in self.late if l[0] > t]
            for _, f, go in due: go(f)
    def exchange(self, f, wait=.3):
        """A frame as it is, and what the board answers to it"""
        self.raw.clear(); self.up(f); end = time.monotonic() + wait
        while not self.raw and time.monotonic() < end: time.sleep(.002)
        return self.raw[0] if self.raw else None

def free_ports(n):
    s = [socket.socket(socket.AF_INET, socket.SOCK_DGRAM) for _ in range(n)]
    for x in s: x.bind(("127.0.0.1", 0))
    return [x.getsockname()[1] for x in s]

class Zynq:
    def __init__(self, qemu, elf, d):
        a, b = free_ports(2); self.d, m = d, d + "/m"; self.cable = Cable(a, b)
        self.q = subprocess.Popen([qemu, "-M", "xilinx-zynq-a9", "-m", "512M", "-display", "none", "-serial", "null", "-monitor", f"unix:{m},server,nowait", "-device", f"loader,file={elf},cpu-num=0",
                                   "-net", "nic,model=cadence_gem,netdev=n", "-netdev", f"dgram,id=n,local.type=inet,local.host=127.0.0.1,local.port={a},remote.type=inet,remote.host=127.0.0.1,remote.port={b}"])
        for _ in range(200):
            if os.path.exists(m): break
            time.sleep(.05)
        self.m = socket.socket(socket.AF_UNIX); self.m.connect(m); self.m.settimeout(30); self.prompt()
    def prompt(self):
        b = b""
        while not b.endswith(b"(qemu) "): b += self.m.recv(65536)
        return b.decode(errors="replace")
    def ask(self, c): self.m.sendall(c.encode() + b"\n"); return self.prompt()
    def memory(self, at, n): self.ask(f'pmemsave {at:#x} {n} "{self.d}/o"'); return open(self.d + "/o", "rb").read()
    def held(self): return int(self.ask("xp /1wx 0xf8000240").rpartition(": ")[2].split()[0], 16) & 1
    def end(self): self.q.kill(); self.q.wait()

def refused(board, *a):
    try: board.send(*a)
    except net.Error as e: return str(e)
    raise AssertionError("taken, but it should have been refused")

def made_bit(r, words, part=b"7z020clg484", idcode=0x03727093, end=13):
    """A .bit file as Vivado writes it, as far as anybody here looks"""
    w = [0xFFFFFFFF] * 8 + [0xAA995566, 0x20000000, 0x30018001, idcode] + [r.getrandbits(31) for _ in range(words - 14)] + [0x30008001, end]; d = struct.pack(f">{words}I", *w)
    field = lambda k, s: k + struct.pack(">H", len(s) + 1) + s + b"\0"
    return bytes.fromhex("00090ff00ff00ff00ff0000001") + field(b"a", b"made_up;Version=1") + field(b"b", part) + field(b"c", b"2027/01/01") + field(b"d", b"00:00:00") + b"e" + struct.pack(">I", len(d)) + d, d

def pl_checks(z, board, file, say):
    c, r = z.cable, random.Random(3); tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ps7_net.py"); name = z.d + "/a.bit"; LOW = 0x10000000
    seen = lambda: struct.unpack("<4I", z.memory(0x300000, 16)); shifters = lambda: int(z.ask("xp /1wx 0xf8000900").rpartition(": ")[2].split()[0], 16)
    def send(d, *more):
        with open(name, "wb") as f: f.write(d)
        p = subprocess.run([sys.executable, tool, "--board", c.where, "send", *more, name], capture_output=True, text=True); return p.returncode, p.stdout + p.stderr
    game = r.randbytes(3000000); board.send(game, LOW); board.run(); before = seen(); assert not z.held()
    d, words = made_bit(r, 1000000)
    for what, bad in {"not one": b"x" * 100, "cut short": d[:-4], "cut in its head": d[:30], "for another part": made_bit(r, 99, b"7z010clg400")[0], "with another part's number": made_bit(r, 99, idcode=0x13722093)[0]}.items():
        code, out = send(bad); assert code and "ps7_net:" in out and "Traceback" not in out, (what, out)
        assert seen() == before and not z.held(), what
    for at, n in ((0x400004, 64), (0x400000, 6), (0x400000, 0x800004), (0x3FFFE0, 64), (0xC00000, 64)): refused(board, bytes(n), at)
    assert not z.held(); say("five kinds of wrong bitstreams and five wrong places are refused, and the console goes on")
    for bad in (0, .1):
        c.bad = bad; before = seen(); code, out = send(d); c.bad = 0; s = seen(); assert not code and "made_up" in out, out
        assert s[0] == before[0] + 1 and s[1] == before[1] and s[2] == len(words) // 4 and s[3] == net.zlib.crc32(b"".join(words[i:i + 4][::-1] for i in range(0, len(words), 4))), s
        assert not z.held() and shifters() == 15 and z.memory(LOW, len(game)) == game
        say(f"a bitstream of {len(words)} bytes, {bad:.0%} of the packets hit: word for word in the PL's port, the console starts with the game that was there")
    code, out = send(d, "--stay"); assert not code and z.held() and shifters() == 15; board.run(); assert not z.held()
    code, out = send(made_bit(r, 5000, end=7)[0]); assert code and "didn't take" in out and z.held() and shifters() == 10, out
    try: board.run(); raise AssertionError("it let the console start without a bitstream")
    except net.Error as e: assert "empty" in str(e)
    board.send(game, LOW); assert z.held(); code, out = send(d); assert not code and not z.held() and shifters() == 15, out
    say("one that the PL doesn't take keeps the console in reset until a good one comes")
    c.cut = True; t = threading.Timer(.7, lambda: setattr(c, "cut", False)); t.start(); code, out = send(d); assert not code, out
    if file:
        before = seen(); out = subprocess.run([sys.executable, tool, "--board", c.where, "send", file], capture_output=True, text=True, check=True).stdout; assert seen()[0] == before[0] + 1; say(out.splitlines()[0])

def read_checks(z, board, say):
    c, r = z.cable, random.Random(4); LOW, ALL = 0x10000000, 1 << 28; tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ps7_net.py"); name = z.d + "/r"
    want = r.randbytes(3000000); board.send(want, LOW + 0x5000000); board.send(want[:4096], LOW + ALL - 4096); board.run()
    for at, n in ((0, 1), (0, 4), (3, 2), (1, 1408), (4, 1408), (0, 1409), (7, 99999), (0, 3000000)): assert board.read(LOW + 0x5000000 + at, n) == want[at:at + n], (at, n)
    assert board.read(LOW + ALL - 4096, 4096) == want[:4096]
    for bad in (.05, .3): c.bad = bad; board.patience = 20; again = board.again; assert board.read(LOW + 0x5000000, 1000000) == want[:1000000]; c.bad = 0; assert board.again > again
    board.patience = 5
    for at, n in ((LOW - 4, 4), (LOW + ALL - 4, 8), (0, 32), (0x400000, 32), (LOW, 0), (LOW, ALL + 4)):
        try: board.read(at, n); raise AssertionError("read outside Greek's memory")
        except net.Error: pass
    for at, n in ((LOW - 4, 4), (LOW + 2, 4), (LOW, 6), (LOW, 0), (LOW, 1412), (LOW + ALL - 4, 8), (0xFFFF0000, 64), (0, 64)):
        board.packet(struct.pack("<4I", net.MAGIC, net.READ, 9, at & 0xFFFF), struct.pack("<2I", at, n)); a = board.answer(net.READ, 9, 1); assert a and a[1] == struct.pack("<2I", net.BAD_RANGE, at), hex(at)
    p = subprocess.run([sys.executable, tool, "--board", c.where, "read", f"{name}1@15000000+5001", f"{name}2@1FFFF000+0x1000"], capture_output=True, text=True); assert not p.returncode, p.stderr
    assert open(name + "1", "rb").read() == want[:5001] and open(name + "2", "rb").read() == want[:4096]
    for a in ("x@15000000", "x@zz+4", "@15000000+4", f"{name}3@0+64"): p = subprocess.run([sys.executable, tool, "--board", c.where, "read", a], capture_output=True, text=True); assert p.returncode and "Traceback" not in p.stderr and "ps7_net:" in p.stderr, a
    assert not os.path.exists(name + "3") and not z.held()
    w, _ = board.ask(net.BEGIN, 1, struct.pack("<3I", LOW, 5000, 0)); assert w == net.GOOD and z.held() and board.read(LOW + 0x5000000, 5000) == want[:5000]; board.send(want[:100], LOW); board.run()
    say("reads of 1 byte to 3 MB, also over a bad cable and while a file is on its way; eight kinds of wrong ones are refused; the console goes on")

def checks(z, file, bit=None):
    c, r = z.cable, random.Random(2); board = net.Board(c.where, most=48); LOW, ALL = 0x10000000, 1 << 28; say = lambda *a: print("PASS:", *a, flush=True)
    h = board.hello(); assert h["link"] and h["low"] == LOW and h["size"] == ALL, h

    arp = b"\xFF" * 6 + PC_MAC + bytes.fromhex("08060001080006040001") + PC_MAC + PC + bytes(6)
    a = c.exchange(arp + BOARD); assert a and a[6:12] == BOARD_MAC and a[20:42] == b"\0\2" + BOARD_MAC + BOARD + PC_MAC + PC
    assert c.exchange(arp + bytes((192, 168, 77, 3)), .1) is None
    for n in (0, 1, 31, 56, 1471, 1472):
        body = b"\x12\x34\0\1" + r.randbytes(n); q = b"\x08\0" + struct.pack(">H", ~total(b"\x08\0\0\0" + body) & 65535) + body; a = c.exchange(ip(1, q))
        assert a and a[34:36] == b"\0\0" and total(a[34:42 + n]) == 65535 and a[38:42 + n] == body, n
    say("it answers ARP and pings of 0 to 1,472 bytes")

    hello = struct.pack("<4I", net.MAGIC, net.HELLO, 7, 0); assert c.exchange(udp(hello))
    wrong = {"another port": udp(hello, port=99), "another board": udp(hello, to=bytes((192, 168, 77, 9))), "a fragment": udp(hello, more=0x2000), "another protocol": udp(b"\0" * 16), "cut short": udp(hello)[:50],
             "no sum": ip(17, struct.pack(">4H", 4000, net.PORT, 24, 0) + hello), "a longer UDP length": ip(17, struct.pack(">4H", 4000, net.PORT, 900, 1) + hello), "an empty frame": bytes(60),
             "a wrong IP sum": udp(hello)[:22] + b"\x3F" + udp(hello)[23:]}
    for name, f in wrong.items(): assert c.exchange(f, .1) is None, name
    assert c.exchange(udp(hello)); say(f"{len(wrong)} kinds of wrong frames go unanswered")

    c.blank = set(); n = board.hello()["no_sum"]; board.run(); board.send(bytes(5000), LOW); board.run(); gone = len(c.blank); c.blank = None; assert gone and board.hello()["no_sum"] >= n + gone - 1
    say(f"{gone} packets whose sum is lost, and would be again if they were sent as they were: the next try gets through")

    board.run(); assert not z.held()
    for at, n in ((0, 32), (LOW - 32, 64), (LOW + 1, 32), (LOW + 4, 32), (LOW + ALL - 32, 33), (LOW + ALL, 32), (0xFFFFFFE0, 64), (LOW, ALL + 1)): refused(board, bytes(n), at)
    assert not z.held(); say("addresses outside Greek's 256 MB are refused, and the console goes on")

    want = {}
    def put(data, at): board.send(data, at); want[at] = data
    def compare():
        for at, d in want.items(): assert z.memory(at, len(d)) == d, hex(at)
    low = z.memory(0x100000, 1 << 20)
    for i, n in enumerate((1, 31, 1407, 1408, 1409, 1408 * 384, 1408 * 385 + 5, 3000001)): put(r.randbytes(n), LOW + i * 0x2000000)
    put(r.randbytes(99), LOW + ALL - 128); assert z.held(); compare(); board.run(); assert not z.held()
    assert z.memory(0x100000, 1 << 20) == low; say("9 files of 1 to 3,000,001 bytes, byte for byte; the console in reset until told to start")

    class Liar(bytes): pass
    real = net.zlib.crc32; net.zlib.crc32 = lambda d: real(d) ^ 1
    try: assert "CRC" in refused(board, r.randbytes(5000), LOW, 1)
    finally: net.zlib.crc32 = real
    try: board.run(); raise AssertionError("it let the console start on a damaged file")
    except net.Error: pass
    assert z.held(); put(r.randbytes(5000), LOW); board.run(); assert not z.held(); say("a file with the wrong CRC keeps the console in reset until a good one comes")

    other = net.Board(c.where); w, _ = board.ask(net.BEGIN, 1, struct.pack("<3I", LOW, 5000, 0)); assert w == net.GOOD; w, _ = board.ask(net.CHECK, 1); assert w == net.NOT_ALL; other.send(r.randbytes(100), LOW + 0x3000000)
    m = mmap.mmap(-1, 5000)
    try: board.chunks(m, 1, 1408, 384); raise AssertionError("two at once")
    except net.Error as e: assert "another PC" in str(e); m.close()
    say("a second PC that begins takes over, and the first is told")

    pl_checks(z, board, bit, say); read_checks(z, board, say)

    for bad in (.02, .1, .4):
        c.bad, c.seen, again = bad, dict.fromkeys(c.seen, 0), board.again; data = r.randbytes(4000003 if bad < .3 else 1000003); t = time.monotonic()
        board.patience = 20; put(data, LOW + 0x1000000); compare_one = z.memory(LOW + 0x1000000, len(data)) == data; t = time.monotonic() - t; c.bad = 0; assert compare_one
        say(f"{bad:.0%} of all packets hit ({', '.join(f'{v} {k}' for k, v in c.seen.items())}): {len(data)} bytes right in {t:.1f} s, {board.again - again} sent again")
    z.cable.late.clear()

    def pull(): time.sleep(.05); c.cut = True; time.sleep(5); c.cut = False
    t = threading.Thread(target=pull); t.start(); data = r.randbytes(20000000); put(data, LOW + 0x2000000); t.join(); assert z.memory(LOW + 0x2000000, len(data)) == data
    n = board.hello()["restarts"]; assert n; say(f"the cable out for 5 s in the middle of 20 MB: it goes on, after {n} new start(s) of the receiver")
    board.patience = .5; c.cut = True
    try: board.hello(); raise AssertionError("an answer without a cable")
    except net.Error: pass
    c.cut = False; board.patience = 5; board.run()

    data = open(file, "rb").read() if file else r.randbytes(1 << 26); before, at = board.again, LOW if file else LOW + ALL - (1 << 26)
    sent, checked = board.send(data, at); assert z.memory(at, len(data)) == data
    say(f"{file or 'the last 64 MB'}: {len(data)} bytes in {sent:.1f} s, the check {checked:.1f} s, {board.again - before} sent again (QEMU's speed, not the board's)")
    board.most = 384; before = board.again; board.send(data, LOW); assert z.memory(LOW, len(data)) == data; say(f"again with up to 384 packets on their way: right, {board.again - before} sent again")
    h = board.hello(); state = struct.unpack("<I", z.memory(32, 4))[0]; assert state == 0x57524B53, hex(state); print("      the loader has counted:", ", ".join(f"{k} {h[k]}" for k in ("frames", "bad_sum", "refused", "no_room", "rx_lost", "restarts")))

if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as d:
        z = Zynq(sys.argv[1], sys.argv[2], d)
        try: checks(z, *(a or None for a in sys.argv[3:5]))
        finally: z.end()
