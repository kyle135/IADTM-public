# System Category

This directory groups system-level infrastructure units: clocking, reset, watchdog,
fault, power and performance-monitoring blocks for the IADTM_1000 roadmap. It is not a
standalone HDL unit; each child unit is checked against the repository unit contract
independently.

| Unit | Status | Roadmap IDs |
|------|--------|-------------|
| [clock_reset_controller](clock_reset_controller/README.md) | **Simulation Verified** | REL-01 |
| [watchdog](watchdog/README.md) | **Simulation Verified** | REL-02 |
