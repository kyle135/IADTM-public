# Author: Kyle D. Gilsdorf
"""WD33C93 SCSI controller and SCSI targets for the IP4 reference model.

The controller is modelled at the level of whole SCSI exchanges, not bus signals: a
Select-and-Transfer command runs the target's command at once, then leaves the result
registers and the interrupt the way the chip does. Register behaviour follows MAME's
src/devices/machine/wd33c9x.cpp. Data moves either through the board's DMA (a callback
per byte, as MAME's IP4 does it on DRQ) or through the Data register in polled mode.
"""
import collections, os

# registers
OWN_ID, CONTROL, TIMEOUT_PERIOD, CDB_1 = 0x00, 0x01, 0x02, 0x03
TARGET_LUN, COMMAND_PHASE, SYNC_TRANSFER = 0x0F, 0x10, 0x11
COUNT_MSB, COUNT_MID, COUNT_LSB = 0x12, 0x13, 0x14
DESTINATION_ID, SOURCE_ID, SCSI_STATUS, COMMAND, DATA, AUX_STATUS = 0x15, 0x16, 0x17, 0x18, 0x19, 0x1F

ASR_DBR, ASR_BSY, ASR_LCI, ASR_INT = 0x01, 0x20, 0x40, 0x80

ST_RESET, ST_RESET_EAF = 0x00, 0x01
ST_SELECT_SUCCESS = 0x11
ST_SELECT_TRANSFER_SUCCESS = 0x16
ST_TRANSFER_SUCCESS = 0x18
ST_INVALID_COMMAND = 0x40
ST_SELECTION_TIMEOUT = 0x42
ST_DISCONNECT = 0x85
ST_REQ = 0x88                                   # | phase: service required, in a phase

PH_DATA_OUT, PH_DATA_IN, PH_COMMAND, PH_STATUS, PH_MSG_OUT, PH_MSG_IN = 0, 1, 2, 3, 6, 7


class Wd33c93:
    def __init__(self, targets=None, log=None):
        self.targets = targets or {}            # SCSI ID -> target
        self.log = log
        self.dma = None                         # dma(direction_in, data=None, count) -> bytes
        self.irq = None                         # irq(level)
        self.icount = 0
        self.hw_reset()

    # ---- reset
    def hw_reset(self):
        self.addr = 0
        self.regs = [0] * 0x20
        for r in range(0x1A, 0x1F):
            self.regs[r] = 0xFF
        self.command_length = 0
        self.mode = 'D'                         # disconnected
        self.fifo = collections.deque()
        self.out_buf = bytearray()
        self.pending = None                     # polled transfer in progress
        self.irq_queue = collections.deque()
        self.target = None
        self.push_irq(ST_RESET)

    # ---- interrupts: one status per interrupt, queued as the chip does
    def push_irq(self, status):
        if not (self.irq_queue and self.irq_queue[-1] == status):   # MAME drops a repeated status
            self.irq_queue.append(status)
        self.update_irq()

    def drop_irqs(self):
        self.irq_queue.clear()
        self.regs[AUX_STATUS] &= ~ASR_INT
        self.update_irq()

    def update_irq(self):
        if not (self.regs[AUX_STATUS] & ASR_INT) and self.irq_queue:
            self.regs[SCSI_STATUS] = self.irq_queue.popleft()
            self.regs[AUX_STATUS] |= ASR_INT
            self.regs[AUX_STATUS] &= ~ASR_BSY
        if self.irq:
            self.irq(bool(self.regs[AUX_STATUS] & ASR_INT))

    # ---- host interface: address port (write) / auxiliary status (read), data port
    def addr_read(self):
        return self.regs[AUX_STATUS]

    def addr_write(self, v):
        self.addr = v & 0x1F

    def reg_read(self):
        a = self.addr
        if a == DATA:
            v = self.fifo.popleft() if self.fifo else 0
            if not self.fifo:
                self.regs[AUX_STATUS] &= ~ASR_DBR
                self.polled_step()
            return v
        v = self.command_length if a == OWN_ID else self.regs[a]
        if a == SCSI_STATUS:
            self.regs[AUX_STATUS] &= ~ASR_INT
            self.update_irq()
        if a not in (COMMAND, AUX_STATUS):
            self.addr = (a + 1) & 0x1F
        return v

    def reg_write(self, v):
        a = self.addr
        if a in (SCSI_STATUS, AUX_STATUS) or 0x1A <= a <= 0x1E:
            return
        if a == COMMAND:
            self.regs[COMMAND] = v
            self.start_command(v)
            return
        if a == DATA:
            self.out_buf.append(v)
            self.regs[AUX_STATUS] &= ~ASR_DBR
            self.polled_step()
            return
        if a == OWN_ID:
            self.command_length = v
        else:
            self.regs[a] = v
        self.addr = (a + 1) & 0x1F

    # ---- transfer count
    def count(self):
        if self.regs[COMMAND] & 0x80:           # single-byte transfer
            return 1
        return (self.regs[COUNT_MSB] << 16) | (self.regs[COUNT_MID] << 8) | self.regs[COUNT_LSB]

    def set_count(self, n):
        self.regs[COUNT_MSB], self.regs[COUNT_MID], self.regs[COUNT_LSB] = (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF

    def dma_mode(self):
        return (self.regs[CONTROL] & 0xE0) != 0

    # ---- commands
    def start_command(self, v):
        cc = v & 0x7F
        if self.log:
            self.log('cmd %02X mode %s dest %d cdb %s' % (cc, self.mode, self.regs[DESTINATION_ID] & 7,
                                                        bytes(self.regs[CDB_1:CDB_1 + 12]).hex()))
        if cc == 0x00:                          # Reset
            self.regs[OWN_ID] = self.command_length
            for r in range(CONTROL, SOURCE_ID):
                self.regs[r] = 0
            self.regs[COMMAND] = 0
            self.regs[AUX_STATUS] &= ~ASR_DBR
            self.mode = 'D'
            self.fifo.clear()
            self.drop_irqs()                    # a pending interrupt (the master reset's) is lost
            self.push_irq(ST_RESET_EAF if self.regs[OWN_ID] & 0x08 else ST_RESET)
        elif cc == 0x01:                        # Abort
            self.mode = 'D'
            self.pending = None
            self.push_irq(ST_RESET_EAF if self.regs[OWN_ID] & 0x08 else ST_RESET)
        elif cc in (0x02, 0x03):                # Assert ATN, Negate ACK
            pass
        elif cc == 0x04:                        # Disconnect
            self.mode = 'D'
            self.pending = None
            self.regs[AUX_STATUS] &= ~ASR_BSY
        elif cc in (0x06, 0x07):                # Select (with ATN)
            t = self.targets.get(self.regs[DESTINATION_ID] & 7)
            if t is None:
                self.push_irq(ST_SELECTION_TIMEOUT)
                return
            self.mode = 'I'
            self.target = t
            self.phase = PH_MSG_OUT if cc == 0x06 else PH_COMMAND
            self.push_irq(ST_REQ | self.phase)
        elif cc in (0x08, 0x09):                # Select (with ATN) and Transfer
            self.select_and_transfer()
        elif cc == 0x20:                        # Transfer Info
            self.transfer_info()
        elif cc == 0x0F:                        # Set IDI
            self.regs[CONTROL] |= 0x04
        else:
            self.regs[AUX_STATUS] |= ASR_LCI
            self.push_irq(ST_INVALID_COMMAND)

    def cdb(self):
        n = {0: 6, 1: 10, 2: 10, 5: 12}.get(self.regs[CDB_1] >> 5, 6)
        if self.regs[OWN_ID] & 0x08 and self.command_length & 0x0F:
            n = self.command_length & 0x0F
        return bytes(self.regs[CDB_1:CDB_1 + n])

    def select_and_transfer(self):
        dest = self.regs[DESTINATION_ID] & 7
        t = self.targets.get(dest)
        if t is None:
            self.regs[COMMAND_PHASE] = 0x00
            self.push_irq(ST_SELECTION_TIMEOUT)
            return
        self.target = t
        self.mode = 'I'
        self.regs[AUX_STATUS] |= ASR_BSY
        lun = self.regs[TARGET_LUN] & 7 if self.regs[TARGET_LUN] & 0x80 else 0
        cdb = self.cdb()
        self.regs[COMMAND_PHASE] = 0x30 + len(cdb)
        direction, data = t.command(cdb, lun)
        n = self.count()
        if direction == 'in':
            data = data[:n] if n else data
            self.after_data = len(data)
            if self.dma_mode():
                self.dma(True, data)
                self.finish(n - len(data))
            else:
                self.fifo.extend(data)
                self.pending = ('in', n - len(data))
                if self.fifo:
                    self.regs[AUX_STATUS] |= ASR_DBR
                else:                           # no data: done now, once (a later Data
                    rest, self.pending = self.pending[1], None  # read must not end it again)
                    self.finish(rest)
        elif direction == 'out':
            want = t.out_length(cdb)
            take = min(want, n) if n else want
            if self.dma_mode():
                buf = self.dma(False, None, take)
                t.write_data(cdb, lun, bytes(buf))
                self.finish(n - take)
            else:
                self.out_buf = bytearray()
                self.pending = ('out', take, n, cdb, lun)
                self.regs[AUX_STATUS] |= ASR_DBR
        else:
            self.finish(n)

    def polled_step(self):
        p = self.pending
        if p is None:
            return
        if p[0] == 'in':
            if not self.fifo:
                self.pending = None
                self.finish(p[1])
        elif p[0] == 'out':
            _, take, n, cdb, lun = p
            if len(self.out_buf) >= take:
                self.pending = None
                self.target.write_data(cdb, lun, bytes(self.out_buf[:take]))
                self.finish(n - take)
            else:
                self.regs[AUX_STATUS] |= ASR_DBR

    def finish(self, remaining):
        """Status and Command Complete message phases, then the completion interrupt."""
        self.set_count(max(remaining, 0))
        self.regs[TARGET_LUN] = self.target.status
        self.regs[COMMAND_PHASE] = 0x60
        self.mode = 'D'
        self.regs[AUX_STATUS] &= ~ASR_BSY
        self.push_irq(ST_SELECT_TRANSFER_SUCCESS)

    def transfer_info(self):
        # Only reached when a driver steps the phases by hand; not used by the PROM so far.
        self.regs[AUX_STATUS] |= ASR_LCI
        self.push_irq(ST_INVALID_COMMAND)


class ScsiDisk:
    """A direct-access target backed by an image file (512-byte blocks)."""
    BLOCK = 512

    def __init__(self, path, vendor='IADTM', product='IP4 DISK IMAGE', writable=True, cdrom=False):
        self.f = open(path, 'r+b' if writable else 'rb')
        self.f.seek(0, 2)
        self.blocks = self.f.tell() // self.BLOCK
        self.vendor, self.product, self.cdrom = vendor, product, cdrom
        self.status = 0
        self.sense = bytes(18)

    def __getstate__(self):                     # an open file does not pickle: keep its path
        d = dict(self.__dict__)
        d['f'] = (os.path.abspath(self.f.name), self.f.mode)
        return d

    def __setstate__(self, d):
        name, mode = d['f']
        d['f'] = open(name, mode)
        self.__dict__.update(d)

    def read_blocks(self, lba, n):
        self.f.seek(lba * self.BLOCK)
        d = self.f.read(n * self.BLOCK)
        return d + bytes(n * self.BLOCK - len(d))

    def check(self, key, asc=0):
        self.status = 0x02                      # CHECK CONDITION
        s = bytearray(18)
        s[0], s[2], s[7], s[12] = 0x70, key, 10, asc
        self.sense = bytes(s)

    def command(self, cdb, lun):
        """Returns (direction, data): 'in' with the bytes to send, 'out', or None."""
        op = cdb[0]
        self.status = 0
        if lun:
            self.check(0x05, 0x25)              # logical unit not supported
            return None, b''
        if op == 0x00:                          # TEST UNIT READY
            return None, b''
        if op == 0x03:                          # REQUEST SENSE
            s, self.sense = self.sense, bytes(18)
            return 'in', s[:cdb[4] or 4]
        if op == 0x12:                          # INQUIRY
            d = bytearray(36)
            d[0] = 0x05 if self.cdrom else 0x00
            d[1] = 0x80 if self.cdrom else 0x00
            d[2], d[3], d[4] = 1, 1, 31
            d[8:16] = self.vendor.ljust(8)[:8].encode()
            d[16:32] = self.product.ljust(16)[:16].encode()
            d[32:36] = b'0001'
            return 'in', bytes(d[:cdb[4]])
        if op == 0x1A:                          # MODE SENSE(6)
            d = bytearray(12)
            d[0], d[3] = 11, 8
            d[5:8] = self.blocks.to_bytes(3, 'big') if self.blocks < 1 << 24 else b'\xff\xff\xff'
            d[9:12] = self.BLOCK.to_bytes(3, 'big')
            return 'in', bytes(d[:cdb[4]])
        if op == 0x25:                          # READ CAPACITY
            return 'in', (self.blocks - 1).to_bytes(4, 'big') + self.BLOCK.to_bytes(4, 'big')
        if op in (0x08, 0x28):                  # READ(6), READ(10)
            if op == 0x08:
                lba, n = int.from_bytes(cdb[1:4], 'big') & 0x1FFFFF, cdb[4] or 256
            else:
                lba, n = int.from_bytes(cdb[2:6], 'big'), int.from_bytes(cdb[7:9], 'big')
            if lba + n > self.blocks:
                self.check(0x05, 0x21)          # logical block address out of range
                return None, b''
            return 'in', self.read_blocks(lba, n)
        if op in (0x0A, 0x2A):                  # WRITE(6), WRITE(10)
            if self.cdrom:
                self.check(0x07, 0x27)          # write protected
                return None, b''
            return 'out', b''
        if op in (0x15, 0x55):                  # MODE SELECT
            return 'out', b''
        if op in (0x1B, 0x1D, 0x16, 0x17, 0x1E, 0x2B, 0x35, 0x04):
            return None, b''                    # start/stop, diagnostics, reserve, release, ...
        self.check(0x05, 0x20)                  # invalid command operation code
        return None, b''

    def out_length(self, cdb):
        op = cdb[0]
        if op == 0x0A:
            return (cdb[4] or 256) * self.BLOCK
        if op == 0x2A:
            return int.from_bytes(cdb[7:9], 'big') * self.BLOCK
        if op == 0x15:
            return cdb[4]
        if op == 0x55:
            return int.from_bytes(cdb[7:9], 'big')
        return 0

    def write_data(self, cdb, lun, data):
        op = cdb[0]
        if op in (0x0A, 0x2A):
            lba = int.from_bytes(cdb[1:4], 'big') & 0x1FFFFF if op == 0x0A else int.from_bytes(cdb[2:6], 'big')
            self.f.seek(lba * self.BLOCK)
            self.f.write(data)
            self.f.flush()
