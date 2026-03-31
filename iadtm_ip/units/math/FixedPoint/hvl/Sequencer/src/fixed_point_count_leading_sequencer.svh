`ifndef __FIXEDPOINTCOUNTLEADINGSEQUENCER__SVH
    `define __FIXEDPOINTCOUNTLEADINGSEQUENCER__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_count_leading_sequencer                               ║
// ║ Description : UVM sequencer for the FixedPointCountLeading verification     ║
// ║               environment.                                                  ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(fixed_point_count_leading_sequence_item) fixed_point_count_leading_sequencer;
`endif // __FIXEDPOINTCOUNTLEADINGSEQUENCER__SVH
