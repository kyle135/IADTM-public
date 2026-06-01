# Altera-Cyclone-IV-GX-PCIe-x4-board-V3

Documentation for relatively cheap Chinese ALTERA Cyclone IV GX EP4CGX75 FPGA PCIe ×4 Development Board

**Board model:** `A-E4GX V3.0` (silkscreen `A-E4GX V30`; supports EP4CGX30 / 50 / 75 chip variants — this build uses GX75; 2019 vintage)

## Board Features

* **PCB:** 6-layer immersion gold, 17 × 11 cm, two complete ground planes for signal integrity
* **FPGA:** ALTERA Cyclone IV GX `EP4CGX75CF23I7N` (672-pin FBGA, industrial −7 speed)
* **Configuration flash:** `M25P128` (128 Mbit, SPI; loaded via AS interface for power-off retention)
* **PCIe:** ×4 edge connector (Gen1, FPGA hard IP for PCI Express)
* **DDR2 memory:** 64-bit SODIMM socket; supports DDR2-400 / 533 / 667 / 800; capacities 1 / 2 / 4 GB (kit ships with 1 GB DDR2-667; this project's build uses 512 MB)
* **Clocks:** on-board 27 MHz + 25 MHz active oscillators
* **User I/O:** 4 LEDs, 2 programmable buttons + 1 reconfiguration button
* **Expansion I/O:** 82 pins broken out from independent BANK7 and BANK8 (each bank has its own VCCIO rail; supports 3.3 / 2.5 / 1.8 / 1.5 V); the 82 pins can be configured as 41 LVDS differential pairs
* **JTAG / AS:** USB-Blaster header for programming/debug; AS header for SPI-flash configuration
* **Ethernet (optional SKU):** dual Marvell 88E1111 Gigabit Ethernet PHYs with RJ45 jacks — the schematics in `doc/Schematics/` describe this option, but the base kit (`不带网卡套餐` — "package without network card") omits the PHYs
* **Power:** PCIe slot when installed in a host chassis; otherwise external 5 V or 12 V DC barrel jack

## Shipping Kit Contents

1. `A-E4GX PCIEX4` board with one DDR2-667 1 GB SODIMM
2. DVD with FPGA source code, PCIe driver, host-PC source, and component footprints (FPGA + DDR2 socket)
3. 5 V or 12 V DC power supply
4. USB debug downloader (USB-Blaster)
5. Mounting copper standoffs

## Schematics

See [doc/Schematics/](doc/Schematics/) for the PCB schematics:

* `PCIe x4 FPGA V3 SCH.pdf` — main board
* `pciex4_v3_power.Sch.pdf` — power tree
* `pcie_v3_ddr2 sodimm.pdf` — DDR2 SODIMM section
* `88E111_POWER.pdf`, `88E_RJ45-A.pdf`, `88E_RJ45-B.pdf` — dual GbE (Ethernet SKU only)
* `board_PIN_IO.xls` — pin map

## Vendor page

* _Unknown — rzrd.net `?79_502.html` is the EP4CE6 board page, not this one._

## Other Helpful Resources

* [Software Download](https://www.intel.com/content/www/us/en/collections/products/fpga/software/downloads.html?s=Newest)
* [USB rules for Linux](https://community.intel.com/t5/Intel-Quartus-Prime-Software/Quartus-II-JTAG-Server-Error-Code-89/td-p/162221)

## Linux Bring-Up Notes

### Quartus on this machine

* Quartus Prime 18.0 is installed under `/NAS/tools/altera/18.0/`.
* The Quartus binaries are not on the default `PATH`; use either the wrapper script or the full binary path:
  * `bash /NAS/tools/altera_env.sh jtagconfig`
  * `bash /NAS/tools/altera_env.sh quartus_pgm -l`
  * `/NAS/tools/altera/18.0/quartus/linux64/jtagconfig`
  * `/NAS/tools/altera/18.0/quartus/linux64/quartus_pgm -l`

### JTAG status

* Quartus can see the USB-Blaster cable, and `jtagd` can start successfully.
* If `jtagconfig` reports `Unable to read device chain - JTAG chain broken`, the host-side install is working and the failure is on the board/cable/power side of the JTAG chain.
* Check cable orientation, board power, header seating, and whether any device in the chain is unpowered before chasing Quartus installation issues.

### PCIe host access on Linux

* This repo includes legacy Windows PCIe utilities under `sw/PCIE_TEST/`; it does not include an active Linux host driver or Linux BAR test utility for the board.
* On Linux, expect PCIe access to be board-image-specific. A custom FPGA endpoint may enumerate correctly on PCIe without binding to any in-tree kernel driver.
* Generic Linux options such as `uio_pci_generic` or `vfio-pci` are suitable starting points when a custom userspace BAR probe is needed.

### Repo status note

* The active repo tree has been reverted to the Cyclone IV board under `iadtm_fpga/altera/cyclone_iv_ep4cgx75/`.
* The newer Arria 10 work remains archived under `iadtm_fpga/altera/_archive/Arria10GX_10AX115/`.
