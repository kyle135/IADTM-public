`ifndef __SHIFTROTATESEQUENCER__SVH
    `define __SHIFTROTATESEQUENCER__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_sequencer                                          ║
// ║ Description : Sequencer — simple typedef, no custom functionality needed.   ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(shift_rotate_sequence_item) shift_rotate_sequencer;
`endif // __SHIFTROTATESEQUENCER__SVH
