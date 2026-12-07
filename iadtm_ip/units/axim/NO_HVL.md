# No HVL

`units/axim` is an aggregate directory: it has no HVL of its own. Each child unit
(`axim_bram`, `axim_gpio`, and so on) has its own `hvl/` bench, and the shared AXI
definitions are in `inc/`. This marker satisfies the unit-contract checker.
