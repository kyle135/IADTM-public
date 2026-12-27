#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The CD block's firmware as a SystemVerilog package, for ss_qk7_cdcpu's block RAM.

usage: mk_cdb_fw.py PROGRAM.bin OUT.sv        (little-endian words; make cdb_fw)
"""
import struct
import sys

b = open(sys.argv[1], 'rb').read()
b += bytes(-len(b) % 4)
w = struct.unpack(f'<{len(b) // 4}I', b)
if len(b) > 32768 - 2048:
    sys.exit(f'{len(b)} bytes: too large for the 32 KB')
lines = [', '.join(f"32'h{v:08X}" for v in w[i:i + 8]) for i in range(0, len(w), 8)]
open(sys.argv[2], 'w').write(f"""//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_cdfw_pkg.sv
//  Description:
//      The Saturn CD block's firmware, iadtm_ip/units/consoles/ss/sw/cdblock/fw.c, for
//      ss_qk7_cdcpu. Generated: make cdb_fw in qmtech_xc7k325t/ss. Not to be edited.
//---------------------------------------------------------------------------------------
package ss_qk7_cdfw_pkg;
    localparam int WORDS = {len(w)};
    localparam logic [31:0] FW [WORDS] = '{{
        {(',' + chr(10) + '        ').join(lines)}
    }};
endpackage : ss_qk7_cdfw_pkg
""")
print(f'{sys.argv[2]}: {len(b)} bytes')
