//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        axim_sram.sv
//  Module:      axim_sram
//  Description:
//      AXI4-Lite slave for a 16-bit asynchronous external SRAM with byte enables,
//      built on sram_controller. The SRAM window is 2**(ADDR_WIDTH+1) bytes from
//      address 0; byte address b is SRAM word b/2, lower byte for even b. A D-bit
//      beat (D = 16, 32 or 64) is carried out as D/16 SRAM accesses, lowest half
//      first; on a write, a half whose two strobes are both low is not accessed, so
//      a beat with no strobes set makes no access. The low address bits within a
//      beat are ignored.
//
//      The AW and W channels are captured independently; the write starts when both
//      are held, and the B response is raised when it has finished. A read starts
//      when AR is held and returns R when every half has been read. One write and
//      one read can be held at a time: AWREADY, WREADY and ARREADY drop when their
//      channel is captured and rise again after the B or R handshake. When a write
//      and a read are both waiting, the write goes first; a direction that has just
//      finished cannot start again until its response is accepted, so the other one
//      always goes next and neither is held off. Addresses outside the window return
//      SLVERR (RDATA = 0) and make no SRAM access.
//
//      READ_WAIT, WRITE_SETUP, WRITE_PULSE and WRITE_HOLD set the SRAM's read time and
//      write shape, and wait_i lengthens a read or a write pulse one clock per clock
//      it is high (see sram_controller). A read access is R = 1 + READ_WAIT clocks and
//      a write access W = WRITE_SETUP + WRITE_PULSE + WRITE_HOLD; with no wait_i the
//      response of a beat rises (R or W + 1) * D/16 + 2 clocks after its last address
//      or data handshake, 2 * D/16 + 2 with the defaults.
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_sram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      A          = 32,     // AXI address width in bits
    parameter integer      D          = 32,     // AXI data width in bits: 16, 32 or 64
    parameter integer      ADDR_WIDTH = 26,     // SRAM address width (16-bit words)
    parameter integer      READ_WAIT   = 0,     // Clocks added to every SRAM read (see sram_controller)
    parameter integer      WRITE_SETUP = 0,     // Clocks of address and data before WE (see sram_controller)
    parameter integer      WRITE_PULSE = 1,     // Clocks of WE and byte enables (see sram_controller)
    parameter integer      WRITE_HOLD  = 0      // Clocks of address and data after WE (see sram_controller)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Address Channel          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_awvalid,      // Write address valid
    output wire           o_s_axi_awready,      // Write address ready
    input  wire [  A-1:0] i_s_axi_awaddr,       // Write address
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Data Channel             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_wvalid,       // Write data valid
    output wire           o_s_axi_wready,       // Write data ready
    input  wire [  D-1:0] i_s_axi_wdata,        // Write data
    input  wire [D/8-1:0] i_s_axi_wstrb,        // Write byte strobes
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Response Channel         // Descriptions
    //------------------------------------------//---------------------------------------
    output reg            o_s_axi_bvalid,       // Write response valid
    input  wire           i_s_axi_bready,       // Write response ready
    output reg  [    1:0] o_s_axi_bresp,        // Write response (00=OKAY, 10=SLVERR)
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Read Address Channel           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_arvalid,      // Read address valid
    output wire           o_s_axi_arready,      // Read address ready
    input  wire [  A-1:0] i_s_axi_araddr,       // Read address
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Read Data Channel              // Descriptions
    //------------------------------------------//---------------------------------------
    output reg            o_s_axi_rvalid,       // Read data valid
    input  wire           i_s_axi_rready,       // Read data ready
    output reg  [  D-1:0] o_s_axi_rdata,        // Read data
    output reg  [    1:0] o_s_axi_rresp,        // Read response (00=OKAY, 10=SLVERR)
    //------------------------------------------//---------------------------------------
    // External SRAM                            // Descriptions
    //------------------------------------------//---------------------------------------
    output wire                  clk_o,         // Clock mirror
    output wire [ADDR_WIDTH-1:0] addr_o,        // Word address
    output wire                  addr_valid_o,  // High during an access
    output wire                  cntl_reg_enable_o, // Unused, tied low
    output wire                  chip_enable_o, // High during an access
    output wire                  output_enable_o, // High during a read
    output wire                  write_en_o,    // High during the write pulse
    output wire                  lower_byte_en_o, // data[7:0] enabled
    output wire                  upper_byte_en_o, // data[15:8] enabled
    inout  wire [          15:0] data_io,       // Bidirectional data
    input  wire                  wait_i         // High lengthens the read or write pulse one clock
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int          HALVES          = D / 16;                           // SRAM accesses per beat
    localparam int          HW              = (HALVES > 1) ? $clog2(HALVES) : 1; // Half index width
    localparam int          WB              = $clog2(D / 8);                    // Byte offset width within a beat
    localparam logic [1:0]  AXI_RESP_OKAY   = 2'b00;
    localparam logic [1:0]  AXI_RESP_SLVERR = 2'b10;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // AXI channel capture; each register is held until the B or R handshake
    reg  [    A-1:0] r_awaddr;          // Captured write address
    reg              r_aw_full;         // AW captured
    reg  [    D-1:0] r_wdata;           // Captured write data
    reg  [  D/8-1:0] r_wstrb;           // Captured write strobes
    reg              r_w_full;          // W captured
    reg  [    A-1:0] r_araddr;          // Captured read address
    reg              r_ar_full;         // AR captured

    // Transaction sequencing
    typedef enum logic [1:0] { S_IDLE, S_ISSUE, S_WAIT } state_t;
    state_t          r_state;
    reg              r_is_write;        // Transaction in progress is a write
    reg  [HALVES-1:0] r_todo;           // Halves still to access
    reg  [   HW-1:0] r_half;            // Half being accessed

    // Decode
    wire             w_wr_pend;         // Write held and not yet answered
    wire             w_rd_pend;         // Read held and not yet answered
    wire             w_start_write;     // Start the held write this clock
    wire             w_start_read;      // Start the held read this clock
    wire             w_aw_oor;          // Write address outside the window
    wire             w_ar_oor;          // Read address outside the window
    reg  [HALVES-1:0] w_wmask;          // Halves with at least one write strobe set
    wire [HALVES-1:0] w_remaining;      // Halves left once the current one is done
    wire [   HW-1:0] w_go_half;         // Half to start this clock
    wire [    A-1:0] w_addr;            // Address of the transaction in progress

    // sram_controller strobe interface
    wire             c_go;
    wire [ADDR_WIDTH-1:0] c_addr;
    wire [     15:0] c_wdata;
    wire [      1:0] c_be;
    wire [     15:0] c_rdata;
    wire             c_done;

    // Lowest set bit of a half mask
    function automatic [HW-1:0] lowest_half(input [HALVES-1:0] m);
        lowest_half = '0;
        for (int i = HALVES - 1; i >= 0; i--)
            if (m[i]) lowest_half = HW'(i);
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_s_axi_awready = !r_aw_full;
    assign o_s_axi_wready  = !r_w_full;
    assign o_s_axi_arready = !r_ar_full;

    // Out of range = byte address at or beyond 2**(ADDR_WIDTH+1)
    assign w_aw_oor = ((r_awaddr >> (ADDR_WIDTH + 1)) != '0);
    assign w_ar_oor = ((r_araddr >> (ADDR_WIDTH + 1)) != '0);

    always_comb begin : WRITE_HALF_MASK
        for (int k = 0; k < HALVES; k++)
            w_wmask[k] = |r_wstrb[2*k +: 2];
    end : WRITE_HALF_MASK

    assign w_wr_pend     = r_aw_full && r_w_full && !o_s_axi_bvalid;
    assign w_rd_pend     = r_ar_full && !o_s_axi_rvalid;
    assign w_start_write = (r_state == S_IDLE) && w_wr_pend;
    assign w_start_read  = (r_state == S_IDLE) && w_rd_pend && !w_wr_pend;

    // The next half starts in the clock the previous one reports done
    assign w_remaining   = r_todo & ~(HALVES'(1) << r_half);
    assign w_go_half     = (r_state == S_ISSUE) ? lowest_half(r_todo) : lowest_half(w_remaining);
    assign w_addr        = r_is_write ? r_awaddr : r_araddr;

    assign c_go          = (r_state == S_ISSUE) || ((r_state == S_WAIT) && c_done && (w_remaining != '0));
    assign c_addr        = ADDR_WIDTH'((w_addr >> WB) * HALVES + w_go_half);
    assign c_wdata       = r_wdata[16*w_go_half +: 16];
    assign c_be          = r_wstrb[ 2*w_go_half +:  2];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : CHANNELS
        if (!i_rst_n) begin
            r_awaddr       <= '0;
            r_aw_full      <= 1'b0;
            r_wdata        <= '0;
            r_wstrb        <= '0;
            r_w_full       <= 1'b0;
            r_araddr       <= '0;
            r_ar_full      <= 1'b0;
            o_s_axi_bvalid <= 1'b0;
            o_s_axi_bresp  <= AXI_RESP_OKAY;
            o_s_axi_rvalid <= 1'b0;
            o_s_axi_rdata  <= '0;
            o_s_axi_rresp  <= AXI_RESP_OKAY;
            r_state        <= S_IDLE;
            r_is_write     <= 1'b0;
            r_todo         <= '0;
            r_half         <= '0;
        end
        else begin
            // Capture the address and data channels
            if (i_s_axi_awvalid && !r_aw_full) begin
                r_awaddr  <= i_s_axi_awaddr;
                r_aw_full <= 1'b1;
            end
            if (i_s_axi_wvalid && !r_w_full) begin
                r_wdata  <= i_s_axi_wdata;
                r_wstrb  <= i_s_axi_wstrb;
                r_w_full <= 1'b1;
            end
            if (i_s_axi_arvalid && !r_ar_full) begin
                r_araddr  <= i_s_axi_araddr;
                r_ar_full <= 1'b1;
            end

            // Responses: release the channels once the master takes them
            if (o_s_axi_bvalid && i_s_axi_bready) begin
                o_s_axi_bvalid <= 1'b0;
                r_aw_full      <= 1'b0;
                r_w_full       <= 1'b0;
            end
            if (o_s_axi_rvalid && i_s_axi_rready) begin
                o_s_axi_rvalid <= 1'b0;
                r_ar_full      <= 1'b0;
            end

            case (r_state)
                S_IDLE: begin
                    if (w_start_write) begin
                        r_is_write   <= 1'b1;
                        if (w_aw_oor || (w_wmask == '0)) begin
                            o_s_axi_bvalid <= 1'b1;
                            o_s_axi_bresp  <= w_aw_oor ? AXI_RESP_SLVERR : AXI_RESP_OKAY;
                        end else begin
                            r_todo  <= w_wmask;
                            r_state <= S_ISSUE;
                        end
                    end
                    else if (w_start_read) begin
                        r_is_write   <= 1'b0;
                        if (w_ar_oor) begin
                            o_s_axi_rvalid <= 1'b1;
                            o_s_axi_rdata  <= '0;
                            o_s_axi_rresp  <= AXI_RESP_SLVERR;
                        end else begin
                            r_todo  <= {HALVES{1'b1}};
                            r_state <= S_ISSUE;
                        end
                    end
                end
                S_ISSUE: begin                      // c_go is high: the controller starts the first half
                    r_half  <= w_go_half;
                    r_state <= S_WAIT;
                end
                S_WAIT: begin
                    if (c_done) begin
                        if (!r_is_write) o_s_axi_rdata[16*r_half +: 16] <= c_rdata;
                        r_todo <= w_remaining;
                        if (w_remaining != '0) begin    // c_go is high: the next half starts now
                            r_half <= w_go_half;
                        end else if (r_is_write) begin
                            o_s_axi_bvalid <= 1'b1;
                            o_s_axi_bresp  <= AXI_RESP_OKAY;
                            r_state        <= S_IDLE;
                        end else begin
                            o_s_axi_rvalid <= 1'b1;
                            o_s_axi_rresp  <= AXI_RESP_OKAY;
                            r_state        <= S_IDLE;
                        end
                    end
                end
                default: r_state <= S_IDLE;
            endcase
        end
    end : CHANNELS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    sram_controller
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .ADDR_WIDTH             ( ADDR_WIDTH         ), // SRAM word address width
        .DATA_WIDTH             ( 16                 ), // SRAM data width
        .READ_WAIT              ( READ_WAIT          ), // Clocks added to every read
        .WRITE_SETUP            ( WRITE_SETUP        ), // Clocks before the write pulse
        .WRITE_PULSE            ( WRITE_PULSE        ), // Clocks of the write pulse
        .WRITE_HOLD             ( WRITE_HOLD         )) // Clocks after the write pulse
    u_sram_controller
    (   //-----------------------------------------//------------------------------------
        // Clock and reset                         // Direction, width, description
        //-----------------------------------------//------------------------------------
        .clk_i                  ( i_clk              ), // [I][1]
        .rst_n_i                ( i_rst_n            ), // [I][1]
        //-----------------------------------------//------------------------------------
        // Strobe interface                        // Direction, width, description
        //-----------------------------------------//------------------------------------
        .addr_i                 ( c_addr             ), // [I][ADDR_WIDTH]
        .we_i                   ( r_is_write         ), // [I][1]
        .data_i                 ( c_wdata            ), // [I][16]
        .be_i                   ( c_be               ), // [I][2]
        .go_i                   ( c_go               ), // [I][1]
        .data_o                 ( c_rdata            ), // [O][16]
        .done_o                 ( c_done             ), // [O][1]
        //-----------------------------------------//------------------------------------
        // External SRAM                           // Direction, width, description
        //-----------------------------------------//------------------------------------
        .clk_o                  ( clk_o              ), // [O][1]
        .addr_o                 ( addr_o             ), // [O][ADDR_WIDTH]
        .addr_valid_o           ( addr_valid_o       ), // [O][1]
        .cntl_reg_enable_o      ( cntl_reg_enable_o  ), // [O][1]
        .chip_enable_o          ( chip_enable_o      ), // [O][1]
        .output_enable_o        ( output_enable_o    ), // [O][1]
        .write_en_o             ( write_en_o         ), // [O][1]
        .lower_byte_en_o        ( lower_byte_en_o    ), // [O][1]
        .upper_byte_en_o        ( upper_byte_en_o    ), // [O][1]
        .data_io                ( data_io            ), // [IO][16]
        .wait_i                 ( wait_i             )); // [I][1]

endmodule : axim_sram
`default_nettype wire
