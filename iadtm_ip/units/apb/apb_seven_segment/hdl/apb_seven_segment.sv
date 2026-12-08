//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (kyle.gilsdorf@e-space.com)
//  File:        apb_seven_segment.sv
//  Module:      apb_seven_segment
//  Description:
//      APB slave register-mapped wrapper around the generic `seven_segment`
//      4-digit hex display driver, so a CPU can update the displayed value and
//      decimal points through the APB bus.
//
//  Register map (byte address, A[5:0] decoded):
//      $00 VALUE   - [15:0] R/W  4 hex nibbles: {dig3, dig2, dig1, dig0}
//      $04 DP      - [ 3:0] R/W  Decimal-point enable per digit (1 = lit)
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_seven_segment
#(  //-------------------------------------------//--------------------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//--------------------------------------
    parameter integer D            = 32,         // APB data bus width (bits)
    parameter integer A            = 8,          // APB address bus width (bits)
    parameter integer O            = 1,          // APB slave select width (number of slaves)
    parameter integer I            = 0,          // APB slave index (0..O-1)
    parameter int     CLK_HZ       = 50_000_000, // Input clock frequency in Hz
    parameter int     REFRESH_HZ   = 200         // Per-digit refresh rate (full bus 4x this)
)  (//-------------------------------------------//--------------------------------------
    // Clocks and resets                         // Descriptions
    //-------------------------------------------//--------------------------------------
    input  wire             i_pclk,              // APB clock
    input  wire             i_presetn,           // APB active-low asynchronous reset
    //-------------------------------------------//--------------------------------------
    // APB interface                             // Descriptions
    //-------------------------------------------//--------------------------------------
    input  wire [A-1:0]     i_paddr,             // APB address bus
    input  wire [2:0]       i_pprot,             // APB protection type (ignored)
    input  wire [O-1:0]     i_pselx,             // APB slave select (one-hot)
    input  wire             i_penable,           // APB enable
    input  wire             i_pwrite,            // APB write enable
    input  wire [D-1:0]     i_pwdata,            // APB write data bus
    input  wire [(D/8)-1:0] i_pstrb,             // APB write strobes (unused)
    output logic            o_pready,            // APB ready
    output logic [D-1:0]    o_prdata,            // APB read data bus
    output logic            o_pslverr,           // APB slave error
    //-------------------------------------------//--------------------------------------
    // 7-segment pads (active-low)                // Descriptions
    //-------------------------------------------//--------------------------------------
    output wire [3:0]       o_dig,               // Digit-select, one-hot active-low
    output wire [7:0]       o_seg                // Segment cathodes: [7]=dp [6:0]=gfedcba
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [A-1:0] ADDR_VALUE = 'h00;  // Display value register
    localparam logic [A-1:0] ADDR_DP    = 'h04;  // Decimal-point enable register

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [15:0] r_value;                        // Display value (4 hex nibbles)
    logic [ 3:0] r_dp;                            // Decimal-point enable per digit
    logic [ 5:0] w_reg_addr;                      // APB register address (6 bits for 64-byte space)
    logic        w_selected;                      // APB slave selected (i_pselx[I])
    logic        w_access_phase;                  // APB access phase (selected + penable)
    logic        w_apb_write_en;                  // APB write enable (access phase + pwrite)
    logic        w_addr_valid;                    // APB address matches a defined register
    // Sink unused APB input bits                //---------------------------------------
    logic        w_unused_pprot;                  // APB protection type is unused
    logic        w_unused_inputs;                 // Upper address/write-data/strobe bits are unused

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_selected     = i_pselx[I];
    assign w_access_phase = w_selected & i_penable;
    assign w_apb_write_en = w_access_phase & i_pwrite;
    assign w_reg_addr     = i_paddr[5:0];

    assign w_addr_valid = (w_reg_addr == ADDR_VALUE[5:0]) ||
                          (w_reg_addr == ADDR_DP[5:0]);

    assign w_unused_pprot  = ^i_pprot;
    assign w_unused_inputs = &{1'b0, i_paddr[A-1:6], i_pwdata[D-1:16], i_pstrb};

    always_comb begin : APB_READ_MUX
        o_pready  = 1'b1;
        o_pslverr = 1'b0;
        o_prdata  = '0;

        if (w_selected && w_access_phase) begin
            if (!w_addr_valid)
                o_pslverr = 1'b1;

            unique case (w_reg_addr)
                ADDR_VALUE[5:0]: o_prdata[15:0] = r_value;
                ADDR_DP[5:0]:    o_prdata[ 3:0] = r_dp;
                default: ;
            endcase
        end
    end : APB_READ_MUX

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_pclk or negedge i_presetn) begin : REGISTER_WRITE
        if (!i_presetn) begin
            r_value <= 16'h0000;
            r_dp    <= 4'b0000;
        end
        else if (w_apb_write_en) begin
            unique case (w_reg_addr)
                ADDR_VALUE[5:0]: r_value <= i_pwdata[15:0];
                ADDR_DP[5:0]:    r_dp    <= i_pwdata[3:0];
                default: ;
            endcase
        end
    end : REGISTER_WRITE

    //-----------------------------------------------------------------------------------
    // Display driver
    //-----------------------------------------------------------------------------------
    seven_segment
    #(  //-------------------------------------//------------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//------------------------------------------
        .CLK_HZ         ( CLK_HZ            ), // Input clock frequency in Hz
        .REFRESH_HZ     ( REFRESH_HZ        )) // Per-digit refresh rate
    u_seven_segment                            //------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // Clocks and resets                   // Descriptions
        //-------------------------------------//------------------------------------------
        .clk            ( i_pclk            ), // [ 1] System clock
        .rst_n          ( i_presetn         ), // [ 1] Active-low asynchronous reset
        //-------------------------------------//------------------------------------------
        // Display data                        // Descriptions
        //-------------------------------------//------------------------------------------
        .value          ( r_value           ), // [16] 4 hex nibbles to display
        .dp             ( r_dp              ), // [ 4] Decimal-point enable per digit
        //-------------------------------------//------------------------------------------
        // 7-segment pads (active-low)         // Descriptions
        //-------------------------------------//------------------------------------------
        .dig            ( o_dig             ), // [ 4] Digit-select, one-hot active-low
        .seg            ( o_seg             ));// [ 8] Segment cathodes: [7]=dp [6:0]=gfedcba

endmodule
`default_nettype wire
