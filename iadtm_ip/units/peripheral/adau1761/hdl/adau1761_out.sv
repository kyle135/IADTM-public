//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        adau1761_out.sv
//  Module:      adau1761_out
//  Description:
//      Stereo playback through an Analog Devices ADAU1761 codec (the ZedBoard's audio
//      chip): sets the codec up over I2C, then sends it 16-bit samples over I2S.
//
//      Clocking: i_clk is also the codec's MCLK (the board forwards it, e.g. with an
//      ODDR). The codec takes MCLK = 512 x fs straight to its core (no PLL), so
//      fs = i_clk / 512: 41.95 kHz from a 21.477 MHz console clock. The FPGA is the I2S
//      master: BCLK = i_clk / 8 (64 bits a frame), LRCLK = i_clk / 512, low for the left
//      channel; each word is MSB first, one BCLK after the LRCLK edge, 16 bits then 16
//      zeros. Data and LRCLK change on BCLK's falling edge.
//
//      Samples: i_left and i_right are read every clock and averaged over each frame
//      (512 clocks), which also keeps tones above fs / 2 from folding back as loudly.
//
//      Setup (after WAIT_CLKS, so the codec has powered up with MCLK running): 3-byte
//      writes to I2C address I2C_ADDR (0x3B with ADDR1 = ADDR0 = 1), register address
//      0x40xx then the value. The register values follow the Linux adau1761 driver
//      (sound/soc/codecs/adau17x1.h, adau1761.c): core clock on from MCLK at 512 x fs;
//      serial port slave, 64 bits a frame, I2S delay; converters at fs; serial input
//      straight to the DACs (no DSP); left and right playback mixers from their DACs;
//      line-out mixers at 0 dB; headphone and line outputs at 0 dB, unmuted; DACs and
//      playback on; all clocks on; then the dejitter circuit restarted. A NACK is retried
//      from the start up to three times; o_error says the codec never answered.
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module adau1761_out
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int        WAIT_CLKS = 262144,     // Before the first write (12 ms at 21.5 MHz)
    parameter int        SCL_DIV   = 128,        // Clocks per SCL half (84 kHz at 21.5 MHz)
    parameter logic [6:0] I2C_ADDR = 7'h3B       // 0111 0 ADDR1 ADDR0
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
    localparam int N_REGS = 21;
    function automatic logic [15:0] reg_write(input int i);
        case (i)
            0:  reg_write = 16'h00_03;          // R0 clock control: core on, MCLK, 512 x fs
            1:  reg_write = 16'h15_00;          // R15 serial port 0: slave, stereo
            2:  reg_write = 16'h16_00;          // R16 serial port 1: 64 BCLKs, 1-BCLK delay
            3:  reg_write = 16'h17_00;          // R17 converter 0: fs, DAC pair 1
            4:  reg_write = 16'hF8_00;          // R64 serial port sampling rate: fs
            5:  reg_write = 16'hEB_01;          // R57 DSP sampling rate: fs
            6:  reg_write = 16'h1C_21;          // R22 left playback mixer: on, left DAC
            7:  reg_write = 16'h1E_41;          // R24 right playback mixer: on, right DAC
            8:  reg_write = 16'h20_03;          // R26 left line-out mixer: on, left 0 dB
            9:  reg_write = 16'h21_09;          // R27 right line-out mixer: on, right 0 dB
            10: reg_write = 16'h23_E7;          // R29 left headphone: 0 dB, unmuted, on
            11: reg_write = 16'h24_E7;          // R30 right headphone: 0 dB, unmuted, HP mode
            12: reg_write = 16'h25_E6;          // R31 left line out: 0 dB, unmuted, line mode
            13: reg_write = 16'h26_E6;          // R32 right line out: 0 dB, unmuted
            14: reg_write = 16'h29_03;          // R35 playback power: left and right on
            15: reg_write = 16'h2A_03;          // R36 DAC control 0: both DACs on
            16: reg_write = 16'hF2_01;          // R58 serial input route: to the DACs
            17: reg_write = 16'hF9_7F;          // R65 clock enable 0: all
            18: reg_write = 16'hFA_03;          // R66 clock enable 1: both digital clocks
            19: reg_write = 16'h36_00;          // Dejitter control (0x4036): restart ...
            default: reg_write = 16'h36_03;     // ... (as the driver does in slave mode)
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Setup over I2C
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { S_WAIT, S_GO, S_GAP, S_BUSY, S_NEXT, S_DONE } state_t;
    state_t               r_state;
    logic [$clog2(WAIT_CLKS+1)-1:0] r_wait;
    logic [4:0]           r_reg;
    logic [1:0]           r_byte;
    logic [1:0]           r_tries;
    logic                 r_nack, r_start;
    wire                  w_done, w_addr_nack, w_data_nack, w_pop;
    wire  [15:0]          w_rw = reg_write(int'(r_reg));
    wire  [7:0]           w_tx = (r_byte == 2'd0) ? 8'h40 : (r_byte == 2'd1) ? w_rw[15:8] : w_rw[7:0];

    always_ff @(posedge i_clk) begin
        r_start <= 1'b0;
        if (!i_rst_n) begin
            r_state <= S_WAIT; r_wait <= '0; r_reg <= '0; r_byte <= '0;
            r_tries <= '0; r_nack <= 1'b0; o_ready <= 1'b0; o_error <= 1'b0;
        end else begin
            if (w_pop) r_byte <= r_byte + 2'd1;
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
                            r_reg <= r_reg + 5'd1; r_state <= S_GO;
                        end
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
        .i_i2c_tx_len   ( 8'd3          ),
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
    // Samples: the average of each 512-clock frame, sent in the next one
    //-----------------------------------------------------------------------------------
    logic [8:0]           r_cnt;                // Frame position: [8] channel, [7:3] bit, [2] BCLK
    logic signed [24:0]   r_acc_l, r_acc_r;
    logic signed [15:0]   r_out_l, r_out_r;
    wire         [15:0]   w_word = r_cnt[8] ? r_out_r : r_out_l;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_cnt <= '0; r_acc_l <= '0; r_acc_r <= '0; r_out_l <= '0; r_out_r <= '0;
            o_bclk <= 1'b0; o_lrclk <= 1'b0; o_sdata <= 1'b0;
        end else begin
            r_cnt <= r_cnt + 9'd1;
            if (r_cnt == 9'd511) begin
                r_out_l <= 16'((r_acc_l + 25'sd256) >>> 9);  // Rounded mean of the frame
                r_out_r <= 16'((r_acc_r + 25'sd256) >>> 9);
                r_acc_l <= 25'(i_left);
                r_acc_r <= 25'(i_right);
            end else begin
                r_acc_l <= r_acc_l + 25'(i_left);
                r_acc_r <= r_acc_r + 25'(i_right);
            end
            // Outputs for clock r_cnt (registered, so all three move together)
            o_bclk  <= r_cnt[2];
            o_lrclk <= r_cnt[8];
            if (r_cnt[7:3] >= 5'd1 && r_cnt[7:3] <= 5'd16)
                o_sdata <= w_word[4'(5'd16 - r_cnt[7:3])];
            else
                o_sdata <= 1'b0;
        end
    end

endmodule
`default_nettype wire
