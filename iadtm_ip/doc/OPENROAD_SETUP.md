# OpenROAD Environment Setup

This document describes the environment configuration required to run OpenROAD synthesis, static timing analysis (STA), and place-and-route (P&R) flows in the IADTM project.

## Quick Start

For most flows, the `ORFS_RUNTIME_ENV` variable (defined in `iadtm_ip/inc/tools.mk`) automatically handles library path setup. Simply prefix OpenROAD tool invocations:

```bash
$(ORFS_RUNTIME_ENV) $(OPENROAD) < script.tcl
$(ORFS_RUNTIME_ENV) $(OPENSTA) -exit script.tcl
```

## Library Path Configuration

### Location
`iadtm_ip/inc/tools.mk` line 272:
```makefile
ORFS_RUNTIME_LIB_DIRS := $(strip \
	$(wildcard $(ORFS_ROOT)/dependencies/lib64) \
	$(wildcard $(ORFS_ROOT)/dependencies/lib) \
	$(wildcard $(ORFS_ROOT)/tools/install/OpenROAD/lib))
ORFS_RUNTIME_ENV = LD_LIBRARY_PATH=$(subst $(space),:,$(strip $(ORFS_RUNTIME_LIB_DIRS))):$$LD_LIBRARY_PATH
```

### Required Libraries
- **libortools.so.9** — Constraint optimization library (from dependencies/lib)
- **libyaml-cpp.so** — YAML configuration parser (see Version Compatibility below)
- OpenROAD runtime libs (from tools/install/OpenROAD/lib)

## Version Compatibility ⚠️

### libyaml-cpp Issue

**Problem**: OpenROAD binary requires `libyaml-cpp.so.0.7`, but most systems have `libyaml-cpp.so.0.8.x`.

**Solution**: Create a symlink in the OpenROAD dependencies directory:
```bash
cd /NAS/tools/openroad/dependencies/lib
ln -sf /usr/lib/x86_64-linux-gnu/libyaml-cpp.so.0.8.0 libyaml-cpp.so.0.7
```

**Why it works**: YAML-cpp 0.7 and 0.8 are ABI-compatible; version 0.8 serves as a drop-in replacement.

**Error message** (if missing):
```
/NAS/tools/openroad/tools/install/OpenROAD/bin/openroad: error while loading shared libraries: 
libyaml-cpp.so.0.7: cannot open shared object file: No such file or directory
```

### How to Check
```bash
# List available libyaml-cpp versions on system
ls -la /usr/lib/x86_64-linux-gnu/libyaml-cpp*

# Verify symlink exists in OpenROAD dependencies
ls -la /NAS/tools/openroad/dependencies/lib/libyaml-cpp.so.0.7
```

## Typical Errors and Solutions

| Error | Cause | Solution |
|-------|-------|----------|
| `libortools.so.9: cannot open shared object file` | Missing dependencies/lib in LD_LIBRARY_PATH | Ensure `ORFS_RUNTIME_LIB_DIRS` includes `dependencies/lib` |
| `libyaml-cpp.so.0.7: cannot open shared object file` | Version mismatch | Create symlink as shown above |
| OpenROAD/STA exits with no output | Missing LD_LIBRARY_PATH entirely | Use `$(ORFS_RUNTIME_ENV)` wrapper |

## Usage Examples

### Synthesis (Z80 CPU)
```makefile
orfs_synth: 
	$(OPENROAD_HOME)/tools/install/yosys/bin/yosys \
		-p "hierarchy -check -top z80" \
		-p "synth -top z80 -flatten" \
		... (more Yosys passes)
```

### Static Timing Analysis
```makefile
sta_openroad:
	$(ORFS_RUNTIME_ENV) $(OPENSTA) -exit "$$tcl_file" | tee "$$log_file"
```

### Place and Route
```makefile
pnr_openroad: orfs_synth
	$(ORFS_RUNTIME_ENV) $(OPENROAD) < z80_pnr.tcl > z80_pnr.log 2>&1
```

## Environment Variables

- `OPENROAD_HOME`: Root directory for OpenROAD installation (default: `/NAS/tools/openroad`)
- `ORFS_ROOT`: Alias for `OPENROAD_HOME`
- `ORFS_RUNTIME_ENV`: Pre-built LD_LIBRARY_PATH wrapper for tool execution
- `OPENROAD`: Path to OpenROAD binary
- `OPENSTA`: Path to OpenSTA binary

## References

- OpenROAD: https://github.com/The-OpenROAD-Project/OpenROAD
- YAML-cpp: https://github.com/jbeder/yaml-cpp
- or-tools: https://developers.google.com/optimization
