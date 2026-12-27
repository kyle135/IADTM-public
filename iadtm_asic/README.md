# IADTM_1000 — Feature Roadmap and Development Tracker

**Revision:** 0.5  
**Updated:** December 23, 2026 (the L1 caches moved to SRAM macros, simulated and synthesized)  
**CPU target:** Four 32-bit MIPS cores (`mips32_1x4`, instantiated by `IADTM_1000/hdl/asic_top.sv` through `asic_cpu_complex.sv`)  
**Planning target:** SKY130 ASIC, with simulation and FPGA prototyping as verification platforms

This document defines the features to pursue, their proposed implementation order, and the evidence needed to close each item. It consolidates the ASIC development tracker and the SoC feature inventory into one roadmap.

The four-core MIPS target and removal of the standalone NPU are established decisions. Priorities below are a proposed development sequence; they do not establish an approved first-silicon feature set or imply that listed features are already implemented. Section 7 records what the repository holds today; historical claims that nothing in the repository backs are marked there. Open work is tracked in the [central issue index](../ISSUES.md): `BUG-018` (the default synthesis run does not finish).

## 1. Target and priorities

### 1.1. Architecture baseline

| Area | Baseline |
| --- | --- |
| CPU | Four 32-bit MIPS cores. Exact ISA revision, ABI, privilege model, and endianness must be frozen. |
| Execution model | Multicore workload partitioning with explicit boot, synchronization, interrupt, and shared-memory behavior. SMP versus AMP remains open. |
| Arithmetic | Single- and double-precision floating-point capability remains a design objective. Per-core FPUs versus a shared accelerator remains open. |
| Accelerators | Common control, DMA, completion, error, and software interfaces. Arithmetic, DSP, cryptography, and graphics are distinct feature families. |
| Process and cells | Existing planning baseline: `sky130A` and `sky130_fd_sc_hd`. Pin the PDK, cell-library, and tool versions before relying on physical results. |
| Memories | Boot ROM and SRAM for initial bring-up; TCM, caches, ECC, and external memory added against explicit budgets. OpenRAM SRAM and LiteDRAM DDR2 are candidates from the prior plan. |
| Frequency and capacity | TBD from implementation evidence. The earlier 400 MHz–1 GHz range, 1–4 MB SRAM, and 2–8 MB embedded flash are unallocated ambitions, not accepted requirements. |
| Physical interfaces | Every enabled interface needs a defined controller, PHY or pad solution, clocking, pin allocation, and verification plan. |
| Excluded architecture items | Arm Cortex cores, Arm Helium/MVE, Arm TrustZone-M, and a standalone NPU. MIPS-compatible protection and general vector/matrix arithmetic remain in scope. |

### 1.2. Proposed priority levels

| Priority | Meaning | Development objective |
| --- | --- | --- |
| **P0 — Foundation** | Required to establish a reproducible platform | Boot four cores from local memory, exercise basic peripherals, and validate bus, reset, interrupt, and memory behavior. |
| **P1 — Core feature set** | Next features to develop and size | Add data movement, external memory, arithmetic/DSP, communications, security, and reliability. Select the first-silicon subset after resource estimates. |
| **P2 — Expansion** | Retained candidates | Add only after a workload, capacity, performance target, and implementation cost are defined. |

Priority is independent of implementation status. A P0 item may already exist; a P2 item may have reusable RTL. Confirm both from the repository.

### 1.3. Feature list at a glance

| Family | Features to pursue first | Expansion candidates |
| --- | --- | --- |
| Compute | Four MIPS cores, boot, interrupts, interprocessor communication, synchronization, debug | CPU DSP/SIMD extensions, per-core FPUs, lockstep configuration |
| Memory | Boot ROM, SRAM/TCM, address map, cache policy, ECC/parity, external flash, DDR2 | Octal/Hex-SPI XIP, HyperRAM, inline memory encryption |
| Interconnect | Bus arbitration, register ABI, DMA, multicore job queues, streaming, fault recovery | Additional bus configurations and protected traffic classes as required |
| Peripherals | GPIO, UART, timers, SPI, I2C, Gigabit Ethernet MAC, CAN-FD | USB, SD/eMMC, I3C, I2S/SAI, CAN-XL, TSN/PTP, PCIe/SFP |
| Math | Floating-point arithmetic, fixed-point arithmetic, CORDIC, vector/MAC, matrix operations | Additional formats, advanced CORDIC functions, matrix solvers |
| DSP | FIR/IIR, rate conversion, NCO/mixer, FFT/IFFT, CRC | Adaptive filters, FEC, application-specific processing chains |
| Security | AES-GCM/CTR, SHA-256/HMAC, entropy/DRBG, key manager, secure boot/update | Additional algorithms, public-key/PQ acceleration, protocol offload, attestation |
| Graphics/media | Capability and bandwidth planning | Sprite/2D engine, display, ISP, image/video/space-data codecs |
| Reliability and ASIC delivery | Watchdogs, fault reporting, CDC/RDC, memory tests, synthesis, timing, physical verification | Safety architecture, certification, advanced tamper resistance |

## 2. Tracking and closure rules

Feature IDs are stable references for issues, RTL, tests, software, and reports. Keep an ID when a heading moves. Split a large feature into child work items when implementation starts.

| Field | Allowed values or required content |
| --- | --- |
| State | **Unassessed**, **Not started**, **In progress**, **Blocked**, **DONE** |
| Maturity | **Unassessed**, **Stub**, **Behavioral**, **Simulation Verified**, **Synthesized**, **Timing Closed**, **Hardware Verified** |
| Owner | Named implementation owner; initially unassigned |
| Configuration | Repository revision, target, parameters, enabled features, tools, and applicable standard/profile |
| Acceptance | The feature-specific condition below plus the common evidence requirements |
| Evidence | Issue/commit, test report, synthesis/timing report, or hardware measurement |

**Initial state:** All feature IDs in this revision are **Unassessed**, with maturity **Unassessed** and owner **Unassigned**, unless an evidence-backed record is subsequently attached. An unchecked item means “not closed,” not “no implementation exists.” Historical claims in Section 7 do not automatically change these states.

For each milestone, define the maturity needed for closure. Simulation closure requires passing functional and integration acceptance tests; ASIC closure additionally requires the applicable mapped-synthesis, timing, physical, and test evidence. Hardware Verified must name the platform: FPGA verification does not establish ASIC silicon verification. A higher implementation stage does not excuse missing functional verification.

Every implemented block must have:

- A frozen interface and capability specification, including numeric limits, reset behavior, error handling, and unsupported operations.
- Functional tests, boundary cases, backpressure/contention tests where applicable, and reset/fault recovery tests.
- Software support and a reproducible usage example when software controls the block.
- Measured latency, sustained throughput, clock, area/resources, and memory bandwidth for the selected configuration.
- An evidence record tied to the tested revision. Certification and standards conformance require separate evidence.

## 3. Foundation and core features

The acceptance column defines the observable result required to close functional development. The State column marks an ID **DONE** only when a bench passes its whole acceptance text, and names the bench; DONE in simulation does not close the physical requirements. Physical implementation requirements apply in addition. Unspecified numeric limits are closed through Section 5 before a feature is committed to a milestone.

### 3.1. CPU complex

| ID | Priority | Feature | Functional acceptance | State |
| --- | --- | --- | --- | --- |
| CPU-01 | P0 | Four-core MIPS CPU complex | Four distinct core IDs execute independent programs concurrently; all instruction/data masters operate correctly under contention. `asic_top` has had four cores (`mips32_1x4`) since 2026-12-21; `make sim-cores` covers this in simulation only; see Section 7. | **DONE** in simulation: `make sim-cores`, four programs at once from DDR2 and the ROM, 34/34 with DDR2 ready and 34/34 with it stalling (Verilator 5.052, 2026-12-23) |
| CPU-02 | P0 | ISA, ABI, and privilege contract | Select ISA revision/subset, ABI, endianness, exceptions, privilege behavior, atomics, and toolchain; architectural tests and compiled firmware match that contract. | Unassessed |
| CPU-03 | P0 | Reset, boot, and secondary-core startup | Reset reaches valid boot storage; one core initializes shared resources and releases other cores through a documented sequence; reset and exception paths pass tests. | Unassessed |
| CPU-04 | P0 | Interrupts and interprocessor communication | External interrupts, per-core routing/masking, mailboxes, and interprocessor interrupts pass delivery, acknowledgement, simultaneous-event, and priority tests. | Unassessed |
| CPU-05 | P0 | Multicore synchronization | The selected AMP/SMP model works with documented barriers, ownership rules, and ISA-supported atomics or hardware locks; shared-queue stress tests show no lost updates. | Unassessed |
| CPU-06 | P1 | Per-core debug and execution visibility | Selected halt/resume, register access, breakpoint, and trace/counter functions work per core without unintended effects on other cores; production access policy is defined. | Unassessed |

### 3.2. Memory subsystem

| ID | Priority | Feature | Functional acceptance | State |
| --- | --- | --- | --- | --- |
| MEM-01 | P0 | Boot ROM | ROM size, image format, contents, and address decoding are fixed; reset fetch and exception-handler access are demonstrated. The legacy 64 KiB window is provisional. | Unassessed |
| MEM-02 | P0 | On-chip SRAM and local/TCM memory | Memory capacities, banking, ports, and placement are allocated; byte writes, simultaneous access, initialization, and access latency are verified. Only claim zero-wait TCM for demonstrated conditions. | Unassessed |
| MEM-03 | P0 | Address map and access protection | CPU-visible addresses, bus/physical addresses, aliases, permissions, and DMA reachability are documented; boundary and forbidden-access tests pass. | Unassessed |
| MEM-04 | P1 | L1 instruction/data caches | Cache geometry, policies, maintenance operations, and shared-memory behavior are specified; self-modifying-code, multicore, and DMA tests pass using hardware coherency or the selected software protocol. | Unassessed |
| MEM-05 | P1 | External boot/data flash | Selected device and SPI mode support initialization, identification, read, program, erase, busy/error handling, and protected ranges; boot loading and interrupted-update recovery are tested. | Unassessed |
| MEM-06 | P1 | DDR2 external memory | Select controller and compatible PHY/I/O implementation; initialization, refresh, supported timings, read/write integrity, and multi-master traffic pass. A controller stub does not close this item. | Unassessed |
| MEM-07 | P1 | SRAM/TCM/cache integrity protection | A memory-by-memory coverage table selects parity/ECC, correction and detection behavior, scrubbing where needed, and fault routing; injected faults produce the specified result. | Unassessed |

Start P0 bring-up from ROM and local SRAM so DDR availability does not block execution tests. This is a proposed development sequence, not a decision to remove external memory.

### 3.3. Interconnect and accelerator interface

| ID | Priority | Feature | Functional acceptance | State |
| --- | --- | --- | --- | --- |
| FAB-01 | P0 | Bus topology, arbitration, and bridges | Inventory existing AHB/AXI connections; freeze protocols and widths; simultaneous CPU/peripheral traffic passes ordering, response, stall, address-error, and fairness tests. | Unassessed |
| FAB-02 | P0 | Common register ABI | Consistent 32-bit identification, capabilities, control, status, interrupt, and error registers; endianness, strobes, atomicity, and access permissions are specified and tested. | Unassessed |
| FAB-03 | P1 | DMA engine | Descriptor chains and scatter/gather operate within fixed alignment, address-width, burst, and length limits; protection, partial transfers, errors, and cancellation are verified. | Unassessed |
| FAB-04 | P1 | Multicore accelerator submission | All four cores submit jobs using ownership and job IDs; arbitration, queue-full behavior, completion routing, and concurrency limits pass stress tests. | Unassessed |
| FAB-05 | P1 | Streaming and scratchpads | Ready/valid behavior, framing, data layout, local storage, and accelerator-to-accelerator connections are defined; stalls do not lose or duplicate data. | Unassessed |
| FAB-06 | P0 | Memory ordering and ownership contract | Define CPU/cache/DMA ownership, barriers, descriptor visibility, and ordering of data, completions, and interrupts; implement the applicable tests as each master is integrated. | Unassessed |
| FAB-07 | P1 | Timeout, abort, and reset recovery | Fault records identify job, cause, and address when available; outstanding transfers drain or terminate safely; software can distinguish success, cancellation, and failure and recover. | Unassessed |

### 3.4. Peripherals and connectivity

| ID | Priority | Feature | Functional acceptance | State |
| --- | --- | --- | --- | --- |
| IO-01 | P0 | GPIO, UART console, and basic timers | A four-core bring-up program exercises GPIO, transmits/receives UART data, and receives timer interrupts; pin direction, reset states, and errors are tested. | Unassessed |
| IO-02 | P1 | SPI controller and transaction support | Selected instance/chip-select counts, word lengths, clock rates, and CPOL/CPHA modes work; multi-transaction sequencing and DMA/FIFO behavior are tested where supported. | Unassessed |
| IO-03 | P1 | I2C controller | Selected rates and controller/target roles pass addressing, NACK, clock-stretching, arbitration where supported, timeout, and stuck-bus recovery tests. | Unassessed |
| IO-04 | P1 | Gigabit Ethernet MAC and packet DMA | Freeze the MAC-to-PHY interface and external/integrated PHY plan; TX/RX, FCS, filtering, buffering, drops, interrupts, and DMA ownership pass tests at allocated packet sizes and throughput. | Unassessed |
| IO-05 | P1 | CAN-FD controller | Selected arbitration/data rates, filters, FIFOs, error counters, and bus-off recovery pass protocol tests; transceiver and pin requirements are defined. | Unassessed |
| IO-06 | P1 | Capture/compare and PWM timers | Channels, counter width, clock resolution, capture accuracy, update boundaries, and safe output states are specified and verified. Sub-nanosecond edge placement is not assumed. | Unassessed |

Instance counts, FIFO depths, pins, and bandwidth are TBD. Do not duplicate interface ownership: SPI flash uses IO-02; camera/display protocol work is tracked under media expansion.

### 3.5. Arithmetic accelerators

| ID | Priority | Feature | Functional acceptance | State |
| --- | --- | --- | --- | --- |
| MATH-01 | P1 | Floating-point arithmetic | Implement the selected binary32/binary64 add, subtract, multiply, divide, square-root, and fused multiply-add set; specify rounding, exceptions, NaNs, infinities, signed zero, and subnormals; reference-model tests pass. | Unassessed |
| MATH-02 | P1 | Fixed-point arithmetic | Q formats, signedness, widened intermediates, conversion, rounding, saturation, and overflow reporting are fixed and match bit-exact tests. | Unassessed |
| MATH-03 | P1 | CORDIC | Initial target: circular rotation/vectoring for sine/cosine, magnitude, and atan2; range reduction, quadrants, gain compensation, iterations, and zero-vector behavior meet measured error bounds. | Unassessed |
| MATH-04 | P1 | Vector and complex MAC | Dot product, real/complex MAC, magnitude-squared, sum, min/max, and indexed min/max match defined layouts, conjugation, accumulator width, reduction order, and saturation rules. | Unassessed |
| MATH-05 | P1 | Matrix arithmetic | Matrix multiply, matrix-vector multiply, and transpose support allocated dimensions, strides, leading dimensions, and tiled execution; results and memory boundaries pass tests. | Unassessed |

**Numerical contract:** Freeze input/coefficient/accumulator formats, output scaling, latency, throughput, and tolerances for each operation. Approximate reciprocal/square root, FP16, BF16, and INT8/INT16 packing are separate capabilities. IEEE 754 is the floating-point reference; fixed-point conventions are project-defined. Shared arithmetic does not establish support for CPU floating-point instructions.

### 3.6. DSP accelerators

| ID | Priority | Feature | Functional acceptance | State |
| --- | --- | --- | --- | --- |
| DSP-01 | P1 | FIR filters | Selected direct/transposed/symmetric/polyphase forms, tap limits, coefficient precision, and channels pass impulse, frequency-response, overflow, backpressure, and bank-switch tests. | Unassessed |
| DSP-02 | P1 | IIR filters | Cascaded biquads use defined state precision, scaling, initialization, and overflow behavior; response and numerical-stability tests pass for supported coefficients. | Unassessed |
| DSP-03 | P1 | Decimation, interpolation, and resampling | Selected CIC, compensation FIR, half-band, rational polyphase, and Farrow paths meet rate, gain, bit-growth, and error limits; rate changes and stream discontinuities are tested. | Unassessed |
| DSP-04 | P1 | NCO/DDS and complex mixer | Phase accumulator, increment, offset, waveform precision, and multichannel updates meet frequency, phase-continuity, and spectral targets. | Unassessed |
| DSP-05 | P1 | FFT/IFFT | Supported lengths, radix, data order, twiddle precision, normalization, scaling/block-floating modes, and buffering are frozen; numerical and stalled-stream tests pass. | Unassessed |
| DSP-06 | P1 | Programmable CRC | Every supported CRC-16/CRC-32 profile specifies polynomial, initialization, reflection, final XOR, and byte order; standard vectors and fragmented-stream tests pass. | Unassessed |

FIR/IIR state, coefficients, history, and channel ownership must remain defined across stalls, reset, flush, and sample/frame-boundary updates.

### 3.7. Security

| ID | Priority | Feature | Functional acceptance | State |
| --- | --- | --- | --- | --- |
| SEC-01 | P1 | AES and authenticated encryption | Initial proposal: AES-128/256 with CTR and GCM; known-answer, partial-block, associated-data, and tag-failure tests pass. Authenticated plaintext is withheld until verification succeeds; nonce/counter ownership and reuse prevention are specified. | Unassessed |
| SEC-02 | P1 | Hashing, HMAC, and key derivation | Initial proposal: SHA-256, HMAC-SHA-256, and selected HKDF use; incremental state, padding, lengths, byte order, protected contexts, and published test vectors are verified. | Unassessed |
| SEC-03 | P1 | Entropy source and DRBG | Choose a physical entropy source and conditioning/DRBG construction; startup, health tests, reseed, readiness, failure, and power transitions are defined. Entropy claims require physical characterization; pseudorandom RTL alone is insufficient. | Unassessed |
| SEC-04 | P1 | Key manager and requester isolation | Key slots, usage permissions, lifecycle state, core/DMA identities, zeroization, and fault/reset behavior are specified; unauthorized access and operation requests fail as designed. | Unassessed |
| SEC-05 | P1 | Secure boot, authenticated update, and recovery | Freeze root-key provisioning, immutable verification path, chosen signature scheme, anti-rollback storage, recovery, and interrupted-update behavior; valid/invalid image tests pass. Public-key verification may initially run in software. | Unassessed |
| SEC-06 | P1 | Debug and security lifecycle control | Provisioning, development, deployed, and recovery states define debug and secret access; prohibited transitions and access attempts are tested. | Unassessed |

OTP/eFuse, PUF, persistent rollback state, and entropy hardware each need an actual technology solution. Security mechanisms must protect all relevant masters, including DMA. Algorithm support, security hardening, and certification are separate deliverables.

### 3.8. Reliability and observability

| ID | Priority | Feature | Functional acceptance | State |
| --- | --- | --- | --- | --- |
| REL-01 | P0 | Clock/reset architecture and CDC/RDC | Clock and reset domains, synchronizers, reset release, and reset dependencies are documented; structural checks and cross-domain/reset tests pass. | Unassessed |
| REL-02 | P1 | Watchdogs and fault reporting | Watchdog scope/timeouts, reset causes, bus and memory faults, counters, and interrupt escalation are verified with injected failures. | Unassessed |
| REL-03 | P1 | Performance and diagnostic counters | Active/stall cycles, transferred bytes, queue occupancy, errors, and job timestamps are observable with defined widths, rollover, and snapshot behavior; secret-state access is restricted. | Unassessed |
| REL-04 | P1 | Clock gating and low-power sequencing | Enabled gating and power transitions preserve required state, respect DMA/interconnect activity, and recover cleanly; power intent and measurements identify supported modes. | Unassessed |

### 3.9. Software, verification, and ASIC implementation

| ID | Priority | Feature | Acceptance | State |
| --- | --- | --- | --- | --- |
| SW-01 | P0 | Toolchain and board-support package | Reproducible compiler/linker setup, startup code, linker map, per-core stacks, console, interrupts, and multicore smoke firmware work on the selected target. | Unassessed |
| SW-02 | P1 | Peripheral and accelerator drivers | Capability discovery, initialization, submission, completion, cancellation, and error handling are implemented; a four-core application exercises shared resources. | Unassessed |
| VER-01 | P0 | Reproducible RTL regression | Pin revision, sources, parameters, tool versions, and seeds; lint/elaboration and CPU/bus/reset/interrupt smoke tests pass with logs and an explicit exclusions list. | Unassessed |
| VER-02 | P1 | Feature and system verification | Reference models, standard vectors, malformed inputs, contention, backpressure, reset-during-transfer, and recovery tests cover the selected features; required coverage goals are met. | Unassessed |
| ASIC-01 | P0 | Reproducible synthesis baseline | Re-run the exact selected hierarchy and manifest; record enabled blocks, black boxes, constraints, mapped/generic status, tool/PDK versions, warnings, and reproducible counts. | Unassessed |
| ASIC-02 | P0 | Technology and macro feasibility | Select the flow/version and confirm available cell, SRAM, ROM, pad, clock, and required PHY solutions; estimate area, pins, clocks, and power before committing the feature subset. | Unassessed |
| ASIC-03 | P1 | ASIC replacements and macro integration | Replace or explicitly exclude FPGA-specific IP; integrate required functional, physical, timing, and verification views. No enabled first-silicon function may depend on an unresolved stub. | Unassessed |
| ASIC-04 | P1 | Physical implementation and signoff | Floorplan, power grid, placement, clock tree, and routing complete; setup/hold and electrical constraints pass across selected corners; DRC, LVS, antenna, and power-integrity checks meet project/foundry acceptance criteria. | Unassessed |
| ASIC-05 | P1 | Manufacturing test and memory BIST | Select scan/test-access and memory-test strategy, coverage targets, and repair policy if needed; generated test collateral and fault/memory tests meet those targets. | Unassessed |
| ASIC-06 | P1 | Gate-level and hardware validation | Selected post-synthesis/post-route tests, SDF scenarios, boot tests, and hardware measurements pass; record FPGA and ASIC evidence separately. | Unassessed |

ASIC-02 runs alongside RTL development. Required macro views and boundary timing must be part of integration; top-level synthesis success alone does not establish usable memory or PHY IP. See the [LibreLane macro integration guidance](https://librelane.readthedocs.io/en/latest/usage/using_macros.html) and [physical signoff overview](https://librelane.readthedocs.io/en/latest/getting_started/newcomers/index.html). The exact production flow remains a project decision.

## 4. Expansion backlog — P2

These candidates preserve the broader feature inventory. They are not required for P0 bring-up. Promote an item only after selecting a use case, limits, verification target, owner, and budget. Each row starts Unassessed; split independent algorithms or interfaces into child IDs before implementation.

| ID | Candidate | Scope to resolve before promotion |
| --- | --- | --- |
| EXT-CPU-01 | Per-core FPU and MIPS DSP/SIMD instructions | ISA compatibility, software ABI/context switching, lane widths, packed/saturating operations, and per-core versus shared execution cost. |
| EXT-MEM-01 | Octal/Hex-SPI, XIP, and HyperRAM | Device/protocol selection, boot behavior, cache interaction, timing, I/O, and capacity. Embedded flash requires an available macro/process option. |
| EXT-MEM-02 | Inline memory encryption | XTS/CTR selection, address-to-tweak/counter mapping, partial writes, reboots, key domains, and separate integrity/replay requirements. Changing plaintext must not reuse a CTR keystream. |
| EXT-IO-01 | USB 2.0 High-Speed and USB-C PD | Host/device/dual-role scope, protocol controller, PHY, connectors, power controller, software, and compliance plan. PD is a separate function. |
| EXT-IO-02 | SD/eMMC, I3C, and I2S/SAI | Separate profiles, instance counts, transfer rates, DMA/FIFOs, pads, and drivers for each selected interface. |
| EXT-IO-03 | PTP, TSN, CAN-XL, and 10BASE-T1S | Select exact standards/profiles, timestamp accuracy, scheduling features, traffic classes, and PHY/transceiver solutions. |
| EXT-IO-04 | PCIe and SFP interfaces | Protocol, controller, SerDes/PHY, clocking, pads, package, and licensed/available IP. Retain as deferred until a compatible implementation is identified. |
| EXT-MATH-01 | Additional math operations and formats | Linear/hyperbolic CORDIC, multiply/divide, sinh/cosh, log/exp/sqrt, reciprocal/refinement, FP16/BF16, and packed INT8/INT16; freeze ranges, accuracy, accumulation, and conversions. |
| EXT-DSP-01 | Adaptive filtering and estimation | LMS/NLMS, RLS/Kalman primitives, factorization/solves; distinguish complete algorithms from kernels and define convergence/stability limits. |
| EXT-DSP-02 | FEC codecs | Separate convolutional/Viterbi, Reed–Solomon, LDPC, turbo, and conditional 5G polar items; select code profiles, encode/decode direction, rates, block sizes, iterations, soft precision, and failure behavior. |
| EXT-SEC-01 | Additional symmetric/hash capabilities | AES-192, CBC/CMAC/CCM/GMAC/XTS/key wrap, ChaCha20–Poly1305, additional SHA-2 variants, SHA-3/SHAKE, and KDFs; select independently and define key/mode restrictions. |
| EXT-SEC-02 | Public-key acceleration | Montgomery arithmetic, RSA, ECDSA/ECDH, X25519, and Ed25519; choose key sizes, curves, validation, encodings, memory, and signing/verification needs. |
| EXT-SEC-03 | Post-quantum and hash-based signatures | ML-KEM, ML-DSA, SLH-DSA, and LMS/HSS; select parameter sets and direction. Stateful signing requires persistent state protection against reuse. |
| EXT-SEC-04 | Protocol offload | MACsec, IPsec ESP, TLS 1.3, and conditional 5G suites; specify parsing, crypto, sequence/replay state, session handling, software split, and measured packet throughput. |
| EXT-SEC-05 | Attestation, TPM compatibility, and hardening | DICE/TPM scope, PUF/key ladders, masking, fault/tamper detection, and evaluation goals; define threat model and measurable acceptance. Required product security controls must be promoted before release. |
| EXT-GFX-01 | Sprite and 2D graphics engine | Sprite descriptors, priority, clipping, BitBLT, fills, line/rectangle operations, blending, scaling/rotation, pixel formats, overlap behavior, and optional OpenVG software support. |
| EXT-GFX-02 | Display controller and compositor | Layers, timing, gamma/color conversion, atomic updates, buffering/fences, tearing/underrun behavior, simultaneous outputs, and bandwidth. Select DSI/DSI-2, HDMI, DisplayPort/eDP, parallel LCD, or LVDS with a PHY and panel mapping. |
| EXT-GFX-03 | Camera input, ISP, and HDR | CSI-2 PHY/lanes, dimensions/frame rate, demosaic, white balance, shading/denoise, statistics, RGB/YCbCr conversion, chroma/range handling, HDR tone mapping, and metadata. |
| EXT-GFX-04 | Still-image codecs | JPEG including 8×8 DCT/IDCT, JFIF/Exif, JPEG 2000, JPEG-LS, and JPEG XS; select encode/decode, profile, bit depth, dimensions, scratch memory, and malformed-stream handling. |
| EXT-GFX-05 | Video codecs | H.264/AVC, H.265/HEVC, H.266/VVC, and AV1 are separate choices; freeze encode/decode, profile/level, resolution, rate, reference frames, latency, and bandwidth. |
| EXT-GFX-06 | Space image/data compression | CCSDS 121 lossless data, 122 wavelet image, and 123 multispectral/hyperspectral compression; select direction, sample format, dimensions, operating modes, and framing. |
| EXT-ANA-01 | Analog and precision-control functions | ADCs, DACs, comparators, op-amps, sigma-delta filter inputs, clock/voltage monitors, and finer PWM timing; select analog IP, references, pads, rates, resolution, calibration, and characterization. |
| EXT-REL-01 | Lockstep and safety architecture | Core pairing, fault comparison, diagnostics, coverage, safe states, watchdog independence, and product safety goals; ordinary four-core operation does not establish lockstep capability. |
| EXT-CERT-01 | Security and functional-safety evaluation | Define whether FIPS 140-3, Common Criteria, PSA Certified, SESIP, IEC 61508, or ISO 26262 applies; select boundary/level and required evidence. No certification is claimed. |

## 5. Decisions that unblock implementation

All decisions below are open unless resolved by repository evidence. Record the decision, owner, date, affected feature IDs, and rationale.

| ID | Decision | Required output | Needed before |
| --- | --- | --- | --- |
| DEC-01 | CPU implementation and execution model | Actual four-core hierarchy; ISA/ABI/endian/privilege profile; AMP/SMP choice; boot and synchronization contract | G1 architecture freeze; G2 CPU closure |
| DEC-02 | CPU and bus address semantics | Reset/exception vectors; virtual-versus-physical mapping; ROM, SRAM, peripheral, DDR, debug, and accelerator windows; DMA address width | G1 map freeze; G2 address-decode closure |
| DEC-03 | Local and external memory | ROM/SRAM/TCM/cache capacities, banks, ECC/parity, ownership/coherency, flash device, DDR controller/PHY | G1 capacity freeze; G2 local-memory closure; G3 external-memory integration |
| DEC-04 | Numeric capabilities | FPU placement, supported formats/operations, fixed-point conventions, rounding, error limits, and context behavior | G1 format freeze; G4b math/DSP implementation |
| DEC-05 | Accelerator interface | Bus protocol, register map, descriptors, job ownership, queues, streaming, scratchpad budgets, cancellation, and fault ABI | G1 interface freeze; G3 accelerator integration |
| DEC-06 | External interfaces | Instance counts, I/O rates, PHY/transceiver sources, pads, package pins, clocks, and voltage domains | G1 pin and floorplan budget; G4a peripheral allocation |
| DEC-07 | Security architecture | Root keys, provisioning, persistent state, entropy source, boot signature, update/recovery, isolation, and lifecycle | G1 architecture freeze; G4c security integration |
| DEC-08 | Technology and flow | Exact PDK/tool versions (flow is LibreLane, the maintained continuation of OpenLane 2, which is frozen at 2.3.10), tapeout vehicle (shuttle or private run) and its die-area and pin limits, macro deliverables, signoff corners, and manufacturing access | G1 (pin versions at G0); reliable area/timing estimates |
| DEC-09 | Performance and resource budgets | CPU clocks, area, power, SRAM, pins, sustained throughput, worst-case latency, and representative workloads | G1 feature commitment and scope freeze |
| DEC-10 | Feature subset for each tapeout spin | Explicit included/excluded IDs, owners, dependencies, acceptance targets, and schedule | G1 scope freeze; reconfirmed at G5 |

## 6. Proposed execution sequence

The gates take the design from the current baseline to every feature implemented and an ASIC ready for fabrication. Gates are sequential; a gate closes only when its exit evidence is attached to a named repository revision. Target maturity uses the scale in Section 2.

### 6.1. Gate definitions

| Gate | Work | Exit evidence | Target maturity |
| --- | --- | --- | --- |
| **G0 — Reproducible baseline** | Pin tool versions (Verilator, Yosys frontend, PDK); make elaboration and synthesis reproducible from a clean checkout; inventory RTL, black boxes, and stubs; reconcile the ASIC top with the four-core target; set initial feature states from evidence | Revision-tagged inventory, tool/PDK manifest, passing elaboration and synthesis logs, black-box list, updated feature-state sheet | Behavioral; generic Synthesized |
| **G1 — Architecture and scope freeze** | Close DEC-01 through DEC-10: ISA/ABI/endianness, SMP/AMP, address map, memory capacities, numeric formats, accelerator interface, external interfaces, security architecture, flow and tapeout vehicle, area/power/pin budgets; select the included feature IDs for this tapeout spin | Signed decision log, frozen specification and address map, area/power/pin estimate, included/excluded ID list with owners | Specification |
| **G2 — Bootable four-core platform** | Four-core top; ROM, SRAM, address decode, bus, reset, interrupts, synchronization, GPIO/UART/timers; toolchain, board-support package, smoke firmware | Four-core smoke and contention tests pass from local memory; reset and address behavior documented; reproducible regression (VER-01) | Simulation Verified (P0) |
| **G3 — Data fabric and memory system** | Register ABI, DMA, job queues, streaming, ordering contract, timeout/abort recovery; caches, ECC/parity, external flash, DDR2 controller/PHY decision and integration | CPU → DMA → accelerator → memory → completion test with injected faults and recovery; cache/DMA coherence tests; per-memory integrity table verified | Simulation Verified (fabric, memory) |
| **G4a — Peripherals complete** | SPI, I2C, Gigabit Ethernet MAC, CAN-FD, capture/compare and PWM, with drivers | Per-ID acceptance tests, protocol and malformed-input tests, driver examples, throughput measurements | Simulation Verified (IO IDs) |
| **G4b — Math and DSP complete** | Floating point, fixed point, CORDIC, vector/MAC, matrix, FIR/IIR, rate conversion, NCO, FFT, CRC | Reference-model and bit-exact tests, error bounds, latency and throughput per configuration | Simulation Verified (MATH, DSP IDs) |
| **G4c — Security complete** | AES-GCM/CTR, SHA-256/HMAC, entropy/DRBG, key manager, secure boot/update, debug and lifecycle control | Standard test vectors, failure-path and isolation tests, entropy characterization plan, DMA-master coverage | Simulation Verified (SEC IDs) |
| **G5 — Feature-complete RTL freeze** | Watchdogs, fault reporting, counters; system-level multicore application; coverage closure; lint, CDC and RDC clean; no unresolved stub in an enabled function | Coverage goals met, clean lint/CDC/RDC reports, RTL freeze tag, approved exclusions list | Simulation Verified (system) |
| **G6 — ASIC-ready RTL** | Replace or exclude FPGA IP; integrate SRAM, ROM, PLL, pad and PHY macros with all views; scan, memory BIST, boundary scan; clock gating and power intent; mapped synthesis; gate-level simulation | Mapped netlist and area/timing budget, DFT coverage, macro integration report, gate-level boot and smoke tests pass | Synthesized (mapped) |
| **G7 — Physical implementation** | Floorplan, power grid, placement, clock tree, routing, multi-corner STA, antenna, IR drop and electromigration | Setup/hold and electrical limits met at selected corners; DRC and LVS clean in the flow | Timing Closed |
| **G8 — Tapeout signoff** | Foundry-deck DRC/LVS/antenna, shuttle or foundry precheck, SDF gate-level tests, IP licensing and provenance, design review, bring-up board and test plan | Signed GDS, all signoff reports tied to one revision, review record, approved exceptions, bring-up plan | Timing Closed, signoff clean |
| **G9 — Silicon bring-up and next spin** | Platform bring-up and characterization; compare measurements with budgets; promote P2 candidates and re-enter G1 for the next spin | Measured evidence per included feature, characterization report, prioritized next-spin scope | Hardware Verified (ASIC) |

### 6.2. Rules for the gates

- **Tapeout spins.** G5 through G9 apply to one tapeout spin at a time. The full P0, P1, and P2 inventory is delivered across multiple spins: each later spin re-enters at G1 to select its included IDs, then repeats G4 through G9 for the new or changed features. G2 and G3 are not repeated unless the platform changes.
- **Parallel tracks.** Technology and macro feasibility (ASIC-02) and synthesis (ASIC-01) run from G0 through G6, so area and timing estimates guide G1. FPGA prototyping may run from G2 for software and digital-feature risk reduction; FPGA results count only as Hardware Verified for the named FPGA board and never as ASIC evidence.
- **Gate entry.** A gate may begin before the previous gate closes only for work that does not depend on open decisions. G5 and later gates require G1 decisions to be closed.
- **No regression.** A change to frozen RTL after G5 reopens G5 and every later gate that depends on the changed block.
- **Excluded features.** A feature left out of a spin must be recorded as excluded at G1, not left as an unresolved stub.

### 6.3. Feature IDs by closing gate

| Gate | Feature IDs |
| --- | --- |
| G2 | CPU-01 through CPU-05, MEM-01 through MEM-03, FAB-01, FAB-02, FAB-06, IO-01, REL-01, SW-01, VER-01, ASIC-01, ASIC-02 |
| G3 | CPU-06, MEM-04 through MEM-07, FAB-03, FAB-04, FAB-05, FAB-07, SW-02 |
| G4a | IO-02 through IO-06 |
| G4b | MATH-01 through MATH-05, DSP-01 through DSP-06 |
| G4c | SEC-01 through SEC-06 |
| G5 | REL-02, REL-03, VER-02 |
| G6 | ASIC-03, ASIC-05, REL-04 |
| G7 | ASIC-04 |
| G8 | ASIC-06 (pre-silicon portion) |
| G9 | ASIC-06 (hardware portion); promoted EXT-* items enter G1 of the next spin |

A successful gate does not imply that every P1 or P2 feature is present; only IDs selected at G1 for the current spin are in scope.

### Next work package

- [x] **NEXT-01 (DONE):** Inspect `asic_top.sv`, `mips32_1x2`, and the source manifest; record actual core count and enabled masters: two cores, with the instruction, data and peripheral AHB masters connected (2026-12-21; moved to four cores in `mips32_1x4` later that day, Section 7). Map to CPU-01 and VER-01.
- [ ] **NEXT-02:** Trace reset instruction fetch, address translation/decoding, and exception paths. Publish a CPU/bus address map. Map to CPU-03 and MEM-03.
- [ ] **NEXT-03:** Re-run elaboration and synthesis at one named revision; record all black boxes. Synthesis done on the pinned tools (2026-12-25, `BUG-018` closed; black boxes `ddr2_controller` and `pcie_endpoint`); elaboration still to be logged at the same revision. Map to VER-01 and ASIC-01.
- [ ] **NEXT-04:** Allocate ROM/SRAM/TCM and confirm available memory, pad, and clock views. Map to MEM-01, MEM-02, and ASIC-02.
- [ ] **NEXT-05:** Freeze the P0 firmware test and four-core pass criteria; assign owners and update states from evidence. Map to SW-01 and CPU-01 through CPU-05.

## 7. Implementation evidence carried forward

This section compares the earlier tracker's statements with the repository on 2026-12-21. It does not change any feature state in Section 3.

| Subject | Repository today | Still open |
| --- | --- | --- |
| CPU complex | `asic_top` instantiates `asic_cpu_complex`: the four cores of `mips32_1x4`, the address decoder and the boot ROM. Core 0 runs at reset; cores 1 to 3 are held until software sets their `CORE_RUN` bit. Instruction, data and peripheral AHB buses are connected. EJTAG, debug, NMI and soft reset are tied off | PCIe writes into DDR2 are not snooped by the L1 caches |
| Elaboration | The 109-file manifest is complete, and `asic_top` elaborates with no errors in slang (pyslang, 2026-12-22). `make check` (Verilator 5.052) passes (2026-12-22, CHANGELOG 6.53) | Attach the log to a revision (VER-01) |
| Synthesis | With the tools pinned in `syn/tools.lock`, on the RTL of `147d336f`, the default `make synthesize_design` finishes (2026-12-25, 28 minutes, at least 3.9 GB of memory left of 31): 413,827 standard cells, 3.71 mm², 32,869 flip-flops and no latches, plus the 32 SRAM macros, 6.85 mm² by their LEF sizes, 10.56 mm² in all. Yosys `check` finds no problems in the mapped netlist; before synthesis it lists 8 logic loops, two in each core, which its clean-up removes, and no undriven bits. The 60 `alu_fast_add` modules are kept as blocks, and Yosys's own area (3.59 mm²) leaves out the 21,604 cells in them that are instantiated by hand. It has fewer flip-flops than the older run below although the RTL has more register bits (43,480 against 42,623 after conversion): most of the ones removed are the instruction side's copy of each core's TLB, merged with the data side's. The netlist is not proven equal to the RTL, and this step gives no timing. Earlier, with unpinned tools: with the SRAM macros and the four-clock multiply, at `43aa94d`, the default flat `make synthesize_design` finishes (2026-12-23, 36 minutes): 389,463 cells, 3.69 mm² of standard cells and 36,157 flip-flops, plus 6.85 mm² of macros, 10.55 mm² in all; Yosys `check` finds no problems. The rest of this row is from before both changes. The four-core `asic_top` at `b40f35f`, before the SRAM macros, mapped to `sky130_fd_sc_hd` block by block (2026-12-23): 2,160,260 cells, 21.20 mm², 340,613 flip-flops, with the caches as flip-flops and the boot ROM as logic; Yosys `check` finds no problems in the mapped netlist. With the 28 cache memories as black boxes, mapped flat: 383,542 cells, 3.61 mm², 34,829 flip-flops. Settings: `AREA 3`, and `SYNTH_HIERARCHY_MODE=deferred_flatten`, `RUN_LINTER=false`, `ERROR_ON_SYNTH_CHECKS=false` added to `LIBRELANE_CONFIG_OVERRIDES` for the block-by-block run. Tools: LibreLane 3.0.17, pyosys 0.71.post40, Yosys 0.72 as the front end, `open_pdks.sky130a` 1.0.471; not those in `syn/tools.lock`, so `check-tools` was skipped for these earlier runs | ASIC-01: no equivalence check of the netlist. With flip-flop caches no run of the whole chip exited cleanly. The default flat run was stopped after 75 minutes in its last mapping pass, with ABC at 21 GB and growing. The block-by-block run was stopped in its last step, which flattens the finished netlist, when memory (over 25 GB) and disk ran out. |
| CPU area and timing | `mips32_1x2` alone, mapped to `sky130_fd_sc_hd` before placement (2026-12-19): 185,175 cells, 1.747 mm², 17,088 flip-flops, without the boot ROM; a cycle takes about 20 ns with the FPU's 25-cycle paths left out ([`mips32_1x2` README](../iadtm_ip/units/cpu/mips32_1x2/README.md#9-synthesis-results)). The four-core `asic_top` of the row above, before placement, with resets and the registers that feed the FPU left out: 19.5 ns a cycle at `tt_025C_1v80`, 39.5 ns at `ss_100C_1v60`; the slowest path ends in the HI register, through the one-cycle multiply. That was before the cores took four clocks for a multiply (`MULTIPLY_PIPE`, later on 2026-12-23): one core alone, mapped flat, went from 27.0 to 18.6 ns typical and 55.2 to 37.0 ns slow ([`mips32_1` README](../iadtm_ip/units/cpu/mips32_1/README.md#92-mapped-synthesis-sky130hd)); the whole chip with both that and the SRAM macros, mapped flat, takes 20.9 ns typical and 39.3 ns slow, on the path from the data address into the ALU. With loads and stores over one more clock and the I-cache's hit check in a clock of its own (`ADDRESS_PIPE`, `ICACHE_HIT_PIPE`, 2026-12-24), it takes 15.7 ns typical and 32.2 ns slow; the slowest path now runs from an MFC1's FPU register number, through the register file read and forwarding, into the fetch address, and 7.0 ns of its 15.7 are a chain of small fan-out buffers. A trial placement (row Physical flow) rebuilds those buffers and takes 14.5 ns typical and 26.8 ns slow with estimated routes; the slowest path is then the ripple adder of the branch target. With prefix adders that mapping keeps (`FAST_ADD`, `d875cffb`, 2026-12-24) it takes 13.2 and 27.8 ns mapped, and 12.0 and 23.0 ns placed with estimated routes; the slowest path at the typical corner runs from CP0's EntryHi into the data memory stage, through the check that a TLB write makes no duplicate. With that check and the D-cache's tag compare registered (`TLB_WRITE_PIPE`, `DCACHE_HIT_PIPE`, `0398e999`, 2026-12-24) it takes 12.9 and 27.0 ns mapped, but still 12.2 and 23.4 ns placed: a pending interrupt, through the exception logic into the data memory stage, is as slow. With that way cut, FP compares in two clocks (`FP_COMPARE_PIPE`) and prefix adders in the divider and the fetch unit (`95283ae1`, 2026-12-25) it takes 12.0 and 25.2 ns mapped, 11.3 and 22.6 ns placed; the slowest path runs from CP0's ASID through the instruction TLB into the next fetch address. With each TLB entry's ASID match and the Watch compare registered (`61e89a5d`, 2026-12-25) it takes 12.3 and 23.9 ns mapped, 10.2 and 19.6 ns placed with estimated wires, but 11.5 and 21.5 ns with a global route, where long wires slow the fetch address on its way to core 3's I-cache. The same netlist laid out with no cells in the gaps between the memories, and repaired on its routed wires at the typical corner, takes 10.4 and 22.9 ns with a global route (row Physical flow). With five of the paths behind that shortened (`be4e9700`, 2026-12-25) it takes 11.6 and 23.3 ns mapped, 10.03 and 20.6 ns with a global route, and with CLZ and CLO counted in a tree (`b42872f0`) 10.8 and 22.6 ns mapped, 9.97 and 20.1 ns with a global route, still without a clock tree. With one, and Status.FR out of the slowest paths (`847e8b45`), it is right on the target: 9.70 ns typical on the route it was repaired on, 9.98 and 10.01 ns on two fresh ones, 20.0 to 20.9 ns slow. With the fast adders in sky130 cells and no 3- and 4-input OR cells (`b04fb6e6`, 2026-12-25) it takes 10.05 and 19.5 ns mapped, and 9.60 and 18.3 ns on a fresh global route with a clock tree: 0.4 ns to spare at the typical corner. **All placed and routed figures up to here are about 2.5 ns too fast:** they left out the coupling between neighbouring wires (row Physical flow). On wires extracted from a detailed route's first pass, `b04fb6e6` takes 10.16 ns typical (2026-12-26), just over the target; laid out once more, with long wires led around the memories and 15 gates enlarged, it takes 9.96 ns typical and 19.2 ns slow on the finished wires, and since 2026-12-27, with `DATA_IDLE_READY`, 9.70 and 19.2 ns. The flat netlist without the cache memories is slower, 27.3 and 55.8 ns, so compare runs only in the same mode | `BUG-018`; the target is 10 ns. Each core of `mips32_1x4` has a 4 KB instruction and a 4 KB data cache, 32 KB in all, against two caches of four lines before; since 2026-12-23 their tags and data are SRAM macros (next row) |
| Cache SRAMs | The tags and data of all eight L1 caches are OpenRAM macros from the PDK's `sky130_sram_macros` library, through `hdl/cache_sram_1r1w.sv` (`SRAM_MACROS=1`, the default; `0` gives flip-flops). Per core: five `sky130_sram_1kbyte_1rw1r_32x256_8` for the I-cache, one of the same for the D-cache's tags and two `sky130_sram_2kbyte_1rw1r_32x512_8` for its data. That is 32 macros and 6.85 mm² by their LEF sizes; the valid bits stay flip-flops. The FPGA builds do not define `CACHE_SRAM_MACRO` and keep their block RAM. `make sim-caches` and the three chip simulations pass on models of the macros. Against flip-flop caches in the same mapping mode (block by block, one-cycle multiply, `b40f35f` against `1548b33`): 21.20 to 11.20 mm², 19.5 to 20.0 ns a cycle typical and 39.5 to 40.2 ns slow, the CPU core setting both. In the newest netlist (`43aa94d`, mapped flat) the caches' own paths need 18.5 ns for a read (tag compare, miss, arbiter) and 15.6 ns for an address, typical. With `ICACHE_HIT_PIPE` and `ADDRESS_PIPE` (2026-12-24) that is 12.5 ns and 15.2 ns | A macro reads after the clock's falling edge, so the logic behind a cache read has half a period; at 10 ns that path misses by 1.2 ns. The library's `.lib` files are typical-corner only and come from OpenRAM's analytical model, so slow-corner timing of the caches is unknown. OpenRAM's log for the 32x256 macro records 10 Magic DRC errors. No placement, power hookup or memory BIST (ASIC-03, ASIC-05) |
| Black boxes | Two without RTL: `ddr2_controller` and `pcie_endpoint`; and the two SRAM macros above, which have library views | MEM-06, ASIC-03; PCIe is deferred (EXT-IO-04) |
| Clock and reset | The SoC runs on the `i_clk` pin, with the reset pin synchronized to it by `reset_synchronizer`; `ddr2_controller` takes that clock and drives none. `CLK_FREQ` (100 MHz) sets UART1's rate and must match the pin | REL-01: no PLL, and `clock_reset_controller` is not instantiated |
| Boot ROM | The chip has its own program, `IADTM_1000/sw/boot_rom.S`: it checks DDR2, starts cores 1 to 3 once to count them, and puts them back in reset. The synthesis build reads it as constants (`hdl/boot_rom_image_pkg.sv`); its area is not measured | MEM-01 |
| UART1 and off-chip SRAM | On the CPU's data bus since 2026-12-22 (`FEAT-046`, closed): `ahb_to_axim`, `axim_xbar` (one master, two slaves) and an `axim_to_axil` bridge for each of `axim_sram` and `axim_uart`. The SRAM's pins are `CE#`, `OE#`, `WE#`, `LB#` and `UB#`, all active low, so a byte store changes one byte. Part chosen 2026-12-23: ISSI IS61WV25616BLL-10 (256K x 16, 10 ns, 2.4 to 3.6 V, 44-pin TSOP-II). Since then a read takes two `i_clk` (one wait state, 20 ns at 100 MHz) and a write three, with `WE#`, `LB#` and `UB#` low only in the middle one, so the address and data are steady a clock before and after the pulse (`SRAM_READ_WAIT`, `SRAM_WRITE_SETUP`, `SRAM_WRITE_PULSE`, `SRAM_WRITE_HOLD`). Data accesses only, uncached; an access to a hole in the window reads 0. Simulated, not synthesized | Pad and board delays are unknown: the read leaves about 10 ns after the part's `tAA` for both pads and the board, and the 10 ns write pulse 2 ns over its `tPWE1`. No instruction fetch from the SRAM. UART1 has no interrupt. PCIe cannot reach either |
| Simulation | `make sim` builds `asic_top` with `SYNTHESIS` and models of the two black boxes: the boot ROM prints its banner before DDR2 is ready, `DDR OK` and `CORES 4` after, and starts again after a reset (10 checks, Verilator 5.052). `make sim-cores` runs four programs at once, from DDR2 and the ROM: separate and shared data, byte writes to one word, LL/SC, interrupts between cores, eight interrupts from a running Timer0 routed to one core, a UART0 lock and repeated hold and release, with DDR2 always ready and with it stalling (34 checks each). `make sim-axi` runs `sw/axi_test.S` against a model of a 16-bit asynchronous SRAM and a UART at the pins: word, byte, halfword and unaligned stores, the SRAM's last word and the holes around it, UART1 both ways, and four cores storing bytes in the same SRAM words; the SRAM model returns wrong data in a read's first clock and counts writes without a setup and a hold clock around `WE#` (23 checks, with and without DDR2 stalls) | CPU-03, VER-01. No operating system or long random run |
| Physical flow | Trial placement only (2026-12-24, OpenROAD 26Q4, the netlist of `d875cffb`), not in the repository's flow: a 4.3 × 4.3 mm die, the 32 SRAM macros placed by hand with one corner per core, mapping's 43,102 fan-out buffers removed and rebuilt, gates resized, cells legalized. Same constraints as the mapped timing, now with wire delay: 11.8 ns typical and 22.6 ns slow with wires estimated from the placement, 12.0 and 23.0 ns with a global route; cache reads 11.7 and 23.0 ns. The same steps on `26e87540`, before `FAST_ADD`, gave 14.5 and 26.8 ns with a global route. On `0398e999`, with the TLB's duplicate check and the D-cache's tag compare registered, they gave 12.2 and 23.4 ns, cache reads 8.6 and 15.9 ns, 4.10 mm² of cells and 26 overflows. On `95283ae1` (2026-12-25) they gave 11.3 and 22.6 ns, cache reads 8.0 and 15.6 ns, 4.16 mm² of cells and 611 overflows. On `61e89a5d` (2026-12-25) wires estimated from the placement give 10.2 and 19.6 ns and a global route 11.5 and 21.5 ns, cache reads 8.6 and 15.6 ns, with 2,214 overflows. The same netlist and die with no cells allowed in the gaps between the memories (`cut_rows`, halo 35 by 52 µm, where about 18,000 had been) and timing repair at the typical corner before and after the route (2026-12-25) give 10.4 and 22.9 ns with a global route from scratch, cache reads 7.3 and 13.2 ns, and no overflows. The same steps on `b42872f0` (2026-12-25) give 9.97 and 20.1 ns, cache reads 8.3 and 15.9 ns, and no overflows. `847e8b45` (2026-12-25) also has a clock tree, 2,808 buffers with 0.32 ns between the earliest and latest clock pin, and hold repair: 10.0 and 20.0 ns, hold met at three corners, no overflows. `b04fb6e6` (2026-12-25), the same way: 9.6 and 18.3 ns with no setup repair, hold met at three corners, cache reads 8.5 and 15.5 ns, no overflows. **These figures used the library's wire capacitance, 0.084 fF/µm, without coupling between neighbouring wires; wires extracted from a detailed route have 0.18 fF/µm, and the layout that took 9.5 ns by the old estimate takes 12.4 ns on them.** With values fitted to the extracted wires, a power grid (met4 straps 1.6 µm wide every 76.8 µm, met5 8 µm every 76.59 µm), buffered resets and a strong buffer beside each of the 928 memory outputs, `b04fb6e6` placed and repaired again (2026-12-26) takes 10.03 ns on a global route and 10.16 ns on extracted wires, typical, hold met; those wires are the detailed router's first pass, and later passes stuck at about 1,200 rule violations on wires that crossed the data cache memories. With those wires led around the memories, and 15 gates enlarged on the extracted wires, the detailed route takes 9.96 ns typical and 19.2 ns slow, hold met at three corners, cache reads 9.0 and 16.2 ns. The detailed route has no rule violations left; 79 nets still break the antenna rule, from 1,507 before 2,418 protection diodes went in. Since 2026-12-27: 9.70 and 19.2 ns, and no net breaks the antenna rule any more. In the `d875cffb` run, cells take 4.07 mm² with 69,659 buffers and the global route leaves 4 overflows, against 1,464 before; without detailed routing or a power grid it is not shown to be routable. Left out before the 2026-12-26 run: reset tree, power grid, detailed routing (and, before `847e8b45`, clock tree and hold), the two black boxes, and the SRAM library's 0.04 ns maximum edge (relaxed to 1.5 ns). There is no `pnr/` directory. `make librelane` from the shared `tools.mk` is the full flow, never recorded as run here | ASIC-04 |

### 7.1. Address map as decoded

| Region | Physical address | Size | Notes |
| --- | --- | --- | --- |
| Boot ROM | `0x1FC0_0000` | 64 KiB | Physical window inside `asic_cpu_complex`, on both its data path and its instruction path (the reset fetch is served there, not by `ddr_arb`) |
| Peripherals | `0x1000_0000` | 64 KiB | Decoded by `ahb_decoder` in `asic_cpu_complex`. `periph_top` uses GPIO `0x000`, UART0 `0x040` and Timer0 `0x080` (its interrupt holds until `TIMER_STAT`, `0x08C`, is written with 1); `0x0C0` up is reserved |
| Off-chip SRAM | `0x1100_0000` | 512 KiB | `kseg1` `0xB100_0000`. The size follows `SRAM_ADDRESS_WIDTH` (18; at most 22). 16 bits wide: a word is two accesses |
| UART1 | `0x1180_0000` | 64 bytes | `kseg1` `0xB180_0000`; registers in the [`axim_uart` README](../iadtm_ip/units/axim/axim_uart/README.md). The rest of `0x1100_0000`-`0x11FF_FFFF` answers with an error inside the fabric: reads give 0, writes do nothing |
| DDR2 | `0x0000_0000` | 256 MiB | `kseg0` `0x8000_0000` and `kseg1` `0xA000_0000`, for data and fetches; simulated with all four cores in `asic_top_cores_tb`. Moved from `0x8000_0000` on 2026-12-21, which `kseg0` and `kseg1` could not reach. A data read outside these windows still gets 0 with no error, and a fetch outside the boot ROM goes to `ddr_arb` (DEC-02) |
| Interrupts and run control | `0x1FFE_0000` | 256 bytes | Inside `mips32_1x4`: interrupt routing, interrupts between cores, `START_PC` (`0x80`) and `CORE_RUN` (`0xC0`); see the [`mips32_1x4` README](../iadtm_ip/units/cpu/mips32_1x4/README.md) |

This is the current RTL, not a frozen bus map (DEC-02). As a documented MIPS implementation example, Microchip's PIC32MZ starts at virtual `0xBFC0_0000`, corresponding to physical `0x1FC0_0000`; see [processor initialization](https://developerhelp.microchip.com/xwiki/bin/view/products/mcu-mpu/32bit-mcu/PIC32/mz-arch-cpu-overview/exception-mechanism/processor-initialization/). `mips32_1x4` uses the same reset address.

### 7.2. Repository locations

| Purpose | Location |
| --- | --- |
| ASIC top | `iadtm_asic/IADTM_1000/hdl/asic_top.sv` |
| CPU complex | `iadtm_asic/IADTM_1000/hdl/asic_cpu_complex.sv`, `iadtm_ip/units/cpu/mips32_1x4/` |
| Cache memories in SRAM macros | `iadtm_asic/IADTM_1000/hdl/cache_sram_1r1w.sv`; models in `hvl/sky130_sram_models.sv` |
| CPU's fast adders in sky130 cells | `iadtm_asic/IADTM_1000/hdl/sky130_prefix_add.sv`, used by LibreLane builds (`FAST_ADD_SKY130=1`, the default) |
| Boot ROM, four-core test and SRAM/UART1 test programs | `iadtm_asic/IADTM_1000/sw/` |
| GPIO/UART0/Timer0 subsystem | `iadtm_ip/units/ahb/periph_top/` |
| AXI UART1 | `iadtm_ip/units/axim/axim_uart/` |
| SRAM interface controller | `iadtm_ip/units/axim/axim_sram/` |
| AXI fabric | `iadtm_ip/units/ahb/ahb_to_axim/`, `iadtm_ip/units/axim/axim_xbar/`, `iadtm_ip/units/axim/axim_to_axil/` |
| DDR arbiter | `iadtm_ip/units/memory/ddr_arb/` |
| Synthesis manifest and stubs | `iadtm_asic/IADTM_1000/syn/sources.mk`, `blackbox_stubs.sv` (`asic_top.ys` is no longer used by the Makefile) |
| Testbenches | `iadtm_asic/IADTM_1000/hvl/`: `asic_top_tb.sv`, `asic_top_cores_tb.sv`, `asic_top_axi_tb.sv`, and the black box models in `asic_top_models.sv` |
| Trial layouts: scripts, reports and results | [`iadtm_asic/IADTM_1000/layout/`](IADTM_1000/layout/README.md) |
| Tool pins | `iadtm_asic/IADTM_1000/syn/tools.lock`, checked by `tool_manifest.sh` |
| Build entry point | `iadtm_asic/IADTM_1000/Makefile` |
| Existing diagram | `iadtm_asic/IADTM_1000/doc/CHIP_DESIGN_REV0.vsdx` |

Build targets (`make help` lists them):

```bash
cd iadtm_asic/IADTM_1000
make check               # Verilator elaboration, no simulation
make sim                 # boots asic_top in Verilator with models of the black boxes
make sim-cores           # four-core test on asic_top, with DDR2 always ready and stalling
make sim-caches          # mips32_1x4's cache and coherency checks on the SRAM macro caches
make boot_rom            # rebuilds the boot ROM from sw/boot_rom.S (MIPS binutils)
make check-fast-add      # proves the sky130 cell adders equal to the generic ones
make check-warnings      # the same with all lint warnings, counted by category
make check-tools         # installed tools against syn/tools.lock
make synth-generic       # technology-independent synthesis with cell counts
make synthesize_design   # LibreLane synthesis to sky130 (default target)
make clean               # remove syn/out/, .librelane_prep/ and runs/
```

`synthesize_design` runs `check-tools` first and stops if a version differs from `tools.lock`, or if the SRAM macros' LEF, GDS or `.lib` files are not in `SRAM_MACRO_LIBRARY` (by default the PDK's `libs.ref/sky130_sram_macros`). It uses LibreLane's `AREA 3` strategy, as `mips32_1x2` does: the default was stopped unfinished after 7.5 hours on that unit's FPU.

## 8. Standards and reference register

Links identify relevant standards, specifications, algorithms, or implementation guidance. They are not conformance claims. Freeze the edition, profile, amendments, errata, test vectors, and applicable licensing/access terms when a feature is promoted. The references carried forward from the source have not undergone a complete edition or link audit; no “latest edition” claim is made.

| Applies to | References | Use |
| --- | --- | --- |
| MATH-01 | [IEEE 754-2019](https://standards.ieee.org/ieee/754/6210/) | Floating-point behavior; document the supported profile and deviations |
| MATH-03, EXT-MATH-01 | [Volder CORDIC](https://doi.org/10.1109/TEC.1959.5222693), [Walther unified algorithm](https://doi.org/10.1145/1478786.1478840) | Algorithm references, not interface standards |
| DSP-03, DSP-05 | [Hogenauer CIC](https://doi.org/10.1109/TASSP.1981.1163535), [Cooley–Tukey FFT](https://doi.org/10.1090/S0025-5718-1965-0178586-1) | Algorithm references |
| IO-04, DSP-06 | [IEEE 802.3](https://www.ieee802.org/3/) | Ethernet MAC/FCS and selected interface/profile requirements |
| EXT-DSP-02 | [CCSDS SLS publications](https://ccsds.org/publications/sls/), [3GPP TS 38.212](https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3214) | Selected TM coding or 5G channel-coding profiles |
| SEC-01 | [FIPS 197](https://csrc.nist.gov/pubs/fips/197/final), [SP 800-38A](https://csrc.nist.gov/pubs/sp/800/38/a/final), [SP 800-38D](https://csrc.nist.gov/pubs/sp/800/38/d/final) | AES, CTR, and GCM/GMAC |
| SEC-02 | [FIPS 180-4](https://csrc.nist.gov/pubs/fips/180-4/upd1/final), [HMAC reference](https://csrc.nist.gov/pubs/fips/198-1/final), [RFC 5869](https://www.rfc-editor.org/rfc/rfc5869) | SHA-2, HMAC, HKDF; confirm the applicable HMAC publication at profile freeze |
| SEC-03 | [SP 800-90B](https://csrc.nist.gov/pubs/sp/800/90/b/final), [SP 800-90A Rev. 1](https://csrc.nist.gov/pubs/sp/800/90/a/r1/final), [BSI AIS 20/31 overview](https://csrc.nist.gov/Presentations/2023/overview-of-ais-2031) | Entropy-source and DRBG requirements; optional evaluation background |
| SEC-05 | [SP 800-193](https://csrc.nist.gov/pubs/sp/800/193/final) | Firmware resilience guidance |
| EXT-MEM-02, EXT-SEC-01 | [SP 800-38B](https://csrc.nist.gov/pubs/sp/800/38/b/upd1/final), [38C](https://csrc.nist.gov/pubs/sp/800/38/c/upd1/final), [38E](https://csrc.nist.gov/pubs/sp/800/38/e/final), [38F](https://csrc.nist.gov/pubs/sp/800/38/f/final), [IEEE 1619](https://standards.ieee.org/ieee/1619/11552/) | CMAC, CCM, XTS, and key wrapping; confidentiality does not by itself establish memory integrity/replay protection |
| EXT-SEC-01 | [RFC 8439](https://www.rfc-editor.org/rfc/rfc8439), [FIPS 202](https://csrc.nist.gov/pubs/fips/202/final), [SP 800-108](https://csrc.nist.gov/pubs/sp/800/108/r1/upd1/final) | ChaCha20–Poly1305, SHA-3/SHAKE, and PRF-based KDFs |
| EXT-SEC-02 | [FIPS 186-5](https://csrc.nist.gov/pubs/fips/186-5/final), [RFC 8017](https://www.rfc-editor.org/rfc/rfc8017), [SP 800-186](https://csrc.nist.gov/pubs/sp/800/186/final), [SP 800-56A](https://csrc.nist.gov/pubs/sp/800/56/a/r3/final), [RFC 7748](https://www.rfc-editor.org/rfc/rfc7748), [RFC 8032](https://www.rfc-editor.org/rfc/rfc8032) | RSA, elliptic-curve signatures/key establishment, X25519/X448, and EdDSA |
| EXT-SEC-03 | [FIPS 203](https://csrc.nist.gov/pubs/fips/203/final), [FIPS 204](https://csrc.nist.gov/pubs/fips/204/final), [FIPS 205](https://csrc.nist.gov/pubs/fips/205/final), [SP 800-208](https://csrc.nist.gov/pubs/sp/800/208/final), [RFC 8554](https://www.rfc-editor.org/rfc/rfc8554) | ML-KEM, ML-DSA, SLH-DSA, and stateful hash-based signatures |
| EXT-SEC-04 | [IEEE 802.1AE](https://1.ieee802.org/security/802-1ae/), [RFC 4303](https://www.rfc-editor.org/rfc/rfc4303), [RFC 8446](https://www.rfc-editor.org/rfc/rfc8446), [3GPP TS 33.501](https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3169) | MACsec, ESP, TLS 1.3, and selected 5G security profiles |
| EXT-SEC-05 | [TCG DICE](https://www.trustedcomputinggroup.org/work-groups/dice), [TCG TPM](https://www.trustedcomputinggroup.org/work-groups/tpm), [ISO/IEC 17825](https://webstore.iec.ch/en/publication/91140) | Attestation/TPM architecture and non-invasive attack testing |
| EXT-GFX-01 | [Porter–Duff compositing](https://doi.org/10.1145/964965.808606), [OpenVG 1.1](https://registry.khronos.org/OpenVG/specs/openvg-1.1.pdf) | Compositing algorithm and optional software API |
| EXT-GFX-02 | [MIPI DSI](https://www.mipi.org/specifications/dsi), [DSI-2](https://www.mipi.org/specifications/dsi-2), [HDMI](https://www.hdmi.org/spec/index), [DisplayPort](https://www.displayport.org/faq/), [VESA standards](https://vesa.org/standards-specifications/), [TI LVDS panel reference](https://edgeworker.ti.com/lit/pdf/slaa592) | Select exact display protocol, revision, PHY, and pixel mapping; prior HDMI 2.1/DisplayPort 2.1 labels were candidate targets |
| EXT-GFX-03 | [MIPI CSI-2](https://www.mipi.org/specifications/csi-2), [BT.601](https://www.itu.int/rec/r-rec-bt.601/), [BT.709](https://www.itu.int/rec/R-REC-BT.709), [BT.2020](https://www.itu.int/rec/R-REC-BT.2020), [BT.2100](https://www.itu.int/rec/R-REC-BT.2100), [ST 2084](https://pub.smpte.org/latest/st2084/st2084-2014.pdf) | Camera transport, colorimetry, and HDR transfer functions |
| EXT-GFX-04 | [T.81 JPEG](https://www.itu.int/rec/T-REC-T.81), [T.871 JFIF](https://www.itu.int/rec/T-REC-T.871), [CIPA Exif](https://www.cipa.jp/e/std/std-sec.html), [T.800 JPEG 2000](https://www.itu.int/rec/T-REC-T.800), [T.87 JPEG-LS](https://www.itu.int/rec/T-REC-T.87), [JPEG XS](https://jpeg.org/jpegxs/) | Codec/interchange references; select encode/decode profiles separately |
| EXT-GFX-05 | [H.264](https://www.itu.int/rec/T-REC-H.264), [H.265](https://www.itu.int/rec/T-REC-H.265), [H.266](https://www.itu.int/rec/T-REC-H.266), [AV1](https://aomedia.org/specifications/av1/) | Video codec specifications |
| EXT-GFX-06 | [CCSDS 121.0-B-3](https://ccsds.org/Pubs/121x0b3.pdf), [122.0-B-2](https://public.ccsds.org/Pubs/122x0b2.pdf), [123.0-B-2](https://public.ccsds.org/Pubs/123x0b2.pdf), [active catalogue](https://ccsds.org/publications/allpubs/) | Space compression profiles; check applicable issues and corrigenda |
| EXT-CERT-01 | [FIPS 140-3](https://csrc.nist.gov/pubs/fips/140-3/final), [ISO security catalogue](https://www.iso.org/ics/35.030/x/), [PSA Certified](https://www.psacertified.org/getting-certified/) | Candidate security evaluation schemes; add exact SESIP/safety references if selected |
| ASIC-02 through ASIC-04 | [SKY130 documentation](https://skywater-pdk.readthedocs.io/en/main/), [macro integration](https://librelane.readthedocs.io/en/latest/usage/using_macros.html), [physical flow/signoff](https://librelane.readthedocs.io/en/latest/getting_started/newcomers/index.html) | Implementation guidance; pin actual process/flow releases and project signoff rules |

Project-defined interfaces still need specifications: register ABI, DMA descriptors, streaming formats, fixed-point conventions, error records, and recovery. Add exact bus, CAN, USB, storage, timing, and safety references when those profiles are selected.

## 9. Acronyms

| Acronym | Meaning |
| --- | --- |
| ABI / ISA | Application Binary Interface / Instruction Set Architecture |
| AMP / SMP | Asymmetric / Symmetric Multiprocessing |
| CDC / RDC | Clock-Domain Crossing / Reset-Domain Crossing |
| DMA / TCM | Direct Memory Access / Tightly Coupled Memory |
| ECC / MPU | Error-Correcting Code / Memory Protection Unit |
| FPU / DSP / SIMD | Floating-Point Unit / Digital Signal Processing / Single Instruction, Multiple Data |
| PHY / PDK | Physical-Layer Transceiver / Process Design Kit |
| ADC / DAC / PWM | Analog-to-Digital Converter / Digital-to-Analog Converter / Pulse-Width Modulation |
| DFT / BIST | Design for Test / Built-In Self-Test |
| DRC / LVS / STA | Design Rule Checking / Layout Versus Schematic / Static Timing Analysis |
| TRNG / DRBG | True Random Number Generator / Deterministic Random Bit Generator |
| TSN / PTP | Time-Sensitive Networking / Precision Time Protocol |
| SIL / ASIL | Safety Integrity Level / Automotive Safety Integrity Level |

