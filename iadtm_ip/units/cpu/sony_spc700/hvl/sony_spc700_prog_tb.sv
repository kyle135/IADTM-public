// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Core-only run of a gilyon/snes-tests spctest program: the image loads at $0300 in flat
// RAM, the bench acts as the main CPU on ports $F4-$F7, and stops at the first failure.
// Plusargs: +PROG=<path> (required), +LAST=<hex, test number before the first> (default
// FFFF), +MAX_CYCLES=<n>.
module sony_spc700_prog_tb;
    localparam int LOAD_ADR = 16'h0300;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [7:0] ram [0:65535];
    logic [7:0] port_in [0:3];
    logic [7:0] port_out [0:3];
    wire  [15:0] adr;
    wire  [7:0]  wdat;
    wire         rd, wr;
    wire  [7:0]  rdat = (adr[15:2] == 14'h003D) ? port_in[adr[1:0]] : ram[adr];

    always #5 clk = ~clk;

    sony_spc700 dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce(1'b1), .i_dat(rdat), .o_adr(adr), .o_dat(wdat),
        .o_rd(rd), .o_wr(wr)
    );

    always @(posedge clk) if (rst_n && wr) begin
        if (adr[15:2] == 14'h003D) port_out[adr[1:0]] <= wdat;
        else ram[adr] <= wdat;
    end

    initial begin
        string path;
        int fd, c, n = 0, last = 32'hFFFF;
        longint max_cycles = 64'd200000000, cycles = 0;
        if (!$value$plusargs("PROG=%s", path)) $fatal(1, "usage: +PROG=<path>");
        void'($value$plusargs("LAST=%h", last));
        void'($value$plusargs("MAX_CYCLES=%d", max_cycles));
        for (int i = 0; i < 65536; i++) ram[i] = 8'h00;
        fd = $fopen(path, "rb");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        while (LOAD_ADR + n < 65536) begin
            c = $fgetc(fd);
            if (c < 0) break;
            ram[LOAD_ADR + n] = 8'(c);
            n++;
        end
        $fclose(fd);
        ram[16'hFFFE] = 8'(LOAD_ADR);
        ram[16'hFFFF] = 8'(LOAD_ADR >> 8);
        port_in[0] = 8'h00;
        port_in[1] = 8'h01;                // The program waits for port 1 = 1
        port_in[2] = 8'(last);
        port_in[3] = 8'(last >> 8);
        for (int i = 0; i < 4; i++) port_out[i] = 8'h00;

        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        forever begin
            @(negedge clk);
            cycles++;
            if (port_out[0] == 8'h01) begin
                $display("PASS through test %02x%02x, %0d cycles", port_out[3], port_out[2], cycles);
                $finish;
            end
            if (port_out[0] == 8'h02) begin
                $display("FAIL test %02x%02x A=%02x X=%02x Y=%02x P=%02x (result_p, saved values at $12-$15: A=%02x X=%02x Y=%02x P=%02x), %0d cycles",
                         port_out[3], port_out[2], dut.r_a, dut.r_x, dut.r_y, dut.r_psw,
                         ram[16'h12], ram[16'h13], ram[16'h14], ram[16'h15], cycles);
                $fatal(1, "test failed");
            end
            if (cycles >= max_cycles) begin
                $display("TIMEOUT test %02x%02x PC=%04x", port_out[3], port_out[2], dut.r_pc);
                $fatal(1, "timeout");
            end
        end
    end
endmodule
`default_nettype wire
