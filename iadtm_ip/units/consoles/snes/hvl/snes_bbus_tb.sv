// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// B-bus devices: APU I/O port latches and mirrors, H/V counter latch and the
// $213C/$213D/$213F readout sequencing.
module snes_bbus_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [7:0] adr = 8'h00;
    logic [7:0] wdat = 8'h00;
    logic wr_stb = 1'b0, rd_stb = 1'b0;
    logic [8:0] h = 9'd0, v = 9'd0;
    logic field = 1'b0;
    logic [31:0] apu_from = 32'hD4C3B2A1;
    wire [31:0] apu_to;
    wire [3:0] apu_wr;
    int wr_pulses [0:3] = '{0, 0, 0, 0};
    wire [7:0] dat;
    wire rd_own, wr_own;

    always #5 clk = ~clk;

    snes_bbus dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_adr(adr), .i_dat(wdat), .i_wr_stb(wr_stb),
        .i_rd_stb(rd_stb), .i_h(h), .i_v(v), .i_field(field), .i_apu_from(apu_from), .o_apu_to(apu_to), .o_apu_wr(apu_wr),
        .o_dat(dat), .o_rd_own(rd_own), .o_wr_own(wr_own)
    );

    int wr_stale = 0;
    always @(posedge clk) for (int i = 0; i < 4; i++) if (apu_wr[i]) begin
        wr_pulses[i] <= wr_pulses[i] + 1;
        if (apu_to[8*i +: 8] != wdat) wr_stale <= wr_stale + 1;
    end

    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0h expected %0h", name, got, expected);
        end
    endtask

    task automatic wr(input logic [7:0] a, input logic [7:0] d);
        @(negedge clk);
        adr = a; wdat = d; wr_stb = 1'b1;
        @(negedge clk);
        wr_stb = 1'b0;
    endtask

    task automatic rd(input logic [7:0] a, output logic [7:0] d);
        @(negedge clk);
        adr = a;
        #1 d = dat;
        rd_stb = 1'b1;
        @(negedge clk);
        rd_stb = 1'b0;
    endtask

    logic [7:0] r;

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // APU ports: independent directions, four-address mirroring
        wr(8'h40, 8'h11); wr(8'h41, 8'h22); wr(8'h42, 8'h33); wr(8'h43, 8'h44);
        check("apu_to", int'(apu_to), 32'h44332211);
        wr(8'h46, 8'hAA);
        check("apu_to mirror $2146 -> port 2", int'(apu_to), 32'h44AA2211);
        wr(8'h7F, 8'hBB);
        check("apu_to mirror $217F -> port 3", int'(apu_to), 32'hBBAA2211);
        @(negedge clk);
        check("port 0 write pulses", wr_pulses[0], 1);
        check("port 1 write pulses", wr_pulses[1], 1);
        check("port 2 write pulses, one by mirror", wr_pulses[2], 2);
        check("port 3 write pulses, one by mirror", wr_pulses[3], 2);
        check("byte is valid during its strobe", wr_stale, 0);
        rd(8'h40, r); check("apu_from port 0", int'(r), 8'hA1);
        rd(8'h45, r); check("apu_from $2145 -> port 1", int'(r), 8'hB2);
        rd(8'h7E, r); check("apu_from $217E -> port 2", int'(r), 8'hC3);
        rd(8'h43, r); check("apu_from port 3", int'(r), 8'hD4);
        apu_from = 32'h00000099;
        rd(8'h60, r); check("apu_from follows APU", int'(r), 8'h99);
        check("apu read not changed by write", int'(apu_to), 32'hBBAA2211);

        // Ownership
        @(negedge clk); adr = 8'h40; #1; check("own $2140 rd", int'(rd_own), 1); check("own $2140 wr", int'(wr_own), 1);
        adr = 8'h7F; #1; check("own $217F rd", int'(rd_own), 1);
        adr = 8'h3C; #1; check("own $213C rd", int'(rd_own), 1); check("own $213C wr", int'(wr_own), 0);
        adr = 8'h3F; #1; check("own $213F rd", int'(rd_own), 1);
        adr = 8'h37; #1; check("$2137 external", int'(rd_own), 0);
        adr = 8'h18; #1; check("$2118 external", int'(rd_own), 0); check("$2118 wr external", int'(wr_own), 0);
        adr = 8'h3F; #1;

        // H/V latch
        rd(8'h3F, r); check("status before latch", int'(r), 8'h03);
        field = 1'b1;
        rd(8'h3F, r); check("field in status bit 7", int'(r), 8'h83);
        field = 1'b0;
        h = 9'd300; v = 9'd250;
        rd(8'h37, r);
        h = 9'd5; v = 9'd6;
        rd(8'h3F, r); check("status after latch", int'(r), 8'h43);
        rd(8'h3F, r); check("status flag cleared by read", int'(r), 8'h03);
        rd(8'h3C, r); check("OPHCT low", int'(r), 8'h2C);
        rd(8'h3C, r); check("OPHCT high bit", int'(r), 8'h01);
        rd(8'h3C, r); check("OPHCT low again", int'(r), 8'h2C);
        rd(8'h3D, r); check("OPVCT low", int'(r), 8'hFA);
        rd(8'h3D, r); check("OPVCT high bit", int'(r), 8'h00);
        rd(8'h3D, r); check("OPVCT low again", int'(r), 8'hFA);
        rd(8'h3C, r); check("OPHCT high (toggle was low)", int'(r), 8'h01);
        rd(8'h3F, r);
        rd(8'h3C, r); check("status read resets toggle", int'(r), 8'h2C);
        h = 9'd7; v = 9'd261;
        rd(8'h37, r);
        rd(8'h3F, r); check("relatch flag", int'(r), 8'h43);
        rd(8'h3C, r); check("relatched OPHCT low", int'(r), 8'h07);
        rd(8'h3D, r); check("relatched OPVCT low", int'(r), 8'h05);
        rd(8'h3D, r); check("relatched OPVCT high", int'(r), 8'h01);

        $display("snes_bbus_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "bbus_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
