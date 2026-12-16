//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_vdp2.sv
//  Module:      ss_vdp2
//  Description:
//      VDP2, the background processor: NBG0-NBG3, RBG0/RBG1, the sprite layer from
//      VDP1's front framebuffer, priority and colour calculation, and the display
//      timing (H/V counters, blanking to the SCU). Its 512 KB VRAM (four 128 KB banks)
//      and 4 KB colour RAM are inside the module: they are read every dot, and the
//      memory plan keeps them on chip.
//
//      Gate 3 step 3 (doc/SS_GATE3.md): the registers and the display timing. The
//      register area (H'000-H'11F, mirrored every 512 bytes) is an ss_regfile that
//      keeps what is written; these registers have behaviour (VDP2 manual 2.4-3.1):
//        TVMD    H'000  kept in flops too: DISP (bit 15), VRESO (5-4), HRESO (2-0)
//        EXTEN   H'002  kept in flops too: EXLTEN (bit 9); a read latches HCNT and VCNT
//                       when EXLTEN is 0
//        TVSTAT  H'004  read only: VBLANK (bit 3; 1 also while DISP is 0), HBLANK (2),
//                       ODD (1, always 1: no interlace yet), PAL (0, NTSC: 0)
//        VRSIZE  H'006  VRAMSZ (bit 15) kept; VER (3-0) reads 0
//        HCNT    H'008  read only: the dot at the latch, in HCT9-1 (the normal modes'
//                       form: HCT0 is not used; VERIFY on the board)
//        VCNT    H'00A  read only: the line at the latch (VCT9-0)
//      The timing, counted on i_ce_dot (the 320- or 352-mode dot clock, which the
//      board picks from o_hres352 = TVMD's HRESO bit 0): a line is 427 dots in the
//      320 modes and 455 in the 352 modes (decision I), the first 320 or 352 the
//      picture, the rest H-blank; a frame is 263 lines (NTSC), the first 224 or 240
//      (VRESO) the picture, the rest V-blank. o_vblank_in, o_vblank_out and o_hblank_in
//      are one-clock pulses as each starts. The counters run while the display is off.
//      VRAM and colour RAM, the picture and the sprite layer are still Gate 5: their
//      cycles finish at once and read 0.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp2
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce_dot,             // Dot clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // B-bus (VRAM, colour RAM, registers)      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_b_req,              // Cycle request
    input  wire  [1:0]    i_b_sel,              // 0 VRAM, 1 colour RAM, 2 registers
    input  wire  [18:0]   i_b_ofs,              // Offset in the window
    input  wire           i_b_we,               // Write
    input  wire  [3:0]    i_b_be,               // Byte enables
    input  wire  [31:0]   i_b_wdat,             // Write data
    output logic          o_b_ready,            // Cycle done
    output logic [31:0]   o_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // Sprite layer reads (to ss_vdp1)          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_spr_req,            // Read request
    output logic [17:0]   o_spr_adr,            // Byte address in the front buffer
    input  wire           i_spr_ready,          // Read done
    input  wire  [15:0]   i_spr_dat,            // Sprite data
    //------------------------------------------//---------------------------------------
    // Timing outputs                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_vblank_in,          // V-blank start pulse (SCU)
    output logic          o_vblank_out,         // V-blank end pulse (SCU)
    output logic          o_hblank_in,          // H-blank start pulse (SCU)
    output logic          o_vblank,             // In V-blank (VDP1 buffer change)
    output logic          o_hres352,            // 352/704-wide mode (clock choice)
    //------------------------------------------//---------------------------------------
    // Video out                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // One pixel
    output logic [7:0]    o_r,                  // Red
    output logic [7:0]    o_g,                  // Green
    output logic [7:0]    o_b,                  // Blue
    output logic          o_hs,                 // Horizontal sync
    output logic          o_vs,                 // Vertical sync
    output logic          o_de                  // Active picture
);
    localparam int V_TOTAL = 263;

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    wire        w_reg   = (i_b_sel == 2'd2);
    wire  [6:0] w_idx   = i_b_ofs[8:2];
    logic       w_rf_ready;
    logic [31:0] w_rf_rdat;

    ss_regfile #(.WORDS(128)) u_regs
    (   .i_clk   ( i_clk              ),
        .i_req   ( i_b_req && w_reg   ),
        .i_idx   ( w_idx              ),
        .i_we    ( i_b_we             ),
        .i_be    ( i_b_be             ),
        .i_wdat  ( i_b_wdat           ),
        .o_ready ( w_rf_ready         ),
        .o_rdat  ( w_rf_rdat          ));

    logic [15:0] r_tvmd, r_exten;
    logic        r_vramsz;
    logic [9:0]  r_hcnt, r_vcnt;
    logic [8:0]  r_dot;                         // 0 .. 454
    logic [8:0]  r_line;                        // 0 .. 262
    logic [6:0]  r_rd_idx;
    logic [31:0] r_spec;                        // the read value of words 1 and 2

    wire        w_disp  = r_tvmd[15];
    wire        w_352   = r_tvmd[0];
    wire [8:0]  w_htot  = w_352 ? 9'd455 : 9'd427;
    wire [8:0]  w_hact  = w_352 ? 9'd352 : 9'd320;
    wire [8:0]  w_vact  = (r_tvmd[5:4] == 2'b01) ? 9'd240 : 9'd224;
    wire        w_hb    = (r_dot >= w_hact);
    wire        w_vb    = (r_line >= w_vact);
    wire [15:0] w_tvstat = {12'd0, w_vb || !w_disp, w_hb, 1'b1, 1'b0};
    wire        w_first = i_b_req && w_reg && !w_rf_ready;  // the request's first clock

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_tvmd <= '0; r_exten <= '0; r_vramsz <= 1'b0;
            r_hcnt <= '0; r_vcnt <= '0;
            r_dot <= '0; r_line <= '0;
            o_vblank_in <= 1'b0; o_vblank_out <= 1'b0; o_hblank_in <= 1'b0;
            r_rd_idx <= '0; r_spec <= '0;
        end else begin
            // the request's first clock: writes to the registers with behaviour, the
            // read value of the status words, the counter latch
            if (w_first) begin
                r_rd_idx <= w_idx;
                if (i_b_we) begin
                    if (w_idx == 7'd0) begin
                        if (i_b_be[3]) r_tvmd[15:8]  <= i_b_wdat[31:24];
                        if (i_b_be[2]) r_tvmd[7:0]   <= i_b_wdat[23:16];
                        if (i_b_be[1]) r_exten[15:8] <= i_b_wdat[15:8];
                        if (i_b_be[0]) r_exten[7:0]  <= i_b_wdat[7:0];
                    end
                    if (w_idx == 7'd1 && i_b_be[1]) r_vramsz <= i_b_wdat[15];
                end else begin
                    if (w_idx == 7'd0 && i_b_be[1:0] != 2'b00 && !r_exten[9]) begin
                        r_hcnt <= {r_dot, 1'b0};    // HCT0 unused (normal modes)
                        r_vcnt <= {1'b0, r_line};
                    end
                    r_spec <= (w_idx == 7'd1) ? {w_tvstat, r_vramsz, 15'd0}
                                              : {6'd0, r_hcnt, 6'd0, r_vcnt};
                end
            end

            // the timing
            o_vblank_in <= 1'b0; o_vblank_out <= 1'b0; o_hblank_in <= 1'b0;
            if (i_ce_dot) begin
                if (r_dot + 9'd1 >= w_htot) begin
                    r_dot <= '0;
                    if (r_line + 9'd1 >= 9'(V_TOTAL)) begin
                        r_line <= '0;
                        o_vblank_out <= 1'b1;
                    end else begin
                        r_line <= r_line + 9'd1;
                        if (r_line + 9'd1 == w_vact) o_vblank_in <= 1'b1;
                    end
                end else begin
                    r_dot <= r_dot + 9'd1;
                    if (r_dot + 9'd1 == w_hact) o_hblank_in <= 1'b1;
                end
            end
        end
    end

    // the read data: words 0-2 from the flops above, the rest from the register file
    always_comb begin
        o_b_ready = w_reg ? w_rf_ready : i_b_req;
        o_b_rdat  = '0;
        if (w_reg) begin
            o_b_rdat = w_rf_rdat;
            if (r_rd_idx == 7'd0) o_b_rdat = {r_tvmd, r_exten};
            if (r_rd_idx == 7'd1 || r_rd_idx == 7'd2) o_b_rdat = r_spec;
        end
    end

    assign o_vblank     = w_vb;
    assign o_hres352    = w_352;
    assign o_spr_req    = 1'b0;
    assign o_spr_adr    = '0;
    assign o_pix_ce     = 1'b0;
    assign o_r          = '0;
    assign o_g          = '0;
    assign o_b          = '0;
    assign o_hs         = 1'b0;
    assign o_vs         = 1'b0;
    assign o_de         = 1'b0;

    wire unused = &{1'b0, i_b_ofs[18:9], i_b_ofs[1:0], i_spr_ready, i_spr_dat};
endmodule
`default_nettype wire
