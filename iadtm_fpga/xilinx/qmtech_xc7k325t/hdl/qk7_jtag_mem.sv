//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_jtag_mem.sv
//  Module:      qk7_jtag_mem
//  Description:
//      Files into the DDR3 and out again over the JTAG cable, and 64 bits each way for a
//      console's counters and controls: what xsdb did on the ZedBoard through the ARM
//      (dow, mrd, mwr and the EMIO GPIO). JTAG instruction USER4 (IR 0x23) through
//      BSCANE2; tcl/jtag_mem.tcl is the other end.
//
//      One scan of the data register is one transfer, bit 0 first:
//        in    bits 63:0   {byte address[31:0], 12'd0, command[3:0], KEY[15:0]}; a scan
//                          without the key does nothing, so zeros read the status
//              then        command 1: words of 128 bits, written from the address on
//                          command 3: 64 bits for o_gpio
//        out   bits 63:0   {words written since configuration[31:0], flags[7:0],
//                          VERSION[7:0], MAGIC[15:0]}
//              then        128 bits of nothing, in which the first word is fetched, then
//                          command 2: words of 128 bits from the address on
//                          command 4: i_gpio, 64 bits
//      Any number of words a scan; addresses are multiples of 16. The byte at the lowest
//      address is bits 7:0 of its word, so a file goes in as it is.
//      flags: 0 the controller has calibrated, 1 a word waits for the controller, 2 a word
//      came before the last was taken (lost), 3 a word was not there in time (read as the
//      one before), 4 the memory port was asked for what it can't do. 2 and 3 stay until
//      the controller's reset. The flags stand still while USER4 is selected: select
//      another instruction (BYPASS) and USER4 again to see new ones.
//      A word takes 128 TCKs, 4 us at 30 MHz; the port takes or gives one in well under
//      1 us, whatever the consoles do.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_jtag_mem
(   //------------------------------------------//---------------------------------------
    // The memory (i_clk: the controller's      // Descriptions
    // user clock)                              //
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] ui_clk
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_port_err,           // For flag 4
    output logic          o_valid,              // One 16-byte word
    output logic          o_we,
    output logic [23:0]   o_adr,
    output logic [127:0]  o_wdat,
    input  wire           i_ready,
    input  wire           i_rvalid,             // A read's data
    input  wire  [127:0]  i_rdat,
    //------------------------------------------//---------------------------------------
    // The console (i_aclk)                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_aclk,               // [CLK]
    input  wire  [63:0]   i_gpio,               // Taken as one when command 4 asks
    output logic [63:0]   o_gpio                // Each bit synchronised on its own; 0 at first
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [15:0] KEY     = 16'h4D37;
    localparam logic [15:0] MAGIC   = 16'h4B37;
    localparam logic [7:0]  VERSION = 8'd1;
    localparam logic [3:0]  C_WRITE = 4'd1;
    localparam logic [3:0]  C_READ  = 4'd2;
    localparam logic [3:0]  C_OUT   = 4'd3;     // o_gpio
    localparam logic [3:0]  C_IN    = 4'd4;     // i_gpio

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals, JTAG side (DRCK). No reset: Capture-DR starts every scan. The
    // values given here are the flip-flops' after configuration.
    logic [127:0]         r_in;                 // The last 128 bits in
    logic [127:0]         r_out;                // Bits on their way out
    logic [6:0]           r_bit;                // Bit of the header or word
    logic                 r_body;               // The header is over
    logic                 r_again;              // ... and so is the first 128 bits after it
    logic [3:0]           r_cmd;
    logic [23:0]          r_adr;                // Next word
    logic [31:0]          r_words   = '0;       // Words written
    logic                 r_req_tog = 1'b0;     // Flips with each word asked for
    logic                 r_req_we  = 1'b0;     // What is asked: still until the next one
    logic [23:0]          r_req_adr = '0;
    logic [127:0]         r_req_dat = '0;
    logic                 r_late_tog = 1'b0;    // Flips when a read word was late
    logic                 r_in_tog  = 1'b0;     // Flips to take i_gpio
    logic [63:0]          r_gpio    = '0;
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_rsp_sync = '0;      // r_rsp_tog in DRCK

    // Registered signals, memory side (i_clk)
    (* ASYNC_REG = "TRUE" *)
    logic [2:0]           r_req_sync = '0;      // r_req_tog; [2] is the last value
    (* ASYNC_REG = "TRUE" *)
    logic [2:0]           r_late_sync = '0;
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_sel_sync;           // USER4 selected
    logic                 r_rsp_tog = 1'b0;     // Follows r_req_tog when a word has come
    logic [127:0]         r_rdat;               // It: still until the next one
    logic                 r_lost;
    logic                 r_late;
    logic [7:0]           r_flags;              // Still while USER4 is selected

    // Registered signals, console side (i_aclk)
    (* ASYNC_REG = "TRUE" *)
    logic [2:0]           r_in_sync = '0;
    logic [63:0]          r_snap;               // i_gpio as taken
    (* ASYNC_REG = "TRUE" *)
    logic [63:0]          r_gpio_meta;

    // Combinational and connectivity signals
    logic [127:0]         c_in;                 // r_in with this bit
    logic                 c_new;                // A word is asked for
    wire                  w_capture;
    wire                  w_drck_unbuf;
    wire                  w_drck;
    wire                  w_sel;
    wire                  w_shift;
    wire                  w_tdi;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_in  = {w_tdi, r_in[127:1]};
    assign c_new = r_req_sync[2] ^ r_req_sync[1];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_drck) begin : SCAN
        r_rsp_sync <= {r_rsp_sync[0], r_rsp_tog};
        if (w_capture) begin
            r_bit   <= '0;
            r_body  <= 1'b0;
            r_again <= 1'b0;
            r_cmd   <= '0;
            r_out   <= {64'd0, r_words, r_flags, VERSION, MAGIC};
        end
        else if (w_shift) begin
            r_in  <= c_in;
            r_out <= {1'b0, r_out[127:1]};
            r_bit <= r_bit + 7'd1;
            if (!r_body) begin
                if (r_bit == 7'd63) begin                       // The header is in
                    r_body <= 1'b1;
                    r_bit  <= '0;
                    r_adr  <= c_in[96 + 4 +: 24];
                    if (c_in[64 +: 16] == KEY) begin
                        r_cmd <= c_in[80 +: 4];
                        if (c_in[80 +: 4] == C_READ) begin      // Fetch the first word
                            r_req_we  <= 1'b0;
                            r_req_adr <= c_in[96 + 4 +: 24];
                            r_req_tog <= ~r_req_tog;
                            r_adr     <= c_in[96 + 4 +: 24] + 24'd1;
                        end
                        if (c_in[80 +: 4] == C_IN) r_in_tog <= ~r_in_tog;
                    end
                end
            end
            else begin
                if (r_cmd == C_OUT && r_bit == 7'd63 && !r_again) r_gpio <= c_in[127:64];
                if (r_bit == 7'd127) begin                      // A word is over
                    r_again <= 1'b1;
                    if (r_cmd == C_WRITE || r_cmd == C_READ) begin
                        r_req_we  <= (r_cmd == C_WRITE);
                        r_req_adr <= r_adr;
                        r_req_dat <= c_in;
                        r_req_tog <= ~r_req_tog;
                        r_adr     <= r_adr + 24'd1;
                    end
                    if (r_cmd == C_WRITE) r_words <= r_words + 32'd1;
                    if (r_cmd == C_READ) begin
                        r_out <= r_rdat;
                        if (r_rsp_sync[1] != r_req_tog) r_late_tog <= ~r_late_tog;
                    end
                    if (r_cmd == C_IN && !r_again) r_out <= {64'd0, r_snap};
                end
            end
        end
    end : SCAN

    // The synchronisers run through the reset, so that its end is no edge
    always_ff @(posedge i_clk) begin : SYNC
        r_req_sync  <= {r_req_sync[1:0], r_req_tog};
        r_late_sync <= {r_late_sync[1:0], r_late_tog};
        r_sel_sync  <= {r_sel_sync[0], w_sel};
    end : SYNC

    always_ff @(posedge i_clk) begin : MEMORY
        if (!i_rst_n) begin
            o_valid <= 1'b0;
            o_we    <= 1'b0;
            o_adr   <= '0;
            o_wdat  <= '0;
            r_rdat  <= '0;
            r_lost  <= 1'b0;
            r_late  <= 1'b0;
        end
        else begin
            if (i_ready) o_valid <= 1'b0;
            if (c_new) begin
                if (o_valid && !i_ready) r_lost <= 1'b1;
                else begin
                    o_valid <= 1'b1;
                    o_we    <= r_req_we;
                    o_adr   <= r_req_adr;
                    o_wdat  <= r_req_dat;
                end
            end
            if (i_rvalid) begin
                r_rdat    <= i_rdat;
                r_rsp_tog <= r_req_sync[2];
            end
            if (r_late_sync[2] ^ r_late_sync[1]) r_late <= 1'b1;
        end
    end : MEMORY

    always_ff @(posedge i_clk) begin : FLAGS
        if (!r_sel_sync[1]) r_flags <= {3'd0, i_port_err, r_late, r_lost, o_valid, i_rst_n};
    end : FLAGS

    always_ff @(posedge i_aclk) begin : CONSOLE
        r_in_sync   <= {r_in_sync[1:0], r_in_tog};
        r_gpio_meta <= r_gpio;
        o_gpio      <= r_gpio_meta;
        if (r_in_sync[2] ^ r_in_sync[1]) r_snap <= i_gpio;
    end : CONSOLE

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    BSCANE2 #(.JTAG_CHAIN(4)) u_bscan
    (   .CAPTURE ( w_capture  ),                // [O][1] Capture-DR
        .DRCK    ( w_drck_unbuf ),              // [O][1] TCK in Capture-DR and Shift-DR
        .RESET   (            ),                // [O][1] Unused
        .RUNTEST (            ),                // [O][1] Unused
        .SEL     ( w_sel      ),                // [O][1] USER4 selected
        .SHIFT   ( w_shift    ),                // [O][1] Shift-DR
        .TCK     (            ),                // [O][1] Unused
        .TDI     ( w_tdi      ),                // [O][1] TDI
        .TMS     (            ),                // [O][1] Unused
        .UPDATE  (            ),                // [O][1] Unused
        .TDO     ( r_out[0]   ));               // [I][1] TDO

`ifdef XILINX_VIVADO
    BUFG u_bufg_drck (.I(w_drck_unbuf), .O(w_drck));
`else
    assign w_drck = w_drck_unbuf;
`endif

endmodule : qk7_jtag_mem
`default_nettype wire
