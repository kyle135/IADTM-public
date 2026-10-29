# IADTM — ASIC Development Tracking

This file is the single source of truth for ASIC-specific development across the
`iadtm_asic/` subtree. It is updated after each milestone and reflects the current
implementation state of the **IADTM_1000** ASIC target.

Planning state: ✅ Done &nbsp;|&nbsp; 🔧 In Progress &nbsp;|&nbsp; ❌ Not Started &nbsp;|&nbsp; ⚠️ Blocked

Maturity uses the repository-wide evidence ladder: **Stub**, **Behavioral**,
**Simulation Verified**, **Synthesized**, **Timing Closed**, and **Hardware
Verified**.

| Acronym	    | Meaning                           |
| ----------- | --------------------------------- |
| MCU	        | Microcontroller Unit              |
| FPU	        | Floating-Point Unit               |
| DSP	        | Digital Signal Processing         |
| SIMD	      | Single Instruction, Multiple Data |
| NPU	        | Neural Processing Unit            |
| TCM	        | Tightly-Coupled Memory            |
| ECC	        | Error-Correcting Code             |
| MPU	        | Memory Protection Unit            |
| DMA	        | Direct Memory Access              |
| ADC         | Analog-to-Digital                 |
| DAC         | Digital-to-Analog Converter       |
| PWM	        | Pulse-Width Modulation            |
| PHY	        | Physical-layer transceiver        |
| TSN	        | Time-Sensitive Networking         |
| HSM	        | Hardware Security Module          |
| PSA	        | Platform Security Architecture    |
| SIL         | Safety Integrity Level            |
| ASIL	      |  Automotive SIL                   |

---

- 1. Compute
  - 1.1. High-end core: Arm Cortex-M7, M55, or M85 running at about 400 MHz to 1 GHz. A few parts are RISC-V instead.
  - 1.2. Dual or heterogeneous cores: for example an M7 paired with an M4 or M33. One core handles real-time control and the other runs the application or connectivity stack.
  - 1.3. Double-precision FPU and DSP/SIMD extensions. The M55 and M85 add Helium (MVE, the M-Vector Extension), which is 128-bit vector processing.
- 1.4. On-chip NPU for edge AI: Arm Ethos-U55/U65, ST Neural-ART, or a vendor's own design. These deliver roughly 0.1 to 1+ TOPS (trillions of operations per second).
# Flagship SoC Microcontroller — Compute and Hardware Accelerators

**Revision:** 0.1 — working feature specification  
**Date:** October 28, 2026  
**CPU baseline:** Four 32-bit MIPS cores

This document combines the initial feature inventory with the proposed accelerator expansion. The four-core MIPS CPU choice is confirmed. Accelerator capabilities are design candidates; their implementation priority, capacities, performance, and resource budgets require allocation before implementation.

The standalone NPU item has been removed. Hardware Accelerators is now Section 1.4, formerly Section 1.5. General-purpose matrix and vector arithmetic remains part of the math accelerator family.

References are linked beside the relevant features. Standards, algorithm papers, interface specifications, implementation guidance, and certification schemes are identified separately. Some publisher links provide a public description while the full specification requires purchase or membership. A linked document is a reference, not a claim of implemented compliance. Freeze the applicable edition, profile, amendments, and errata for each implemented block.

## 1. Compute

### 1.1. Four-core 32-bit MIPS CPU complex

- Four CPU cores implementing a selected 32-bit MIPS ISA revision.
- Specify the exact ISA revision, ABI, endianness, privilege model, exceptions, and interrupt behavior.
- Define private and shared caches, local memories, and the shared-memory architecture.
- Specify reset, boot, secondary-core startup, debug, and per-core interrupt routing.
- Establish CPU and interconnect clock targets against the selected FPGA or ASIC technology. The original 400 MHz–1 GHz planning range is not a validated implementation frequency.

### 1.2. Multicore execution and workload partitioning

- Support a defined execution model: symmetric multiprocessing, asymmetric multiprocessing, or an explicitly supported combination.
- Allow workload partitioning among real-time control, application processing, communications, and accelerator management.
- Define interprocessor interrupts, mailboxes, atomic synchronization, and memory-ordering rules.
- Specify core-to-core cache coherency or the required software cache-maintenance protocol.
- Define shared-resource arbitration and interrupt affinity for time-sensitive workloads.
- CPU role assignments are software configuration choices until the application architecture is frozen.

### 1.3. CPU floating-point, DSP, and SIMD capability

- Retain double-precision floating-point capability as a design objective; specify whether it is provided by per-core FPUs, a shared accelerator, or both.
- Specify single- and double-precision operations, rounding modes, exception behavior, and context-switch requirements.
- Select DSP/SIMD extensions compatible with the chosen MIPS implementation. Define lane widths, packed arithmetic, saturation, and multiply-accumulate behavior.
- Specify the distinction between CPU instructions and memory-mapped accelerator operations.
- Arm Helium/MVE is not part of this MIPS CPU definition.

**Arithmetic standard:** [IEEE 754-2019 — Floating-Point Arithmetic](https://standards.ieee.org/ieee/754/6210/). State the supported conformance profile; any reduced-precision or flush-to-zero modes need explicit semantics.

### 1.4. Hardware Accelerators

#### 1.4.1. CORDIC, scalar, vector, and matrix math

##### 1.4.1.1. CORDIC engine

- Circular, linear, and hyperbolic coordinate modes, with rotation and vectoring operations.
- Circular rotation for sine/cosine generation; circular vectoring for magnitude and phase/atan2.
- Extended function support for multiply/divide, sinh/cosh, logarithm, exponential, and square root where the selected mode and range-reduction scheme support them.
- Programmable iteration count and documented precision/latency tradeoffs.
- Explicit angle representation, fixed-point Q format, input range, convergence limits, quadrant handling, and gain compensation.
- Document zero-vector behavior, overflow, rounding, and saturation.
- Use shift/add/subtract iterations; specify any additional scaling hardware separately.

**Algorithm references, not formal standards:** [Volder, 1959 — The CORDIC Trigonometric Computing Technique](https://doi.org/10.1109/TEC.1959.5222693); [Walther, 1971 — A Unified Algorithm for Elementary Functions](https://doi.org/10.1145/1478786.1478840).

##### 1.4.1.2. Floating-point and fixed-point arithmetic

- Floating-point add, subtract, multiply, divide, square root, reciprocal, and fused multiply-add.
- Specify supported formats from binary16, binary32, and binary64; allocate throughput separately for each format.
- Define NaN, infinity, signed-zero, subnormal, exception, and rounding behavior.
- For approximate reciprocal or square root, state the error bound and any refinement steps.
- Fixed-point arithmetic with configurable binary-point position, widened intermediates, rounding, saturation, and overflow reporting.

**Standard:** [IEEE 754-2019](https://standards.ieee.org/ieee/754/6210/). Fixed-point Q formats require a project-defined numerical contract, including whether the sign bit is counted in the integer width.

##### 1.4.1.3. Vector and matrix/MAC engine

- Real and complex multiply-accumulate, dot product, magnitude-squared, vector sum, minimum/maximum, and indexed minimum/maximum.
- Matrix multiplication, matrix-vector multiplication, and transpose.
- Tiled execution for matrices larger than local memory; programmable dimensions, strides, and leading dimensions.
- Explicit real/complex data layouts and conjugation controls.
- Define supported integer and floating-point formats, accumulator width, reduction order, and conversion behavior.
- Candidate compact formats include INT8, INT16, FP16, and BF16. Their inclusion, packing, scaling, and accumulation rules are separate design choices; they do not define an accelerator interface standard.
- Support general numerical workloads such as beamforming and the matrix operations used by estimation and control algorithms.
- Allow all four MIPS cores to submit work through the common accelerator interface.

#### 1.4.2. Filtering, DSP, transforms, and channel coding

##### 1.4.2.1. FIR and IIR filters

- FIR implementations: direct, transposed, symmetric, and polyphase forms as appropriate to the resource/throughput target.
- Programmable coefficients, tap count, data width, coefficient width, and output scaling.
- Cascaded biquad IIR sections with explicitly defined state precision and overflow behavior.
- Independent multichannel history/state storage.
- Active and pending coefficient banks, with atomic changes at a selected sample or frame boundary.
- Defined reset, state initialization, flush, and stream-discontinuity behavior.

**Reference classification:** FIR/IIR structures are algorithm families. Their numerical behavior and programming interfaces are project-defined unless a specific application standard imposes requirements.

##### 1.4.2.2. Decimation, interpolation, and resampling

- CIC decimator/interpolator with programmable rate, stage count, and differential delay within supported limits.
- Explicit CIC gain, internal bit growth, truncation, and output scaling; compensation FIR where required by the passband specification.
- Half-band and rational polyphase conversion.
- Farrow fractional-delay processing for timing-offset correction and fractional-rate conversion.
- Define filter state across rate changes, coefficient changes, stalls, and frame boundaries.

**Algorithm reference:** [Hogenauer, 1981 — An Economical Class of Digital Filters for Decimation and Interpolation](https://doi.org/10.1109/TASSP.1981.1163535).

##### 1.4.2.3. NCO/DDS and complex mixing

- Programmable phase accumulator, phase increment, initial phase, and phase offset.
- Sine/cosine generation using a lookup table, CORDIC, or another explicitly characterized method.
- Phase-continuous frequency changes and synchronized multichannel updates.
- Real-to-complex and complex-to-complex mixing for digital downconversion/upconversion.
- Specify phase truncation, amplitude precision, output rounding, and spectral-performance targets.

##### 1.4.2.4. FFT/IFFT and DCT/IDCT

- Configurable FFT/IFFT lengths and supported radix configurations.
- Streaming or iterative execution, with documented buffering and backpressure behavior.
- Windowing, twiddle-factor precision, scaling schedules, and optional block-floating-point operation.
- Natural or permuted output order, with an explicit permutation definition.
- Overflow reporting and documented transform normalization.
- 8×8 DCT/IDCT support for JPEG processing, with specified coefficient precision and reconstruction accuracy.

**Algorithm reference:** [Cooley and Tukey, 1965 — An Algorithm for the Machine Calculation of Complex Fourier Series](https://doi.org/10.1090/S0025-5718-1965-0178586-1).

**Application standard for JPEG DCT usage:** [ITU-T T.81 / ISO/IEC 10918-1](https://www.itu.int/rec/T-REC-T.81). This defines JPEG coding processes; it is not a general FFT accelerator standard.

##### 1.4.2.5. Adaptive filtering and estimation

- LMS/NLMS coefficient updates with programmable step size, normalization, and update cadence.
- Define coefficient precision, convergence-related bounds, and state storage.
- Matrix primitives supporting RLS and Kalman-filter workloads.
- Specify whether complete algorithms or only selected arithmetic kernels execute in hardware.
- Include numerical-stability and reference-model requirements for any implemented matrix factorization or solve operation.

##### 1.4.2.6. CRC and FEC engines

| Engine | Proposed capability | Standard or reference |
| --- | --- | --- |
| CRC-16 / CRC-32 | Programmable polynomial, initial value, reflection, final XOR, and byte ordering | [IEEE 802.3 Ethernet standards](https://www.ieee802.org/3/) for Ethernet CRC-32/FCS. Select an explicit profile for every CRC-16 variant. |
| Convolutional codec | Encoder and Viterbi decoder; selectable supported puncturing and soft-input precision | [CCSDS 131.0-B — TM Synchronization and Channel Coding](https://ccsds.org/publications/sls/) |
| Reed–Solomon codec | Encoder/decoder; explicit field polynomial, symbol basis, block size, and interleaving | [CCSDS 131.0-B](https://ccsds.org/publications/sls/) for selected space-link profiles |
| LDPC codec | Encoder and iterative decoder; explicit code family, block sizes, rates, and iteration limits | [CCSDS 131.0-B](https://ccsds.org/publications/sls/); [3GPP TS 38.212](https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3214) for selected 5G NR profiles |
| Turbo codec | Encoder and iterative decoder; explicit interleaver, code rate, termination, and iteration limits | [CCSDS 131.0-B](https://ccsds.org/publications/sls/) for selected space-link profiles |
| Polar codec — conditional on 5G scope | Explicit supported control-channel profiles and block sizes | [3GPP TS 38.212 — NR Multiplexing and Channel Coding](https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3214) |

- Keep convolutional/Viterbi, LDPC, and turbo as distinct entries. “Viterbi LDPC” and “Viterbi Turbo” are not the intended engine names.
- Specify whether throughput is measured in coded bits or information bits, and include decoder-iteration assumptions.
- Define error flags, early termination, failed-decoding behavior, and output-valid qualification.
- Freeze exact CCSDS and 3GPP editions and profiles. The linked CCSDS catalogue supplies active publications; its listed TM coding issue at document preparation is 131.0-B-6.

#### 1.4.3. Cryptography and security engines

##### 1.4.3.1. Symmetric encryption and authentication

- AES with 128-, 192-, and 256-bit keys, with per-mode key-size restrictions documented.
- Descriptor-based operation, scatter/gather input/output, and partial-block handling appropriate to each mode.
- Explicit IV/nonce, counter, tweak, associated-data, and authentication-tag interfaces.
- Protected intermediate state and context switching.
- Authenticated-decryption output remains unavailable to consumers until authentication succeeds, using an explicit staging or access-control mechanism.

| Function | Standards link | Scope |
| --- | --- | --- |
| AES primitive | [FIPS 197](https://csrc.nist.gov/pubs/fips/197/final) | AES block cipher |
| CTR and CBC | [NIST SP 800-38A](https://csrc.nist.gov/pubs/sp/800/38/a/final) | Confidentiality modes |
| CMAC | [NIST SP 800-38B](https://csrc.nist.gov/pubs/sp/800/38/b/upd1/final) | Message authentication |
| CCM | [NIST SP 800-38C](https://csrc.nist.gov/pubs/sp/800/38/c/upd1/final) | Authenticated encryption |
| GCM / GMAC | [NIST SP 800-38D](https://csrc.nist.gov/pubs/sp/800/38/d/final) | Authenticated encryption / authentication |
| XTS-AES | [NIST SP 800-38E](https://csrc.nist.gov/pubs/sp/800/38/e/final); [IEEE 1619-2025](https://standards.ieee.org/ieee/1619/11552/) | Storage confidentiality; freeze the applicable edition for conformance |
| Key Wrap | [NIST SP 800-38F](https://csrc.nist.gov/pubs/sp/800/38/f/final) | Key wrapping |
| ChaCha20–Poly1305 | [RFC 8439](https://www.rfc-editor.org/rfc/rfc8439) | Stream cipher and authenticated-encryption construction |

##### 1.4.3.2. Hashing, HMAC, and key derivation

- SHA-2 and SHA-3 hash engines; SHAKE extendable-output functions.
- Streaming updates, incremental hashing, protected context save/restore, and finalization commands.
- HMAC and supported key-derivation constructions.
- Specify digest variants, output lengths, message-length limits, padding behavior, and byte ordering.

| Function | Standard or specification |
| --- | --- |
| SHA-2 | [FIPS 180-4 — Secure Hash Standard](https://csrc.nist.gov/pubs/fips/180-4/upd1/final) |
| SHA-3 and SHAKE | [FIPS 202](https://csrc.nist.gov/pubs/fips/202/final) |
| HMAC | [FIPS 198-1](https://csrc.nist.gov/pubs/fips/198-1/final) |
| KDF using pseudorandom functions | [NIST SP 800-108 Rev. 1, updated edition](https://csrc.nist.gov/pubs/sp/800/108/r1/upd1/final) |
| HKDF | [RFC 5869](https://www.rfc-editor.org/rfc/rfc5869) |

**Revision tracking:** NIST proposes moving the HMAC specification to [SP 800-224](https://csrc.nist.gov/pubs/sp/800/224/ipd), whose linked publication is a draft. Select the final applicable reference when the security profile is frozen.

##### 1.4.3.3. Public-key accelerator

- Montgomery modular multiplication and modular exponentiation for RSA workloads.
- Elliptic-curve point multiplication and required finite-field operations.
- Specify supported key sizes, curves, signature formats, validation checks, and scratch-memory requirements.
- Candidate capabilities: RSA, ECDSA, ECDH, X25519, and Ed25519, each with a separate capability declaration.

**Standards/specifications:** [FIPS 186-5 — Digital Signature Standard](https://csrc.nist.gov/pubs/fips/186-5/final); [RFC 8017 — PKCS #1 / RSA](https://www.rfc-editor.org/rfc/rfc8017); [NIST SP 800-186 — Elliptic Curve Domain Parameters](https://csrc.nist.gov/pubs/sp/800/186/final); [NIST SP 800-56A Rev. 3 — Discrete-Logarithm Key Establishment](https://csrc.nist.gov/pubs/sp/800/56/a/r3/final); [RFC 7748 — X25519/X448](https://www.rfc-editor.org/rfc/rfc7748); [RFC 8032 — EdDSA](https://www.rfc-editor.org/rfc/rfc8032).

##### 1.4.3.4. TRNG and DRBG

- Hardware entropy source with startup and continuous health tests.
- Conditioning, entropy accounting, startup-ready status, and explicit health-failure reporting.
- DRBG seeded and reseeded from the entropy subsystem, with protected internal state.
- Define reseed policy, request limits, power-state transitions, and failure handling.

**Standards/evaluation references:** [NIST SP 800-90B — Entropy Sources](https://csrc.nist.gov/pubs/sp/800/90/b/final); [NIST SP 800-90A Rev. 1 — DRBGs](https://csrc.nist.gov/pubs/sp/800/90/a/r1/final); [BSI AIS 31 — Physical Random Number Generator Evaluation](https://www.bsi.bund.de/SharedDocs/Downloads/DE/BSI/Zertifizierung/Interpretationen/AIS_31_pdf.pdf?__blob=publicationFile). A [BSI-authored AIS 20/31 overview hosted by NIST](https://csrc.nist.gov/Presentations/2023/overview-of-ais-2031) provides supplementary background. Select the exact BSI functionality class and edition if that evaluation is required.

##### 1.4.3.5. Post-quantum and hash-based signature acceleration

- ML-KEM key encapsulation and decapsulation.
- ML-DSA signature generation and verification.
- SLH-DSA hash-based signatures.
- LMS/HSS support for selected boot or firmware-authentication workflows.
- Specify parameter sets, signing versus verification support, scratch space, latency, and error handling.
- For stateful signing, define persistent signing-state management and protection against state reuse.

**Standards/specifications:** [FIPS 203 — ML-KEM](https://csrc.nist.gov/pubs/fips/203/final); [FIPS 204 — ML-DSA](https://csrc.nist.gov/pubs/fips/204/final); [FIPS 205 — SLH-DSA](https://csrc.nist.gov/pubs/fips/205/final); [NIST SP 800-208 — Stateful Hash-Based Signatures](https://csrc.nist.gov/pubs/sp/800/208/final); [RFC 8554 — LMS/HSS](https://www.rfc-editor.org/rfc/rfc8554).

##### 1.4.3.6. Root of trust and key manager

- Secure boot and authenticated firmware update.
- OTP/eFuse provisioning, optional PUF-based key derivation, protected key storage, and key ladders.
- Protected key slots with algorithm, operation, lifecycle, and requester permissions.
- Debug authorization/lock, anti-rollback state, and controlled recovery.
- Key zeroization and defined behavior across reset, fault, and power transitions.
- Access control covering CPU cores and DMA requesters.

| Reference | Role in the design |
| --- | --- |
| [NIST SP 800-193](https://csrc.nist.gov/pubs/sp/800/193/final) | Firmware protection, detection, and recovery guidance |
| [TCG DICE](https://www.trustedcomputinggroup.org/work-groups/dice) | Device identity and attestation architecture references |
| [TCG TPM specifications](https://www.trustedcomputinggroup.org/work-groups/tpm); [ISO/IEC 11889-1:2015](https://committee.iso.org/cms/live/live/en/sites/isoorg/contents/data/standard/06/65/66510.html) | TPM architecture and commands if TPM compatibility is selected; use the applicable parts of the library |
| [FIPS 140-3](https://csrc.nist.gov/pubs/fips/140-3/final) | Cryptographic-module security and validation requirements |
| [ISO/IEC 15408 family — ISO catalogue](https://www.iso.org/ics/35.030/x/) | Common Criteria evaluation framework |
| [PSA Certified](https://www.psacertified.org/getting-certified/) | Candidate security evaluation scheme |

Algorithm acceleration, root-of-trust functionality, TPM compatibility, and certification are separate deliverables. Define the desired certification boundary and level explicitly.

##### 1.4.3.7. Inline memory encryption

- Candidate AES-XTS or AES-CTR encryption on the external-memory path.
- Define protected address ranges, address-to-tweak/counter mapping, key domains, partial writes, and reset behavior.
- For CTR, define counter uniqueness across writes under a key; an address-only counter reused for changing plaintext is insufficient.
- Specify integrity and replay protection separately if required.
- Reference [SP 800-38A for CTR](https://csrc.nist.gov/pubs/sp/800/38/a/final) and [SP 800-38E for XTS](https://csrc.nist.gov/pubs/sp/800/38/e/final). These confidentiality modes alone do not provide authenticated memory or replay protection.

##### 1.4.3.8. Protocol offload

| Protocol/function | Reference |
| --- | --- |
| MACsec | [IEEE 802.1AE](https://1.ieee802.org/security/802-1ae/) |
| IPsec ESP | [RFC 4303](https://www.rfc-editor.org/rfc/rfc4303) |
| TLS 1.3 | [RFC 8446](https://www.rfc-editor.org/rfc/rfc8446) |
| 5G security integration; selected SNOW 3G, ZUC, and AES suites | [3GPP TS 33.501](https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3169), including its referenced algorithm specifications |

- Specify hardware/software responsibility for parsing, encryption, authentication, sequence numbers, replay windows, and session management.
- State whether TLS support covers record protection, handshake acceleration, or both.
- Define “line rate” for explicit interfaces, packet sizes, concurrency, and cipher suites.

##### 1.4.3.9. Side-channel and fault hardening

- Candidate measures: masking, operation shuffling, secret-independent execution where applicable, fault detection, and protected error response.
- Define the attack model, protected operations, entropy requirements, and verification methods.
- Use [ISO/IEC 17825:2024](https://webstore.iec.ch/en/publication/91140) as a non-invasive attack-testing reference where applicable.
- Map hardening requirements to the selected FIPS 140-3 or Common Criteria evaluation target. These schemes do not universally mandate every listed countermeasure.

#### 1.4.4. SPRITE_ENGINE, display, imaging, and compression

##### 1.4.4.1. Sprite engine and 2D graphics

- Sprite descriptors: position, size, source address, stride, pixel format, priority, transparency, and clipping.
- BitBLT, fills, line and rectangle drawing, raster operations, alpha blending, scaling, and rotation.
- Pixel-format conversion including ARGB8888, RGB565, and explicitly defined YCbCr/YUV layouts.
- Command lists and defined behavior for overlapping source and destination regions.
- Specify straight versus premultiplied alpha, blending arithmetic, rounding, and color-space assumptions.

**Algorithm reference:** [Porter and Duff, 1984 — Compositing Digital Images](https://doi.org/10.1145/964965.808606).

**Optional software API:** [Khronos OpenVG 1.1 specification](https://registry.khronos.org/OpenVG/specs/openvg-1.1.pdf). API support requires a software/driver implementation in addition to hardware primitives.

##### 1.4.4.2. Display controller and compositor

- Multilayer overlay with per-layer position, format, alpha, scaling, and priority.
- Gamma correction, color-space conversion, and timing generation.
- Atomic layer and timing updates at defined frame boundaries.
- Double/triple buffering, completion fences, tearing prevention, and underrun reporting.
- Specify the number of simultaneously active outputs and shared memory-bandwidth requirements.

| Candidate output | Specification/reference | Required implementation decisions |
| --- | --- | --- |
| MIPI DSI | [MIPI DSI](https://www.mipi.org/specifications/dsi); [DSI-2](https://www.mipi.org/specifications/dsi-2) if selected | Protocol generation, command/video modes, PHY, lanes, and link rate |
| HDMI 2.1 capability target | [HDMI specification access](https://www.hdmi.org/spec/index); [HDMI Forum version/access FAQ](https://hdmiforum.org/about/faq/) | Exact licensed revision, supported features, PHY, link rates, color formats, and audio scope |
| DisplayPort 2.1 capability target | [VESA DisplayPort specification information](https://www.displayport.org/faq/) | Exact 2.1-family revision, lanes, link rates, training, and PHY |
| eDP | [VESA standards](https://vesa.org/standards-specifications/); [eDP 1.5 publication](https://vesa.org/featured-articles/vesa-publishes-embedded-displayport-standard-version-1-5/) | Revision, panel features, lanes, and link rate |
| LVDS panel output | TIA-644 electrical signaling; [TI technical reference](https://edgeworker.ti.com/lit/pdf/slaa592) | Panel serialization, bit mapping, clocking, voltage levels, and connector |

The HDMI 2.1 and DisplayPort 2.1 labels are retained as capability targets from the feature list, not assertions that those are the latest published revisions. LVDS electrical signaling does not itself define the panel pixel mapping.

##### 1.4.4.3. Color-space and HDR processing

- RGB ↔ YCbCr conversion with programmable matrix coefficients and explicit signal ranges.
- Tone mapping, transfer functions, and defined internal precision.
- Specify chroma siting, subsampling, rounding, clipping, and metadata handling.

**Standards:** [ITU-R BT.601](https://www.itu.int/rec/r-rec-bt.601/), [BT.709](https://www.itu.int/rec/R-REC-BT.709), and [BT.2020](https://www.itu.int/rec/R-REC-BT.2020); [SMPTE ST 2084:2014 — PQ](https://pub.smpte.org/latest/st2084/st2084-2014.pdf); [ITU-R BT.2100 — HDR, including HLG and PQ](https://www.itu.int/rec/R-REC-BT.2100).

##### 1.4.4.4. Camera input and ISP

- Raw-sensor input through [MIPI CSI-2](https://www.mipi.org/specifications/csi-2), with the selected PHY, lane configuration, data types, and virtual-channel limits specified.
- Demosaic, white balance, lens-shading correction, denoise, and tone mapping.
- Statistics collection for auto-exposure and white balance; define the split between hardware statistics and software control loops.
- Frame/line metadata, error reporting, and synchronized processing-parameter updates.
- Define the supported sensor formats, image dimensions, frame rate, and pipeline latency.

CSI-2 specifies the input transport. The internal ISP algorithm pipeline requires its own specification.

##### 1.4.4.5. Still-image codecs

| Codec/container | Proposed scope | Standard/specification |
| --- | --- | --- |
| Baseline JPEG | Color conversion, chroma subsampling, 8×8 DCT, quantization, zig-zag ordering, and Huffman coding; corresponding decode path | [ITU-T T.81 / ISO/IEC 10918-1](https://www.itu.int/rec/T-REC-T.81) |
| JFIF | JPEG interchange wrapper support | [ITU-T T.871 / ISO/IEC 10918-5](https://www.itu.int/rec/T-REC-T.871) |
| Exif | Metadata parsing/generation with a defined hardware/software split | [CIPA DC-008 — Exif specifications](https://www.cipa.jp/e/std/std-sec.html) |
| JPEG 2000 | Reversible 5/3 and irreversible 9/7 wavelet paths, with supported EBCOT coding profiles | [ITU-T T.800 / ISO/IEC 15444-1](https://www.itu.int/rec/T-REC-T.800) |
| JPEG-LS | Lossless and near-lossless coding | [ITU-T T.87 / ISO/IEC 14495-1](https://www.itu.int/rec/T-REC-T.87) |
| JPEG XS | Low-latency image/video compression with explicit profile and operating point | [ISO/IEC 21122 family — JPEG committee overview](https://jpeg.org/jpegxs/) |

- Define encode and decode capability separately for every codec.
- Specify supported profiles, component count, bit depths, chroma formats, maximum dimensions, and working memory.
- Specify throughput and latency for explicit image sizes and operating modes.
- Provide malformed-bitstream detection, bounded memory accesses, and defined failure behavior.

##### 1.4.4.6. Video codecs

- Candidate acceleration for motion estimation/compensation, prediction, transforms, quantization, and entropy coding.
- H.264/AVC, H.265/HEVC, H.266/VVC, and AV1 are separate codec choices with independent encode/decode resource budgets.
- Specify profile, level/tier where applicable, resolution, frame rate, bit depth, chroma format, reference-frame limits, and latency.

**Standards/specifications:** [ITU-T H.264 / ISO/IEC 14496-10](https://www.itu.int/rec/T-REC-H.264); [ITU-T H.265 / ISO/IEC 23008-2](https://www.itu.int/rec/T-REC-H.265); [ITU-T H.266 / ISO/IEC 23090-3](https://www.itu.int/rec/T-REC-H.266); [AOMedia AV1 specification access](https://aomedia.org/specifications/av1/).

##### 1.4.4.7. Space image/data compression

| Function | Reference |
| --- | --- |
| Lossless source-data compression | [CCSDS 121.0-B-3 — Lossless Data Compression](https://ccsds.org/Pubs/121x0b3.pdf) |
| Wavelet image compression | [CCSDS 122.0-B-2 — Image Data Compression](https://public.ccsds.org/Pubs/122x0b2.pdf) |
| Multispectral/hyperspectral lossless and near-lossless compression | [CCSDS 123.0-B-2](https://public.ccsds.org/Pubs/123x0b2.pdf) |

- Specify sample widths, signedness, dimensions, spectral bands, compression modes, and packet/file framing.
- State whether encoder, decoder, or both are implemented.
- Include applicable corrigenda from the [CCSDS active-publications catalogue](https://ccsds.org/publications/allpubs/), which also provides alternate access to the listed documents.

#### 1.5. Common accelerator interface

##### 1.5.1. CPU control and multicore submission

- Consistent 32-bit memory-mapped registers for identification, capabilities, control, status, interrupts, and errors.
- Protected command submission with job identifiers, ownership tracking, and completion routing to the requesting core.
- Define arbitration, queue-full behavior, command ordering, and allowed concurrency.
- Specify register endianness, byte strobes, atomicity, and access permissions.
- Select the interconnect protocol separately; the MIPS ISA does not determine the peripheral-bus protocol.

##### 1.5.2. DMA and memory consistency

- Descriptor chains, scatter/gather buffers, explicit alignment rules, and bounded transfer lengths.
- Declare DMA address width independently of CPU word width, with a defined software representation and addressability model.
- Address-range protection and requester identification for every DMA access.
- Hardware coherency or an explicit software cache-maintenance protocol covering descriptors and data.
- Define memory barriers and buffer ownership transitions before submission and after completion.
- Document ordering between data writes, completion records, and interrupts.

##### 1.5.3. Streaming, scratchpads, and resource sharing

- Ready/valid flow control, frame boundaries, end-of-packet indicators, and backpressure behavior.
- Direct accelerator-to-accelerator paths where selected, with explicit buffering and format compatibility.
- Local scratchpad capacity, banking, arbitration, and buffering requirements.
- Define simultaneous CPU, DMA, and streaming access behavior.
- Document bandwidth allocation, maximum burst sizes, and contention limits for time-sensitive traffic.

##### 1.5.4. Fault handling and recovery

- Timeout, cancellation, and abort behavior with defined safe boundaries.
- Fault capture containing job ID, error class, address where appropriate, and completion status.
- Reset handling that accounts for outstanding reads/writes and partial outputs.
- Explicit recovery and resubmission rules; completion must distinguish success, cancellation, and failure.

The register ABI, descriptor format, streaming contract, and recovery semantics are project specifications. If an industry bus protocol is selected, add its exact revision and compliance requirements here.

#### 1.6. Performance, diagnostics, power, and verification

##### 1.6.1. Performance contract

- State latency and sustained throughput for every supported precision and operating mode.
- Include clock rate, lane count, problem size, memory placement, and contention assumptions.
- Report memory-bandwidth requirements alongside compute throughput.
- Define worst-case or bounded service latency for real-time use cases where required.
- Separate FPGA resource/timing estimates from ASIC area, power, and frequency targets.

##### 1.6.2. Diagnostics and observability

- Counters for active cycles, stalls, transferred bytes, queue occupancy, and errors.
- Per-job timestamps and completion/error records.
- Trace or debug-dump access to selected non-secret internal state, controlled by permissions and lifecycle state.
- Define counter widths, rollover behavior, and atomic snapshot semantics.

##### 1.6.3. Clock, reset, and memory protection

- Clock gating and defined low-power entry/exit behavior.
- Independent reset with a documented relationship to interconnect and DMA reset.
- SRAM parity/ECC requirements and correctable/uncorrectable error handling.
- Clock-domain crossing and reset-domain crossing requirements.

##### 1.6.4. Verification and software support

- Reference models for arithmetic, transforms, filtering, codecs, and cryptographic functions.
- Bit-exact comparison where the numerical contract requires it; bounded-error comparison where approximation is specified.
- Standard test vectors, boundary cases, malformed-command tests, and applicable codec conformance vectors.
- Multicore contention, cache/DMA ownership, backpressure, reset-during-transfer, and recovery scenarios.
- C driver/API definitions for initialization, capability discovery, submission, completion, cancellation, and error reporting.
- A per-block capability table connecting implemented operations to supported standard editions and profiles.

## Implementation decisions to resolve

| Decision | Required output |
| --- | --- |
| FPGA prototype or ASIC target | Technology, device/process, clocks, power envelope, and resource budget |
| MIPS implementation | ISA revision, ABI, endianness, FPU/DSP choices, and toolchain |
| Multicore memory model | Cache topology, coherency, synchronization, and memory protection |
| Accelerator selection | Required first implementation, optional configurations, and deferred candidates |
| Numerical formats | Data, coefficient, accumulator, and conversion rules per operation |
| Interfaces and local storage | Interconnect protocol, DMA address width, streaming formats, and scratchpad sizes |
| Standards baseline | Edition, profile, amendments, errata, and conformance evidence per implemented feature |
| Performance acceptance | Representative workloads, sustained throughput, latency, bandwidth, and verification criteria |

  

1.2. Memory
- Large on-chip memory: 1 to 4 MB of SRAM and 2 to 8 MB of flash. Some recent parts drop internal flash entirely and - execute from external flash.
- TCM: zero-wait-state instruction and data RAM, so time-critical code runs with fixed timing.
- L1 instruction and data caches.
- ECC on flash and SRAM.
- External memory interfaces: Octo- or Hex-SPI with execute-in-place (XIP) and on-the-fly decryption, plus SDRAM or HyperRAM controllers.

1. Connectivity
- Gigabit Ethernet, often with TSN and IEEE 1588 (precision time protocol) support.
- USB 2.0 High-Speed with an integrated PHY. Some parts add USB-C Power Delivery.
- Multiple CAN-FD controllers. Newer automotive-oriented parts add CAN-XL or 10BASE-T1S single-pair Ethernet.
- SD/eMMC, MIPI CSI-2 camera input, and MIPI DSI or parallel LCD display output.
- Many UARTs, SPIs, I2Cs, I3C, and I2S/SAI audio ports.

1. Analog and control
- Several 12- to 16-bit ADCs at multiple MSPS, plus DACs, comparators, and op-amps.
- High-resolution timers with sub-nanosecond PWM edge placement, which matters for digital power conversion and motor - control.
- Sigma-delta filter inputs for isolated current sensing.

1. Security
- Arm TrustZone-M, which splits the chip into secure and non-secure worlds.
- Secure boot with an immutable root of trust, plus anti-rollback protection.
- Crypto accelerators (AES, SHA, public-key) and a true random number generator.
- Side-channel and tamper resistance, sometimes an on-die HSM.
- Certifications such as PSA Certified Level 2/3 or SESIP (Security Evaluation Standard for IoT Platforms).

1. Safety and reliability
- Lockstep core option, ECC everywhere, MPU, and watchdogs.
- Clock and voltage monitors, and built-in self-test (BIST).
- Compliance packages for IEC 61508 (SIL 2/3) and ISO 26262 (ASIL B/D).
---

## Target Device — IADTM_1000

| Attribute | Value |
|-----------|-------|
| Process node | SkyWater **sky130A** (open PDK) |
| Standard cell library | `sky130_fd_sc_hd` (high-density) |
| SRAM macros | OpenRAM sky130 (Phase 3) |
| Synthesis | **Yosys** (generic `synth` → sky130 mapping) |
| Place & Route | **OpenROAD / OpenLane** |
| SerDes (PCIe, SFP) | Black-boxed — sky130 has no SerDes IP |
| DDR controller | **liteDRAM** DDR2 (Phase 3 replacement for MIG) |
| Current maturity | **Synthesized** — historical Yosys result; the repaired manifest has passed structural validation but was not re-synthesized in the current environment |

---

## SoC Architecture

### CPU Complex

| Block | Module | Location |
|-------|--------|----------|
| 2× MIPS32 5-stage core + AHB arbiters | `mips32_1x2` | `iadtm_ip/units/cpu/mips32_1x2/` |
| Peripheral subsystem (GPIO, UART0, Timer0) | `periph_top` | `iadtm_ip/units/ahb/periph_top/` |
| UART1 (AXI4-MM slave) | `axim_uart` | `iadtm_ip/units/axim/axim_uart/` |
| SRAM interface controller | `axim_sram` | `iadtm_ip/units/axim/axim_sram/` |
| DDR2 arbiter (I-bus + D-bus + PCIe DMA) | `ddr_arb` | `iadtm_ip/units/memory/ddr_arb/` |

### Memory Map

| Region | Base Address | Size | Notes |
|--------|-------------|------|-------|
| Boot ROM | `0x1FC0_0000` | 64 KiB | Internal reset-vector window |
| Peripherals | `0x1000_0000` | 64 KiB | `periph_top` |
| DDR2 | `0x8000_0000` | 256 MiB | CPU-visible window; controller remains black-boxed |

### Bus Topology


### Deferred / Black-boxed IPs

| IP | Reason | Plan |
|----|--------|------|

---

## Phase Plan

### Phase 1 — RTL Baseline Fix ✅

**Goal:** Fix all compile-blocking bugs in the original `Top.sv` stub so the design
elaborates cleanly.

**Changes made:**

| File | Change |
|------|--------|


**Verification:** `vlog` elaboration passes with 0 errors from `iadtm_asic/`.

---

### Phase 2 — Full SoC Top + Yosys Flow ✅

**Goal:** Rename `top.sv` → `asic_top.sv`; expand to match both FPGA top-levels in IP
coverage; add Yosys synthesis infrastructure.

**Deliverables:**

| File | Status | Description |
|------|--------|-------------|


**Resource Estimates — Generic Synthesis (`synth -noabc`, no PDK mapping):**

| Metric | Count |
|--------|------:|


Combinational cell breakdown:

| Cell | Count |
|------|------:|


Hierarchy cell count (including submodules):

| Block | Cells (incl. sub) | Notes |
|-------|------------------:|-------|
| `asic_top` (entire flat) | 285,422 |


**Yosys 0.63 Compatibility Fixes Applied to `iadtm_ip/`:**

| File | Fix |
|------|-----|


**Blackboxed Modules (Yosys 0.63 Limitations):**

| Module | Reason |
|--------|--------|

**Synthesis Exclusions:**


**Port interface (top-level pins):**

---

### Phase 3 — RTL Hardening (FPGA IP Replacement) 🔧


### Phase 4 — LibreLane Integration ❌

---

### Phase 5 — ASIC HVL / UVM Regression ❌

**Goal:** Adapt the existing `iadtm_ip` UVM regression infrastructure to target `asic_top`.

| Deliverable | Description |
|------------|-------------|
| `IADTM_1000/hvl/` | ASIC-specific testbench top, VIPs for DDR2 and PCIe black-box BFMs |
| `IADTM_1000/Makefile` target `sim` | Runs QuestaSim / Verilator UVM regression |
| Gate-level sim | Post-synthesis netlist simulation with SDF back-annotation |

---

## Directory Structure

```
iadtm_asic/
├── README.md                        ← this file
├── Discrete/                        ← discrete / stand-alone ASIC experiments
└── IADTM_1000/
    ├── doc/
    │   └── CHIP_DESIGN_REV0.vsdx    ← block diagram (Visio)
    ├── hdl/
    │   └── asic_top.sv              ← SoC top-level (Phase 2)
    ├── syn/                         ← Yosys synthesis scripts (Phase 2)
    │   ├── blackbox_stubs.sv
    │   ├── sources.mk               ← explicit hierarchy source manifest
    │   └── asic_top.ys
    ├── pnr/                         ← OpenLane P&R config (Phase 4)
    ├── hvl/                         ← ASIC-specific HVL testbenches (Phase 5)
    └── Makefile                     ← top-level build entry point (Phase 2)
```

---

## Build Quick Reference

```bash
# (Phase 2+) Yosys generic synthesis
cd iadtm_asic/IADTM_1000
make synthesize_design

# (Phase 4+) OpenLane full hardening pass
make harden

# Clean all generated outputs
make clean
```

---

## Known Issues / Pre-existing Bugs

| File | Issue | Owner |
|------|-------|-------|
| `iadtm_ip/units/axim/axim_uart/hdl/axim_uart_registers.sv` | Undeclared `DAY`/`MONTH`/`YEAR`/`HOUR`/`MINUTE`/`SECOND` variables; missing AXI port bindings (`axim_arready`, `axim_rresp`, etc.) | Pre-existing — tracked in top-level `README.md` |
