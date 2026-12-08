//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_sequencer
// Description:  UVM Sequencer for program_counter testbench.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_SEQUENCER__SVH
    `define __PROGRAM_COUNTER_SEQUENCER__SVH
typedef uvm_sequencer #(program_counter_sequence_item) program_counter_sequencer;
`endif // __PROGRAM_COUNTER_SEQUENCER__SVH
