# ecc_memory

Dual-clock, dual-port memory with **SECDED** (Single Error Correction, Double Error Detection) ecc using a parameterized Hamming code.

## Architecture

```mermaid
flowchart LR
    subgraph Write Path
        A["wdata[N-1:0]"] --> B[ENCODER]
        B -->|"C-bit codeword"| C["mem[wadr]"]
    end
    subgraph Storage
        C --- D["mem[0:D-1]\n(C bits wide)"]
    end
    subgraph Read Path
        D -->|"C-bit codeword"| E["mem[radr]"]
        E --> F["read_cw\n(registered)"]
        F --> G[DECODER]
        G --> H["rdata[N-1:0]"]
        G --> I["sec"]
        G --> J["ded"]
    end
```

```
     wdata[N-1:0]                                                 rdata[N-1:0]
          |                                                             ^
          v                                                             |
    .-----------.       .---------------------.       .-----------.     |
    |  ENCODER  |------>|  mem[0:D-1] (C-bit) |------>|  DECODER  |-----+---> sec
    '-----------'       '---------------------'       '-----------'     '---> ded
          ^                   ^           ^                  ^
          |                   |           |                  |
        wclk                wclk        rclk               rclk
```

## Parameters

| Parameter | Type  | Default      | Description                                               |
|-----------|-------|--------------|-----------------------------------------------------------|
| `N`       | `int` | 8            | Data width in bits                                        |
| `D`       | `int` | 1024         | Memory depth (number of words)                            |
| `A`       | `int` | `$clog2(D)`  | Address width in bits (derived)                           |

### Derived Constants (computed internally)

| Constant | Formula                     | N=8 | N=16 | N=32 | N=64 | Description                          |
|----------|-----------------------------|-----|------|------|------|--------------------------------------|
| `P`      | smallest P: 2^P >= N+P+1    | 4   | 5    | 6    | 7    | Number of Hamming parity bits        |
| `C`      | N + P + 1                   | 13  | 22   | 39   | 72   | Total codeword width (stored in RAM) |
| `CW`     | 2^P                         | 16  | 32   | 64   | 128  | Padded width (safe syndrome index)   |

## Port Map

### Write Interface (wclk domain)

| Port    | Dir | Width | Description                                      |
|---------|-----|-------|--------------------------------------------------|
| `wclk`  | in  | 1     | Write clock                                      |
| `wrst`  | in  | 1     | Write reset (active-high, gates writes)           |
| `wadr`  | in  | A     | Write address                                    |
| `wena`  | in  | 1     | Write enable                                     |
| `wdata` | in  | N     | Write data (unprotected)                         |

### Read Interface (rclk domain)

| Port    | Dir | Width | Description                                      |
|---------|-----|-------|--------------------------------------------------|
| `rclk`  | in  | 1     | Read clock                                       |
| `rrst`  | in  | 1     | Read reset (active-high, clears read register)    |
| `radr`  | in  | A     | Read address                                     |
| `rena`  | in  | 1     | Read enable                                      |
| `rdata` | out | N     | Read data (ecc-corrected)                        |

### ecc Status (rclk domain, combinational from registered codeword)

| Port  | Dir | Width | Description                                        |
|-------|-----|-------|----------------------------------------------------|
| `sec` | out | 1     | Single Error Corrected — data on `rdata` is valid   |
| `ded` | out | 1     | Double Error Detected — data on `rdata` is corrupt  |

## Theory of Operation

### Hamming SECDED Code

The module uses a standard Hamming code augmented with an overall parity bit for double-error detection (SECDED).

**Codeword position layout** (1-indexed):

| Position | Type                          | N=8 example                           |
|----------|-------------------------------|---------------------------------------|
| 0        | Overall parity (SECDED)       | position 0                            |
| 1        | Hamming parity p₀             | covers positions 1,3,5,7,9,11         |
| 2        | Hamming parity p₁             | covers positions 2,3,6,7,10,11        |
| 3        | **Data bit d₀**               | `wdata[0]`                            |
| 4        | Hamming parity p₂             | covers positions 4,5,6,7,12           |
| 5        | **Data bit d₁**               | `wdata[1]`                            |
| 6        | **Data bit d₂**               | `wdata[2]`                            |
| 7        | **Data bit d₃**               | `wdata[3]`                            |
| 8        | Hamming parity p₃             | covers positions 8,9,10,11,12         |
| 9        | **Data bit d₄**               | `wdata[4]`                            |
| 10       | **Data bit d₅**               | `wdata[5]`                            |
| 11       | **Data bit d₆**               | `wdata[6]`                            |
| 12       | **Data bit d₇**               | `wdata[7]`                            |

**Rule:** Parity bit at position $2^i$ covers every position whose binary representation has bit $i$ set.

### Encoder / Decoder Dataflow

```mermaid
flowchart TD
    subgraph Encoder
        WD["wdata[N-1:0]"] --> PL["Place data bits\nat non-power-of-2\npositions"]
        PL --> HP["Compute Hamming\nparity bits at\npositions 2^i"]
        HP --> OP["Compute overall\nparity (XOR all)\nat position 0"]
        OP --> CW["enc_cw[C-1:0]"]
    end

    subgraph Decoder
        RCW["read_cw[C-1:0]"] --> SYN["Compute P-bit\nsyndrome"]
        RCW --> OVP["Compute overall\nparity"]
        SYN --> CLASS["Classify error"]
        OVP --> CLASS
        CLASS -->|"syn!=0 & ovp=1"| CORR["Single-bit\ncorrection"]
        CLASS -->|"syn!=0 & ovp=0"| DED["Report ded=1\n(uncorrectable)"]
        CLASS -->|"syn=0 & ovp=1"| SEC1["Report sec=1\n(parity-only)"]
        CLASS -->|"syn=0 & ovp=0"| NOERR["No error"]
        CORR --> EXT["Extract data\nbits"]
        DED --> EXT
        SEC1 --> EXT
        NOERR --> EXT
        EXT --> RD["rdata[N-1:0]"]
    end
```

### Syndrome Interpretation

| Syndrome | Overall Parity | Meaning                                      | `sec` | `ded` |
|----------|----------------|----------------------------------------------|-------|-------|
| 0        | 0              | No error                                     | 0     | 0     |
| ≠ 0      | 1              | Single-bit error at position = syndrome value | 1     | 0     |
| 0        | 1              | Overall parity bit flipped (no data impact)   | 1     | 0     |
| ≠ 0      | 0              | Double-bit error — uncorrectable              | 0     | 1     |

## Timing

```mermaid
sequenceDiagram
    participant W as Writer
    participant ENC as Encoder
    participant MEM as Memory
    participant REG as Read Register
    participant DEC as Decoder
    participant R as Reader

    Note over W,R: Write Path (wclk domain)
    W->>ENC: wdata = 0xA5
    ENC->>MEM: enc_cw (13-bit codeword for N=8)
    Note over MEM: mem[wadr] ← codeword

    Note over W,R: Read Path (rclk domain)
    R->>MEM: rena=1, radr
    MEM->>REG: read_cw ← mem[radr]
    Note over REG: 1-cycle read latency
    REG->>DEC: read_cw
    DEC->>DEC: syndrome = 0, overall = 0
    DEC->>R: rdata = 0xA5, sec=0, ded=0

    Note over W,R: Read with Single-Bit Error
    R->>MEM: rena=1, radr
    Note over MEM: bit flip in stored word!
    MEM->>REG: read_cw (corrupted)
    REG->>DEC: read_cw
    DEC->>DEC: syndrome != 0, overall = 1
    DEC->>DEC: Flip bit at position 'syndrome'
    DEC->>R: rdata = 0xA5 (corrected), sec=1, ded=0
```

### Write Timing

| Cycle | `wena` | `wadr` | `wdata` | Action                        |
|-------|--------|--------|---------|-------------------------------|
| 0     | 1      | addr   | data    | Encoder computes codeword     |
| 1     | —      | —      | —       | `mem[addr]` ← `enc_cw` (posedge wclk) |

**Write latency:** 1 clock cycle (wclk).

### Read Timing

| Cycle | `rena` | `radr` | `rdata`      | `sec` | `ded` | Action                        |
|-------|--------|--------|--------------|-------|-------|-------------------------------|
| 0     | 1      | addr   | (prev)       | (prev) | (prev) | Address registered           |
| 1     | —      | —      | (prev)       | (prev) | (prev) | `read_cw` ← `mem[addr]` (posedge rclk) |
| 1+δ   | —      | —      | corrected    | valid  | valid  | Decoder output settles (comb) |

**Read latency:** 1 clock cycle (rclk) + combinational decoder delay.

## Design Notes

1. **Parameterized** — Works for any data width N. Parity bits and codeword width are computed automatically.
2. **Dual-clock** — Independent read and write clocks. No CDC logic is included; the user must handle clock-domain crossing externally if `wclk ≠ rclk`.
3. **Memory inference** — The `reg [C-1:0] mem [0:D-1]` pattern should infer Block RAM in Xilinx/Intel FPGAs.
4. **Decoder outputs are combinational** — `rdata`, `sec`, and `ded` settle combinationally after `read_cw` is registered. add an output register externally if timing closure requires it.
5. **Reset behavior** — `wrst` (active-high) gates writes. `rrst` (active-high) clears the read codeword register. Memory contents are not cleared on reset (standard BRAM behavior).
6. **Syndrome indexing safety** — The decoder uses a zero-padded codeword (`CW = 2^P` bits) so that any syndrome value is a valid index, even for multi-bit errors where the syndrome may exceed the codeword width `C`.

## Revision History

| Date       | Author         | Description                                                                          |
|------------|----------------|--------------------------------------------------------------------------------------|
| 2026-02-25 | GitHub Copilot | Complete rewrite: converted pseudocode/notes into synthesizable parameterized RTL. Fixed module name mismatch, added SECDED encoder/decoder, memory array, and sec/ded status outputs. |
