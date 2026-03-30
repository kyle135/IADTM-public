`ifndef __SHIFTROTATESEQUENCER__SVH
    `define __SHIFTROTATESEQUENCER__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_sequencer                                          ║
// ║ Description : Sequencer — simple typedef, no custom functionality needed.   ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(shift_rotate_sequence_item) shift_rotate_sequencer;
`endif // __SHIFTROTATESEQUENCER__SVH
