#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""OpenOCD remote_bitbang to the ML505's EJTAG tunnel (FEAT-086).

The CPU's EJTAG TAP sits behind ml505_ejtag_tunnel, a register on the FPGA's USER3
instruction. This bridge serves OpenOCD's remote_bitbang adapter on a TCP port, gathers
the TCK cycles OpenOCD asks for into batches of up to N, and sends each batch through a
scan server: one DR scan carries the batch in, the next ones read back TDO.

    ejtag_bridge.py --port 44853 --sim 127.0.0.1:44860   the Verilator bench (scan_server.cpp)
    ejtag_bridge.py --port 44853 --xsdb                  the board, through Vivado's xsdb and
                                                         hw_server (host/ejtag_xsdb.tcl)
    ejtag_bridge.py --port 44853 --server 'CMD ...'      any scan server on stdin/stdout, such as
                                                         OpenOCD with a Digilent FT232H cable
                                                         (host/ejtag_openocd.tcl)

Scan servers speak lines: "S <hex>" shifts the bits (bit 0 first) and answers "R <hex>",
the bits captured; "Q" quits. A board server prints "READY ..." first.
Then point OpenOCD at the bridge with iadtm_ip/units/cpu/mips32_1/hvl/ocd/mips32_1.cfg
(OCD_PORT=44853).
"""
import argparse, os, select, shlex, socket, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
CMD_RUN = 0xE5
ID = 0x4A


class SocketServer:
    """A scan server on a TCP port (the Verilator bench)."""

    def __init__(self, addr):
        host, port = addr.rsplit(':', 1)
        self.s = socket.create_connection((host, int(port)))
        self.s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.f = self.s.makefile('rw', buffering=1, newline='\n')

    def scan(self, value, width):
        self.f.write('S %0*x\n' % (width // 4, value))
        self.f.flush()
        line = self.f.readline().strip()
        if not line.startswith('R '):
            sys.exit(f'scan server: {line or "closed"}')
        return int(line[2:], 16)

    def close(self):
        try:
            self.f.write('Q\n')
            self.f.flush()
        except OSError:
            pass
        self.s.close()


class ProcessServer(SocketServer):
    """A scan server on a child's stdin and stdout (the board)."""

    def __init__(self, argv):
        self.p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
        self.f = None
        while True:
            line = self.p.stdout.readline()
            if not line:
                sys.exit(f'scan server exited: {" ".join(argv)}')
            line = line.strip()
            if line.startswith('READY'):
                print(f'[ejtag_bridge] {line}', flush=True)
                break
            if line.startswith('ERR'):
                sys.exit(f'scan server: {line}')

    def scan(self, value, width):
        self.p.stdin.write('S %0*x\n' % (width // 4, value))
        self.p.stdin.flush()
        while True:
            line = self.p.stdout.readline()
            if not line:
                sys.exit('scan server exited')
            line = line.strip()
            if line.startswith('R '):
                return int(line[2:], 16)
            if line.startswith('ERR'):
                sys.exit(f'scan server: {line}')

    def close(self):
        try:
            self.p.stdin.write('Q\n')
            self.p.stdin.flush()
            self.p.wait(timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            self.p.kill()


class Tunnel:
    """ml505_ejtag_tunnel's register: batches of TCK cycles in, TDO samples out."""

    def __init__(self, server, n):
        self.srv, self.n, self.w = server, n, 24 + 2 * n
        self.trst = self.srst = 0
        self.scans = self.batches = 0
        st = self.status(self.scan(0))
        if st['id'] != ID or st['n'] != n:
            sys.exit(f'no EJTAG tunnel: captured id 0x{st["id"]:02x}, N {st["n"]} (expected 0x{ID:02x}, {n})')
        if st['busy']:
            self.wait(st['seq'])

    def scan(self, value):
        self.scans += 1
        return self.srv.scan(value, self.w)

    @staticmethod
    def status(v):
        return {'id': v & 0xFF, 'version': (v >> 8) & 0xF, 'seq': (v >> 12) & 3, 'busy': (v >> 14) & 1,
                'tdo': (v >> 15) & 1, 'n': (v >> 16) & 0xFF, 'res': v >> 24}

    def wait(self, seq):
        """Poll until the count of finished batches is seq and none runs."""
        for _ in range(1000):
            st = self.status(self.scan(0))
            if st['id'] != ID:
                sys.exit(f'EJTAG tunnel lost: captured id 0x{st["id"]:02x}')
            if st['seq'] == seq and not st['busy']:
                return st
        sys.exit('EJTAG tunnel: a batch never finished')

    def run(self, cycles, trst, srst):
        """Play cycles [(tms, tdi), ...]; return (TDO before each rising edge, TDO now)."""
        v = CMD_RUN | (trst << 8) | (srst << 9) | (len(cycles) << 16)
        for k, (tms, tdi) in enumerate(cycles):
            v |= (tms << (24 + 2 * k)) | (tdi << (25 + 2 * k))
        st = self.status(self.scan(v))
        if st['busy']:
            sys.exit('EJTAG tunnel: busy when a batch was sent')
        seq = ((st['seq'] & 1) << 1) | (~(st['seq'] >> 1) & 1)         # Gray increment
        st = self.wait(seq)
        self.batches += 1
        return [(st['res'] >> k) & 1 for k in range(len(cycles))], st['tdo']


class Bridge:
    """remote_bitbang commands to tunnel batches."""

    def __init__(self, tunnel, conn):
        self.t, self.c = tunnel, conn
        self.tck = self.tms = self.tdi = 0
        self.trst = self.srst = 0                   # levels requested by OpenOCD
        self.sent = None                            # levels the tunnel holds
        self.cycles, self.reads = [], []

    def flush(self):
        if not self.cycles and not self.reads and self.sent == (self.trst, self.srst):
            return
        res, now = self.t.run(self.cycles, self.trst, self.srst)
        self.sent = (self.trst, self.srst)
        out = bytes(ord('1') if (res[i] if i < len(res) else now) else ord('0') for i in self.reads)
        self.cycles, self.reads = [], []
        if out:
            self.c.sendall(out)

    def feed(self, data):
        for b in data:
            ch = chr(b)
            if '0' <= ch <= '7':
                v = b - ord('0')
                tck, self.tms, self.tdi = (v >> 2) & 1, (v >> 1) & 1, v & 1
                if tck and not self.tck:
                    self.cycles.append((self.tms, self.tdi))
                    if len(self.cycles) == self.t.n:
                        self.flush()
                self.tck = tck
            elif ch == 'R':
                self.reads.append(len(self.cycles))
            elif 'r' <= ch <= 'u':
                v = b - ord('r')
                levels = ((v >> 1) & 1, v & 1)
                if levels != (self.trst, self.srst):
                    self.flush()
                    self.trst, self.srst = levels
            elif ch == 'Q':
                self.flush()
                return False
        return True

    def serve(self):
        while True:
            r, _, _ = select.select([self.c], [], [], 0)
            if not r:
                self.flush()                        # OpenOCD may be waiting on a read
            data = self.c.recv(65536)
            if not data or not self.feed(data):
                self.flush()
                return


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--port', type=int, default=44853, help='remote_bitbang TCP port (default 44853)')
    ap.add_argument('--entries', type=int, default=116, help="the tunnel's N (default 116)")
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument('--sim', metavar='HOST:PORT', help="the Verilator bench's scan server")
    g.add_argument('--xsdb', action='store_true', help='the board through xsdb (XSDB, HW_SERVER_URL)')
    g.add_argument('--server', metavar='CMD', help='a scan server command line')
    a = ap.parse_args()

    if a.sim:
        srv = SocketServer(a.sim)
    elif a.xsdb:
        xsdb = os.environ.get('XSDB', '/NAS/tools/xilinx/Vivado/2024.2/Vivado/2024.2/bin/xsdb')
        srv = ProcessServer([xsdb, os.path.join(HERE, 'ejtag_xsdb.tcl'), str(24 + 2 * a.entries),
                             os.environ.get('HW_SERVER_URL', '')])
    else:
        srv = ProcessServer(shlex.split(a.server))
    tun = Tunnel(srv, a.entries)

    ls = socket.socket()
    ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    ls.bind(('127.0.0.1', a.port))
    ls.listen(1)
    print(f'[ejtag_bridge] tunnel found (N {a.entries}); remote_bitbang on 127.0.0.1:{a.port}', flush=True)
    conn, _ = ls.accept()
    conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    print('[ejtag_bridge] OpenOCD connected', flush=True)
    try:
        Bridge(tun, conn).serve()
    except (ConnectionError, BrokenPipeError):
        pass
    print(f'[ejtag_bridge] done: {tun.batches} batches, {tun.scans} scans', flush=True)
    conn.close()
    srv.close()


if __name__ == '__main__':
    main()
