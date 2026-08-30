//---------------------------------------------------------------------------------------
//  File:        nes_prg_banks.sv
//  Module:      nes_prg_banks
//  Description:
//      Flat PRG ROM storage, loaded via $readmemh instead of the old macro/case-item
//      table (which overflowed the Verilator preprocessor's token limit and won't
//      scale to Mapper 1/4's larger images). Read stays combinational/zero-latency,
//      matching the pre-refactor nes_prg_rom.sv exactly -- the CPU core here samples
//      PRG data with no extra setup cycle, unlike nes_cpu_ram.sv's internal RAM path
//      (which the CPU core's own multi-cycle bus sequencing budgets registered
//      latency for). A registered/BRAM-inferring read is future work, not required
//      by the preprocessor limit this change actually fixes.
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_cart_data.svh"
module nes_prg_banks
#(
    parameter int TOTAL_BYTES = 16384,
    // XST's HDL compiler rejects `$clog2` inside a port declaration's bit-range
    // expression, so the address width is a plain parameter the caller sets
    // explicitly instead of one derived automatically from TOTAL_BYTES.
    parameter int ADDR_WIDTH  = 14
)
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire                            i_clk,   // Clock input
    //--------------------------------------//-------------------------------------------
    // Read Port                            // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [ADDR_WIDTH-1:0]           i_rd_adr,// Byte offset into the PRG image
    output logic [7:0]                     o_rdat   // Combinational read data
);

    // The generated NES_CART_PRG_INIT_FILE macro is referenced directly here (rather
    // than threaded through as a string parameter from nes_cart/nes_mapper0) because
    // Quartus doesn't reliably propagate string parameter overrides into a $readmemh
    // call across more than one level of instantiation.
    logic [7:0] r_mem [0:TOTAL_BYTES-1];

    initial begin
        $readmemh(`NES_CART_PRG_INIT_FILE, r_mem);
    end

    // A plain continuous assignment (not always_comb) avoids XST rejecting the
    // memory array r_mem as a sensitivity-list item.
    assign o_rdat = r_mem[i_rd_adr];

endmodule : nes_prg_banks
`default_nettype wire
