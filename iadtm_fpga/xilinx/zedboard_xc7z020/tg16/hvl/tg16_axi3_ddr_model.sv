// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// A behavioural AXI3 slave, 64 bits, standing in for the Zynq PS DDR behind S_AXI_HP0:
// MEM_BYTES of memory at BASE (tg16's copy of snes/hvl/axi3_ddr_model.sv, with write strobes
// and +DDR_LOAD=<file>: its bytes from BASE on; the rest starts random). One read burst and
// one write at a time; a master with more writes waits for each response. Ready signals drop at random, and a read's first beat comes RD_MIN..RD_MAX clocks
// after its address (with random gaps between beats), so the master must follow the
// handshakes. With i_dead nothing is ever ready (the PS not set up). Checks: INCR bursts of
// 8-byte beats, addresses inside the memory, WLAST on a write burst's last beat only. o_errors counts
// protocol faults; o_reads / o_writes count bursts.
module tg16_axi3_ddr_model #(
    parameter int          MEM_BYTES = 4194304,
    parameter logic [31:0] BASE      = 32'h1000_0000,
    parameter int          RD_MIN    = 6,
    parameter int          RD_MAX    = 24
) (
    input  wire          i_clk,
    input  wire          i_dead,
    input  wire  [31:0]  i_araddr,
    input  wire  [3:0]   i_arlen,
    input  wire          i_arvalid,
    output logic         o_arready,
    output logic [63:0]  o_rdata,
    output logic [1:0]   o_rresp,
    output logic         o_rlast,
    output logic         o_rvalid,
    input  wire          i_rready,
    input  wire  [31:0]  i_awaddr,
    input  wire  [3:0]   i_awlen,
    input  wire          i_awvalid,
    output logic         o_awready,
    input  wire  [63:0]  i_wdata,
    input  wire  [7:0]   i_wstrb,
    input  wire          i_wlast,
    input  wire          i_wvalid,
    output logic         o_wready,
    output logic [1:0]   o_bresp,
    output logic         o_bvalid,
    input  wire          i_bready,
    output int           o_errors,
    output int           o_reads,
    output int           o_writes
);
    logic [7:0] mem [0:MEM_BYTES-1];
    initial begin
        string f;
        int fd, n;
        for (int i = 0; i < MEM_BYTES; i++) mem[i] = 8'($urandom);
        if ($value$plusargs("DDR_LOAD=%s", f)) begin
            fd = $fopen(f, "rb");
            if (fd == 0) $fatal(1, "tg16_axi3_ddr_model: cannot open %s", f);
            n = $fread(mem, fd);
            $fclose(fd);
            $display("tg16_axi3_ddr_model: %0d bytes of %s at %08x", n, f, BASE);
        end
    end

    function automatic logic [63:0] word(input int a);
        logic [63:0] w;
        for (int i = 0; i < 8; i++) w[8*i +: 8] = mem[a + i];
        return w;
    endfunction

    // Read side
    bit         r_busy = 0;
    int         r_adr, r_left, r_wait;
    int         rd_err = 0, wr_err = 0;
    assign o_errors = rd_err + wr_err;
    initial begin
        o_arready = 0; o_rvalid = 0; o_rlast = 0; o_rresp = 0; o_rdata = '0;
        o_awready = 0; o_wready = 0; o_bvalid = 0; o_bresp = 0;
        o_reads = 0; o_writes = 0;
    end

    always @(posedge i_clk) begin
        // Address: accepted when ready and valid meet
        if (o_arready && i_arvalid) begin
            if (i_araddr < BASE || i_araddr + 8 * (32'(i_arlen) + 1) > BASE + MEM_BYTES || i_araddr[2:0] != 0) begin
                rd_err <= rd_err + 1; $display("axi3_ddr_model: bad read address %08x", i_araddr);
            end
            r_busy <= 1; r_adr <= int'(i_araddr - BASE); r_left <= int'(i_arlen) + 1;
            r_wait <= $urandom_range(RD_MAX, RD_MIN);
            o_reads <= o_reads + 1;
        end
        o_arready <= !i_dead && !r_busy && !(o_arready && i_arvalid) && ($urandom_range(3) != 0);

        // Beats
        if (o_rvalid && i_rready) begin
            o_rvalid <= 0;
            if (o_rlast) r_busy <= 0;
        end
        else if (o_rvalid && !i_rready) ;                       // Hold the beat
        else if (r_busy && r_left > 0) begin
            if (r_wait > 0) r_wait <= r_wait - 1;
            else if ($urandom_range(3) != 0) begin
                o_rvalid <= 1; o_rdata <= word(r_adr); o_rresp <= 2'b00; o_rlast <= (r_left == 1);
                r_adr <= r_adr + 8; r_left <= r_left - 1;
            end
        end
    end

    // Write side: address and data in any order, then the response
    bit         w_aw = 0, w_w = 0;
    int         w_adr, w_len, w_n = 0;
    logic [63:0] w_dat [0:15];
    logic [7:0]  w_stb [0:15];
    always @(posedge i_clk) begin
        if (o_awready && i_awvalid) begin
            w_aw <= 1; w_adr <= int'(i_awaddr - BASE); w_len <= int'(i_awlen) + 1;
            if (i_awaddr < BASE || i_awaddr + 8 * (32'(i_awlen) + 1) > BASE + MEM_BYTES || i_awaddr[2:0] != 0) begin
                wr_err <= wr_err + 1; $display("axi3_ddr_model: bad write address %08x", i_awaddr);
            end
        end
        if (o_wready && i_wvalid) begin
            w_dat[w_n[3:0]] <= i_wdata; w_stb[w_n[3:0]] <= i_wstrb;
            w_n <= w_n + 1; w_w <= i_wlast;
        end
        o_awready <= !i_dead && !w_aw && !(o_awready && i_awvalid) && !o_bvalid && ($urandom_range(3) != 0);
        o_wready  <= !i_dead && !w_w  && !(o_wready && i_wvalid)  && !o_bvalid && ($urandom_range(3) != 0);
        if (o_bvalid && i_bready) o_bvalid <= 0;
        else if (w_aw && w_w && !o_bvalid && $urandom_range(3) == 0) begin
            if (w_n != w_len) begin wr_err <= wr_err + 1; $display("axi3_ddr_model: %0d beats, AWLEN %0d", w_n, w_len - 1); end
            for (int b = 0; b < w_n && b < 16; b++)
                for (int i = 0; i < 8; i++) if (w_stb[b][i]) mem[w_adr + 8 * b + i] = w_dat[b][8*i +: 8];
            w_aw <= 0; w_w <= 0; w_n <= 0; o_bvalid <= 1; o_bresp <= 2'b00; o_writes <= o_writes + 1;
        end
    end
endmodule
`default_nettype wire
