`ifndef __FIXEDPOINTCOUNTLEADINGSEQUENCER__SVH
    `define __FIXEDPOINTCOUNTLEADINGSEQUENCER__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_count_leading_sequencer                               ║
// ║ Description : UVM sequencer for the FixedPointCountLeading verification     ║
// ║               environment.                                                  ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(fixed_point_count_leading_sequence_item) fixed_point_count_leading_sequencer;
`endif // __FIXEDPOINTCOUNTLEADINGSEQUENCER__SVH
