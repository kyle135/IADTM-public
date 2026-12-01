//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        i2s_mic_rx.sv
//  Module:      i2s_mic_rx
//  Description:
//      I2S master receiver for one MEMS microphone such as the MSM261S4030H0R on the
//      MuseLab PMOD-Microphone v1.0. Drives SCK (i_clk / CLK_DIV) and WS (SCK / 64)
//      and shifts in the 24-bit, MSB-first, two's-complement word that the mic puts
//      in the channel selected by its L/R pin. The MSB comes one SCK after the WS
//      edge, as in standard I2S. SD is synchronised through two flip-flops and
//      sampled at the SCK rising edge. o_sample_valid pulses for one i_clk cycle per
//      frame (fs = i_clk / (64 * CLK_DIV)).
//
//  Date:        2026-12-01
//---------------------------------------------------------------------------------------
`default_nettype none

module i2s_mic_rx
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      CLK_DIV    = 16,     // i_clk cycles per SCK (even, >= 8)
    parameter integer      CHANNEL    = 0       // 0 = left (mic L/R low), 1 = right
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // I2S microphone pins                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_sck,                // Bit clock to the mic
    output logic          o_ws,                 // Word select (low = left half-frame)
    input  wire           i_sd,                 // Serial data from the mic (async)
    //------------------------------------------//---------------------------------------
    // Sample output                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic   [23:0] o_sample,             // Last sample, two's complement
    output logic          o_sample_valid        // One-cycle strobe: o_sample updated
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer HALF         = CLK_DIV / 2;          // i_clk cycles per SCK phase
    localparam integer DW           = $clog2(CLK_DIV);      // Divider counter width
    localparam integer SAMPLE_PHASE = HALF + 1;             // Divider count to read SD
    localparam integer BITS         = 24;                   // Mic word length
    localparam integer SLOT_OFFSET  = (CHANNEL != 0) ? 32 : 0;
    localparam integer FIRST_SLOT   = SLOT_OFFSET + 1;      // Slot carrying the MSB
    localparam integer LAST_SLOT    = SLOT_OFFSET + BITS;   // Slot carrying the LSB

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [DW-1:0]   r_div;                     // SCK phase counter, 0 .. CLK_DIV-1
    logic [5:0]      r_slot;                    // SCK cycle within the 64-cycle frame
    logic            r_sd_meta;                 // SD synchroniser, first stage
    logic            r_sd_sync;                 // SD synchroniser, second stage
    logic [BITS-2:0] r_shift;                   // Bits received so far (MSB first)

    // Combinational signals
    logic            c_fall;                    // SCK falls on this edge (new slot)
    logic            c_rise;                    // SCK rises on this edge
    logic            c_sample;                  // r_sd_sync holds SD at the SCK rise
    logic            c_in_word;                 // Current slot carries a data bit
    logic            c_last_bit;                // Current slot carries the LSB

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // r_sd_sync lags the pin by two edges, so at r_div == HALF + 1 it holds the value
    // the pin had on the edge that raised SCK (r_div == HALF - 1).
    assign c_fall     = (r_div == DW'(CLK_DIV - 1));
    assign c_rise     = (r_div == DW'(HALF - 1));
    assign c_sample   = (r_div == DW'(SAMPLE_PHASE));
    assign c_in_word  = (r_slot >= 6'(FIRST_SLOT)) && (r_slot <= 6'(LAST_SLOT));
    assign c_last_bit = (r_slot == 6'(LAST_SLOT));

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Synchroniser for the asynchronous SD input; no reset needed on a data path.
    always_ff @(posedge i_clk) begin : SD_SYNC
        r_sd_meta <= i_sd;
        r_sd_sync <= r_sd_meta;
    end : SD_SYNC

    always_ff @(posedge i_clk) begin : CLOCK_GEN
        if (!i_rst_n) begin
            r_div  <= '0;
            r_slot <= 6'd63;                    // First fall starts slot 0 (WS low)
            o_sck  <= 1'b0;
            o_ws   <= 1'b1;
        end
        else begin
            if (c_fall) begin
                r_div  <= '0;
                r_slot <= r_slot + 6'd1;
                o_sck  <= 1'b0;
                o_ws   <= (r_slot + 6'd1) >= 6'd32;   // WS changes with SCK falling
            end
            else begin
                r_div  <= r_div + DW'(1);
                if (c_rise)
                    o_sck <= 1'b1;
            end
        end
    end : CLOCK_GEN

    always_ff @(posedge i_clk) begin : SHIFT_IN
        if (!i_rst_n) begin
            r_shift        <= '0;
            o_sample       <= '0;
            o_sample_valid <= 1'b0;
        end
        else begin
            o_sample_valid <= 1'b0;
            if (c_sample && c_in_word) begin
                if (c_last_bit) begin
                    o_sample       <= {r_shift, r_sd_sync};
                    o_sample_valid <= 1'b1;
                end
                r_shift <= {r_shift[BITS-3:0], r_sd_sync};
            end
        end
    end : SHIFT_IN

endmodule : i2s_mic_rx
`default_nettype wire
