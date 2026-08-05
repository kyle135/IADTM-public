# Gate P Hardware Sign-Off

Gate P is complete only after every required observation below is recorded on the target EP4CE6 board. Automated preflight does not substitute for physical evidence.

## Release Identity

- Date: 2026-08-05
- Device: `EP4CE6E22C8`
- SOF: `syn/fpga_top.sof`
- SOF SHA-256: `7cbd5ce5be5e62e80f685197e89fc60696a7e0f87e64dfa4fbfaabfce5fc4d94`
- Fit: 4,955 / 6,272 logic elements (79%)
- RAM: 65,536 / 276,480 bits (24%)
- Worst-corner setup slack: 3.766 ns
- Worst-corner hold slack: 0.186 ns
- TNS: 0.000 ns

## Required Evidence

| Check | Expected observation | Result | Evidence |
| --- | --- | --- | --- |
| JTAG enumeration | Cable and `EP4CE6E22C8` appear in `jtagconfig` | Pending | No hardware attached on 2026-08-05 |
| Programming | SOF programs without verify/configuration error | Pending | |
| Reset | Reset returns VGA, audio, and CPU activity to deterministic startup | Pending | |
| VGA sync | Stable 640x480 sync accepted by display/analyzer | Pending | |
| VGA color | Red, green, and blue diagnostic regions are visible | Pending | |
| Animation | Diagnostic scene scroll changes once per frame | Pending | |
| Audio | PWM output produces an audible or measured repeating waveform | Pending | |
| Keys/controller | Each active-low key changes the sampled controller nibble | Pending | |
| Raster IRQ | IRQ activity is visible through CPU/system behavior or instrumentation | Pending | |
| Long run | No reset, sync loss, or output lockup for at least 30 minutes | Pending | |

## Sign-Off Record

- JTAG cable:
- Board identifier:
- Supply voltage:
- Ambient temperature:
- Display/analyzer:
- Audio measurement:
- Start time:
- End time:
- Operator:
- Gate P result: **Pending**
