//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        zbt_sram_controller.sv
//  Module:      zbt_sram_controller
//  Description:
//      Generic synchronous ZBT/NoBL SRAM controller. Every cycle with i_req
//      asserted issues one address/control phase (random-access mode: ADV_LD#
//      held low so every cycle loads a fresh address, no burst). Address, CE#,
//      WE# and the byte enables go out in the request cycle, so the SRAM
//      registers them at the clock edge that ends it (edge n). ZBT writes are
//      late writes: the SRAM takes the data from DQ at edge n + WRITE_LATENCY,
//      so i_wdata is delayed and driven in the cycle before that edge. Read
//      data is captured from DQ at edge n + READ_LATENCY into o_rdata, with
//      o_rdata_valid high the cycle after. Pipelined ZBT parts (the ML505's,
//      measured on the board) need 2 and 2; flow-through parts need 1 and 1.
//      OE# is low whenever the controller is not driving DQ.
//
//      Board-independent by design: this core assumes the SRAM's data/control
//      pins are sampled/driven directly by i_clk. It does NOT compensate for
//      PCB trace delay using the SRAM's clock-feedback output (o_sram_clk /
//      the board's sram_zbt_clk_fb net) - that compensation, if a given board
//      needs it at its target frequency, belongs in the board-specific top
//      level using vendor I/O primitives (e.g. Xilinx IDDR/ODDR), not here.
//      Consumers should budget their own timing margin at the target clock
//      rate; this core is a functional/protocol reference, not a fully
//      timing-closed board interface.
//
//      CE# is low only in request cycles; WE# and the byte enables follow
//      i_req and i_wr_en; the DQ output enable and OE# follow the write-data
//      pipeline, so back-to-back reads and writes need no dead cycle.
//
//  Date:        2026-09-19
//---------------------------------------------------------------------------------------
`default_nettype none
module zbt_sram_controller
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer AW = 24,                  // SRAM word-address width (bits)
    parameter integer DW = 32,                  // SRAM data width (bits, DW/8 byte lanes)
    parameter integer WRITE_LATENCY = 2,        // Edges from the write address to the write data (1-4)
    parameter integer READ_LATENCY  = 2         // Edges from the read address to read-data capture (1-4)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Controller / SRAM clock
    input  wire            i_rst_n,              // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Command interface                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_req,                // 1 = issue an access this cycle
    input  wire            i_wr_en,              // 1 = write, 0 = read
    input  wire [AW-1:0]   i_addr,               // Word address
    input  wire [(DW/8)-1:0] i_byte_en,          // Per-byte write enable (active-high, 1=write that lane)
    input  wire [DW-1:0]   i_wdata,              // Write data
    output reg  [DW-1:0]   o_rdata,              // Read data (valid when o_rdata_valid)
    output reg             o_rdata_valid,        // 1-cycle pulse: o_rdata is valid this cycle
    //------------------------------------------//---------------------------------------
    // ZBT SRAM device pins                     // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [AW-1:0]   o_sram_a,             // Address bus
    output wire            o_sram_cen_n,         // Chip enable (active-low)
    output wire            o_sram_oen_n,         // Output enable (active-low)
    output wire            o_sram_wen_n,         // Write enable (active-low)
    output wire [(DW/8)-1:0] o_sram_ben_n,       // Per-byte enable (active-low)
    output wire            o_sram_adv_ld_n,      // Address advance/load (active-low; held low => random access, no burst)
    output wire [DW-1:0]   o_sram_dq,            // Write data driven to the bidirectional DQ bus
    output wire            o_sram_dq_oe,         // 1 = drive o_sram_dq onto the bus this cycle (write)
    input  wire [DW-1:0]   i_sram_dq             // Read data sampled from the bidirectional DQ bus
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Stage k (1-based) of each pipeline holds the request registered k - 1
    // edges after the SRAM registered its address.
    reg [4*DW-1:0] r_wdata_pipe;                 // Write data
    reg [3:0]      r_write_pipe;                 // 1 = that stage carries a write
    reg [3:0]      r_read_pipe;                  // 1 = that stage carries a read

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_sram_a        = i_addr;
    assign o_sram_cen_n    = ~i_req;
    assign o_sram_wen_n    = ~(i_req &  i_wr_en);
    assign o_sram_ben_n    = (i_req & i_wr_en) ? ~i_byte_en : {(DW/8){1'b1}};
    assign o_sram_adv_ld_n = 1'b0;                // always load a fresh address (no burst mode)
    assign o_sram_dq       = r_wdata_pipe[(WRITE_LATENCY-1)*DW +: DW];
    assign o_sram_dq_oe    = r_write_pipe[WRITE_LATENCY-1];
    assign o_sram_oen_n    = o_sram_dq_oe;        // the SRAM may drive whenever the FPGA does not

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_wdata_pipe  <= {(4*DW){1'b0}};
            r_write_pipe  <= 4'd0;
            r_read_pipe   <= 4'd0;
            o_rdata_valid <= 1'b0;
            o_rdata       <= {DW{1'b0}};
        end
        else begin
            r_wdata_pipe  <= {r_wdata_pipe[3*DW-1:0], i_wdata};
            r_write_pipe  <= {r_write_pipe[2:0], i_req &  i_wr_en};
            r_read_pipe   <= {r_read_pipe[2:0],  i_req & ~i_wr_en};
            o_rdata_valid <= r_read_pipe[READ_LATENCY-1];
            if (r_read_pipe[READ_LATENCY-1])
                o_rdata <= i_sram_dq;
        end
    end

endmodule : zbt_sram_controller
`default_nettype wire
