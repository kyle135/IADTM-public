//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        gx75_ddr2_port.sv
//  Module:      gx75_ddr2_port
//  Description:
//      Avalon-MM target (PCIe BAR2: 256 MiB, 64-bit data, byte addresses, no
//      bursts) onto the DDR2 controller's bus port in another clock domain.
//      The host sees a quarter of the 1 GiB at a time; the page register
//      supplies DDR2 address bits [29:28].
//
//      The page register is BAR2's top 64-bit word (offset 0x0FFF_FFF8): a write
//      there with byte 0 enabled sets the page to bits [1:0], a read returns it;
//      neither reaches DDR2, so that word of each page is out of the host's reach.
//      It sits in BAR2's own request stream so that it is ordered with the data:
//      every BAR2 request the host sent before a page write uses the old page and
//      every one after it the new page. (In BAR0 it was not: BAR0 and BAR2 have
//      separate Avalon-MM bridges, and a BAR2 write held in its bridge while this
//      port stalled could take a page written after it; the board bench showed it,
//      VER-068.) A read of it waits until every earlier BAR2 read has returned, so
//      read data stays in order. BAR0 0x2030 shows the page, read-only (o_page).
//
//      Requests cross in a dcfifo (16 deep; waitrequest while it is full), read
//      data comes back in a second dcfifo (16 deep, show-ahead, popped as soon
//      as it is not empty). The Avalon bridge in front allows at most 8
//      pending reads, so the read-data FIFO cannot overflow.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_ddr2_port
(   //------------------------------------------//---------------------------------------
    // Avalon-MM target (PCIe core clock)       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_av_clk,                // PCIe core clock
    input  wire        i_av_rst_n,              // PCIe core reset (active low)
    input  wire [27:0] i_av_address,            // Byte address within BAR2
    input  wire        i_av_read,               // Read request
    input  wire        i_av_write,              // Write request
    input  wire [63:0] i_av_writedata,          // Write data
    input  wire [7:0]  i_av_byteenable,         // Byte enables
    output wire        o_av_waitrequest,        // Request FIFO full
    output wire [63:0] o_av_readdata,           // Read data
    output wire        o_av_readdatavalid,      // Read data valid
    output reg  [1:0]  o_page,                  // Page register: DDR2 address [29:28]
    //------------------------------------------//---------------------------------------
    // Controller bus port (DDR2 clk0)          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_ddr_clk,               // DDR2 clk0
    output wire        o_bus_valid,             // A request is waiting
    output wire        o_bus_write,             // 1 = write
    output wire [29:0] o_bus_addr,              // Byte address (1 GiB map)
    output wire [63:0] o_bus_wdata,             // Write data (one beat)
    output wire [7:0]  o_bus_be,                // Byte enables
    input  wire        i_bus_pop,               // Controller took the request
    input  wire        i_bus_rvalid,            // Read data valid (one cycle)
    input  wire [63:0] i_bus_rdata              // Read data
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    localparam integer RW = 1 + 30 + 64 + 8;    // Request width

    wire [RW-1:0] w_req_in, w_req_out;
    wire [63:0]   w_rsp_q;
    wire          w_req_full, w_req_empty;
    wire          w_rsp_empty;
    reg  [4:0]    r_rd_out;                     // DDR2 reads queued, data not yet returned
    reg           r_loc_valid;                  // Page register read data this clock
    wire          w_page_acc = &i_av_address[27:3];            // the page register
    wire          w_page_rd  = i_av_read & w_page_acc;
    wire          w_page_wait = w_page_rd & (r_rd_out != 5'd0);  // earlier reads first
    wire          w_push = (i_av_read | i_av_write) & ~w_page_acc & ~w_req_full;
    wire          w_ddr_rd = w_push & i_av_read;                 // a DDR2 read queued

    assign w_req_in         = {i_av_write, o_page, i_av_address, i_av_writedata, i_av_byteenable};
    assign o_av_waitrequest = w_page_acc ? w_page_wait : w_req_full;
    assign o_bus_valid      = ~w_req_empty;
    assign {o_bus_write, o_bus_addr, o_bus_wdata, o_bus_be} = w_req_out;
    assign o_av_readdatavalid = ~w_rsp_empty | r_loc_valid;
    assign o_av_readdata      = r_loc_valid ? {62'd0, o_page} : w_rsp_q;

    //-----------------------------------------------------------------------------------
    // Page register (Avalon clock)
    //-----------------------------------------------------------------------------------
    always @(posedge i_av_clk or negedge i_av_rst_n) begin
        if (!i_av_rst_n) begin
            o_page      <= 2'd0;
            r_rd_out    <= 5'd0;
            r_loc_valid <= 1'b0;
        end
        else begin
            if (i_av_write & w_page_acc & i_av_byteenable[0])
                o_page <= i_av_writedata[1:0];
            r_loc_valid <= w_page_rd & ~w_page_wait;
            r_rd_out    <= r_rd_out + {4'd0, w_ddr_rd} - {4'd0, ~w_rsp_empty};
        end
    end

    //-----------------------------------------------------------------------------------
    // Module instantiations
    //-----------------------------------------------------------------------------------
    dcfifo
    #(  .intended_device_family ( "Cyclone IV GX" ),
        .lpm_type               ( "dcfifo"        ),
        .lpm_numwords           ( 16              ),
        .lpm_width              ( RW              ),
        .lpm_widthu             ( 4               ),
        .lpm_showahead          ( "ON"            ),
        .overflow_checking      ( "ON"            ),
        .underflow_checking     ( "ON"            ),
        .use_eab                ( "ON"            ),
        .rdsync_delaypipe       ( 4               ),
        .wrsync_delaypipe       ( 4               ),
        .write_aclr_synch       ( "ON"            ),
        .read_aclr_synch        ( "ON"            ))
    u_req
    (   .aclr    ( ~i_av_rst_n ),
        .wrclk   ( i_av_clk    ),
        .wrreq   ( w_push      ),
        .data    ( w_req_in    ),
        .wrfull  ( w_req_full  ),
        .rdclk   ( i_ddr_clk   ),
        .rdreq   ( i_bus_pop   ),
        .q       ( w_req_out   ),
        .rdempty ( w_req_empty ),
        .eccstatus (), .rdfull (), .rdusedw (), .wrempty (), .wrusedw ());

    dcfifo
    #(  .intended_device_family ( "Cyclone IV GX" ),
        .lpm_type               ( "dcfifo"        ),
        .lpm_numwords           ( 16              ),
        .lpm_width              ( 64              ),
        .lpm_widthu             ( 4               ),
        .lpm_showahead          ( "ON"            ),
        .overflow_checking      ( "ON"            ),
        .underflow_checking     ( "ON"            ),
        .use_eab                ( "ON"            ),
        .rdsync_delaypipe       ( 4               ),
        .wrsync_delaypipe       ( 4               ),
        .write_aclr_synch       ( "ON"            ),
        .read_aclr_synch        ( "ON"            ))
    u_rsp
    (   .aclr    ( ~i_av_rst_n   ),
        .wrclk   ( i_ddr_clk     ),
        .wrreq   ( i_bus_rvalid  ),
        .data    ( i_bus_rdata   ),
        .wrfull  (               ),
        .rdclk   ( i_av_clk      ),
        .rdreq   ( ~w_rsp_empty  ),
        .q       ( w_rsp_q       ),
        .rdempty ( w_rsp_empty   ),
        .eccstatus (), .rdfull (), .rdusedw (), .wrempty (), .wrusedw ());

endmodule : gx75_ddr2_port
`default_nettype wire
