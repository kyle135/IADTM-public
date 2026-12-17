// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_apu from the main CPU's side: the boot signature, a program upload over the IPL
// protocol (three blocks), and that program checking the DSP registers, the boot ROM over
// RAM, timers, port latches, the port clear and a played note. Results come back in APU RAM.
module snes_apu_tb;
    localparam int          MASTER_PER_CYCLE = 21;      // 21.477 MHz / 1.024 MHz, rounded
    localparam logic [15:0] PROG_ADR = 16'h0300;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [31:0] apu_to = 32'd0;
    logic [3:0] apu_wr = 4'd0;
    wire [31:0] apu_from;
    wire [15:0] left;
    wire [15:0] right;
    wire valid;

    always #5 clk = ~clk;

    snes_apu dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_apu_to(apu_to), .i_apu_wr(apu_wr), .o_apu_from(apu_from),
        .o_left(left), .o_right(right), .o_valid(valid)
    );

    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0h expected %0h", name, got, expected);
        end
    endtask

    task automatic port_wr(input int p, input logic [7:0] d);
        @(negedge clk);
        apu_to[8*p +: 8] = d;
        apu_wr[p] = 1'b1;
        @(negedge clk);
        apu_wr[p] = 1'b0;
    endtask

    task automatic wait_port(input int p, input logic [7:0] d, input string what);
        for (int i = 0; i < 2000000; i++) begin
            @(negedge clk);
            if (apu_from[8*p +: 8] == d) return;
        end
        $fatal(1, "timeout waiting for %s: port %0d = %02x, PC %04x", what, p,
               apu_from[8*p +: 8], dut.u_cpu.r_pc);
    endtask

    // One IPL block: address, kick (nonzero; for later blocks, last index + 2), bytes.
    task automatic send_block(input logic [15:0] adr, input logic [7:0] data [],
                              input logic [7:0] kick);
        port_wr(2, adr[7:0]);
        port_wr(3, adr[15:8]);
        port_wr(1, 8'h01);
        port_wr(0, kick);
        wait_port(0, kick, "block kick echo");
        // A real CPU takes a while to answer; the boot code must wait for index 0.
        repeat (30 * MASTER_PER_CYCLE) @(negedge clk);
        for (int i = 0; i < data.size(); i++) begin
            port_wr(1, data[i]);
            port_wr(0, 8'(i));
            wait_port(0, 8'(i), "byte echo");
        end
    endtask

    int cycles_tick;
    int mark2_clk = -1, mark3_clk = -1, clocks = 0;
    logic marks_armed = 1'b0;                  // Upload echoes use the same port values
    always @(posedge clk) begin
        clocks <= clocks + 1;
        if (marks_armed && apu_from[7:0] == 8'h02 && mark2_clk < 0) mark2_clk <= clocks;
        if (marks_armed && apu_from[7:0] == 8'h03 && mark3_clk < 0) mark3_clk <= clocks;
    end

    // The first byte is $00: a boot loop that took it as a new block would run the program.
    logic [7:0] filler [] = '{8'h00, 8'hDE, 8'hAD};
    // DSP directory at $0400 (start and loop $0410), then one looping BRR block of nibble 1,
    // shift 12: every decoded sample is 4096.
    logic [7:0] sound [] = '{
        8'h10, 8'h04, 8'h10, 8'h04, 8'h00, 8'h00, 8'h00, 8'h00,
        8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00,
        8'hC3, 8'h11, 8'h11, 8'h11, 8'h11, 8'h11, 8'h11, 8'h11, 8'h11
    };
    logic [7:0] prog [] = '{
        8'h8F, 8'h0C, 8'hF2,    // mov $f2,#$0c        DSP round trip
        8'h8F, 8'h5A, 8'hF3,    // mov $f3,#$5a
        8'hE4, 8'hF3,           // mov a,$f3
        8'hC4, 8'h10,           // mov $10,a
        8'h8F, 8'h8C, 8'hF2,    // mov $f2,#$8c        Bit 7: read mirror, no write
        8'h8F, 8'h11, 8'hF3,    // mov $f3,#$11
        8'hE4, 8'hF3,           // mov a,$f3
        8'hC4, 8'h11,           // mov $11,a
        8'hE8, 8'h77,           // mov a,#$77          RAM below the boot ROM
        8'hC5, 8'hC0, 8'hFF,    // mov !$ffc0,a
        8'hE5, 8'hC0, 8'hFF,    // mov a,!$ffc0
        8'hC4, 8'h12,           // mov $12,a           The boot ROM's first byte
        8'h8F, 8'h00, 8'hF1,    // mov $f1,#0
        8'hE5, 8'hC0, 8'hFF,    // mov a,!$ffc0
        8'hC4, 8'h13,           // mov $13,a           The RAM byte
        8'h8F, 8'h04, 8'hFC,    // mov $fc,#4          Timer 2
        8'h8F, 8'h04, 8'hF1,    // mov $f1,#$04
        8'hE4, 8'hFF,           // mov a,$ff
        8'hF0, 8'hFC,           // beq -4
        8'hC4, 8'h14,           // mov $14,a           Counter reached 1
        8'hE4, 8'hFF,           // mov a,$ff
        8'hC4, 8'h15,           // mov $15,a           Cleared by the read
        8'hCD, 8'h40,           // mov x,#$40          Let the counter become nonzero
        8'h1D,                  // dec x
        8'hD0, 8'hFD,           // bne -3
        8'h8F, 8'h00, 8'hF1,    // mov $f1,#0          Disable, then enable clears it
        8'h8F, 8'h04, 8'hF1,    // mov $f1,#$04
        8'hE4, 8'hFF,           // mov a,$ff
        8'hC4, 8'h1A,           // mov $1a,a
        8'h8F, 8'hC3, 8'hF7,    // mov $f7,#$c3        To the CPU
        8'hE4, 8'hF7,           // mov a,$f7
        8'hC4, 8'h16,           // mov $16,a           From the CPU, separate latch
        8'h8F, 8'h20, 8'hF1,    // mov $f1,#$20        Clear ports 2/3, timers off
        8'hE4, 8'hF7,           // mov a,$f7
        8'hC4, 8'h17,           // mov $17,a
        8'hE4, 8'hF4,           // mov a,$f4           Ports 0/1 not cleared
        8'hC4, 8'h18,           // mov $18,a
        8'h8F, 8'h01, 8'hFA,    // mov $fa,#1          Timer 0: one tick per 8 kHz period
        8'h8F, 8'h01, 8'hF1,    // mov $f1,#$01
        8'hE4, 8'hFD,           // mov a,$fd
        8'hF0, 8'hFC,           // beq -4
        8'h8F, 8'h02, 8'hF4,    // mov $f4,#2          Mark the first tick
        8'hE4, 8'hFD,           // mov a,$fd
        8'hF0, 8'hFC,           // beq -4
        8'h8F, 8'h03, 8'hF4,    // mov $f4,#3          Mark the next
        8'hC4, 8'h19,           // mov $19,a
        // Play the block on voice 0 at one sample per output sample, envelope $7F0.
        8'h8F, 8'h6C, 8'hF2, 8'h8F, 8'h00, 8'hF3,   // FLG = 0: out of soft reset
        8'h8F, 8'h5D, 8'hF2, 8'h8F, 8'h04, 8'hF3,   // DIR = $04
        8'h8F, 8'h00, 8'hF2, 8'h8F, 8'h40, 8'hF3,   // Voice 0 left volume
        8'h8F, 8'h01, 8'hF2, 8'h8F, 8'h7F, 8'hF3,   // Voice 0 right volume
        8'h8F, 8'h02, 8'hF2, 8'h8F, 8'h00, 8'hF3,   // Pitch low
        8'h8F, 8'h03, 8'hF2, 8'h8F, 8'h10, 8'hF3,   // Pitch high: $1000
        8'h8F, 8'h04, 8'hF2, 8'h8F, 8'h00, 8'hF3,   // SRCN 0
        8'h8F, 8'h05, 8'hF2, 8'h8F, 8'h00, 8'hF3,   // ADSR off
        8'h8F, 8'h07, 8'hF2, 8'h8F, 8'h7F, 8'hF3,   // GAIN direct $7F
        8'h8F, 8'h0C, 8'hF2, 8'h8F, 8'h40, 8'hF3,   // Main left volume
        8'h8F, 8'h1C, 8'hF2, 8'h8F, 8'h7F, 8'hF3,   // Main right volume
        8'h8F, 8'h5C, 8'hF2, 8'h8F, 8'h00, 8'hF3,   // KOFF = 0
        8'h8F, 8'h4C, 8'hF2, 8'h8F, 8'h01, 8'hF3,   // KON voice 0
        8'h8F, 8'h7C, 8'hF2,    // mov $f2,#$7c
        8'hE4, 8'hF3,           // mov a,$f3           Wait for the loop to show in ENDX
        8'hF0, 8'hFC,           // beq -4
        8'hC4, 8'h1B,           // mov $1b,a
        8'h8F, 8'h08, 8'hF2,    // mov $f2,#$08
        8'hE4, 8'hF3,           // mov a,$f3           ENVX
        8'hC4, 8'h1C,           // mov $1c,a
        8'h8F, 8'h09, 8'hF2,    // mov $f2,#$09
        8'hE4, 8'hF3,           // mov a,$f3           OUTX
        8'hC4, 8'h1D,           // mov $1d,a
        8'h8F, 8'h99, 8'hF4,    // mov $f4,#$99        Done
        8'hFF                   // stop
    };

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // Boot signature
        wait_port(0, 8'hAA, "signature $AA");
        wait_port(1, 8'hBB, "signature $BB");
        check("boot cleared $EF", int'(dut.r_ram[16'h00EF]), 0);

        // A first block to a scratch address, then the program; the boot code echoes a byte
        // before it stores it, so give it time before looking at RAM.
        send_block(16'h0200, filler, 8'hCC);
        repeat (10 * MASTER_PER_CYCLE) @(negedge clk);
        check("block 1 byte 0", int'(dut.r_ram[16'h0200]), 8'h00);
        check("block 1 byte 1", int'(dut.r_ram[16'h0201]), 8'hDE);
        check("block 1 byte 2", int'(dut.r_ram[16'h0202]), 8'hAD);
        send_block(16'h0400, sound, 8'(filler.size() + 1));
        send_block(PROG_ADR, prog, 8'(sound.size() + 1));
        repeat (10 * MASTER_PER_CYCLE) @(negedge clk);
        for (int i = 0; i < prog.size(); i++)
            if (dut.r_ram[PROG_ADR + 16'(i)] != prog[i]) begin
                check($sformatf("program byte %0d", i), int'(dut.r_ram[PROG_ADR + 16'(i)]), int'(prog[i]));
                break;
            end

        // Port 1 = 0 runs it
        port_wr(2, PROG_ADR[7:0]);
        port_wr(3, PROG_ADR[15:8]);
        port_wr(1, 8'h00);
        port_wr(0, 8'(prog.size() + 1));
        marks_armed = 1'b1;
        wait_port(0, 8'h99, "program end");

        check("DSP register round trip", int'(dut.r_ram[16'h10]), 8'h5A);
        check("DSP address bit 7 blocks the write", int'(dut.r_ram[16'h11]), 8'h5A);
        check("boot ROM mapped", int'(dut.r_ram[16'h12]), 8'hCD);
        check("RAM below the boot ROM", int'(dut.r_ram[16'h13]), 8'h77);
        check("timer 2 counter", int'(dut.r_ram[16'h14]), 1);
        check("timer read clears", int'(dut.r_ram[16'h15]), 0);
        check("timer enable clears", int'(dut.r_ram[16'h1A]), 0);
        check("port 3 to the CPU", int'(apu_from[31:24]), 8'hC3);
        check("port 3 from the CPU", int'(dut.r_ram[16'h16]), int'(PROG_ADR[15:8]));
        check("port 3 cleared", int'(dut.r_ram[16'h17]), 0);
        check("port 0 not cleared", int'(dut.r_ram[16'h18]), (prog.size() + 1) & 255);
        check("timer 0 second tick", int'(dut.r_ram[16'h19]), 1);
        // Interpolation of 4096 at position 0 gives 4098; x $7F0 >> 11, even: 4064.
        check("ENDX after the loop", int'(dut.r_ram[16'h1B]), 1);
        check("ENVX", int'(dut.r_ram[16'h1C]), 8'h7F);
        check("OUTX", int'(dut.r_ram[16'h1D]), 8'h0F);
        repeat (2) @(posedge valid);
        @(negedge clk);
        check("left sample", int'(left), 1016);         // 4064 x $40 >> 7, x $40 >> 7
        check("right sample", int'(right), 4000);       // 4064 x $7F >> 7, x $7F >> 7

        // Timer 0: 128 CPU cycles between ticks, within the polling loop of 5 cycles
        cycles_tick = (mark3_clk - mark2_clk) / MASTER_PER_CYCLE;
        check("timer 0 period", (cycles_tick >= 120 && cycles_tick <= 136) ? 1 : 0, 1);
        repeat (10 * MASTER_PER_CYCLE) @(negedge clk);
        check("STOP halts the CPU", (dut.u_cpu.r_state == dut.u_cpu.S_STOP) ? 1 : 0, 1);

        $display("snes_apu_tb: %0d PASS, %0d FAIL (timer 0 period %0d cycles)",
                 pass_count, fail_count, cycles_tick);
        if (fail_count != 0) $fatal(1, "snes_apu_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
