//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ps1_gpu_zedboard_top.sv
//  Module:      ps1_gpu_zedboard_top
//  Description:
//      The PS1 GPU alone (iadtm_ip ps1_gpu, no CPU) on the ZedBoard's PL: a command ROM
//      (sw/ps1_gpu_scene.py) is played into the GPU's bus port after reset, and the GPU's
//      scan-out shows the display area on the 12-bit VGA port (640 x 480 at 60 Hz).
//        * VRAM is cut to 256 rows (1024 x 256 x 16 bits, 128 RAMB36): the PS1's 512
//          rows (1 MB) do not fit in the XC7Z020's 140. The scene stays above row 256.
//        * ROM word {wait, gp1, data}: a GP1 word is written at once; before a GP0
//          word the player reads GPUSTAT until bit 25 (FIFO not full; the ROM sets DMA
//          direction 1 first) is set, and for a word marked wait bit 26 (idle) too.
//          Each access holds i_sel until o_ack, then leaves a cycle with i_sel low.
//        * One 25 MHz clock (zedboard_clk_rst) runs the GPU and the scan-out.
//      BTNC resets and plays the ROM again. LEDs: LD0 blinks about once a second
//      (vsync count), LD1 the ROM has been played, LD2 GPUSTAT idle at the player's last read,
//      LD7 MMCM locked.
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
`include "ps1_gpu_rom.svh"                      // PS1_GPU_ROM_HEX, PS1_GPU_ROM_WORDS (make)
module ps1_gpu_zedboard_top
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // VGA                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [3:0]    o_vga_r,
    output wire  [3:0]    o_vga_g,
    output wire  [3:0]    o_vga_b,
    output wire           o_vga_hs,
    output wire           o_vga_vs
);

    localparam int ROM_WORDS = `PS1_GPU_ROM_WORDS;
    localparam int AW        = $clog2(ROM_WORDS + 1);
    localparam int BLINK     = 30;              // vsyncs a blink half-period

    //-----------------------------------------------------------------------------------
    // Clock and reset
    //-----------------------------------------------------------------------------------
    wire                  w_clk, w_locked, w_rst_n;

    zedboard_clk_rst u_clk_rst (
        .i_clk_100      ( i_clk_100         ),
        .i_rst_btn      ( i_btn_c           ),
        .o_clk_pix      ( w_clk             ),
        .o_locked       ( w_locked          ),
        .o_rst_n        ( w_rst_n           ));

    //-----------------------------------------------------------------------------------
    // Command ROM
    //-----------------------------------------------------------------------------------
    logic [33:0]          r_rom [0:ROM_WORDS-1];
    initial $readmemh(`PS1_GPU_ROM_HEX, r_rom);

    logic [AW-1:0]        r_pc;
    logic [33:0]          r_word;
    always_ff @(posedge w_clk) r_word <= r_rom[(r_pc < AW'(ROM_WORDS)) ? r_pc : '0];

    //-----------------------------------------------------------------------------------
    // Player
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {
        S_LOAD, S_DECODE, S_POLL, S_TEST, S_WRITE, S_NEXT, S_DONE
    } state_t;
    state_t               r_state;
    logic [31:0]          r_stat;
    wire                  w_ack;
    wire  [31:0]          w_rdat;

    wire                  w_wait = r_word[33];
    wire                  w_is1  = r_word[32];
    wire                  w_sel  = (r_state == S_POLL) || (r_state == S_WRITE);
    wire                  w_we   = (r_state == S_WRITE);
    wire                  w_re   = (r_state == S_POLL);
    wire                  w_gp1  = (r_state == S_POLL) || w_is1;

    always_ff @(posedge w_clk) begin
        if (!w_rst_n) begin
            r_state <= S_LOAD;
            r_pc    <= '0;
            r_stat  <= '0;
        end else begin
            case (r_state)
                S_LOAD:   r_state <= S_DECODE;  // r_word follows r_pc
                S_DECODE: r_state <= (r_pc == AW'(ROM_WORDS)) ? S_DONE
                                   : w_is1 ? S_WRITE : S_POLL;
                S_POLL:   if (w_ack) begin
                              r_stat  <= w_rdat;
                              r_state <= S_TEST;
                          end
                S_TEST:   r_state <= (r_stat[25] && (!w_wait || r_stat[26])) ? S_WRITE : S_POLL;
                S_WRITE:  if (w_ack) r_state <= S_NEXT;
                S_NEXT: begin                   // i_sel low for a cycle
                    r_pc    <= r_pc + AW'(1);
                    r_state <= S_LOAD;
                end
                default:  r_state <= S_DONE;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // The GPU
    //-----------------------------------------------------------------------------------
    wire  [7:0]           w_r, w_g, w_b;

    ps1_gpu #(
        .VRAM_ROWS      ( 256               )
    ) u_gpu (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_sel          ( w_sel             ),
        .i_gp1          ( w_gp1             ),
        .i_wdat         ( r_word[31:0]      ),
        .i_we           ( w_we              ),
        .i_re           ( w_re              ),
        .o_rdat         ( w_rdat            ),
        .o_ack          ( w_ack             ),
        .i_dma_wr       ( 1'b0              ),
        .i_dma_wdat     ( 32'd0             ),
        .o_dma_wrdy     (                   ),
        .i_dma_rd       ( 1'b0              ),
        .o_dma_rdat     (                   ),
        .o_dma_rrdy     (                   ),
        .o_dma_req      (                   ),
        .i_vclk         ( w_clk             ),
        .o_vga_hsync    ( o_vga_hs          ),
        .o_vga_vsync    ( o_vga_vs          ),
        .o_vga_r        ( w_r               ),
        .o_vga_g        ( w_g               ),
        .o_vga_b        ( w_b               ),
        .o_hblank       (                   ),
        .o_vblank       (                   ),
        .o_dot          (                   ),
        .o_irq          (                   ));

    assign o_vga_r = w_r[7:4];                  // 4 bits a channel on the ZedBoard
    assign o_vga_g = w_g[7:4];
    assign o_vga_b = w_b[7:4];

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_blink_cnt;
    logic                 r_blink, r_vs_q;
    always_ff @(posedge w_clk) begin
        r_vs_q <= o_vga_vs;
        if (!w_rst_n) begin
            r_blink_cnt <= '0;
            r_blink     <= 1'b0;
        end else if (r_vs_q && !o_vga_vs) begin
            if (r_blink_cnt == 6'(BLINK - 1)) begin
                r_blink_cnt <= '0;
                r_blink     <= !r_blink;
            end else
                r_blink_cnt <= r_blink_cnt + 6'd1;
        end
        o_led <= {w_locked, 4'd0, r_stat[26], (r_state == S_DONE), r_blink};
    end

endmodule
`default_nettype wire
