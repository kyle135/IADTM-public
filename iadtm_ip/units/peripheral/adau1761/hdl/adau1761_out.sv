//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        adau1761_out.sv
//  Module:      adau1761_out
//  Description:
//      Stereo playback through an Analog Devices ADAU1761 codec (the ZedBoard's audio
//      chip): sets the codec up over I2C, then sends it 16-bit samples over I2S.
//
//      Clocking: i_clk is also the codec's MCLK (the board forwards it, e.g. with an
//      ODDR). Without PLL_ENA the codec takes MCLK = 512 x fs straight to its core, so
//      fs = i_clk / 512 (FRAME_CLKS must be 512): 41.95 kHz from a 21.477 MHz console
//      clock. With PLL_ENA its core runs from its fractional PLL at 1024 x fs, with
//      fs = i_clk / FRAME_CLKS: the PLL must make MCLK / (PLL_X + 1) x (PLL_R + PLL_N /
//      PLL_M) = 1024 x MCLK / FRAME_CLKS, with MCLK / (PLL_X + 1) at most 13.5 MHz, as the
//      Linux driver's adau_calc_pll_cfg chooses (21.477 MHz and FRAME_CLKS 487, CD audio's
//      44.1 kHz: X 1, R 4, N 100, M 487). The FPGA is the I2S master: 64 BCLKs a frame,
//      LRCLK = i_clk / FRAME_CLKS, low for the left channel; each word is MSB first, one
//      BCLK after the LRCLK edge, 16 bits then 16 zeros. Data and LRCLK change on BCLK's
//      falling edge. BCLK's half periods are FRAME_CLKS / 128 clocks, rounded down or up
//      so that each frame is exactly FRAME_CLKS (all 4 at 512).
//
//      Samples: i_left and i_right are read every clock and averaged over each frame
//      (FRAME_CLKS clocks), which also keeps tones above fs / 2 from folding back as
//      loudly. With AVERAGE = 0 the frame's last clock's sample is sent instead (for a
//      source whose sample period is the frame, such as the Saturn's SCSP: one sample
//      each frame, unchanged, and no multiplier).
//
//      Setup (after WAIT_CLKS, so the codec has powered up with MCLK running): 3-byte
//      writes to I2C address I2C_ADDR (0x3B with ADDR1 = ADDR0 = 1), register address
//      0x40xx then the value. The register values follow the Linux adau1761 driver
//      (sound/soc/codecs/adau17x1.h, adau1761.c): core clock on from MCLK at 512 x fs
//      (with PLL_ENA instead: the core off with the PLL as its source at 1024 x fs, the
//      PLL's six bytes (0x4002) in one write with the PLL on, WAIT_CLKS for it to lock,
//      then the core on); serial port slave, 64 bits a frame, I2S delay; converters at
//      fs; serial input straight to the DACs (no DSP); left and right playback mixers from
//      their DACs; line-out mixers at 0 dB; headphone and line outputs at 0 dB, unmuted;
//      DACs and playback on; all clocks on; then the dejitter circuit restarted. A NACK is
//      retried from the start up to three times; o_error says the codec never answered.
//  Date:        2026-12-04 (PLL 2026-12-06, AVERAGE 2026-12-25)
//---------------------------------------------------------------------------------------
`default_nettype none
module adau1761_out
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int        WAIT_CLKS = 262144,     // Before the first write (12 ms at 21.5 MHz)
    parameter int        SCL_DIV   = 128,        // Clocks per SCL half (84 kHz at 21.5 MHz)
    parameter logic [6:0] I2C_ADDR = 7'h3B,      // 0111 0 ADDR1 ADDR0
    parameter int        FRAME_CLKS = 512,       // Clocks a frame: 512 without the PLL
    parameter bit        PLL_ENA   = 1'b0,       // Core clock from the codec's PLL
    parameter int        PLL_X     = 1,          // Its input divider - 1 (0-3)
    parameter int        PLL_R     = 4,          // Its integer part (2-8)
    parameter int        PLL_N     = 100,        // Its fraction's numerator
    parameter int        PLL_M     = 487,        // and denominator
    parameter int        HP_VOL    = 0,          // Headphone volume, dB (-57 to +6, 1 dB steps)
    parameter bit        AVERAGE   = 1'b1        // 0: each frame's last sample, not the mean
) ( //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // Also the codec's MCLK
    input  wire              i_rst_n,           // Active low, synchronous to i_clk
    //------------------------------------------//---------------------------------------
    // Samples                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire signed [15:0] i_left,
    input  wire signed [15:0] i_right,
    //------------------------------------------//---------------------------------------
    // Codec                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic             o_bclk,
    output logic             o_lrclk,
    output logic             o_sdata,           // To the codec's DAC_SDATA (GPIO0)
    output wire              o_scl_oen,         // 0 = pull SCL low
    input  wire              i_scl,
    output wire              o_sda_oen,         // 0 = pull SDA low
    input  wire              i_sda,
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic             o_ready,           // Every register written and acknowledged
    output logic             o_error            // Gave up after three NACKed attempts
);

    //-----------------------------------------------------------------------------------
    // Setup table: {register address low byte, value}
    //-----------------------------------------------------------------------------------
    localparam int N_BASE = 21;
    localparam int N_REGS = PLL_ENA ? N_BASE + 2 : N_BASE;
    localparam int PLL_REG = 1;                 // With PLL_ENA: the PLL's 6-byte write
    // R29/R30: volume in bits 7:2 (57 = 0 dB), then unmute and enable / HP mode
    localparam logic [7:0] HP_REG = {6'(57 + HP_VOL), 2'b11};
    initial if (HP_VOL < -57 || HP_VOL > 6) $fatal(1, "adau1761_out: HP_VOL out of range");

    function automatic logic [15:0] base_write(input int i);
        case (i)
            0:  base_write = 16'h00_03;         // R0 clock control: core on, MCLK, 512 x fs
            1:  base_write = 16'h15_00;         // R15 serial port 0: slave, stereo
            2:  base_write = 16'h16_00;         // R16 serial port 1: 64 BCLKs, 1-BCLK delay
            3:  base_write = 16'h17_00;         // R17 converter 0: fs, DAC pair 1
            4:  base_write = 16'hF8_00;         // R64 serial port sampling rate: fs
            5:  base_write = 16'hEB_01;         // R57 DSP sampling rate: fs
            6:  base_write = 16'h1C_21;         // R22 left playback mixer: on, left DAC
            7:  base_write = 16'h1E_41;         // R24 right playback mixer: on, right DAC
            8:  base_write = 16'h20_03;         // R26 left line-out mixer: on, left 0 dB
            9:  base_write = 16'h21_09;         // R27 right line-out mixer: on, right 0 dB
            10: base_write = {8'h23, HP_REG};   // R29 left headphone: HP_VOL, unmuted, on
            11: base_write = {8'h24, HP_REG};   // R30 right headphone: HP_VOL, unmuted, HP mode
            12: base_write = 16'h25_E6;         // R31 left line out: 0 dB, unmuted, line mode
            13: base_write = 16'h26_E6;         // R32 right line out: 0 dB, unmuted
            14: base_write = 16'h29_03;         // R35 playback power: left and right on
            15: base_write = 16'h2A_03;         // R36 DAC control 0: both DACs on
            16: base_write = 16'hF2_01;         // R58 serial input route: to the DACs
            17: base_write = 16'hF9_7F;         // R65 clock enable 0: all
            18: base_write = 16'hFA_03;         // R66 clock enable 1: both digital clocks
            19: base_write = 16'h36_00;         // Dejitter control (0x4036): restart ...
            default: base_write = 16'h36_03;    // ... (as the driver does in slave mode)
        endcase
    endfunction
    // With PLL_ENA: R0 core off from the PLL at 1024 x fs, the PLL, R0 core on, then the rest
    function automatic logic [15:0] reg_write(input int i);
        if (!PLL_ENA)  reg_write = base_write(i);
        else if (i == 0) reg_write = 16'h00_0E;
        else if (i == 2) reg_write = 16'h00_0F;
        else           reg_write = base_write(i - 2);
    endfunction
    // The PLL control register (0x4002): M, N, {R, X, fractional}, {enable}
    localparam logic [47:0] PLL_BYTES = {16'(PLL_M), 16'(PLL_N),
                                         {1'b0, 4'(PLL_R), 2'(PLL_X), 1'b1}, 8'h01};

    //-----------------------------------------------------------------------------------
    // Setup over I2C
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { S_WAIT, S_GO, S_GAP, S_BUSY, S_NEXT, S_LOCK, S_DONE } state_t;
    state_t               r_state;
    logic [$clog2(WAIT_CLKS+1)-1:0] r_wait;
    logic [4:0]           r_reg;
    logic [2:0]           r_byte;
    logic [1:0]           r_tries;
    logic                 r_nack, r_start;
    wire                  w_done, w_addr_nack, w_data_nack, w_pop;
    wire                  w_pll = PLL_ENA && (r_reg == 5'(PLL_REG));
    wire  [15:0]          w_rw = reg_write(int'(r_reg));
    logic [7:0]           w_tx;
    always_comb begin
        if (r_byte == 3'd0)  w_tx = 8'h40;
        else if (w_pll)      w_tx = (r_byte == 3'd1) ? 8'h02 : PLL_BYTES[8*(7-int'(r_byte)) +: 8];
        else                 w_tx = (r_byte == 3'd1) ? w_rw[15:8] : w_rw[7:0];
    end

    always_ff @(posedge i_clk) begin
        r_start <= 1'b0;
        if (!i_rst_n) begin
            r_state <= S_WAIT; r_wait <= '0; r_reg <= '0; r_byte <= '0;
            r_tries <= '0; r_nack <= 1'b0; o_ready <= 1'b0; o_error <= 1'b0;
        end else begin
            if (w_pop) r_byte <= r_byte + 3'd1;
            case (r_state)
                S_WAIT: if (r_wait == ($bits(r_wait))'(WAIT_CLKS)) begin
                            r_wait <= '0; r_state <= S_GO;
                        end else r_wait <= r_wait + 1'b1;
                S_GO:   begin r_byte <= '0; r_start <= 1'b1; r_state <= S_GAP; end
                S_GAP:  r_state <= S_BUSY;
                S_BUSY: if (w_done) begin
                            if (w_addr_nack || w_data_nack) r_nack <= 1'b1;
                            r_state <= S_NEXT;
                        end
                S_NEXT: if (r_reg == 5'(N_REGS - 1)) begin
                            if (!r_nack) begin
                                o_ready <= 1'b1; r_state <= S_DONE;
                            end else if (r_tries == 2'd2) begin
                                o_error <= 1'b1; r_state <= S_DONE;
                            end else begin
                                r_tries <= r_tries + 2'd1; r_nack <= 1'b0;
                                r_reg <= '0; r_state <= S_WAIT;
                            end
                        end else begin
                            r_reg <= r_reg + 5'd1;
                            r_state <= (w_pll && !r_nack) ? S_LOCK : S_GO;
                        end
                S_LOCK: if (r_wait == ($bits(r_wait))'(WAIT_CLKS)) begin  // The PLL locks
                            r_wait <= '0; r_state <= S_GO;
                        end else r_wait <= r_wait + 1'b1;
                default: ;
            endcase
        end
    end

    i2c_master #(.SCL_DIV(SCL_DIV)) u_i2c (
        .i_clk          ( i_clk         ),
        .i_rst_n        ( i_rst_n       ),
        .i_i2c_start    ( r_start       ),
        .i_i2c_recover  ( 1'b0          ),
        .o_i2c_done     ( w_done        ),
        .o_i2c_bus_err  (               ),
        .o_i2c_arb_lost (               ),
        .o_i2c_addr_ack ( w_addr_nack   ),
        .o_i2c_data_ack ( w_data_nack   ),
        .i_i2c_addr10   ( 1'b0          ),
        .i_i2c_dev_addr ( {3'b000, I2C_ADDR} ),
        .i_i2c_tx_len   ( w_pll ? 8'd8 : 8'd3 ),
        .i_i2c_rx_len   ( 8'd0          ),
        .o_tx_pop       ( w_pop         ),
        .i_tx_data      ( w_tx          ),
        .o_rx_push      (               ),
        .o_rx_data      (               ),
        .o_scl_oen      ( o_scl_oen     ),
        .i_scl_in       ( i_scl         ),
        .o_sda_oen      ( o_sda_oen     ),
        .i_sda_in       ( i_sda         ));

    //-----------------------------------------------------------------------------------
    // Samples: the average of each frame, sent in the next one. r_h counts BCLK half
    // periods (128 a frame): r_h = floor(r_cnt x 128 / FRAME_CLKS)
    //-----------------------------------------------------------------------------------
    localparam int CW    = $clog2(FRAME_CLKS);
    localparam int AW    = 16 + CW;                         // Sum of a frame's samples
    localparam longint RECIP = ((longint'(1) << 25) + longint'(FRAME_CLKS) / 2) / longint'(FRAME_CLKS);
    logic [CW-1:0]        r_cnt;                // Clock within the frame
    logic [CW-1:0]        r_ph;                 // r_cnt x 128 mod FRAME_CLKS
    logic [6:0]           r_h;                  // [6] channel, [5:1] bit, [0] BCLK
    logic signed [AW-1:0] r_acc_l, r_acc_r;
    logic signed [15:0]   r_out_l, r_out_r;
    wire         [15:0]   w_word = r_h[6] ? r_out_r : r_out_l;

    function automatic logic signed [15:0] mean(input logic signed [AW-1:0] a);
        logic signed [AW+19:0] p;
        p = (AW+20)'(a) * (AW+20)'(signed'({1'b0, 18'(RECIP)}));
        return 16'((p + (AW+20)'(longint'(1) << 24)) >>> 25);   // Rounded
    endfunction

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_cnt <= '0; r_ph <= '0; r_h <= '0;
            r_acc_l <= '0; r_acc_r <= '0; r_out_l <= '0; r_out_r <= '0;
            o_bclk <= 1'b0; o_lrclk <= 1'b0; o_sdata <= 1'b0;
        end else begin
            if (r_cnt == CW'(FRAME_CLKS - 1)) begin
                r_cnt <= '0; r_ph <= '0; r_h <= '0;
                r_out_l <= AVERAGE ? mean(r_acc_l) : i_left;
                r_out_r <= AVERAGE ? mean(r_acc_r) : i_right;
                r_acc_l <= AW'(i_left);
                r_acc_r <= AW'(i_right);
            end else begin
                r_cnt <= r_cnt + 1'b1;
                if (32'(r_ph) + 32'd128 >= 32'(FRAME_CLKS)) begin
                    r_ph <= CW'(32'(r_ph) + 32'd128 - 32'(FRAME_CLKS)); r_h <= r_h + 7'd1;
                end else
                    r_ph <= CW'(32'(r_ph) + 32'd128);
                r_acc_l <= r_acc_l + AW'(i_left);
                r_acc_r <= r_acc_r + AW'(i_right);
            end
            // Outputs for this half period (registered, so all three move together)
            o_bclk  <= r_h[0];
            o_lrclk <= r_h[6];
            if (r_h[5:1] >= 5'd1 && r_h[5:1] <= 5'd16)
                o_sdata <= w_word[4'(5'd16 - r_h[5:1])];
            else
                o_sdata <= 1'b0;
        end
    end

endmodule
`default_nettype wire
