//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_sequencer
// Description:  UVM Sequencer for registers testbench.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_SEQUENCER__SVH
    `define __REGISTERS_SEQUENCER__SVH
typedef uvm_sequencer #(registers_sequence_item) registers_sequencer;
`endif // __REGISTERS_SEQUENCER__SVH
