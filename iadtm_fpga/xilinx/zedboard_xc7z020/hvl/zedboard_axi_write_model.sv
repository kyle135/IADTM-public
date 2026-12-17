// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// A behavioural AXI3 write slave, 64 bits, for the ZedBoard benches: one INCR burst at a
// time, ready signals at random, the response a few clocks after the last beat. Each beat
// taken comes out as o_beat_we with its address and data, for the bench to store in its
// memory model. o_faults counts protocol faults (data before its address excepted: the
// slave takes data only once it has the address); o_bursts counts bursts.
//---------------------------------------------------------------------------------------
module zedboard_axi_write_model (
    input  wire          i_clk,
    input  wire  [31:0]  i_awaddr,
    input  wire  [3:0]   i_awlen,
    input  wire          i_awvalid,
    output logic         o_awready = 1'b0,
    input  wire  [63:0]  i_wdata,
    input  wire          i_wlast,
    input  wire          i_wvalid,
    output logic         o_wready = 1'b0,
    output logic [1:0]   o_bresp = 2'b00,
    output logic         o_bvalid = 1'b0,
    input  wire          i_bready,
    output logic         o_beat_we = 1'b0,
    output logic [31:0]  o_beat_adr,
    output logic [63:0]  o_beat_dat,
    output int           o_faults = 0,
    output int           o_bursts = 0
);
    bit          have_aw = 0, data_done = 0;
    logic [31:0] adr;
    int          beat = 0, len = 0;
    always @(posedge i_clk) begin
        o_beat_we <= 1'b0;
        if (o_awready && i_awvalid) begin
            have_aw <= 1; adr = i_awaddr; beat = 0; len = int'(i_awlen) + 1;
            o_bursts <= o_bursts + 1;
            if (i_awaddr[2:0] != 0) o_faults <= o_faults + 1;
        end
        o_awready <= !have_aw && !o_awready && ($urandom_range(2) == 0);
        if (o_wready && i_wvalid) begin
            o_beat_we <= 1'b1; o_beat_adr <= adr + 32'(8 * beat); o_beat_dat <= i_wdata;
            if (i_wlast != (beat == len - 1)) o_faults <= o_faults + 1;
            beat++;
            if (i_wlast) data_done <= 1;
        end
        o_wready <= have_aw && !data_done && !(o_wready && i_wvalid && i_wlast) && ($urandom_range(3) != 0);
        if (o_bvalid && i_bready) begin o_bvalid <= 0; have_aw <= 0; data_done <= 0; end
        else if (data_done && have_aw && !o_bvalid && $urandom_range(4) == 0) o_bvalid <= 1;
    end
endmodule
`default_nettype wire
