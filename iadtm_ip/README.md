# IADTM IP Library

Reusable RTL (SystemVerilog/Verilog) IP cores for ASIC and FPGA targets. Where IP is specific to an FPGA or ASIC target, the design exists in the corresponding `iadtm_fpga` or `iadtm_asic` folder.

## Directory Structure

```
iadtm_ip/
├── doc/            # Documentation, language specs, IP-XACT references
├── inc/            # Shared build infrastructure (tools.mk, verilog headers)
├── units/          # IP core library (18 categories)
├── Makefile        # Top-level help and unit discovery
└── README.md
```

## Build System

Each IP unit has its own `Makefile`. From any unit directory, the following targets are available:

| Target              | Description                |
|---------------------|----------------------------|
| `clean`             | Remove build artifacts     |
| `xilinx_all`        | Xilinx Vivado simulation   |
| `questa_all`        | QuestaSim simulation       |
| `iverilog_all`      | Icarus Verilog simulation  |
| `synthesize_design` | Yosys synthesis            |

To discover all units with Makefiles:

```bash
make list-units
```

Shared tool paths and simulator configuration are defined in `inc/tools.mk`.

## Run All UVM-Capable Units

Use the helper script to discover and run units that include UVM testbench sources:

```bash
./run_uvm_units.sh --list-only
./run_uvm_units.sh
```

Useful options:

- `--target <name>`: force a single target for every unit (for example `verilator_uvm_smoke_stable`)
- `--jobs <N>`: run up to N units in parallel (auto-splits Verilator build cores across jobs)
- `--total-cores <N>`: override detected host core count used for auto-splitting
- `--stop-on-error`: stop at the first failing unit
- `--limit <N>`: run only the first N discovered units
- `--log-dir <path>`: write logs to a custom directory

## IP Units

### Bus Protocols

| Unit | Description | Sub-modules |
|------|-------------|-------------|
| **APB** | AMBA Advanced Peripheral Bus | APBMemory, APBMemoryInterface |
| **Avalon** | Intel/Altera Avalon bus interfaces | AvalonMemoryMapped, AvalonMemoryMappedTrafficGenerator, AvalonStream |
| **AXIM** | AXI4 Memory-Mapped peripherals | AXIM\_AXIS\_DMA, AXIM\_BRAM, AXIM\_FIFO, AXIM\_GPIO, AXIM\_I2C, AXIM\_Master\_BFM, AXIM\_SPI, AXIM\_SRAM, AXIM\_UART |
| **AXIS** | AXI4-Stream interfaces | AXIS\_Buffer, AXIS\_To\_AXIM\_DMA, AXIS\_To\_FIFO |
| **Wishbone** | Wishbone bus architecture | WishboneArbiter, WishboneGenericMaster |

### Logic Primitives

| Unit | Description | Sub-modules |
|------|-------------|-------------|
| **BasicCombinationalLogic** | Combinational logic building blocks | BitWise (GrayCode), Code, Logical, Unary |
| **BasicSynchronousLogic** | Sequential logic building blocks | Counter, Counters, DFF, EdgeDetect, ShiftRegister, Synchronizer, ToggleDFF |

### Processors

| Unit | Description | Sub-modules |
|------|-------------|-------------|
| **CPU** | Processor cores | Intel4004, MCS4, MIPS32\_1 (4-stage pipeline with ALU, CoProcessors, DataMemory, InstructionDecoder, InstructionMemory, ProgramCounter, Registers) |

### Memory

| Unit | Description | Sub-modules |
|------|-------------|-------------|
| **Memory** | Memory primitives | SimpleMemory, SimpleDualPortMemory, TrueDualPortMemory, BRAM\_To\_FIFO, CacheController, ECCMemory |
| **FIFO** | FIFO buffers | SynchronousFIFO, AsynchronousFIFO, FIFO\_Read\_Buffer, FIFO\_Write\_Buffer, FIFO\_To\_AXIM, FIFO\_To\_AXIS, FIFO\_To\_BRAM |

### Math & DSP

| Unit | Description | Sub-modules |
|------|-------------|-------------|
| **Math** | Arithmetic units | Cordic, FixedPoint, FloatingPoint |
| **DSP** | Digital signal processing | DDS (Direct Digital Synthesizer) |

### Cryptography

| Unit | Description | Sub-modules |
|------|-------------|-------------|
| **Crypto** | Cryptographic engines | CRC, ECCMathEngine, SHA256HMAC, common |

### Display & Graphics

| Unit | Description | Sub-modules |
|------|-------------|-------------|
| **Display** | Display interfaces | DisplayPort, HDMI, SevenSegment, VGA |
| **Graphics** | Graphics processing | SpriteEngine |

### Networking

| Unit | Description | Sub-modules |
|------|-------------|-------------|
| **Ethernet** | Ethernet MAC/PHY | *(verification phase)* |

### System

| Unit | Description | Sub-modules |
|------|-------------|-------------|
| **SystemControllerUnit** | System-level control | ClockGenerator, PerformanceCounter |

## Unit Directory Convention

Each IP unit typically follows this layout:

```
units/<Category>/<Unit>/
├── hdl/        # RTL source (SystemVerilog / Verilog)
├── hvl/        # Verification testbenches
├── inc/        # Unit-specific include files and parameters
├── doc/        # Unit documentation
├── sw/         # Associated software (if applicable)
├── syn/        # Synthesis scripts
├── Makefile    # Build and simulation targets
└── README.md   # Unit description and usage
```

## Documentation

- **`doc/Languages/`** — Language specifications (IEEE 1364 Verilog, IEEE 1800 SystemVerilog, UVM 1800.2, SystemRDL 2.0)
- **`doc/IPXact/`** — IP-XACT 2022 user guide
- **`doc/artifacts/`** — Architecture diagrams (StaticTimingAnalysis, SuperSwitch)
- **`inc/verilog_headers/`** — Shared SystemVerilog headers (`my_report_server.svh`)

