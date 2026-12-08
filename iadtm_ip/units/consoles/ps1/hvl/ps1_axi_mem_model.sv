//---------------------------------------------------------------------------------------
// File Name: ps1_axi_mem_model.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: AXI3 slave memory for simulation (64 bits), with random latency
//      Stands in for the Zynq PS DDR behind S_AXI_HP0. WORDS 64-bit words from BASE;
//      an address outside them gets SLVERR. One read and one write at a time (the
//      master in ps1_ddr never issues more). Every handshake and response waits a random
//      0 to MAX_WAIT cycles (+SEED=n seeds it), so the master meets the latencies a real
//      DDR port gives. Bursts: INCR, 8-byte beats. The array mem is public: a bench
//      preloads it.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_axi_mem_model
#(
    parameter logic [31:0] BASE     = 32'h0100_0000,
    parameter int          WORDS    = 1 << 20,          // 8 MB
    parameter int          MAX_WAIT = 12
)
(
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire  [31:0] i_araddr,
    input  wire  [ 5:0] i_arid,
    input  wire  [ 3:0] i_arlen,
    input  wire  [ 1:0] i_arsize,
    input  wire  [ 1:0] i_arburst,
    input  wire         i_arvalid,
    output logic        o_arready,
    output logic [63:0] o_rdata,
    output logic [ 5:0] o_rid,
    output logic [ 1:0] o_rresp,
    output logic        o_rlast,
    output logic        o_rvalid,
    input  wire         i_rready,
    input  wire  [31:0] i_awaddr,
    input  wire  [ 5:0] i_awid,
    input  wire  [ 3:0] i_awlen,
    input  wire  [ 1:0] i_awsize,
    input  wire  [ 1:0] i_awburst,
    input  wire         i_awvalid,
    output logic        o_awready,
    input  wire  [63:0] i_wdata,
    input  wire  [ 5:0] i_wid,
    input  wire  [ 7:0] i_wstrb,
    input  wire         i_wlast,
    input  wire         i_wvalid,
    output logic        o_wready,
    output logic [ 5:0] o_bid,
    output logic [ 1:0] o_bresp,
    output logic        o_bvalid,
    input  wire         i_bready
);
    logic [63:0] mem [0:WORDS-1];
    initial for (int i = 0; i < WORDS; i++) mem[i] = 64'd0;

    int unsigned seed = 1;
    initial void'($value$plusargs("SEED=%d", seed));
    function automatic int wait_cycles();
        return $urandom(seed) % (MAX_WAIT + 1);
    endfunction
    initial seed = $urandom(seed);

    function automatic logic in_range(input logic [31:0] a);
        return a >= BASE && (a - BASE) < WORDS * 8;
    endfunction

    // Read channel
    int          r_wait;
    logic        r_busy;
    logic [31:0] r_addr;
    logic [ 3:0] r_left;
    logic        r_bad;

    // Write channel
    int          w_wait;
    logic        w_have_a, w_have_d, w_resp;
    logic [31:0] w_addr;
    logic        w_bad;
    logic [63:0] r_wdata_q;                 // the data beat
    logic [ 7:0] r_wstrb_q;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_arready <= 1'b0;  o_rvalid <= 1'b0;  o_rlast <= 1'b0;
            o_rdata   <= 64'd0; o_rid    <= 6'd0;  o_rresp <= 2'b00;
            r_busy    <= 1'b0;  r_wait   <= 0;     r_addr  <= 32'd0;
            r_left    <= 4'd0;  r_bad    <= 1'b0;
            o_awready <= 1'b0;  o_wready <= 1'b0;  o_bvalid <= 1'b0;
            o_bid     <= 6'd0;  o_bresp  <= 2'b00;
            w_have_a  <= 1'b0;  w_have_d <= 1'b0;  w_resp  <= 1'b0;
            w_wait    <= 0;     w_addr   <= 32'd0; w_bad   <= 1'b0;
            r_wdata_q <= 64'd0; r_wstrb_q <= 8'd0;
        end else begin
            //-------------------------------------------------------------------------
            // Reads
            //-------------------------------------------------------------------------
            o_arready <= 1'b0;
            if (!r_busy) begin
                if (i_arvalid && !o_arready) begin
                    if (r_wait == 0) begin
                        o_arready <= 1'b1;
                        r_busy    <= 1'b1;
                        r_addr    <= i_araddr;
                        r_left    <= i_arlen;
                        o_rid     <= i_arid;
                        r_wait    <= wait_cycles();
                        if (i_arsize != 2'b11 || i_arburst != 2'b01 || i_araddr[2:0] != 3'd0)
                            $error("ps1_axi_mem_model: unsupported read %h size %0d burst %0d",
                                   i_araddr, i_arsize, i_arburst);
                    end else begin
                        r_wait <= r_wait - 1;
                    end
                end else if (!i_arvalid) begin
                    r_wait <= wait_cycles();
                end
            end else if (o_rvalid) begin
                if (i_rready) begin
                    o_rvalid <= 1'b0;
                    if (o_rlast) r_busy <= 1'b0;
                    r_wait <= wait_cycles();
                end
            end else if (r_wait != 0) begin
                r_wait <= r_wait - 1;
            end else begin
                r_bad    = !in_range(r_addr);
                o_rdata  <= r_bad ? 64'hDEAD_BEEF_DEAD_BEEF : mem[(r_addr - BASE) >> 3];
                o_rresp  <= r_bad ? 2'b10 : 2'b00;
                o_rlast  <= (r_left == 4'd0);
                o_rvalid <= 1'b1;
                r_addr   <= r_addr + 32'd8;
                r_left   <= r_left - 4'd1;
            end

            //-------------------------------------------------------------------------
            // Writes (single beats; the address and data handshakes in any order)
            //-------------------------------------------------------------------------
            o_awready <= 1'b0;
            o_wready  <= 1'b0;
            if (!w_resp) begin
                if (w_wait != 0) begin
                    w_wait <= w_wait - 1;
                end else begin
                    if (i_awvalid && !w_have_a && !o_awready) begin
                        o_awready <= 1'b1;
                        w_have_a  <= 1'b1;
                        w_addr    <= i_awaddr;
                        o_bid     <= i_awid;
                        if (i_awlen != 4'd0 || i_awsize != 2'b11 || i_awaddr[2:0] != 3'd0)
                            $error("ps1_axi_mem_model: unsupported write %h len %0d",
                                   i_awaddr, i_awlen);
                    end
                    if (i_wvalid && !w_have_d && !o_wready && (w_have_a || i_awvalid)) begin
                        o_wready  <= 1'b1;
                        w_have_d  <= 1'b1;
                        r_wdata_q <= i_wdata;       // held by the master until WREADY
                        r_wstrb_q <= i_wstrb;
                        if (!i_wlast) $error("ps1_axi_mem_model: write without WLAST");
                    end
                    w_wait <= wait_cycles();
                end
                if (w_have_a && w_have_d && !o_awready && !o_wready) begin
                    w_bad = !in_range(w_addr);
                    if (!w_bad) begin
                        for (int b = 0; b < 8; b++)
                            if (r_wstrb_q[b]) mem[(w_addr - BASE) >> 3][8*b +: 8] <= r_wdata_q[8*b +: 8];
                    end
                    o_bresp  <= w_bad ? 2'b10 : 2'b00;
                    o_bvalid <= 1'b1;
                    w_resp   <= 1'b1;
                end
            end else if (i_bready && o_bvalid) begin
                o_bvalid <= 1'b0;
                w_resp   <= 1'b0;
                w_have_a <= 1'b0;
                w_have_d <= 1'b0;
                w_wait   <= wait_cycles();
            end
        end
    end

    wire w_unused = &{1'b0, i_wid, r_bad, w_bad};

endmodule : ps1_axi_mem_model
`default_nettype wire
