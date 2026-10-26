# Math Unit Category

This directory groups the fixed-point, floating-point and vector math units, and
holds `hdl/math_common_pkg.sv`, whose `clog2` function (a portable `$clog2`) units
across the repository import. It is an aggregate directory, not a
standalone HDL unit: each child unit is checked against the repository unit
contract independently.
