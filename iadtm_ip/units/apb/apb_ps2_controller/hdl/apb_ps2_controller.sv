//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_ps2_controller.sv
//  Module:      apb_ps2_controller
//  Description:
//      APB slave PS/2 receive controller. Captures PS/2 frames (start, 8 data,
//      odd parity, stop), exposes DATA/STATUS/CONTROL registers, and raises an
//      optional interrupt when a valid byte is received.
//
//  Date:        2026-06-03
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_ps2_controller
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      D = 32,              // APB data width in bits
    parameter integer      A = 8,               // APB address width in bits
    parameter integer      O = 1,               // APB slave-select bus width
    parameter integer      I = 0                // Slave index in i_pselx
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_pclk,              // APB clock
    input  wire            i_presetn,           // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // APB interface                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [A-1:0]    i_paddr,             // APB address
    input  wire [2:0]      i_pprot,             // APB protection bits (unused)
    input  wire [O-1:0]    i_pselx,             // APB select bus
    input  wire            i_penable,           // APB enable (access phase)
    input  wire            i_pwrite,            // APB direction (1=write)
    input  wire [D-1:0]    i_pwdata,            // APB write data
    input  wire [(D/8)-1:0] i_pstrb,            // APB write strobes (unused)
    output logic           o_pready,            // APB ready
    output logic [D-1:0]   o_prdata,            // APB read data
    output logic           o_pslverr,           // APB slave error
    //------------------------------------------//---------------------------------------
    // PS/2 interface                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_ps2_clk,           // PS/2 clock input
    input  wire            i_ps2_data,          // PS/2 data input
    output logic           o_irq                // Interrupt request output
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer       B            = D / 8;  // Number of bytes in APB data bus
    localparam logic [A-1:0] ADDR_DATA    = 'h00;   // Data register address
    localparam logic [A-1:0] ADDR_STATUS  = 'h04;   // Status register address
    localparam logic [A-1:0] ADDR_CONTROL = 'h08;   // Control register address

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic         w_selected;                   // APB slave selected
    logic         w_access_phase;               // APB access phase (selected + penable)
    logic         w_apb_write_en;               // APB write enable (access phase + pwrite)
    logic         w_apb_read_en;                // APB read enable (access phase + ~pwrite)
    logic         w_ps2_fall;                   // PS/2 clock falling edge detected

    logic [10:0]  c_frame_shift;                // Shift register for PS/2 frame bits
    logic [7:0]   c_frame_data;                 // Data bits extracted from PS/2 frame
    logic         c_frame_start_ok;             // Start bit is valid (0)
    logic         c_frame_stop_ok;              // Stop bit is valid (1)
    logic         c_frame_parity_ok;            // Parity bit is valid (odd parity)
    logic [5:0]   w_reg_addr;                   // Register address (6 bits for 64 registers)
    //
    logic         r_irq_enable;                 // Interrupt enable register
    logic         r_irq_pending;                // Interrupt pending flag
    logic [7:0]   r_rx_data;                    // Received data byte
    logic         r_rx_valid;                   // Received data valid flag
    logic         r_rx_overflow;                // Received data overflow flag
    logic         r_rx_parity_error;            // Received data parity error flag
    logic         r_rx_framing_error;           // Received data framing error flag
    logic [10:0]  r_ps2_shift;                  // Shift register for PS/2 frame bits
    logic [3:0]   r_ps2_bit_count;              // Bit counter for PS/2 frame (0-10)
    logic         r_ps2_clk_meta;               // Metastability register for PS/2 clock
    logic         r_ps2_clk_sync;               // Synchronized PS/2 clock
    logic         r_ps2_clk_sync_d;             // Delayed synchronized PS/2 clock
    logic         r_ps2_data_meta;              // Metastability register for PS/2 data
    logic         r_ps2_data_sync;              // Synchronized PS/2 data
    // Unused signals to avoid synthesis warnings
    logic         w_unused_pprot;               // Unused APB protection bits
    logic         w_unused_pstrb;               // Unused APB write strobes
    logic         w_unused_paddr;               // Unused APB address bits
    logic         w_unused_pwdata;              // Unused APB write data bits

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_selected     = i_pselx[I];
    assign w_access_phase = w_selected & i_penable;
    assign w_apb_write_en = w_access_phase & i_pwrite;
    assign w_apb_read_en  = w_access_phase & ~i_pwrite;
    assign w_reg_addr     = i_paddr[5:0];
    assign w_ps2_fall     = r_ps2_clk_sync_d & ~r_ps2_clk_sync;

    assign o_irq = r_irq_enable & r_irq_pending;

    assign w_unused_pprot = ^i_pprot;
    assign w_unused_pstrb = ^i_pstrb;
    assign w_unused_paddr = ^i_paddr[A-1:6];   // only paddr[5:0] selects a register
    assign w_unused_pwdata = ^i_pwdata[D-1:3]; // only pwdata[2:0] are written

    always_comb begin : APB_READ_MUX
        o_pready  = 1'b1;
        o_pslverr = 1'b0;
        o_prdata  = '0;

        if (w_selected) begin
            unique case (w_reg_addr)
                ADDR_DATA[5:0]: begin
                    o_prdata[7:0] = r_rx_data;
                end

                ADDR_STATUS[5:0]: begin
                    o_prdata[0] = r_rx_valid;
                    o_prdata[1] = r_rx_parity_error;
                    o_prdata[2] = r_rx_framing_error;
                    o_prdata[3] = r_rx_overflow;
                    o_prdata[4] = r_irq_pending;
                    o_prdata[5] = (r_ps2_bit_count != 4'd0);
                end

                ADDR_CONTROL[5:0]: begin
                    o_prdata[0] = r_irq_enable;
                end

                default: begin
                    o_pslverr = w_access_phase;
                end
            endcase
        end
    end : APB_READ_MUX

    always_comb begin : FRAME_DECODE
        c_frame_shift                   = r_ps2_shift;
        c_frame_shift[r_ps2_bit_count]  = r_ps2_data_sync;
        c_frame_data                    = c_frame_shift[8:1];
        c_frame_start_ok                = (c_frame_shift[0]  == 1'b0);
        c_frame_stop_ok                 = (c_frame_shift[10] == 1'b1);
        c_frame_parity_ok               = (^({c_frame_data, c_frame_shift[9]})) == 1'b1;
    end : FRAME_DECODE

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_pclk or negedge i_presetn) begin : PS2_SYNC
        if (!i_presetn) begin
            r_ps2_clk_meta   <= 1'b1;
            r_ps2_clk_sync   <= 1'b1;
            r_ps2_clk_sync_d <= 1'b1;
            r_ps2_data_meta  <= 1'b1;
            r_ps2_data_sync  <= 1'b1;
        end
        else begin
            r_ps2_clk_meta   <= i_ps2_clk;
            r_ps2_clk_sync   <= r_ps2_clk_meta;
            r_ps2_clk_sync_d <= r_ps2_clk_sync;
            r_ps2_data_meta  <= i_ps2_data;
            r_ps2_data_sync  <= r_ps2_data_meta;
        end
    end : PS2_SYNC

    always_ff @(posedge i_pclk or negedge i_presetn) begin : REG_CONTROL_RX
        if (!i_presetn) begin
            r_irq_enable       <= 1'b0;
            r_irq_pending      <= 1'b0;
            r_rx_data          <= 8'h00;
            r_rx_valid         <= 1'b0;
            r_rx_overflow      <= 1'b0;
            r_rx_parity_error  <= 1'b0;
            r_rx_framing_error <= 1'b0;
            r_ps2_shift        <= 11'h000;
            r_ps2_bit_count    <= 4'd0;
        end
        else begin
            if (w_apb_write_en && (w_reg_addr == ADDR_CONTROL[5:0])) begin
                r_irq_enable <= i_pwdata[0];

                if (i_pwdata[1]) begin
                    r_rx_parity_error  <= 1'b0;
                    r_rx_framing_error <= 1'b0;
                    r_rx_overflow      <= 1'b0;
                end

                if (i_pwdata[2]) begin
                    r_rx_valid      <= 1'b0;
                    r_irq_pending   <= 1'b0;
                    r_ps2_bit_count <= 4'd0;
                end
            end

            if (w_apb_read_en && (w_reg_addr == ADDR_DATA[5:0])) begin
                r_rx_valid    <= 1'b0;
                r_irq_pending <= 1'b0;
            end

            if (w_ps2_fall) begin
                r_ps2_shift <= c_frame_shift;

                if (r_ps2_bit_count == 4'd10) begin
                    if (c_frame_start_ok && c_frame_parity_ok && c_frame_stop_ok) begin
                        if (r_rx_valid) begin
                            r_rx_overflow <= 1'b1;
                        end
                        else begin
                            r_rx_data     <= c_frame_data;
                            r_rx_valid    <= 1'b1;
                            r_irq_pending <= 1'b1;
                        end
                    end
                    else begin
                        if (!c_frame_parity_ok)
                            r_rx_parity_error <= 1'b1;
                        if (!c_frame_start_ok || !c_frame_stop_ok)
                            r_rx_framing_error <= 1'b1;
                    end

                    r_ps2_bit_count <= 4'd0;
                end
                else begin
                    r_ps2_bit_count <= r_ps2_bit_count + 4'd1;
                end
            end
        end
    end : REG_CONTROL_RX

endmodule : apb_ps2_controller
`default_nettype wire
