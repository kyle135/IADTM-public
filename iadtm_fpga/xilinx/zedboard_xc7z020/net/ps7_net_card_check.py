#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The start from an SD card in QEMU: AMD's first-stage boot loader, the bitstream, the game and the loader from a BOOT.BIN, then ps7_net.py.

  ps7_net_card_check.py BOOT_DIR BUILD QEMU MTOOLS ARM_CROSS [BITSTREAM [GAME]]

Not covered, as in ../boot: the Zynq's boot ROM, the DDR's own start and the PL (qemu_pcap.c and ps7_net_pl_model.h stand in)."""
import glob, os, random, re, struct, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ps7_net as net, ps7_net_check as check
boot, build, qemu, mtools, cross = sys.argv[1:6]; bit, own = (sys.argv[6:8] + ["", ""])[:2]; sys.path.insert(0, boot)
import zedboard_boot_check as card
LOW = 0x10000000; r = random.Random(5); say = lambda *a: print("PASS:", *a, flush=True)

class Zynq(check.Zynq):
    """As in ps7_net_check.py, but it starts from a card"""
    def __init__(self, fsbl, image, d):
        a, b = check.free_ports(2); self.d, m = d, d + "/m"; self.cable = check.Cable(a, b)
        for f in (m, d + "/uart"):
            if os.path.exists(f): os.remove(f)
        self.q = subprocess.Popen([qemu, "-M", "xilinx-zynq-a9,boot-mode=sd", "-m", "512M", "-display", "none", "-kernel", fsbl, "-drive", f"file={image},if=sd,format=raw", "-serial", "null", "-serial", f"file:{d}/uart",
                                   "-monitor", f"unix:{m},server,nowait", "-net", "nic,model=cadence_gem,netdev=n", "-netdev", f"dgram,id=n,local.type=inet,local.host=127.0.0.1,local.port={a},remote.type=inet,remote.host=127.0.0.1,remote.port={b}"])
        for _ in range(200):
            if os.path.exists(m): break
            time.sleep(.05)
        self.m = check.socket.socket(check.socket.AF_UNIX); self.m.connect(m); self.m.settimeout(60); self.prompt()

def make(*a): subprocess.run(["make", "--no-print-directory", "-C", boot, f"ARM_CROSS={cross}", *a], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

with tempfile.TemporaryDirectory() as d:
    make("qemu_fsbl"); fsbl = os.path.join(boot, "../build/boot/qemu/fsbl.elf"); game = open(own, "rb").read() if own else r.randbytes(5000001); open(d + "/game.bin", "wb").write(game)
    if not bit: bit = d + "/pl.bit"; open(bit, "wb").write(check.made_bit(r, 1011391)[0])
    new, _ = check.made_bit(r, 100000); open(d + "/new.bit", "wb").write(new)
    for wait in (0, 1):
        make("image", f"BIT={bit}", f"OUT={d}/BOOT.BIN", f"APP={build}/model_card{'_wait' * wait}.elf", "IMAGES=" + ("" if wait else f"{d}/game.bin@0x10000000"))
        card.make_card(mtools, d + "/card.img", d + "/BOOT.BIN"); z = Zynq(fsbl, d + "/card.img", d)
        try:
            b = net.Board(z.cable.where, patience=20 + len(game) / 1.5e6, most=48)
            try: h = b.hello()
            except net.Error: print(open(d + "/uart", errors="replace").read()[-1500:], z.ask("info registers")[-900:], z.memory(32, 12).hex()); raise
            uart = open(d + "/uart", errors="replace").read(); assert "SUCCESSFUL_HANDOFF" in uart and "FAIL" not in uart, uart[-600:]
            b.patience = 5; assert h["card"] == wait + 1 and h["unsafe"] == wait and h["kinds"] == net.READ, h
            raw = open(build + "/ps7_net_model.raw", "rb").read(); got = z.memory(0, len(raw)); assert got[:32] == raw[:32] and got[44:0x2000] == raw[44:0x2000] and z.held() == wait
            pl = card.pl_partition(open(d + "/BOOT.BIN", "rb").read()); assert f"words 0x{len(pl) // 4:08X}" in uart
            if wait:
                try: b.run(); raise AssertionError("it let the console start without a game")
                except net.Error as e: assert "incomplete" in str(e)
            else: assert z.memory(LOW, len(game)) == game and b.read(LOW, len(game)) == game; b.run(); assert not z.held()
            other = r.randbytes(3000000); w, _ = net.bitstream(d + "/new.bit"); b.configure(w); b.send(other, LOW); b.run(); assert z.memory(LOW, len(other)) == other and not z.held()
            say("a card without a game: the loader answers, the console waits in reset, and starts with what comes over Ethernet" if wait else
                f"a card with a bitstream of {len(pl)} bytes and a game of {len(game)}: both in place, the console runs, the loader answers, and another bitstream and game come over Ethernet")
        finally: z.end()
