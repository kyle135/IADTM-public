`ifndef __FIXEDPOINTADDSUBTRACTSEQUENCER__SVH
    `define __FIXEDPOINTADDSUBTRACTSEQUENCER__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_add_subtract_sequencer                                ║
// ║ Description : Sequencer — simple typedef, no custom functionality needed.   ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(fixed_point_add_subtract_sequence_item) fixed_point_add_subtract_sequencer;
`endif // __FIXEDPOINTADDSUBTRACTSEQUENCER__SVH
