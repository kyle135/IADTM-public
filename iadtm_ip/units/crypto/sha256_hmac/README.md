# SHA-256 / HMAC

**Unit path:** `iadtm_ip/units/crypto/sha256_hmac`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

`sha256_hmac` computes SHA-256 (FIPS 180-4) or HMAC-SHA-256 (FIPS 198-1, RFC 2104) of a
message of any length. The key and the message arrive on two valid/ready streams of
32-bit words. The engine normalizes the key, keeps the chaining values of the inner and
outer padded keys, and adds the SHA-256 padding and length itself, so the caller sends
only the key bytes and the message bytes.

Every compression goes through one `sha256_compress`, which runs one round per clock
and takes 66 cycles per 512-bit block (`HW-022`; it was a fully unrolled 64-round
datapath, one block per cycle at 2.45 MHz). While a full block of stream words is
compressed the engine takes the next block's words, so a long message streams at 64
bytes per 66 cycles. It closes at 151 MHz on an Artix-7 -1 and 110 MHz on a Cyclone IV
GX -7 (see Implementation). The key hash, the inner hash and the outer hash share it.

## Interface

| Port | Direction | Description |
|------|-----------|-------------|
| `i_clk` | input | Clock |
| `i_rst_n` | input | Active-low synchronous reset; afterwards the key is empty |
| `i_key_valid` / `o_key_ready` | input / output | Key stream handshake: a word moves on a cycle with both high |
| `i_key_data[31:0]` | input | Key word, big-endian |
| `i_key_last` | input | Last key word |
| `i_key_bytes[2:0]` | input | Valid bytes in the last key word, 0 to 4 |
| `i_msg_valid` / `o_msg_ready` | input / output | Message stream handshake |
| `i_msg_data[31:0]` | input | Message word, big-endian |
| `i_msg_last` | input | Last message word |
| `i_msg_bytes[2:0]` | input | Valid bytes in the last message word, 0 to 4 |
| `i_msg_hmac` | input | With the first message word: 1 = HMAC-SHA-256, 0 = SHA-256 |
| `o_digest[255:0]` | output | Digest, H0 in `[255:224]`; held until the next one |
| `o_digest_valid` | output | One-cycle pulse with each message's digest |

The module has no parameters.

### Stream words

Both streams carry bytes in order, four to a word, the first byte in bits `[31:24]`.
Every word but the last carries 4 bytes, and its `i_*_bytes` is ignored. The last word
has `i_*_last` high and its byte count in `i_*_bytes`: the valid bytes are the
high-order ones, the rest of the word is ignored, and a count above 4 means 4. A last
word may carry 0 bytes: an empty key or message is that word alone, and a stream whose
length is a multiple of 4 may end with one. For example, the message `"abc"` is the
single word `0x616263xx` with `i_msg_last` = 1 and `i_msg_bytes` = 3.

`o_key_ready` and `o_msg_ready` depend only on the engine state, not on the inputs.

### Keys

A key of up to 64 bytes is zero-padded to the 64-byte block K0. A longer key is hashed
first, and K0 is its digest, zero-padded. The engine then compresses K0 ⊕ ipad and
K0 ⊕ opad and keeps both chaining values, so HMAC messages after that need no key
work. The key stays until another is loaded or the engine is reset. After reset it is
the empty key (K0 = 0): the reset itself derives its two chaining values.

### Messages

`i_msg_hmac` is sampled with the first message word, so hold it with that word until
the word is accepted. With it high the digest is HMAC-SHA-256(key, message): the inner
hash SHA-256((K0 ⊕ ipad) ‖ message), then the outer hash SHA-256((K0 ⊕ opad) ‖ inner).
With it low the digest is SHA-256(message), and the key is not used.

### Sequencing and timing

One stream is open at a time. In idle the engine opens the key stream if `i_key_valid`
is high, otherwise the message stream if `i_msg_valid` is high, and takes one word per
cycle from that stream until its last word; the other stream waits. A key loaded
between messages applies to the messages after it, and a key presented during a
message waits for that message to finish.

With no gaps on the bus, a message's `o_digest_valid` comes

    1 + min(B, 16) + 66 * (floor((B - 1) / 16) + P + H)   cycles

after its first word is presented, where B is the number of words, counting a 0-byte
last word, and H is 1 for HMAC (the outer hash) and 0 for SHA-256. The first cycle is
the one in which the engine sees the word in idle, and the first 16 words take one
cycle each. Each compression takes 66 cycles; a full block of stream words starts
compressing as soon as the previous one is done, and the engine takes the next 16
words meanwhile, so each 64 bytes before the last word cost 66 cycles and a long
message streams at 64 bytes per 66 cycles. The padding blocks and the HMAC outer hash
follow one at a time, with neither stream ready. P is 2 when the message length mod
64 is 56 or more (the length needs a further block), or when the length is a non-zero
multiple of 64 sent without a 0-byte last word (the last data block is compressed in
the padding step); otherwise P is 1. Loading a key takes one cycle per word, the hash
of a key longer than 64 bytes, and two compressions (132 cycles) for the padded-key
chaining values, which the reset also runs; a message presented meanwhile waits.

## HDL Files

| File | Module | Function | Status |
|------|--------|----------|--------|
| `hdl/sha256_hmac.sv` | `sha256_hmac` | Streaming SHA-256 / HMAC-SHA-256 engine: key normalization, padding, inner and outer hash | Implemented |
| `hdl/sha256_compress.sv` | `sha256_compress` | One-block compression from any chaining value, one round per clock, with its 16-word message-schedule window (start/busy/done) | Implemented |
| `hdl/sha256_hmac_rnd.sv` | `sha256_hmac_rnd` | Compression round (takes h + K[t] + W[t] already summed) | Implemented |
| `hdl/sha256_hmac_k.sv` | `sha256_hmac_k` | Round constants | Implemented |
| `hdl/sha256_hmac_sigma0.sv` | `sha256_hmac_sigma0` | Upper sigma 0 | Implemented |
| `hdl/sha256_hmac_sigma1.sv` | `sha256_hmac_sigma1` | Upper sigma 1 | Implemented |

The rounds use `ch` and `maj` from [`crypto/common`](../common/README.md). The Sigma
rotations are fixed bit selects, so `ror`, `shl` and `shr` (whose `$clog2` parameter
defaults XST cannot parse) are not in the filelist, and the unit builds with ISE for
the ML505.

## Verification

`hvl/sha256_hmac_tb.sv` is a self-checking Verilator bench (`make verilator_all`). Its
reference model, `ref_sha256` and `ref_hmac` over byte queues, is first checked against
the published vectors. Every digest is then compared with the model or with a
published vector:

- **Known answers:** SHA-256 of `""`, `"abc"`, the NIST 448-bit and 896-bit messages and
  one million `a` (a 25-bit length); HMAC with the empty key after reset; RFC 4231 test
  cases 1-7 (case 5 truncated to 128 bits; cases 6 and 7 hash a 131-byte key).
- **Length sweeps:** every message length 0-200 for SHA-256 and for HMAC, and every key
  length 0-200, which hits each padding case for the message, the long-key hash and
  the inner hash. Lengths that are a multiple of 4 are also sent with a 0-byte last
  word, including the 64-byte key, which must not be hashed.
- **Latency:** the formula above, for 62 lengths and modes.
- **Arbitration:** a key and a message valid together (the key goes first), a key
  presented during a message (it waits, and the message keeps the old key),
  back-to-back messages and keys with no idle cycle.
- **Reset:** during a message, during a key and during an HMAC outer hash. No digest
  appears, and the key is empty again.
- **Random:** 800 keys and messages (about 15% keys), random modes, lengths up to 400
  bytes, valid gaps and stream switches.

Throughout, the bytes past `i_*_bytes`, the byte count on words before the last, the
data on idle cycles and `i_msg_hmac` after the first word are random. The bench also
checks that `o_digest` holds between digests and that the two readies are never both
high. On 2026-12-01 all 1,618 checks pass in Verilator 5.052 (`make verilator_all`),
as do 1,632 in Vivado 2023.2 xsim (`make xilinx_all`) and 1,631 in Questa
(`QUESTA_HOME=<Libero>/QuestaSim_Pro`); the counts differ because the random section
draws from each simulator's seed. The 23 single-change mutants were run against the
earlier unrolled `sha256_hmac.sv`; the iterative engine has not been mutated.

`tools/sha256_hmac_cycle_model.py` models the engine and core register by register
from the RTL. It gives the right digest for every padding case, messages after keys of
0-200 bytes and, with `--long`, one million `a` (about 10 s), and the latency formula
above in every case.

`inc/crypto_sha256_hmac_filelist.mk` provides the reusable source list.

## Implementation

`sha256_compress` holds the working variables a-h, the starting chaining value and a
16-word schedule window in registers and computes one round per clock, so the logic is
one round, one schedule step and the final eight additions. The sum h + K[t] + W[t] is
registered a round ahead (the next round's h is this round's g), which takes the K
lookup and two additions out of the round path. The round is then no longer the worst
path: on the Artix-7 that is now the engine's stream control, 5 LUT levels from
`r_key` to the clock enables of `r_blk`, mostly routing. Results on 2026-12-01
(Vivado 2023.2, Quartus 18.0, ISE 14.7):

| Flow | Device | Result |
|------|--------|--------|
| `make xilinx_impl` (out of context, `XILINX_IMPL_OOC`) | Artix-7 `xc7a35tcpg236-1` | 2,808 LUTs (13.5%), 2,699 registers, 120 CARRY4, no block RAM or DSP. Meets the 10 ns `syn/sha256_hmac.xdc` (WNS +1.837 ns), and a 6.667 ns target (WNS +0.056 ns): Fmax 151.3 MHz, about 147 MB/s for long messages |
| `make altera_impl` (data buses and digest as virtual pins) | Cyclone IV GX `EP4CGX75CF23I7` | 4,694 logic elements of 73,920, 2,679 registers. Fmax 109.58 MHz at the slow 100 C corner (125.69 MHz slow -40 C, 234.58 MHz fast), about 106 MB/s for long messages |
| `make xilinx_ise_synth FPGA_SYNTH_MEMORY_KB=` | Virtex-5 `xc5vlx50t-1-ff1136` (ML505) | 3,017 LUTs (10%), 2,423 registers; XST's estimate 5.725 ns (174.7 MHz), before place and route. sv2v needs more address space than the flow's default `ulimit`, hence the empty `FPGA_SYNTH_MEMORY_KB` |

The first iterative version (2026-11-30, Vivado 2024.2) took no words while a block
compressed (64 bytes per 82 cycles) and had the K lookup in the round: 111.1 MHz on the
Artix-7 (8.95 ns, 15 levels from the round counter into the schedule window, against
6.667 ns) and 82.85 MHz on the Cyclone IV, about 87 and 65 MB/s.

The top has 337 ports (the 256-bit digest), more than either default part has pins, so
the place-and-route targets run Vivado out of context and give Quartus the data buses
and the digest as virtual pins (`syn/sha256_hmac.xdc`, `syn/sha256_hmac.sdc`).

Before `HW-022` the 64 rounds were one combinational path, one block per cycle at a long
clock period:

| Flow | Device | Result |
|------|--------|--------|
| Vivado 2024.2, out-of-context place and route (a one-off script, not a make target) | Artix-7 `xc7a100tcsg324-1` | 22,303 LUTs, 1,629 registers, 2,512 CARRY4. Worst path 407.8 ns, 641 logic levels from `r_widx` through the rounds: Fmax 2.45 MHz, about 9 MB/s for long messages |
| `make xilinx_synth` | Artix-7 `xc7a35tcpg236-1` (the default part) | 20,966 LUTs, 100.8% of the part: the engine does not fit it |
| `make altera_synth` | Cyclone IV GX `EP4CGX75CF23I7` | 33,052 logic elements of 73,920, 1,613 registers |

## Known Issues / TODO

None open in `ISSUES.md`. The engine has not run on hardware yet; the ML505
(`ml505_xc5vlx50t`) is the board for that test.
