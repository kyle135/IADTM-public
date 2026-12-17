//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_vdp1.sv
//  Module:      ss_vdp1
//  Description:
//      VDP1, the sprite and polygon processor. It walks the command tables in its
//      512 KB VRAM and draws into the back framebuffer of two 256 KB framebuffers; VDP2
//      reads the front one as its sprite layer.
//
//      Memories: VRAM and both framebuffers are outside the module, on one memory port
//      (the board puts them in DDR): o_mem_adr[19] = 0 VRAM (512 KB), 1 framebuffers
//      (bit 18 picks the buffer). VDP2's sprite-layer reads come in on their own port.
//
//      Gate 3 step 3 (doc/SS_GATE3.md): the registers. H'00-H'17 (mirrored every 32
//      bytes) are an ss_regfile that keeps what is written, so the write-only
//      registers (TVMR, FBCR, PTMR, EWDR, EWLR, EWRR, ENDR) read back as written; these
//      have behaviour (VDP1 manual 4.x):
//        PTMR   H'04  PTM = 01 starts a draw when written; PTM = 10 starts one at each
//                     frame change
//        EDSR   H'10  read only: CEF (bit 1) the current draw ended, BEF (bit 0) the
//                     last frame's draw ended
//        LOPR   H'12  read only: 0 (the last command's table address)
//        COPR   H'14  read only: 0 (the current command's table address)
//        MODR   H'16  read only: VER = 1 (15-12), PTM1 (8), EOS, DIE, DIL, FCM from FBCR
//                     (7-4), VBE and TVM from TVMR (3-0)
//      A draw takes no time until Gate 6 (decision J): it ends as it starts, setting
//      CEF and pulsing o_draw_end. The frame changes at each V-blank start (decision
//      J): BEF takes CEF and CEF clears. The B-bus reaches VRAM and the
//      framebuffer window through ss_b16 (Gate 3 step 5: the BIOS writes them); the
//      window is buffer 0 until Gate 6 draws.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // System clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // B-bus (VRAM, framebuffer, registers)     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_b_req,              // Cycle request
    input  wire  [1:0]    i_b_sel,              // 0 VRAM, 1 framebuffer, 2 registers
    input  wire  [18:0]   i_b_ofs,              // Offset in the window
    input  wire           i_b_we,               // Write
    input  wire  [3:0]    i_b_be,               // Byte enables
    input  wire  [31:0]   i_b_wdat,             // Write data
    output logic          o_b_ready,            // Cycle done
    output logic [31:0]   o_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // VRAM and framebuffer memory port         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,            // Cycle request
    output logic [19:0]   o_mem_adr,            // Byte address (see above)
    output logic          o_mem_we,             // Write
    output logic [1:0]    o_mem_be,             // Byte enables (16-bit)
    output logic [15:0]   o_mem_wdat,           // Write data
    input  wire           i_mem_ready,          // Cycle done
    input  wire  [15:0]   i_mem_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // Display: VDP2 sprite layer               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vblank,             // VDP2 V-blank (framebuffer change)
    input  wire           i_spr_req,            // VDP2 sprite-layer read
    input  wire  [17:0]   i_spr_adr,            // Byte address in the front buffer
    output logic          o_spr_ready,          // Read done
    output logic [15:0]   o_spr_dat,            // Sprite data
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_draw_end            // Draw end (to the SCU)
);
    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    wire        w_reg   = (i_b_sel == 2'd2);
    wire  [2:0] w_idx   = i_b_ofs[4:2];
    logic       w_rf_ready;
    logic [31:0] w_rf_rdat;

    ss_regfile #(.WORDS(8)) u_regs
    (   .i_clk   ( i_clk              ),
        .i_req   ( i_b_req && w_reg   ),
        .i_idx   ( w_idx              ),
        .i_we    ( i_b_we             ),
        .i_be    ( i_b_be             ),
        .i_wdat  ( i_b_wdat           ),
        .o_ready ( w_rf_ready         ),
        .o_rdat  ( w_rf_rdat          ));

    logic [3:0]  r_tvmr;                        // VBE, TVM
    logic [4:1]  r_fbcr;                        // EOS, DIE, DIL, FCM
    logic [1:0]  r_ptm;
    logic        r_cef, r_bef;
    logic        r_vb_d;
    logic [2:0]  r_rd_idx;

    wire        w_first = i_b_req && w_reg && !w_rf_ready;
    wire        w_ptm_wr = w_first && i_b_we && w_idx == 3'd1 && i_b_be[2];
    wire        w_frame  = i_vblank && !r_vb_d;
    wire        w_draw   = (w_ptm_wr && i_b_wdat[17:16] == 2'b01)
                        || (w_frame && r_ptm == 2'b10);
    wire [15:0] w_modr   = {4'h1, 3'd0, r_ptm[1], r_fbcr[4:1], r_tvmr};

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_tvmr <= '0; r_fbcr <= '0; r_ptm <= '0;
            r_cef <= 1'b0; r_bef <= 1'b0; r_vb_d <= 1'b0;
            r_rd_idx <= '0; o_draw_end <= 1'b0;
        end else begin
            r_vb_d <= i_vblank;
            if (w_first) begin
                r_rd_idx <= w_idx;
                if (i_b_we && w_idx == 3'd0) begin
                    if (i_b_be[2]) r_tvmr <= i_b_wdat[19:16];
                    if (i_b_be[0]) r_fbcr <= i_b_wdat[4:1];
                end
                if (w_ptm_wr) r_ptm <= i_b_wdat[17:16];
            end
            if (w_frame) begin
                r_bef <= r_cef;
                r_cef <= 1'b0;
            end
            if (w_draw) r_cef <= 1'b1;
            o_draw_end <= w_draw;
        end
    end

    // VRAM and the framebuffer window from the B-bus (Gate 3 step 5): the framebuffer
    // window reaches buffer 0 until Gate 6 picks the one being drawn (VERIFY)
    logic        w_mem_ready;
    logic [31:0] w_mem_rdat;

    ss_b16 #(.AW(20)) u_b16
    (   .i_clk       ( i_clk                       ),
        .i_rst_n     ( i_rst_n                     ),
        .i_req       ( i_b_req && !w_reg           ),
        .i_adr       ( (i_b_sel == 2'd1) ? {2'b10, i_b_ofs[17:0]} : {1'b0, i_b_ofs} ),
        .i_we        ( i_b_we                      ),
        .i_be        ( i_b_be                      ),
        .i_wdat      ( i_b_wdat                    ),
        .o_ready     ( w_mem_ready                 ),
        .o_rdat      ( w_mem_rdat                  ),
        .o_mem_req   ( o_mem_req                   ),
        .o_mem_adr   ( o_mem_adr                   ),
        .o_mem_we    ( o_mem_we                    ),
        .o_mem_be    ( o_mem_be                    ),
        .o_mem_wdat  ( o_mem_wdat                  ),
        .i_mem_ready ( i_mem_ready                 ),
        .i_mem_rdat  ( i_mem_rdat                  ));

    always_comb begin
        o_b_ready = w_reg ? w_rf_ready : w_mem_ready;
        o_b_rdat  = w_reg ? 32'd0 : w_mem_rdat;
        if (w_reg) begin
            case (r_rd_idx)
                3'd4:    o_b_rdat = {14'd0, r_cef, r_bef, 16'd0};
                3'd5:    o_b_rdat = {16'd0, w_modr};
                default: o_b_rdat = w_rf_rdat;
            endcase
        end
    end

    assign o_spr_ready = i_spr_req;
    assign o_spr_dat   = '0;

    wire unused = &{1'b0, i_ce, i_spr_adr};
endmodule
`default_nettype wire
