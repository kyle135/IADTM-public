#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Runs ps7_unpack.elf in QEMU's Zynq as tcl/ps7_program.tcl does on the board, and compares the whole DDR it writes.

  ps7_unpack_check.py QEMU ELF PACKED FILE@ADDRESS [...]
  ps7_unpack_check.py image OUT | host PROGRAM PACKED      the test's own file; the PC's test

Then once more with one bit of PACKED turned over, which it must refuse. QEMU has no caches: that they are written back
at the end only the board can show."""
import os, socket, struct, subprocess, sys, tempfile, time

if sys.argv[1] == "image":      # OUT: 9 MB of everything: zeros, noise, text, tables, long and short repeats, over more than two blocks
    import random
    r = random.Random(1); noise = r.randbytes(900000); text = b" ".join(b"%d squared is %d." % (i, i * i) for i in range(60000)); table = struct.pack("<90000H", *((i * i >> 6) & 65535 for i in range(90000)))
    open(sys.argv[2], "wb").write((bytes(700001) + noise + text + table + b"abc" * 9000 + noise[:300000] + b"\xFF" * 99 + bytes(r.choice(b"ab") for _ in range(200000))) * 2 + text[::-1]); sys.exit()
if sys.argv[1] == "host":       # PROGRAM PACKED: one bit turned over, 200 times; with the check of the whole, and with the blocks' own only
    import random
    data = open(sys.argv[3], "rb").read(); r = random.Random(1); assert subprocess.run(sys.argv[2:4]).returncode == 0
    def damaged(k_i_bit):
        k, i, bit = k_i_bit; b = bytearray(data); b[i] ^= 1 << bit
        with tempfile.NamedTemporaryFile() as f: f.write(b); f.flush(); return subprocess.run([sys.argv[2], f.name] + ["deep"] * (k % 2), capture_output=True).returncode == (1 if k % 2 else 4)
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(6) as pool: found = sum(pool.map(damaged, [(k, r.randrange(20 + 24 * struct.unpack_from("<I", data, 4)[0], len(data)), r.randrange(8)) for k in range(200)]))
    print(f"{'PASS' if found == 200 else 'FAIL'}: {found} of 200 damaged files found out"); sys.exit(found != 200)
qemu, elf, packed, files = sys.argv[1], sys.argv[2], sys.argv[3], [a.rpartition("@")[::2] for a in sys.argv[4:]]
STATE, MAIL = 32, 0x2FFF0

def run(data, want):
    own = struct.unpack_from("<I", data, 8)[0]
    with tempfile.TemporaryDirectory() as d:
        open(d + "/p", "wb").write(data); s = d + "/m"
        q = subprocess.Popen([qemu, "-M", "xilinx-zynq-a9", "-m", "512M", "-display", "none", "-serial", "null", "-monitor", f"unix:{s},server,nowait",
                              "-device", f"loader,file={d}/p,addr={own:#x},force-raw=on", "-device", f"loader,addr={MAIL:#x},data={own:#x},data-len=4", "-device", f"loader,file={elf},cpu-num=0"])
        try:
            for _ in range(100):
                if os.path.exists(s): break
                time.sleep(.05)
            m = socket.socket(socket.AF_UNIX); m.connect(s); m.settimeout(20)
            def ask(c):
                m.sendall(c.encode() + b"\n"); b = b""
                while b.count(b"(qemu) ") < 1: b += m.recv(65536)
                return b
            ask("")
            def memory(at, n): ask(f'pmemsave {at:#x} {n} "{d}/o"'); ask(""); return open(d + "/o", "rb").read()
            begin = time.time()
            while True:
                state, block = struct.unpack("<2I", memory(STATE, 8))
                if state not in (0, 0x57524B53): break
                assert time.time() - begin < 60, "it doesn't end"; time.sleep(.2)
            time.sleep(.2); assert state == want, f"state {state:#x} at block {block}"
            if want == 0x444F4E45:
                for name, at in files: assert memory(int(at, 16), os.path.getsize(name)) == open(name, "rb").read(), name
        finally: q.kill(); q.wait()
    print(f"PASS: {'all is where it belongs' if want == 0x444F4E45 else 'damaged data is refused'} ({time.time() - begin:.1f} s in QEMU)")

data = open(packed, "rb").read(); run(data, 0x444F4E45)
bad = bytearray(data); bad[len(bad) // 2] ^= 4; run(bytes(bad), 0xBAD00002)
