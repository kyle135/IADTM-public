// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// A behavioural AXI3 read slave, 64 bits, standing in for the Zynq PS DDR behind
// S_AXI_HP0, for the Neo Geo bench. Reads only: INCR and WRAP bursts of 8-byte beats,
// up to 8 accepted at once and answered in order (one ID). Each burst's first beat comes
// at least a latency after its address, drawn from LAT_MIN..LAT_MAX clocks (plusargs
// +lat_min / +lat_max override), with random gaps between beats; ARREADY drops at random.
// The memory is sparse (bytes never written read 0); the bench writes it with poke.
// o_errors counts protocol faults; o_bursts counts bursts.
//---------------------------------------------------------------------------------------
module ng_axi_ddr_model #(
    parameter int LAT_MIN = 16,
    parameter int LAT_MAX = 32
) (
    input  wire          i_clk,
    input  wire  [31:0]  i_araddr,
    input  wire  [3:0]   i_arlen,
    input  wire  [1:0]   i_arburst,
    input  wire          i_arvalid,
    output logic         o_arready,
    output logic [63:0]  o_rdata,
    output logic [1:0]   o_rresp,
    output logic         o_rlast,
    output logic         o_rvalid,
    input  wire          i_rready,
    output int           o_errors,
    output int           o_bursts
);
    bit [7:0]  mem [longint];
    int        lat_min = LAT_MIN, lat_max = LAT_MAX;
    initial begin
        void'($value$plusargs("lat_min=%d", lat_min));
        void'($value$plusargs("lat_max=%d", lat_max));
    end

    function automatic void poke(longint a, bit [7:0] b);
        mem[a] = b;
    endfunction

    function automatic logic [63:0] beat(longint a);
        logic [63:0] w;
        for (int i = 0; i < 8; i++) w[8*i +: 8] = mem.exists(a + i) ? mem[a + i] : 8'h00;
        return w;
    endfunction

    typedef struct { longint addr; int len; bit wrap; longint due; } burst_t;
    burst_t    q [$];
    longint    now = 0;
    int        beat_n = 0;

    initial begin
        o_arready = 0; o_rvalid = 0; o_rlast = 0; o_rresp = 0; o_rdata = '0;
        o_errors = 0; o_bursts = 0;
    end

    always @(posedge i_clk) begin
        burst_t b;
        longint a, line;
        now++;
        if (o_arready && i_arvalid) begin
            b.addr = i_araddr; b.len = int'(i_arlen) + 1; b.wrap = (i_arburst == 2'b10);
            b.due  = now + $urandom_range(lat_max, lat_min);
            if (i_araddr[2:0] != 0 || i_arburst == 2'b00 || i_arburst == 2'b11 ||
                (b.wrap && !(b.len inside {2, 4, 8, 16}))) begin
                o_errors <= o_errors + 1;
                $display("ng_axi_ddr_model: bad burst %08x len %0d burst %0d", i_araddr, b.len, i_arburst);
            end
            q.push_back(b);
            o_bursts <= o_bursts + 1;
        end
        o_arready <= (q.size() < 8) && !(o_arready && i_arvalid) && ($urandom_range(3) != 0);

        if (o_rvalid && i_rready) o_rvalid <= 0;
        if (!(o_rvalid && !i_rready) && q.size() != 0 && now >= q[0].due && $urandom_range(5) != 0
            && !(o_rvalid && i_rready && o_rlast && q.size() == 0)) begin
            b = q[0];
            if (b.wrap) begin
                line = b.addr & ~longint'(8 * b.len - 1);
                a = line + ((b.addr - line + 8 * beat_n) % (8 * b.len));
            end
            else a = b.addr + 8 * beat_n;
            o_rvalid <= 1; o_rdata <= beat(a); o_rresp <= 2'b00;
            o_rlast  <= (beat_n == b.len - 1);
            if (beat_n == b.len - 1) begin beat_n = 0; void'(q.pop_front()); end
            else beat_n++;
        end
    end
endmodule
`default_nettype wire
