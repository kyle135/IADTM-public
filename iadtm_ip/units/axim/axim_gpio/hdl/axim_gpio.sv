//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_gpio.sv
//  Module:      axim_gpio
//  Description:
//      AXI4-Lite slave peripheral providing a simple GPIO controller with three
//      register-mapped resources: OUTPUT_DATA (R/W), OUTPUT_ENABLE (R/W, 1=output,
//      0=input), and INPUT_STATUS (RO). The write path latches the AW and W
//      channels independently and commits the access when both have been received;
//      the read path returns data on the cycle following the address handshake.
//
//  Date:        2026-05-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_gpio
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      N          =  8,     // GPIO pin count
    parameter integer      A          = 32,     // AXI address width in bits
    parameter integer      D          = 32,     // AXI data width in bits
    parameter bit          SYNC_INPUT =  1      // 1=2-FF synchronize i_gpio_in; 0=bypass
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,               // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Address Channel          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_awvalid,      // Write address valid
    output reg            o_s_axi_awready,      // Write address ready
    input  wire [  A-1:0] i_s_axi_awaddr,       // Write address
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Data Channel             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_wvalid,       // Write data valid
    output reg            o_s_axi_wready,       // Write data ready
    input  wire [  D-1:0] i_s_axi_wdata,        // Write data
    input  wire [D/8-1:0] i_s_axi_wstrb,        // Write byte strobes
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Response Channel         // Descriptions
    //------------------------------------------//---------------------------------------
    output reg            o_s_axi_bvalid,       // Write response valid
    input  wire           i_s_axi_bready,       // Write response ready
    output reg  [    1:0] o_s_axi_bresp,        // Write response (00=OKAY)
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Read Address Channel           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_arvalid,      // Read address valid
    output reg            o_s_axi_arready,      // Read address ready
    input  wire [  A-1:0] i_s_axi_araddr,       // Read address
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Read Data Channel              // Descriptions
    //------------------------------------------//---------------------------------------
    output reg            o_s_axi_rvalid,       // Read data valid
    input  wire           i_s_axi_rready,       // Read data ready
    output reg  [  D-1:0] o_s_axi_rdata,        // Read data
    output reg  [    1:0] o_s_axi_rresp,        // Read response (00=OKAY)
    //------------------------------------------//---------------------------------------
    // GPIO                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [  N-1:0] i_gpio_in,            // GPIO input pins
    output wire [  N-1:0] o_gpio_out,           // GPIO output value
    output wire [  N-1:0] o_gpio_oe             // GPIO output enable (1=output)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Register-map addresses (full A-bit compare — no aliasing across the address space)
    localparam logic [A-1:0] ADDR_OUTPUT_DATA   = 'h0; // OUTPUT_DATA   (R/W)
    localparam logic [A-1:0] ADDR_OUTPUT_ENABLE = 'h4; // OUTPUT_ENABLE (R/W)
    localparam logic [A-1:0] ADDR_INPUT_STATUS  = 'h8; // INPUT_STATUS  (RO)

    // AXI4-Lite response codes
    localparam logic [1:0]   AXI_RESP_OKAY     = 2'b00;
    localparam logic [1:0]   AXI_RESP_SLVERR   = 2'b10;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    reg  [  D-1:0] r_output_data;       // OUTPUT_DATA   register value
    reg  [  D-1:0] r_output_enable;     // OUTPUT_ENABLE register value
    reg            r_aw_done;           // AW handshake completed and address latched
    reg            r_w_done;            // W  handshake completed and data latched
    reg  [  A-1:0] r_waddr;             // Latched write address
    reg  [  D-1:0] r_wdata;             // Latched write data
    reg  [D/8-1:0] r_wstrb;             // Latched write byte strobes

    // Sampled GPIO input feeding the INPUT_STATUS read mux. Driven by a two-FF
    // synchronizer when SYNC_INPUT=1, or a direct passthrough when SYNC_INPUT=0
    // (caller guarantees i_gpio_in is already synchronous to i_clk).
    wire [  N-1:0] w_gpio_in_sampled;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_gpio_out = r_output_data  [N-1:0];
    assign o_gpio_oe  = r_output_enable[N-1:0];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Write path — latch AW and W independently, commit when both received
    always_ff @(posedge i_clk, negedge i_rst_n) begin : WRITE_PATH
        if (!i_rst_n) begin
            o_s_axi_awready <= 1'b1;
            o_s_axi_wready  <= 1'b1;
            o_s_axi_bvalid  <= 1'b0;
            o_s_axi_bresp   <= AXI_RESP_OKAY;
            r_aw_done       <= 1'b0;
            r_w_done        <= 1'b0;
            r_output_data   <= '0;
            r_output_enable <= '0;
            r_waddr         <= '0;
            r_wdata         <= '0;
            r_wstrb         <= '0;
        end
        else begin
            // Accept write address
            if (i_s_axi_awvalid && o_s_axi_awready) begin
                r_waddr         <= i_s_axi_awaddr;
                o_s_axi_awready <= 1'b0;
                r_aw_done       <= 1'b1;
            end
            // Accept write data
            if (i_s_axi_wvalid && o_s_axi_wready) begin
                r_wdata        <= i_s_axi_wdata;
                r_wstrb        <= i_s_axi_wstrb;
                o_s_axi_wready <= 1'b0;
                r_w_done       <= 1'b1;
            end
            // Commit write when both address and data have been captured
            if (r_aw_done && r_w_done) begin
                o_s_axi_bresp <= AXI_RESP_OKAY;
                case (r_waddr)
                    ADDR_OUTPUT_DATA: begin
                        for (int b = 0; b < D/8; b++)
                            if (r_wstrb[b])
                                r_output_data[b*8 +: 8] <= r_wdata[b*8 +: 8];
                    end
                    ADDR_OUTPUT_ENABLE: begin
                        for (int b = 0; b < D/8; b++)
                            if (r_wstrb[b])
                                r_output_enable[b*8 +: 8] <= r_wdata[b*8 +: 8];
                    end
                    ADDR_INPUT_STATUS:
                        ; // Read-only register: ignore data, address is still mapped → OKAY
                    default:
                        o_s_axi_bresp <= AXI_RESP_SLVERR; // Unmapped offset
                endcase
                o_s_axi_bvalid  <= 1'b1;
                r_aw_done       <= 1'b0;
                r_w_done        <= 1'b0;
            end
            // Clear bvalid when the master accepts the response, and only then take the
            // next AW and W. (Until 2026-12-07 AWREADY/WREADY rose at the commit, so a
            // second write could commit while the first B was pending: its response
            // overwrote the first, or was cleared by the first B handshake in the same
            // clock and never sent.)
            if (o_s_axi_bvalid && i_s_axi_bready) begin
                o_s_axi_bvalid  <= 1'b0;
                o_s_axi_awready <= 1'b1;
                o_s_axi_wready  <= 1'b1;
            end
        end
    end : WRITE_PATH

    // Read path — single-cycle response
    always_ff @(posedge i_clk, negedge i_rst_n) begin : READ_PATH
        if (!i_rst_n) begin
            o_s_axi_arready <= 1'b1;
            o_s_axi_rvalid  <= 1'b0;
            o_s_axi_rdata   <= '0;
            o_s_axi_rresp   <= AXI_RESP_OKAY;
        end
        else begin
            if (i_s_axi_arvalid && o_s_axi_arready) begin
                o_s_axi_arready <= 1'b0;
                o_s_axi_rvalid  <= 1'b1;
                case (i_s_axi_araddr)
                    ADDR_OUTPUT_DATA: begin
                        o_s_axi_rdata <= {{(D-N){1'b0}}, r_output_data[N-1:0]};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_OUTPUT_ENABLE: begin
                        o_s_axi_rdata <= {{(D-N){1'b0}}, r_output_enable[N-1:0]};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_INPUT_STATUS: begin
                        o_s_axi_rdata <= {{(D-N){1'b0}}, w_gpio_in_sampled};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    default: begin
                        o_s_axi_rdata <= '0;
                        o_s_axi_rresp <= AXI_RESP_SLVERR; // Unmapped offset
                    end
                endcase
            end
            if (o_s_axi_rvalid && i_s_axi_rready) begin
                o_s_axi_rvalid  <= 1'b0;
                o_s_axi_arready <= 1'b1;
            end
        end
    end : READ_PATH

    // GPIO input sampling — 2-FF synchronizer when SYNC_INPUT=1, direct
    // passthrough when SYNC_INPUT=0 (saves two flops and one cycle of read
    // latency when i_gpio_in is already in the i_clk domain).
    generate
        if (SYNC_INPUT) begin : g_sync
            reg [N-1:0] r_gpio_in_meta;     // First flop — metastability staging
            reg [N-1:0] r_gpio_in_sync;     // Second flop — clock-domain-safe sample
            always_ff @(posedge i_clk, negedge i_rst_n) begin : GPIO_SYNC
                if (!i_rst_n) begin
                    r_gpio_in_meta <= '0;
                    r_gpio_in_sync <= '0;
                end
                else begin
                    r_gpio_in_meta <= i_gpio_in;
                    r_gpio_in_sync <= r_gpio_in_meta;
                end
            end : GPIO_SYNC
            assign w_gpio_in_sampled = r_gpio_in_sync;
        end
        else begin : g_bypass
            assign w_gpio_in_sampled = i_gpio_in;
        end
    endgenerate

endmodule : axim_gpio
`default_nettype wire
