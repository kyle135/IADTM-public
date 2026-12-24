#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""PCIe transmitter analog settings of the bring-up image (BAR0 0x2040, HW-030).

    gx75_gxb.py show                      requested and applied VOD / pre-emphasis
    gx75_gxb.py read                      read the four lanes' settings back
    gx75_gxb.py set <vod> <preemp>        apply to all four lanes (VOD 0-7, pre-emphasis 0-31)
    gx75_gxb.py load [secs]               run the HW-030 trigger (host BAR0 reads during the
                                          CPU DDR2 test) and report the card's AER status
    gx75_gxb.py sweep [vods] [preemps] [windows] [secs]
                                          for each setting, count trigger windows that log a
                                          correctable error (lists like 3,4,5; default
                                          VOD 2-6, pre-emphasis 0-3, 10 windows of 0.5 s)

The AER correctable status of the card (config 0x810) and of the root port
above it is read and cleared through `sudo setpci`; a window counts as failed
if either logs RxErr, BadTLP, BadDLLP, Rollover or Timeout. The card alone
logs 0x1100 (replay timer timeout + REPLAY_NUM rollover) only when errors are
bad enough to be replayed; at a lower rate only the root port's RxErr (0x1)
shows them (2026-12-24). The image
applies VOD 4, pre-emphasis 0 after configuration and after every PCIe core
reset (a host setting lasts until then). Pre-emphasis codes are sparse: 2-4
encode the same as 0, and 1, 5, 9, 13 are distinct settings.
"""
import os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gx75_pcie import BDF, open_bar0, rd, wr  # noqa: E402

GXB = 0x2040
MBOX, MB_ACK, MB_CMD_SEQ, MB_CMD, MB_ARG0, MB_ARG1 = 0x3000, 8, 32, 33, 34, 35
CMD_TEST = 1
AER_CE = 0x810

m = open_bar0()


# the root port above the card: /sys/devices/pci0000:00/0000:00:02.2/0000:04:00.0
PORT = os.path.basename(os.path.dirname(os.path.realpath(f'/sys/bus/pci/devices/{BDF}')))


def setpci(arg, dev=BDF):
    return subprocess.run(['sudo', '-n', 'setpci', '-s', dev[5:], arg],
                          check=True, capture_output=True, text=True).stdout.strip()


def port_ce_read():
    return int(setpci('ECAP_AER+10.L', PORT), 16)


def ce_read():
    return int(setpci(f'{AER_CE:#x}.L'), 16)


def ce_clear():
    setpci(f'{AER_CE:#x}.L=ffffffff')
    setpci('ECAP_AER+10.L=ffffffff', PORT)


def status():
    v = rd(m, GXB)
    st = v & ((1 << 40) - 1)
    return {'busy': st & 1, 'error': (st >> 1) & 1, 'done': (st >> 4) & 15,
            'vod': [(st >> (8 + 3 * i)) & 7 for i in range(4)],
            'pre': [(st >> (20 + 5 * i)) & 31 for i in range(4)],
            'req_vod': (v >> 48) & 7, 'req_pre': (v >> 56) & 31}


def wait_idle(done0, timeout=1.0):
    t = time.time()
    while True:
        s = status()
        if not s['busy'] and s['done'] != done0:
            return s
        if time.time() - t > timeout:
            sys.exit(f'transceiver reconfiguration did not finish: {s}')


def request(bit, vod=None, pre=None):
    s = status()
    if vod is None:
        vod, pre = s['req_vod'], s['req_pre']
    wr(m, GXB, (pre << 8) | vod)                # values first, then the request
    wr(m, GXB, (pre << 8) | vod | (1 << bit))
    s = wait_idle(s['done'])
    if s['error']:
        print('warning: alt_c3gxb_reconfig reported an error (sticky)')
    return s


def show(s=None):
    s = s or status()
    print(f"requested VOD {s['req_vod']} pre-emphasis {s['req_pre']}; "
          f"lanes VOD {s['vod']} pre-emphasis {s['pre']}  "
          f"busy {s['busy']} error {s['error']} requests {s['done']}")


def mb(n):
    return rd(m, MBOX + 8 * n) & 0xFFFFFFFF


def load(secs):
    """Host BAR0 reads while the CPU repeats its 1 MiB DDR2 test; returns reads."""
    n, t = 0, time.time()
    seq = mb(MB_CMD_SEQ)
    while time.time() - t < secs:
        if mb(MB_ACK) == seq:                   # previous test finished: start another
            seq = (seq + 1) & 0xFFFFFFFF
            wr(m, MBOX + 8 * MB_CMD, CMD_TEST)
            wr(m, MBOX + 8 * MB_ARG0, 0)
            wr(m, MBOX + 8 * MB_ARG1, 0x100000)
            wr(m, MBOX + 8 * MB_CMD_SEQ, seq)
        for _ in range(256):
            rd(m, 0x1000)
        n += 257
    while mb(MB_ACK) != seq and time.time() - t < secs + 5:
        time.sleep(0.01)
    return n


def windows(nwin, secs):
    bad = 0
    for _ in range(nwin):
        ce_clear()
        load(secs)
        if (ce_read() | port_ce_read()) & 0x11C1:   # RxErr, BadTLP, BadDLLP, Rollover, Timeout
            bad += 1
    return bad


def ints(arg, default):
    return [int(x, 0) for x in arg.split(',')] if arg else default


def main():
    a = sys.argv[1:]
    cmd = a[0] if a else 'show'
    if cmd == 'show':
        show()
    elif cmd == 'read':
        show(request(17))
    elif cmd == 'set':
        show(request(16, int(a[1], 0) & 7, int(a[2], 0) & 31))
    elif cmd == 'load':
        secs = float(a[1]) if len(a) > 1 else 3.0
        ce_clear()
        n = load(secs)
        print(f'{n} BAR0 reads in {secs} s during the CPU DDR2 test: AER CE card '
              f'{ce_read():08x}, root port {PORT} {port_ce_read():08x}')
    elif cmd == 'sweep':
        vods = ints(a[1] if len(a) > 1 else '', [2, 3, 4, 5, 6])
        pres = ints(a[2] if len(a) > 2 else '', [0, 1, 2, 3])
        nwin = int(a[3]) if len(a) > 3 else 10
        secs = float(a[4]) if len(a) > 4 else 0.5
        s0 = status()
        print(f'{nwin} windows of {secs} s per setting; entries = windows with an error')
        print('VOD \\ pre ' + ''.join(f'{p:>5}' for p in pres))
        try:
            for v in vods:
                row = []
                for p in pres:
                    request(16, v, p)
                    time.sleep(0.05)
                    row.append(windows(nwin, secs))
                print(f'{v:>9} ' + ''.join(f'{b:>5}' for b in row), flush=True)
        finally:
            request(16, s0['req_vod'], s0['req_pre'])
            ce_clear()
            print(f"restored VOD {s0['req_vod']} pre-emphasis {s0['req_pre']}")
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
