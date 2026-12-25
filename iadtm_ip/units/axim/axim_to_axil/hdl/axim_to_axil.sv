//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        axim_to_axil.sv
//  Module:      axim_to_axil
//  Description:
//      AXI4 slave to AXI4-Lite master bridge (FEAT-046), between axim_xbar and a slave
//      that takes one beat at a time. Each beat of a FIXED, INCR or WRAP burst becomes one
//      AXI4-Lite transfer at that beat's address, rounded down to the data width: WSTRB
//      says which bytes a write changes, and a narrow read returns the whole word.
//
//      One write burst and one read burst at a time, independent of each other. The ID is
//      kept and returned. The B response is the first error of the burst's beats, or OKAY;
//      each R beat carries its own. A write whose WLAST is not on beat AWLEN+1 gets SLVERR:
//      an early WLAST ends the burst, and beats past AWLEN+1 are taken and dropped.
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_to_axil
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int         IDW = 4,              // ID width in bits
    parameter int         A   = 32,             // Address width in bits
    parameter int         D   = 32              // Data width in bits, both sides: 32 or 64
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // AXI4 slave                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axi_awvalid,      // Write address valid
    output wire           o_s_axi_awready,      // Write address ready
    input  wire [IDW-1:0] i_s_axi_awid,         // Write ID
    input  wire [  A-1:0] i_s_axi_awaddr,       // Write address
    input  wire [    7:0] i_s_axi_awlen,        // Beats - 1
    input  wire [    2:0] i_s_axi_awsize,       // Bytes a beat, log2
    input  wire [    1:0] i_s_axi_awburst,      // 00 FIXED, 01 INCR, 10 WRAP
    input  wire           i_s_axi_wvalid,       // Write data valid
    output wire           o_s_axi_wready,       // Write data ready
    input  wire [  D-1:0] i_s_axi_wdata,        // Write data
    input  wire [D/8-1:0] i_s_axi_wstrb,        // Write byte strobes
    input  wire           i_s_axi_wlast,        // Last beat
    output wire           o_s_axi_bvalid,       // Write response valid
    input  wire           i_s_axi_bready,       // Write response ready
    output wire [IDW-1:0] o_s_axi_bid,          // Write response ID
    output wire [    1:0] o_s_axi_bresp,        // Write response
    input  wire           i_s_axi_arvalid,      // Read address valid
    output wire           o_s_axi_arready,      // Read address ready
    input  wire [IDW-1:0] i_s_axi_arid,         // Read ID
    input  wire [  A-1:0] i_s_axi_araddr,       // Read address
    input  wire [    7:0] i_s_axi_arlen,        // Beats - 1
    input  wire [    2:0] i_s_axi_arsize,       // Bytes a beat, log2
    input  wire [    1:0] i_s_axi_arburst,      // 00 FIXED, 01 INCR, 10 WRAP
    output wire           o_s_axi_rvalid,       // Read data valid
    input  wire           i_s_axi_rready,       // Read data ready
    output wire [IDW-1:0] o_s_axi_rid,          // Read data ID
    output wire [  D-1:0] o_s_axi_rdata,        // Read data
    output wire [    1:0] o_s_axi_rresp,        // Read response
    output wire           o_s_axi_rlast,        // Last beat
    //------------------------------------------//---------------------------------------
    // AXI4-Lite master                         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_m_axi_awvalid,      // Write address valid
    input  wire           i_m_axi_awready,      // Write address ready
    output wire [  A-1:0] o_m_axi_awaddr,       // Write address, aligned to D
    output wire           o_m_axi_wvalid,       // Write data valid
    input  wire           i_m_axi_wready,       // Write data ready
    output wire [  D-1:0] o_m_axi_wdata,        // Write data
    output wire [D/8-1:0] o_m_axi_wstrb,        // Write byte strobes
    input  wire           i_m_axi_bvalid,       // Write response valid
    output wire           o_m_axi_bready,       // Write response ready
    input  wire [    1:0] i_m_axi_bresp,        // Write response
    output wire           o_m_axi_arvalid,      // Read address valid
    input  wire           i_m_axi_arready,      // Read address ready
    output wire [  A-1:0] o_m_axi_araddr,       // Read address, aligned to D
    input  wire           i_m_axi_rvalid,       // Read data valid
    output wire           o_m_axi_rready,       // Read data ready
    input  wire [  D-1:0] i_m_axi_rdata,        // Read data
    input  wire [    1:0] i_m_axi_rresp         // Read response
);

    //-----------------------------------------------------------------------------------
    // Local parameters and types
    //-----------------------------------------------------------------------------------
    localparam logic [A-1:0] LANES       = A'(D / 8 - 1);   // Address bits within a beat
    localparam logic [1:0]   BURST_FIXED = 2'b00;
    localparam logic [1:0]   BURST_WRAP  = 2'b10;
    localparam logic [1:0]   RESP_OKAY   = 2'b00;
    localparam logic [1:0]   RESP_SLVERR = 2'b10;

    typedef enum logic [2:0] { W_IDLE, W_BEAT, W_RESP, W_DROP, W_DONE } wstate_t;
    typedef enum logic [1:0] { R_IDLE, R_ADDR, R_DATA } rstate_t;

    // Address of the beat after the one at a. INCR: the next multiple of the beat size.
    // WRAP: the same within a block of (len + 1) beats, a power of two.
    function automatic logic [A-1:0] next_address(input logic [A-1:0] a, input logic [7:0] len,
                                                  input logic [2:0] size, input logic [1:0] burst);
        logic [A-1:0] step, block;
        // Filling the bits below the beat size with ones and adding one is the same as adding
        // one above them, without shifting the address there and back
        step  = (a | ((A'(1) << size) - A'(1))) + A'(1);
        block = ((A'(len) + A'(1)) << size) - A'(1);
        case (burst)
            BURST_FIXED: next_address = a;
            BURST_WRAP:  next_address = (a & ~block) | (step & block);
            default:     next_address = step;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Writes
    //-----------------------------------------------------------------------------------
    wstate_t        r_wstate;
    reg [IDW-1:0]   r_wid;
    reg [  A-1:0]   r_waddr;            // Address of this beat
    reg [    7:0]   r_wlen;
    reg [    2:0]   r_wsize;
    reg [    1:0]   r_wburst;
    reg [    7:0]   r_wleft;            // Beats after this one
    reg             r_aw_done;          // This beat's address was taken
    reg             r_w_done;           // This beat's data was taken
    reg             r_wlast;            // This beat had WLAST
    reg [    1:0]   r_bresp;            // First error so far

    wire            w_aw_hs = o_m_axi_awvalid && i_m_axi_awready;
    wire            w_w_hs  = o_m_axi_wvalid  && i_m_axi_wready;

    assign o_s_axi_awready = (r_wstate == W_IDLE);
    assign o_m_axi_awvalid = (r_wstate == W_BEAT) && !r_aw_done;
    assign o_m_axi_awaddr  = r_waddr & ~LANES;
    assign o_m_axi_wvalid  = (r_wstate == W_BEAT) && !r_w_done && i_s_axi_wvalid;
    assign o_m_axi_wdata   = i_s_axi_wdata;
    assign o_m_axi_wstrb   = i_s_axi_wstrb;
    assign o_s_axi_wready  = ((r_wstate == W_BEAT) && !r_w_done && i_m_axi_wready) || (r_wstate == W_DROP);
    assign o_m_axi_bready  = (r_wstate == W_RESP);
    assign o_s_axi_bvalid  = (r_wstate == W_DONE);
    assign o_s_axi_bid     = r_wid;
    assign o_s_axi_bresp   = r_bresp;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : WRITES
        if (!i_rst_n) begin
            r_wstate  <= W_IDLE;
            r_wid     <= '0;
            r_waddr   <= '0;
            r_wlen    <= '0;
            r_wsize   <= '0;
            r_wburst  <= '0;
            r_wleft   <= '0;
            r_aw_done <= 1'b0;
            r_w_done  <= 1'b0;
            r_wlast   <= 1'b0;
            r_bresp   <= RESP_OKAY;
        end
        else begin
            case (r_wstate)
                W_IDLE: if (i_s_axi_awvalid) begin
                    r_wid    <= i_s_axi_awid;
                    r_waddr  <= i_s_axi_awaddr;
                    r_wlen   <= i_s_axi_awlen;
                    r_wsize  <= i_s_axi_awsize;
                    r_wburst <= i_s_axi_awburst;
                    r_wleft  <= i_s_axi_awlen;
                    r_bresp  <= RESP_OKAY;
                    r_wstate <= W_BEAT;
                end
                W_BEAT: begin
                    if (w_aw_hs) r_aw_done <= 1'b1;
                    if (w_w_hs) begin
                        r_w_done <= 1'b1;
                        r_wlast  <= i_s_axi_wlast;
                    end
                    if ((r_aw_done || w_aw_hs) && (r_w_done || w_w_hs)) begin
                        r_aw_done <= 1'b0;
                        r_w_done  <= 1'b0;
                        r_wstate  <= W_RESP;
                    end
                end
                W_RESP: if (i_m_axi_bvalid) begin
                    if (r_bresp == RESP_OKAY) begin
                        if (i_m_axi_bresp[1])                  r_bresp <= i_m_axi_bresp;
                        else if (r_wlast != (r_wleft == 8'd0)) r_bresp <= RESP_SLVERR;
                    end
                    r_waddr <= next_address(r_waddr, r_wlen, r_wsize, r_wburst);
                    r_wleft <= r_wleft - 8'd1;
                    if (r_wlast)              r_wstate <= W_DONE;
                    else if (r_wleft == 8'd0) r_wstate <= W_DROP;
                    else                      r_wstate <= W_BEAT;
                end
                W_DROP: if (i_s_axi_wvalid && i_s_axi_wlast) r_wstate <= W_DONE;
                W_DONE: if (i_s_axi_bready) r_wstate <= W_IDLE;
                default: r_wstate <= W_IDLE;
            endcase
        end
    end : WRITES

    //-----------------------------------------------------------------------------------
    // Reads
    //-----------------------------------------------------------------------------------
    rstate_t        r_rstate;
    reg [IDW-1:0]   r_rid;
    reg [  A-1:0]   r_raddr;            // Address of this beat
    reg [    7:0]   r_rlen;
    reg [    2:0]   r_rsize;
    reg [    1:0]   r_rburst;
    reg [    7:0]   r_rleft;            // Beats after this one

    assign o_s_axi_arready = (r_rstate == R_IDLE);
    assign o_m_axi_arvalid = (r_rstate == R_ADDR);
    assign o_m_axi_araddr  = r_raddr & ~LANES;
    assign o_m_axi_rready  = (r_rstate == R_DATA) && i_s_axi_rready;
    assign o_s_axi_rvalid  = (r_rstate == R_DATA) && i_m_axi_rvalid;
    assign o_s_axi_rid     = r_rid;
    assign o_s_axi_rdata   = i_m_axi_rdata;
    assign o_s_axi_rresp   = i_m_axi_rresp;
    assign o_s_axi_rlast   = (r_rleft == 8'd0);

    always_ff @(posedge i_clk or negedge i_rst_n) begin : READS
        if (!i_rst_n) begin
            r_rstate <= R_IDLE;
            r_rid    <= '0;
            r_raddr  <= '0;
            r_rlen   <= '0;
            r_rsize  <= '0;
            r_rburst <= '0;
            r_rleft  <= '0;
        end
        else begin
            case (r_rstate)
                R_IDLE: if (i_s_axi_arvalid) begin
                    r_rid    <= i_s_axi_arid;
                    r_raddr  <= i_s_axi_araddr;
                    r_rlen   <= i_s_axi_arlen;
                    r_rsize  <= i_s_axi_arsize;
                    r_rburst <= i_s_axi_arburst;
                    r_rleft  <= i_s_axi_arlen;
                    r_rstate <= R_ADDR;
                end
                R_ADDR: if (i_m_axi_arready) r_rstate <= R_DATA;
                R_DATA: if (i_m_axi_rvalid && i_s_axi_rready) begin
                    r_raddr  <= next_address(r_raddr, r_rlen, r_rsize, r_rburst);
                    r_rleft  <= r_rleft - 8'd1;
                    r_rstate <= (r_rleft == 8'd0) ? R_IDLE : R_ADDR;
                end
                default: r_rstate <= R_IDLE;
            endcase
        end
    end : READS

endmodule : axim_to_axil
`default_nettype wire
