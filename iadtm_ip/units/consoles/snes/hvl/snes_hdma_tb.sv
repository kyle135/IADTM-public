// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// HDMA against a running CPU: a small ROM sets up one channel writing COLDATA on every visible
// line, then spins in JMP. HDMA takes the bus in the middle of instructions, so a read that
// ends as it lets go must still get the CPU's byte. The CPU has to stay in the loop, and every
// line's byte has to arrive in order. A second channel's table starts with a line count of $80,
// which is 128 lines and one write, not a repeat.
module snes_hdma_tb;
    localparam int          FRAMES        = 6;
    localparam int          CLOCKS_PER_LINE = 1364;
    localparam int          LINES         = 262;
    localparam int          TABLE_LINES   = 127;        // Lines per table entry (repeat mode)
    localparam int          TABLE_ENTRIES = 2;
    localparam logic [15:0] ROM_BASE      = 16'h8000;
    localparam logic [15:0] TABLE_ADR     = 16'h8100;
    localparam logic [7:0]  B_COLDATA     = 8'h32;
    localparam logic [15:0] TABLE2_ADR    = 16'h8300;
    localparam logic [7:0]  B_TABLE2      = 8'h31;      // CGADSUB: nothing else writes it
    localparam logic [7:0]  TABLE2_A      = 8'h5A;
    localparam logic [7:0]  TABLE2_B      = 8'hA5;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [7:0] rom [0:32767];
    wire [23:0] cart_adr;
    wire [7:0] bbus_adr, wdat;
    wire bbus_wr_stb;

    always #5 clk = ~clk;

    snes dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_port1(2'b00), .i_port2(2'b00), .i_overscan(1'b0), .i_interlace(1'b0), .o_field(),
        .i_cart_dat(rom[cart_adr[14:0]]), .i_cart_rdy(1'b1), .i_bbus_dat(8'h00), .i_abort_n(1'b1), .i_apu_from(32'd0),
        .o_cart_adr(cart_adr), .o_cart_rd(), .o_cart_wr(), .o_bbus_adr(bbus_adr), .o_bbus_rd(),
        .o_bbus_wr(), .o_bbus_rd_stb(), .o_bbus_wr_stb(bbus_wr_stb), .o_wdat(wdat),
        .o_joy_latch(), .o_joy_clk1(), .o_joy_clk2(), .o_dot_tick(), .o_h(), .o_v(), .o_vblank(),
        .o_hblank(), .o_apu_to(), .o_apu_wr()
    );

    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0d expected %0d", name, got, expected);
        end
    endtask

    // The program, in order: channel 0 parameters, then HDMA on, then the loop.
    logic [7:0] prog [] = '{
        8'hA9, 8'h00, 8'h8D, 8'h00, 8'h43,      // $4300 DMAP: one byte, to the B-bus
        8'hA9, B_COLDATA, 8'h8D, 8'h01, 8'h43,  // $4301 BBAD
        8'hA9, TABLE_ADR[7:0], 8'h8D, 8'h02, 8'h43,
        8'hA9, TABLE_ADR[15:8], 8'h8D, 8'h03, 8'h43,
        8'hA9, 8'h00, 8'h8D, 8'h04, 8'h43,      // $4304 bank
        8'hA9, 8'h00, 8'h8D, 8'h10, 8'h43,      // Channel 1: $4310 DMAP
        8'hA9, B_TABLE2, 8'h8D, 8'h11, 8'h43,   // $4311 BBAD
        8'hA9, TABLE2_ADR[7:0], 8'h8D, 8'h12, 8'h43,
        8'hA9, TABLE2_ADR[15:8], 8'h8D, 8'h13, 8'h43,
        8'hA9, 8'h00, 8'h8D, 8'h14, 8'h43,
        8'hA9, 8'h03, 8'h8D, 8'h0C, 8'h42       // $420C HDMA on channels 0 and 1
    };

    int loop_ofs;
    logic loop_entered = 1'b0;
    int stray_fetches = 0;
    int loop_fetches = 0;
    int writes = 0;
    int order_errors = 0;
    logic [7:0] next_byte = 8'd0;
    int table2_writes = 0;
    int table2_wrong = 0;

    wire opcode_fetch = dut.w_vda && dut.w_vpa && dut.w_rdy && rst_n;

    always @(posedge clk) begin
        // The loop's JMP is the only instruction once it has started.
        if (opcode_fetch) begin
            if (dut.w_adr[15:0] == ROM_BASE + 16'(loop_ofs)) begin
                loop_entered <= 1'b1;
                loop_fetches <= loop_fetches + 1;
            end
            else if (loop_entered) stray_fetches <= stray_fetches + 1;
        end
        if (bbus_wr_stb && bbus_adr == B_TABLE2) begin
            table2_writes <= table2_writes + 1;
            if (wdat !== TABLE2_A && wdat !== TABLE2_B) table2_wrong <= table2_wrong + 1;
        end
        if (bbus_wr_stb && bbus_adr == B_COLDATA) begin
            writes <= writes + 1;
            // The table counts up, and starts over from 0 with each frame.
            if ((wdat !== next_byte) && (wdat !== 8'd0)) order_errors <= order_errors + 1;
            next_byte <= wdat + 8'd1;
        end
    end

    initial begin
        int p;
        for (int i = 0; i < 32768; i++) rom[i] = 8'hEA;
        foreach (prog[i]) rom[int'(i)] = prog[i];
        loop_ofs = prog.size();
        rom[loop_ofs]     = 8'h4C;                  // JMP loop
        rom[loop_ofs + 1] = 8'(16'(ROM_BASE + 16'(loop_ofs)));
        rom[loop_ofs + 2] = 8'((ROM_BASE + 16'(loop_ofs)) >> 8);
        // Table: two repeat-mode entries of one byte per line, then the end.
        p = int'(TABLE_ADR - ROM_BASE);
        for (int e = 0; e < TABLE_ENTRIES; e++) begin
            rom[p++] = 8'h80 | 8'(TABLE_LINES);
            for (int i = 0; i < TABLE_LINES; i++) rom[p++] = 8'(e * TABLE_LINES + i);
        end
        rom[p] = 8'h00;
        p = int'(TABLE2_ADR - ROM_BASE);
        rom[p]     = 8'h80;                         // 128 lines, one write
        rom[p + 1] = TABLE2_A;
        rom[p + 2] = 8'h01;                         // One line, one write
        rom[p + 3] = TABLE2_B;
        rom[p + 4] = 8'h00;
        rom[16'h7FFC] = ROM_BASE[7:0];              // Reset vector
        rom[16'h7FFD] = ROM_BASE[15:8];

        repeat (5) @(negedge clk);
        rst_n = 1'b1;
        repeat (FRAMES * LINES * CLOCKS_PER_LINE) @(negedge clk);

        check("the loop was reached", int'(loop_entered), 1);
        check("no instruction fetched outside the loop", stray_fetches, 0);
        check("the loop kept running", (loop_fetches > 1000) ? 1 : 0, 1);
        check("HDMA bytes arrive in table order", order_errors, 0);
        // 224 visible lines a frame, the table covering all of them; the first frame may be cut.
        check("about one write per visible line", (writes >= (FRAMES - 2) * 224) ? 1 : 0, 1);

        check("a $80 line count writes once: two writes a frame", (table2_writes >= 2 * (FRAMES - 1) && table2_writes <= 2 * FRAMES) ? 1 : 0, 1);
        check("those writes carry the table's bytes", table2_wrong, 0);

        $display("snes_hdma_tb: %0d PASS, %0d FAIL (%0d HDMA writes, %0d loop fetches)",
                 pass_count, fail_count, writes, loop_fetches);
        if (fail_count != 0) $fatal(1, "snes_hdma_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
