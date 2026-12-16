//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_scu.sv
//  Module:      ss_scu
//  Description:
//      System Control Unit: the bridge from the C-bus to the A-bus (cartridge CS0/CS1,
//      dummy, CD block CS2) and the B-bus (SCSP, VDP1, VDP2), its own registers, the
//      interrupt controller in front of the master SH-2, DMA levels 0-2 (a C-bus master
//      and an A/B-bus master), timers 0 and 1, and the SCU DSP (ss_scu_dsp).
//
//      CPU cycles to the A- and B-bus pass straight through (region and offset from
//      ss_map); no DMA and no interrupts yet (Gate 4).
//
//      Gate 3 step 3 (doc/SS_GATE3.md): the registers. H'00-H'FF (mirrored through the
//      region) are an ss_regfile that keeps what is written; these have behaviour
//      (SCU manual 3.x):
//        IMS  H'A0  interrupt mask, kept in flops too: H'BFFF after reset (all masked)
//        IST  H'A4  interrupt status, read only: 0 until the interrupts (Gate 4)
//        VER  H'C8  read only: SCU_VER (4; VERIFY on the board)
//      Until Gate 4 the other registers keep no reset value of their own (decision K):
//      the DMA and timer registers read back what was written, or 0.
//
//      Every port uses the core's req/ready handshake (see ss_cbus).
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scu
#(  parameter logic [3:0] SCU_VER = 4'h4      // VER H'C8 (VERIFY)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // System clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU side: A-bus, B-bus and SCU regions   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cpu_req,            // Cycle request
    input  wire  [4:0]    i_cpu_rgn,            // Region (SS_RGN_*)
    input  wire  [24:0]   i_cpu_ofs,            // Offset in the region
    input  wire           i_cpu_we,             // Write
    input  wire  [3:0]    i_cpu_be,             // Byte enables
    input  wire  [31:0]   i_cpu_wdat,           // Write data
    output logic          o_cpu_ready,          // Cycle done
    output logic [31:0]   o_cpu_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // DMA on the C-bus (to ss_cbus master 0)   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_dma_req,            // Cycle request
    output logic [26:0]   o_dma_adr,            // Byte address
    output logic          o_dma_we,             // Write
    output logic [3:0]    o_dma_be,             // Byte enables
    output logic [31:0]   o_dma_wdat,           // Write data
    input  wire           i_dma_ready,          // Cycle done
    input  wire  [31:0]   i_dma_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // A-bus (cartridge, CD block)              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_a_req,              // Cycle request
    output logic [4:0]    o_a_rgn,              // SS_RGN_CS0/CS1/DUMMY/CS2
    output logic [24:0]   o_a_ofs,              // Offset in the region
    output logic          o_a_we,               // Write
    output logic [3:0]    o_a_be,               // Byte enables
    output logic [31:0]   o_a_wdat,             // Write data
    input  wire           i_a_ready,            // Cycle done
    input  wire  [31:0]   i_a_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // B-bus (SCSP, VDP1, VDP2)                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_b_req,              // Cycle request
    output logic [4:0]    o_b_rgn,              // SS_RGN_SNDRAM .. SS_RGN_VDP2_REG
    output logic [24:0]   o_b_ofs,              // Offset in the region
    output logic          o_b_we,               // Write
    output logic [3:0]    o_b_be,               // Byte enables
    output logic [31:0]   o_b_wdat,             // Write data
    input  wire           i_b_ready,            // Cycle done
    input  wire  [31:0]   i_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // Interrupt sources                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vblank_in,          // VDP2: V-blank start
    input  wire           i_vblank_out,         // VDP2: V-blank end
    input  wire           i_hblank_in,          // VDP2: H-blank start
    input  wire           i_vdp1_end,           // VDP1: sprite draw end
    input  wire           i_scsp_irq,           // SCSP: sound request
    input  wire           i_smpc_irq,           // SMPC: system manager
    input  wire           i_pad_irq,            // SMPC: pad interrupt
    input  wire           i_abus_irq,           // A-bus external interrupt (CD block)
    //------------------------------------------//---------------------------------------
    // Master SH-2 interrupt lines              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [3:0]    o_irl,                // Level on the master's IRL3-0
    input  wire           i_iack,               // Master's external vector fetch
    input  wire  [3:0]    i_iack_lvl,           // Level acknowledged
    output logic          o_ivec_ready,         // Vector valid
    output logic [7:0]    o_ivec                // Vector number
);
    `include "ss_defs.svh"

    wire to_scu = (i_cpu_rgn == SS_RGN_SCU);
    wire to_a   = (i_cpu_rgn == SS_RGN_CS0) || (i_cpu_rgn == SS_RGN_CS1) ||
                  (i_cpu_rgn == SS_RGN_DUMMY) || (i_cpu_rgn == SS_RGN_CS2);

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    wire        w_rq     = i_cpu_req && to_scu;
    wire  [5:0] w_idx    = i_cpu_ofs[7:2];
    logic       w_rf_ready;
    logic [31:0] w_rf_rdat;
    logic [15:0] r_ims;
    logic [5:0]  r_rd_idx;

    ss_regfile #(.WORDS(64)) u_regs
    (   .i_clk   ( i_clk      ),
        .i_req   ( w_rq       ),
        .i_idx   ( w_idx      ),
        .i_we    ( i_cpu_we   ),
        .i_be    ( i_cpu_be   ),
        .i_wdat  ( i_cpu_wdat ),
        .o_ready ( w_rf_ready ),
        .o_rdat  ( w_rf_rdat  ));

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_ims    <= 16'hBFFF;
            r_rd_idx <= '0;
        end else if (w_rq && !w_rf_ready) begin
            r_rd_idx <= w_idx;
            if (i_cpu_we && w_idx == 6'h28) begin          // IMS, H'A0
                if (i_cpu_be[1]) r_ims[15:8] <= i_cpu_wdat[15:8];
                if (i_cpu_be[0]) r_ims[7:0]  <= i_cpu_wdat[7:0];
            end
        end
    end

    logic [31:0] w_scu_rdat;
    always_comb begin
        case (r_rd_idx)
            6'h28:   w_scu_rdat = {16'd0, r_ims};          // IMS
            6'h29:   w_scu_rdat = 32'd0;                   // IST
            6'h32:   w_scu_rdat = {28'd0, SCU_VER};        // VER
            default: w_scu_rdat = w_rf_rdat;
        endcase
    end

    // pass-through to the A- and B-bus
    assign o_a_req  = i_cpu_req && to_a;
    assign o_b_req  = i_cpu_req && !to_a && !to_scu;
    assign o_a_rgn  = i_cpu_rgn;  assign o_b_rgn  = i_cpu_rgn;
    assign o_a_ofs  = i_cpu_ofs;  assign o_b_ofs  = i_cpu_ofs;
    assign o_a_we   = i_cpu_we;   assign o_b_we   = i_cpu_we;
    assign o_a_be   = i_cpu_be;   assign o_b_be   = i_cpu_be;
    assign o_a_wdat = i_cpu_wdat; assign o_b_wdat = i_cpu_wdat;

    assign o_cpu_ready = to_scu ? w_rf_ready : to_a ? i_a_ready : i_b_ready;
    assign o_cpu_rdat  = to_scu ? w_scu_rdat : to_a ? i_a_rdat  : i_b_rdat;

    assign o_dma_req  = 1'b0;
    assign o_dma_adr  = '0;
    assign o_dma_we   = 1'b0;
    assign o_dma_be   = '0;
    assign o_dma_wdat = '0;

    assign o_irl        = '0;
    assign o_ivec_ready = 1'b0;
    assign o_ivec       = '0;

    // The DSP's register port and DMA are wired at Gate 4.
    /* verilator lint_off PINCONNECTEMPTY */
    ss_scu_dsp u_dsp
    (   .i_clk      ( i_clk   ),
        .i_ce       ( i_ce    ),
        .i_rst_n    ( i_rst_n ),
        .i_reg_req  ( 1'b0    ),
        .i_reg_adr  ( 2'd0    ),
        .i_reg_we   ( 1'b0    ),
        .i_reg_wdat ( 32'd0   ),
        .o_reg_ready(         ),
        .o_reg_rdat (         ),
        .o_dma_req  (         ),
        .o_dma_adr  (         ),
        .o_dma_we   (         ),
        .o_dma_wdat (         ),
        .i_dma_ready( 1'b0    ),
        .i_dma_rdat ( 32'd0   ),
        .o_end_irq  (         ));
    /* verilator lint_on PINCONNECTEMPTY */

    wire unused = &{1'b0, i_dma_ready, i_dma_rdat, i_vblank_in, i_vblank_out,
                    i_hblank_in, i_vdp1_end, i_scsp_irq, i_smpc_irq, i_pad_irq,
                    i_abus_irq, i_iack, i_iack_lvl};
endmodule
`default_nettype wire
