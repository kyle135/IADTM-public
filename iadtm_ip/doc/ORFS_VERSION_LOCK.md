# ORFS Toolchain Version Lock

This file pins the exact versions of every tool in the OpenROAD Flow Scripts
(ORFS) toolchain used to synthesise, place, route, and generate GDS for IP units
in this repository.  Reproduce the environment exactly by matching these hashes
and applying the compatibility notes below.

## Install Root

```
/NAS/tools/openroad/
```

## Tool Versions

| Tool | Version | Git SHA |
|------|---------|---------|
| OpenROAD | 26Q2-1164-g08f67ee5ec | `08f67ee5ec` |
| Yosys (bundled) | 0.64 | `8449dd470` |
| KLayout (system) | 0.30.7 | n/a (apt) |
| ORFS repo | HEAD | `69ae727f6d269a25a17e4a1df822dc9dd2987a89` |

## Binary SHA-256 Hashes

```
728dd483a40a5766633fa0e2ae65e1bb15a7f94406532adb0f429e3144370f0a  openroad
1c144a7957c764c4b13bbc05ecf2f81bb9a827c9bd78053f1b2ef72ceb71e07d  yosys
c068a1d6f8f4626e7eda4d5c3bf08dc2a6edb1fe60d0621446a927db6b22d60b  klayout (system /usr/bin/klayout)
```

Paths:
- `openroad` → `/NAS/tools/openroad/tools/install/OpenROAD/bin/openroad`
- `yosys`    → `/NAS/tools/openroad/tools/install/yosys/bin/yosys`
- `klayout`  → `/usr/bin/klayout`

## PDK / Platform

| Platform | Liberty Corner | Version |
|----------|---------------|---------|
| sky130hd | tt_025C_1v80 | SkyWater 130nm HD (bundled with ORFS) |

Platform path: `/NAS/tools/openroad/flow/platforms/sky130hd/`

## Compatibility Fixes

### libyaml-cpp version mismatch (0.7 vs 0.8)

OpenROAD was compiled against `libyaml-cpp.so.0.7` but Ubuntu 22.04 ships
`libyaml-cpp.so.0.8.0`.  The two versions are ABI-compatible.  Apply the symlink
once after installing:

```bash
ln -sf /usr/lib/x86_64-linux-gnu/libyaml-cpp.so.0.8.0 \
       /NAS/tools/openroad/dependencies/lib/libyaml-cpp.so.0.7
```

### Runtime library path

OpenROAD requires `LD_LIBRARY_PATH` to include both the bundled or-tools and the
yaml-cpp compatibility symlink directory:

```bash
export LD_LIBRARY_PATH=/NAS/tools/openroad/dependencies/lib:\
/NAS/tools/openroad/tools/install/OpenROAD/lib:$LD_LIBRARY_PATH
```

This is handled automatically by `ORFS_RUNTIME_ENV` in
[`iadtm_ip/inc/tools.mk`](../inc/tools.mk).

## Binary Archive

A tar snapshot of the full 13 GB install is stored on the NAS:

```
/NAS/tools/archives/openroad_26Q2-1164-g08f67ee5ec_$(date +%Y%m%d).tar.zst
```

To restore:

```bash
zstd -d openroad_*.tar.zst | tar -xC /NAS/tools/
```

To recreate the archive (run once, takes ~5 min):

```bash
make -C iadtm_ip orfs_archive
```

## Verified Designs

| Unit | Platform | Cells | Fmax |
|------|----------|-------|------|
| `iadtm_ip/units/cpu/z80` | sky130hd | 7,723 | ~292 MHz |
