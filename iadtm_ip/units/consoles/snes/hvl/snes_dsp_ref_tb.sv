// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_dsp against recorded reference outputs: replays a stimulus from sw/dsp_stim_gen.py and
// compares every sample, the ENDX/ENVX/OUTX snapshots and a final hash of the RAM with the
// output of sw/dsp_ref.cpp. +STIM=<file> +GOLD=<file>
module snes_dsp_ref_tb;
    localparam int CLOCKS_PER_CE_MIN = 20;              // 21.477 / 1.024 MHz, rounded down
    localparam int MAX_BUSY_CLOCKS   = 17;              // Leaves the last clocks to the CPU
    localparam int SNAPSHOT_CLOCKS   = 1024;
    localparam int MAX_FAILS         = 20;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic ce = 1'b0;
    logic [6:0] reg_adr = 7'd0;
    logic reg_wr = 1'b0;
    logic [7:0] reg_wdat = 8'd0;
    wire [7:0] reg_rdat;
    wire busy;
    wire [15:0] ram_adr;
    wire ram_wr;
    wire [7:0] ram_wdat;
    logic [7:0] ram_q;
    wire [15:0] left;
    wire [15:0] right;
    wire valid;
    logic [7:0] ram [0:65535];

    always #5 clk = ~clk;

    // A plain always: the tasks below also write ram, which always_ff forbids
    // (IEEE 1800-2017 9.2.2.4; Questa vlog-7061, VER-061).
    always @(posedge clk) begin
        ram_q <= ram[ram_adr];
        if (busy && ram_wr) ram[ram_adr] <= ram_wdat;
    end

    snes_dsp dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce(ce),
        .i_reg_adr(reg_adr), .i_reg_wr(reg_wr), .i_reg_wdat(reg_wdat), .o_reg_rdat(reg_rdat),
        .o_busy(busy), .o_ram_adr(ram_adr), .o_ram_wr(ram_wr), .o_ram_wdat(ram_wdat),
        .i_ram_rdat(ram_q), .o_left(left), .o_right(right), .o_valid(valid)
    );

    int gold_fd;
    int fails = 0;
    int checked_samples = 0;
    int checked_snaps = 0;
    int busy_clocks = 0;
    int busy_max = 0;

    always_ff @(posedge clk) begin
        if (busy) begin
            busy_clocks <= busy_clocks + 1;
            if (busy_clocks + 1 > busy_max) busy_max <= busy_clocks + 1;
        end
        else begin
            busy_clocks <= 0;
        end
    end

    task automatic fail(input string msg);
        fails++;
        if (fails <= MAX_FAILS) $display("FAIL %s", msg);
        if (fails == MAX_FAILS) $display("... further failures not shown");
    endtask

    logic [15:0] want_l, want_r;
    always @(negedge clk) begin
        if (valid) begin
            int n;
            string kind;
            n = $fscanf(gold_fd, " %s %h %h", kind, want_l, want_r);
            if (n != 3 || kind != "S") begin
                fail($sformatf("sample %0d: golden file has %s", checked_samples, kind));
            end
            else if (left !== want_l || right !== want_r) begin
                fail($sformatf("sample %0d: got %04x %04x want %04x %04x", checked_samples,
                               left, right, want_l, want_r));
            end
            checked_samples++;
        end
    end

    function automatic logic [31:0] ram_hash();
        logic [31:0] h = 32'd2166136261;
        for (int i = 0; i < 65536; i++) begin
            h ^= 32'(ram[i]);
            h *= 32'd16777619;
        end
        return h;
    endfunction

    task automatic reg_read(input logic [6:0] a, output logic [7:0] d);
        @(negedge clk);
        reg_adr = a;
        @(negedge clk);
        @(posedge clk);
        #1 d = reg_rdat;
    endtask

    int writes_at [int];
    int write_reg [int];
    int write_dat [int];

    initial begin
        string stim_path, gold_path, kind;
        int fd, n, clocks = 0;
        int a, b, c;
        logic [7:0] snap, want;
        if (!$value$plusargs("STIM=%s", stim_path) || !$value$plusargs("GOLD=%s", gold_path))
            $fatal(1, "need +STIM= and +GOLD=");
        for (int i = 0; i < 65536; i++) ram[i] = 8'd0;
        fd = $fopen(stim_path, "r");
        if (fd == 0) $fatal(1, "cannot open %s", stim_path);
        gold_fd = $fopen(gold_path, "r");
        if (gold_fd == 0) $fatal(1, "cannot open %s", gold_path);
        forever begin
            n = $fscanf(fd, " %s", kind);
            if (n != 1) break;
            if (kind == "M") begin
                n = $fscanf(fd, " %h %h", a, b);
                ram[a] = 8'(b);
            end
            else if (kind == "W") begin
                n = $fscanf(fd, " %h %h %h", a, b, c);
                write_reg[a] = b;
                write_dat[a] = c;
                writes_at[a] = 1;
            end
            else if (kind == "E") begin
                n = $fscanf(fd, " %h", clocks);
            end
            else begin
                $fatal(1, "bad stimulus record %s", kind);
            end
        end
        $fclose(fd);

        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        // Registers have no reset; the reference starts with them at zero.
        for (int i = 0; i < 128; i++) begin
            @(negedge clk);
            reg_adr  = 7'(i);
            reg_wdat = (i == 7'h6C) ? 8'hE0 : 8'h00;
            reg_wr   = 1'b1;
        end
        @(negedge clk);
        reg_wr = 1'b0;

        for (int clock = 0; clock < clocks; clock++) begin
            @(negedge clk);
            ce = 1'b1;
            if (writes_at.exists(clock)) begin
                reg_adr  = 7'(write_reg[clock]);
                reg_wdat = 8'(write_dat[clock]);
                reg_wr   = 1'b1;
            end
            @(negedge clk);
            ce = 1'b0;
            reg_wr = 1'b0;
            repeat (CLOCKS_PER_CE_MIN - 2) @(negedge clk);
            if (busy) fail($sformatf("still busy at the end of clock %0d", clock));
            if ((clock + 1) % SNAPSHOT_CLOCKS == 0) begin
                n = $fscanf(gold_fd, " %s", kind);
                if (kind != "X") fail($sformatf("clock %0d: golden file has %s", clock, kind));
                n = $fscanf(gold_fd, " %h", want);
                reg_read(7'h7C, snap);
                if (snap !== want)
                    fail($sformatf("clock %0d: ENDX %02x want %02x", clock, snap, want));
                for (int v = 0; v < 8; v++) begin
                    n = $fscanf(gold_fd, " %h", want);
                    reg_read(7'((v << 4) | 8), snap);
                    if (snap !== want)
                        fail($sformatf("clock %0d: ENVX%0d %02x want %02x", clock, v, snap, want));
                    n = $fscanf(gold_fd, " %h", want);
                    reg_read(7'((v << 4) | 9), snap);
                    if (snap !== want)
                        fail($sformatf("clock %0d: OUTX%0d %02x want %02x", clock, v, snap, want));
                end
                checked_snaps++;
            end
        end

        repeat (4) @(negedge clk);
        n = $fscanf(gold_fd, " %s %h", kind, a);
        if (n != 2 || kind != "R") fail($sformatf("golden file ends with %s", kind));
        else if (ram_hash() !== 32'(a))
            fail($sformatf("RAM hash %08x want %08x", ram_hash(), 32'(a)));
        if (busy_max > MAX_BUSY_CLOCKS)
            fail($sformatf("a phase took %0d clocks; the limit is %0d", busy_max, MAX_BUSY_CLOCKS));

        $display("snes_dsp_ref_tb: %0d samples, %0d snapshots, %0d failures, longest phase %0d clocks",
                 checked_samples, checked_snaps, fails, busy_max);
        if (fails != 0) $fatal(1, "snes_dsp_ref_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
