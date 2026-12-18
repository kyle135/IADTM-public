#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Talk to the bring-up image's mips32_1x1 through the mailbox (BAR0 0x3000).

    gx75_cpu.py status                 decode the CPU-written mailbox words
    gx75_cpu.py reset                  pulse the CPU reset (BAR0 0x2038)
    gx75_cpu.py hold | run             hold the CPU in reset / let it run
    gx75_cpu.py test <off> <bytes>     firmware DDR2 test in the low 128 MiB window
    gx75_cpu.py load <file.bin> [off]  put a program-RAM image into DDR2 (default
                                       offset 0x0100_0000) and have the loader run it

The layout matches sw/fw/src/gx75.h.
"""
import os, struct, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gx75_pcie import open_bar0, rd, wr  # noqa: E402

MBOX, CPU_CTL = 0x3000, 0x2038
PAGE_REG = (1 << 28) - 8       # BAR2's top word: the BAR2 page register
MB_MAGIC, MB_VERSION, MB_HEARTBEAT, MB_STATE = 0, 1, 2, 3
MB_TEST_ERRORS, MB_TEST_ADDR, MB_TEST_GOT, MB_TEST_WORDS, MB_ACK, MB_APP = 4, 5, 6, 7, 8, 16
MB_CAL, MB_CAL_SLOTS, MB_CAL_START = 9, 10, 11
MB_CMD_SEQ, MB_CMD, MB_ARG0, MB_ARG1, MB_ARG2 = 32, 33, 34, 35, 36
CMD_TEST, CMD_LOAD_GO = 1, 2
STATES = {0: 'none', 1: 'boot', 2: 'DDR2 test', 3: 'idle (loader)', 4: 'loading', 5: 'running program'}
DDR2_LO = 0x0800_0000          # CPU physical base of the low DDR2 window = DDR2 offset 0

m = open_bar0()


def mb(n):
    return rd(m, MBOX + 8 * n) & 0xFFFFFFFF


def mb_set(n, v):
    wr(m, MBOX + 8 * n, v & 0xFFFFFFFF)


def status():
    magic = mb(MB_MAGIC)
    print(f"cpu_run={rd(m, CPU_CTL) & 1}  magic {magic:08x} "
          f"({'firmware running' if magic == 0x47583735 else 'no firmware signature'})  "
          f"version {mb(MB_VERSION):08x}")
    hb0 = mb(MB_HEARTBEAT)
    time.sleep(0.1)
    hb1 = mb(MB_HEARTBEAT)
    print(f"  state {STATES.get(mb(MB_STATE), mb(MB_STATE))}  heartbeat {hb1} "
          f"(+{(hb1 - hb0) & 0xFFFFFFFF} in 0.1 s)  ack {mb(MB_ACK)} / seq {mb(MB_CMD_SEQ)}")
    cal = mb(MB_CAL)
    if not cal >> 16 & 1:
        print('  DDR2 calibration: not run (firmware before 1.1)')
    elif cal >> 17 & 1:
        print('  DDR2 calibration: FAILED, built-in setting in use (phase 46, slot 6)')
    else:
        print(f"  DDR2 calibration: phase {cal & 63}, window {cal >> 8 & 127} steps from phase "
              f"{mb(MB_CAL_START)}, slots {mb(MB_CAL_SLOTS):08x}")
    print(f"  DDR2 test: {mb(MB_TEST_WORDS)} words, {mb(MB_TEST_ERRORS)} errors"
          + (f", first at {mb(MB_TEST_ADDR):08x} read {mb(MB_TEST_GOT):08x}" if mb(MB_TEST_ERRORS) else ''))
    print('  app words 16-31: ' + ' '.join(f'{mb(MB_APP + i):08x}' for i in range(16)))


def command(cmd, a0=0, a1=0, a2=0, wait=True, timeout=10.0):
    seq = (mb(MB_CMD_SEQ) + 1) & 0xFFFFFFFF
    mb_set(MB_CMD, cmd)
    mb_set(MB_ARG0, a0)
    mb_set(MB_ARG1, a1)
    mb_set(MB_ARG2, a2)
    mb_set(MB_CMD_SEQ, seq)                     # last: the firmware polls this word
    if not wait:
        return
    t = time.time()
    while mb(MB_ACK) != seq:
        if time.time() - t > timeout:
            sys.exit(f'firmware did not acknowledge command {cmd} (state '
                     f'{STATES.get(mb(MB_STATE), mb(MB_STATE))})')
        time.sleep(0.01)


def load(path, off=0x0100_0000):
    img = open(path, 'rb').read()
    img += b'\0' * (-len(img) % 8)
    import mmap
    from gx75_pcie import DEV
    fd = os.open(f'{DEV}/resource2', os.O_RDWR | os.O_SYNC)
    w = mmap.mmap(fd, os.fstat(fd).st_size, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)
    base = off & 0x0FFFFFFF
    if base + len(img) > PAGE_REG:
        sys.exit('image must end before the page register (the top 8 bytes of each page)')
    words = struct.unpack(f'<{len(img) // 8}Q', img)
    mv = memoryview(w).cast('Q')
    mv[PAGE_REG // 8] = off >> 28               # page change, ordered with the data
    mv[base // 8:base // 8 + len(words)] = memoryview(img).cast('Q')
    back = mv[base // 8:base // 8 + len(words)].tolist()
    if list(words) != back:
        sys.exit('image did not read back from DDR2')
    print(f'{path}: {len(img)} bytes at DDR2 offset {off:#x} (CPU physical {DDR2_LO + off:#x})')
    command(CMD_LOAD_GO, off, len(img), 0x8000_0000)
    print('loader acknowledged; program started at 0x80000000')


def main():
    c = sys.argv[1] if len(sys.argv) > 1 else 'status'
    if c == 'status':
        status()
    elif c == 'reset':
        wr(m, CPU_CTL, 0)
        time.sleep(0.01)
        wr(m, CPU_CTL, 1)
        time.sleep(0.2)
        status()
    elif c == 'hold':
        wr(m, CPU_CTL, 0)
    elif c == 'run':
        wr(m, CPU_CTL, 1)
    elif c == 'test':
        command(CMD_TEST, int(sys.argv[2], 0), int(sys.argv[3], 0), timeout=120)
        status()
    elif c == 'load':
        load(sys.argv[2], int(sys.argv[3], 0) if len(sys.argv) > 3 else 0x0100_0000)
        time.sleep(0.5)
        status()
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
