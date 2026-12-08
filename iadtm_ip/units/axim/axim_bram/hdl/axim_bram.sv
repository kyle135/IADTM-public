//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_bram.sv
//  Module:      axim_bram
//  Description:
//      AXI4-Lite slave bridge to a linearly-addressed block-RAM window of DEPTH
//      D-bit words. The write path captures the AW and W channels independently
//      and commits the access with per-byte strobe support when both have been
//      received; the read path returns data after two cycles of registered
//      latency (one for the captured AR address, one for the synchronous BRAM
//      read). Addresses outside the window return AXI_RESP_SLVERR on both the
//      write and read channels and do not modify or sample memory.
//
//      Same-word read-while-write: the BRAM samples a read one clock after the AR
//      handshake and commits a write one clock after the AW/W handshake, with
//      read-first semantics. A read whose AR handshake lands on the same clock as
//      the AW/W handshake, or earlier, returns the old word; one accepted a clock
//      or more later returns the new word.
//
//      Vendor block RAM: Vivado maps each inferred byte lane to a RAMB36E1 whose
//      write port is READ_FIRST, which keeps that behavior. Quartus infers the
//      lane's read-enabled port as a dual-clock RAM whose read-during-write is
//      undefined, so Quartus builds use the altsyncram lane with OLD_DATA
//      (IMPLEMENTATION = "ALTERA", the default under ALTERA_DUAL_PORT_RAM).
//
//  Date:        2026-05-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_bram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      A     = 32,          // AXI address width in bits
    parameter integer      D     = 32,          // AXI data width in bits
    parameter integer      DEPTH = 4096,        // BRAM word depth (D-bit words)
    // IMPLEMENTATION: byte-lane memory, "RTL" (inferred) or "ALTERA" (altsyncram); see
    // simple_dual_port_memory. The ALTERA_DUAL_PORT_RAM define selects "ALTERA" as default.
`ifdef ALTERA_DUAL_PORT_RAM
    parameter              IMPLEMENTATION = "ALTERA"
`else
    parameter              IMPLEMENTATION = "RTL"
`endif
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
    output reg  [    1:0] o_s_axi_bresp,        // Write response (00=OKAY, 10=SLVERR)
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
    output reg  [    1:0] o_s_axi_rresp         // Read response (00=OKAY, 10=SLVERR)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int          AW              = $clog2(DEPTH);    // BRAM word-address width
    localparam int          WB              = $clog2(D/8);      // Word-byte-offset width
    localparam int          BL              = D/8;              // Byte-lane count
    localparam integer      WINDOW_BYTES    = DEPTH * BL;       // Memory-window size (bytes)
    localparam logic [1:0]  AXI_RESP_OKAY   = 2'b00;
    localparam logic [1:0]  AXI_RESP_SLVERR = 2'b10;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // AXI write capture
    reg  [  A-1:0] r_waddr;             // Latched AXI write address
    reg  [  D-1:0] r_wdata;             // Latched AXI write data
    reg  [ BL-1:0] r_wstrb;             // Latched AXI write byte strobes
    reg            r_aw_done;           // AW handshake captured
    reg            r_w_done;            // W  handshake captured

    // AXI read pipeline (two cycles of registered latency, one of BRAM latency)
    reg  [ AW-1:0] r_rd_addr;           // Latched BRAM read index
    reg            r_ar_oor;            // Captured AR was out-of-range (will SLVERR)
    reg            r_rd_stage1;         // Cycle following AR handshake (address presented)
    reg            r_rd_stage2;         // Cycle BRAM data is ready (sample w_bram_rd_data)

    // BRAM port drivers
    reg            c_bram_wr_en;        // Commit pulse (1 cycle)
    reg  [ AW-1:0] c_bram_wr_addr;      // BRAM write word index
    reg  [ BL-1:0] c_bram_we_lane;      // Per-byte write enables (commit gated by strobes)
    wire [  D-1:0] w_bram_rd_data;      // BRAM read data (concatenated byte lanes)

    // Address decode helpers
    wire           w_aw_oor;            // Captured write address out-of-range
    wire           w_ar_oor;            // Incoming read address out-of-range

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Out-of-range = address byte beyond the DEPTH*BL window
    assign w_aw_oor = (r_waddr        >= WINDOW_BYTES[A-1:0]);
    assign w_ar_oor = (i_s_axi_araddr >= WINDOW_BYTES[A-1:0]);

    // Per-byte write enables: gate the commit signal with per-byte strobes
    always_comb begin : BRAM_WRITE_DECODE
        c_bram_wr_en   = r_aw_done && r_w_done && !w_aw_oor;
        c_bram_wr_addr = r_waddr[AW+WB-1:WB];
        for (int b = 0; b < BL; b++)
            c_bram_we_lane[b] = c_bram_wr_en && r_wstrb[b];
    end : BRAM_WRITE_DECODE

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Write path - latch AW and W independently, commit when both received
    always_ff @(posedge i_clk, negedge i_rst_n) begin : WRITE_PATH
        if (!i_rst_n) begin
            o_s_axi_awready <= 1'b1;
            o_s_axi_wready  <= 1'b1;
            o_s_axi_bvalid  <= 1'b0;
            o_s_axi_bresp   <= AXI_RESP_OKAY;
            r_aw_done       <= 1'b0;
            r_w_done        <= 1'b0;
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
                o_s_axi_bresp   <= w_aw_oor ? AXI_RESP_SLVERR : AXI_RESP_OKAY;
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

    // Read path - register the address, wait one cycle for BRAM latency, present R
    always_ff @(posedge i_clk, negedge i_rst_n) begin : READ_PATH
        if (!i_rst_n) begin
            o_s_axi_arready <= 1'b1;
            o_s_axi_rvalid  <= 1'b0;
            o_s_axi_rdata   <= '0;
            o_s_axi_rresp   <= AXI_RESP_OKAY;
            r_rd_addr       <= '0;
            r_ar_oor        <= 1'b0;
            r_rd_stage1     <= 1'b0;
            r_rd_stage2     <= 1'b0;
        end
        else begin
            // Default: shift the pipeline one stage and clear stage1
            r_rd_stage1 <= 1'b0;
            r_rd_stage2 <= r_rd_stage1;

            // AR handshake -> latch address, drop arready, enter pipeline
            if (i_s_axi_arvalid && o_s_axi_arready) begin
                r_rd_addr       <= i_s_axi_araddr[AW+WB-1:WB];
                r_ar_oor        <= w_ar_oor;
                o_s_axi_arready <= 1'b0;
                r_rd_stage1     <= 1'b1;
            end

            // One cycle later: BRAM data is ready -> register R
            if (r_rd_stage2) begin
                o_s_axi_rvalid <= 1'b1;
                o_s_axi_rdata  <= r_ar_oor ? '0              : w_bram_rd_data;
                o_s_axi_rresp  <= r_ar_oor ? AXI_RESP_SLVERR : AXI_RESP_OKAY;
            end

            // R handshake -> drop rvalid and re-arm arready for the next access
            if (o_s_axi_rvalid && i_s_axi_rready) begin
                o_s_axi_rvalid  <= 1'b0;
                o_s_axi_arready <= 1'b1;
            end
        end
    end : READ_PATH

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // One simple_dual_port_memory per byte lane. Each lane is independently
    // enabled by its corresponding wstrb bit, so partial-strobe writes touch
    // only the bytes the master requested.
    genvar gb;
    generate
        for (gb = 0; gb < BL; gb = gb + 1) begin : GEN_BYTE_LANE
            simple_dual_port_memory
            #(  //-----------------------------------------//------------------------------
                // Parameters                              // Descriptions
                //-----------------------------------------//------------------------------
                .D                  ( 8                  ), // Lane data width in bits
                .N                  ( DEPTH              ), // Number of words
                .A                  ( AW                 ), // Word-address width (full window)
                .REGISTERED         ( 1                  ), // Registered read port
                .RESET_RDAT         ( 0                  ), // No reset on lane o_rdat (BRAM-style)
                .MEM_INIT_FILE      ( ""                 ), // No preloaded contents
                .IMPLEMENTATION     ( IMPLEMENTATION     )) // Inferred or vendor primitive
            u_lane                                          //------------------------------
            (   //-----------------------------------------//------------------------------
                // Global signals                          // Direction, width, description
                //-----------------------------------------//------------------------------
                .i_clk              ( i_clk              ), // [I][1]   Clock
                .i_rst_n             ( 1'b1               ), // [I][1]   Reset tied off (RESET_RDAT=0)
                //-----------------------------------------//------------------------------
                // Write port                              // Direction, width, description
                //-----------------------------------------//------------------------------
                .i_wadr             ( c_bram_wr_addr     ), // [I][AW]  Write word index
                .i_wena             ( c_bram_we_lane[gb] ), // [I][1]   Per-byte write enable
                .i_wstrb            ( 1'b1               ), // [I][1]   Single byte per lane: always strobe
                .i_wdat             ( r_wdata [gb*8 +: 8]), // [I][8]   Lane write data
                //-----------------------------------------//------------------------------
                // Read port                               // Direction, width, description
                //-----------------------------------------//------------------------------
                .i_radr             ( r_rd_addr          ), // [I][AW]  Read word index
                .i_rena             ( 1'b1               ), // [I][1]   Always read
                .i_rstrb            ( 1'b1               ), // [I][1]   Read byte enable (READ_STRB=0: unused)
                .i_einj_mask        ( 8'd0               ), // [I][8]   Error injection mask (INJECT_PORT=0: unused)
                .o_rdat             ( w_bram_rd_data[gb*8 +: 8] ));// [O][8] Lane read data
        end : GEN_BYTE_LANE
    endgenerate

endmodule : axim_bram
`default_nettype wire
