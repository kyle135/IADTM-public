// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_mapper4_tb;
    logic clk;
    logic rst_n;
    logic [14:0] cpu_prg_adr;
    logic cpu_wr;
    logic [7:0] cpu_wdat;
    logic ppu_a12;
    wire [7:0] cpu_prg_rdat;
    wire [4:0] chr_bank0;
    wire [4:0] chr_bank1;
    wire [7:0] chr_bank0_2k;
    wire [7:0] chr_bank1_2k;
    wire [7:0] chr_bank2_1k;
    wire [7:0] chr_bank3_1k;
    wire [7:0] chr_bank4_1k;
    wire [7:0] chr_bank5_1k;
    wire chr_2k_mode;
    wire [1:0] mirror_mode;
    wire mapper4_active;
    wire irq_n;
    wire irq_a_n;

    nes_mapper4 #(.PRG_BANKS(8), .ADDR_WIDTH(17)) dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cpu_prg_adr(cpu_prg_adr),
        .i_cpu_wr(cpu_wr),
        .i_cpu_wdat(cpu_wdat),
        .i_ppu_a12(ppu_a12),
        .o_cpu_prg_rdat(cpu_prg_rdat),
        .o_chr_bank0(chr_bank0),
        .o_chr_bank1(chr_bank1),
        .o_chr_bank0_2k(chr_bank0_2k),
        .o_chr_bank1_2k(chr_bank1_2k),
        .o_chr_bank2_1k(chr_bank2_1k),
        .o_chr_bank3_1k(chr_bank3_1k),
        .o_chr_bank4_1k(chr_bank4_1k),
        .o_chr_bank5_1k(chr_bank5_1k),
        .o_chr_2k_mode(chr_2k_mode),
        .o_mirror_mode(mirror_mode),
        .o_mapper4_active(mapper4_active),
        .o_irq_n(irq_n)
    );

    // The same inputs into an MMC3 revision A (mmc3_test_2/6-MMC3_alt). dut, with
    // the default REVISION, is revision B. Only its IRQ state is checked.
    /* verilator lint_off PINCONNECTEMPTY */
    nes_mapper4 #(.PRG_BANKS(8), .ADDR_WIDTH(17), .REVISION("A")) dut_a (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cpu_prg_adr(cpu_prg_adr),
        .i_cpu_wr(cpu_wr),
        .i_cpu_wdat(cpu_wdat),
        .i_ppu_a12(ppu_a12),
        .o_cpu_prg_rdat(),
        .o_chr_bank0(),
        .o_chr_bank1(),
        .o_chr_bank0_2k(),
        .o_chr_bank1_2k(),
        .o_chr_bank2_1k(),
        .o_chr_bank3_1k(),
        .o_chr_bank4_1k(),
        .o_chr_bank5_1k(),
        .o_chr_2k_mode(),
        .o_mirror_mode(),
        .o_mapper4_active(),
        .o_irq_n(irq_a_n)
    );
    /* verilator lint_on PINCONNECTEMPTY */

    task automatic check_rev_a(
        input logic [7:0] expected_counter,
        input logic       expected_pending,
        input string      message
    );
        if (dut_a.r_irq_counter !== expected_counter || dut_a.r_irq_pending !== expected_pending ||
            irq_a_n !== ~expected_pending)
            $fatal(1, "FAIL [revision A: %0s] counter=%0d pending=%0d irq_n=%0d",
                   message, dut_a.r_irq_counter, dut_a.r_irq_pending, irq_a_n);
    endtask

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check(input logic condition, input string message);
        if (!condition)
            $fatal(1, "FAIL [%0s] adr=%04h data=%02h bank0=%0d bank1=%0d mirror=%0d active=%0d",
                   message, cpu_prg_adr, cpu_prg_rdat, chr_bank0, chr_bank1, mirror_mode, mapper4_active);
    endtask

    task automatic check_irq_state(
        input logic [7:0] expected_counter,
        input logic       expected_reload,
        input logic       expected_enable,
        input logic       expected_pending,
        input string      message
    );
        if (dut.r_irq_counter !== expected_counter ||
            dut.r_irq_reload !== expected_reload ||
            dut.r_irq_enable !== expected_enable ||
            dut.r_irq_pending !== expected_pending ||
            irq_n !== ~expected_pending)
            $fatal(1, "FAIL [%0s] counter=%0d reload=%0d enable=%0d pending=%0d irq_n=%0d",
                   message, dut.r_irq_counter, dut.r_irq_reload, dut.r_irq_enable,
                   dut.r_irq_pending, irq_n);
    endtask

    task automatic mapper_write(input logic [14:0] address, input logic [7:0] value);
        begin
            cpu_prg_adr = address;
            cpu_wdat = value;
            cpu_wr = 1'b1;
            @(posedge clk);
            #1;
            cpu_wr = 1'b0;
        end
    endtask

    task automatic select_bank_register(input logic [2:0] bank_register, input logic [7:0] value);
        begin
            mapper_write(15'h0000, {5'b00000, bank_register});
            mapper_write(15'h0001, value);
        end
    endtask

    task automatic check_prg_window(
        input logic [1:0] window,
        input logic [7:0] expected_data,
        input string      message
    );
        begin
            cpu_prg_adr = {window, 13'b0};
            #1;
            check(cpu_prg_rdat == expected_data, message);
        end
    endtask

    task automatic ppu_a12_rise;
        begin
            ppu_a12 = 1'b1;
            @(posedge clk);
            #1;
            ppu_a12 = 1'b0;
            repeat (8) @(posedge clk);
            #1;
        end
    endtask

    task automatic ppu_a12_rise_with_short_repeat;
        begin
            ppu_a12 = 1'b1;
            @(posedge clk);
            #1;
            ppu_a12 = 1'b0;
            @(posedge clk);
            #1;
            ppu_a12 = 1'b1;
            @(posedge clk);
            #1;
            ppu_a12 = 1'b0;
            repeat (8) @(posedge clk);
            #1;
        end
    endtask

    initial begin
        rst_n = 1'b0;
        cpu_prg_adr = 15'h0000;
        cpu_wr = 1'b0;
        cpu_wdat = 8'h00;
        ppu_a12 = 1'b0;
        repeat (2) @(posedge clk);
        #1;
        check_irq_state(8'd0, 1'b0, 1'b0, 1'b0,
                "reset clears IRQ counter, reload, enable, and pending state");
        @(negedge clk);
        rst_n = 1'b1;

        dut.u_prg_banks.r_mem[17'h00000] = 8'h10;
        dut.u_prg_banks.r_mem[17'h02000] = 8'h11;
        dut.u_prg_banks.r_mem[17'h04000] = 8'h20;
        dut.u_prg_banks.r_mem[17'h06000] = 8'h21;
        dut.u_prg_banks.r_mem[17'h08000] = 8'h30;
        dut.u_prg_banks.r_mem[17'h0A000] = 8'h31;
        dut.u_prg_banks.r_mem[17'h0C000] = 8'h40;
        dut.u_prg_banks.r_mem[17'h0E000] = 8'h41;
        dut.u_prg_banks.r_mem[17'h10000] = 8'h50;
        dut.u_prg_banks.r_mem[17'h12000] = 8'h51;
        dut.u_prg_banks.r_mem[17'h14000] = 8'h60;
        dut.u_prg_banks.r_mem[17'h16000] = 8'h61;
        dut.u_prg_banks.r_mem[17'h1C000] = 8'h70;
        dut.u_prg_banks.r_mem[17'h1E000] = 8'h71;

        #1;
        check(cpu_prg_rdat == 8'h10 && mapper4_active,
              "reset selects the first 8 KB bank");

                select_bank_register(3'd0, 8'h11);
                select_bank_register(3'd1, 8'h13);
                select_bank_register(3'd2, 8'h21);
                select_bank_register(3'd3, 8'h22);
                select_bank_register(3'd4, 8'h23);
                select_bank_register(3'd5, 8'h24);
                select_bank_register(3'd6, 8'h02);
                select_bank_register(3'd7, 8'h03);
                check(chr_bank0_2k == 8'h10 && chr_bank1_2k == 8'h12 &&
                            chr_bank2_1k == 8'h21 && chr_bank3_1k == 8'h22 &&
                            chr_bank4_1k == 8'h23 && chr_bank5_1k == 8'h24 &&
                            dut.r_bank_data[6] == 8'h02 && dut.r_bank_data[7] == 8'h03,
                            "all eight MMC3 bank-register selections retain independent values");

                check(!chr_2k_mode && chr_bank0 == 5'h11 && chr_bank1 == 5'h13,
                            "CHR mode zero exposes the normal R0/R1 layout");
                mapper_write(15'h0000, 8'h80);
                check(chr_2k_mode && chr_bank0 == 5'h01 && chr_bank1 == 5'h02,
                            "CHR mode one exposes the alternate R2/R3 compatibility layout");
                mapper_write(15'h0000, 8'h06);

                check_prg_window(2'b00, 8'h20, "PRG mode zero maps R6 at $8000");
                check_prg_window(2'b01, 8'h21, "PRG mode zero maps R7 at $A000");
                check_prg_window(2'b10, 8'h70, "PRG mode zero fixes second-last bank at $C000");
                check_prg_window(2'b11, 8'h71, "PRG mode zero fixes last bank at $E000");

                mapper_write(15'h0000, 8'h46);
                check_prg_window(2'b00, 8'h70, "PRG mode one fixes second-last bank at $8000");
                check_prg_window(2'b01, 8'h21, "PRG mode one preserves R7 at $A000");
                check_prg_window(2'b10, 8'h20, "PRG mode one maps R6 at $C000");
                check_prg_window(2'b11, 8'h71, "PRG mode one fixes last bank at $E000");

                mapper_write(15'h2001, 8'h01);
                check_prg_window(2'b01, 8'h21,
                                                 "odd mirroring-window writes do not disturb PRG banking");

          mapper_write(15'h2000, 8'h01);
          check(mirror_mode == 2'b01 && mapper4_active,
              "A000 selects horizontal mirroring");
          mapper_write(15'h2000, 8'h00);
          check(mirror_mode == 2'b00 && mapper4_active,
              "A000 selects vertical mirroring");

                mapper_write(15'hC000, 8'h03);
                #1;
                  check(mirror_mode == 2'b00 && mapper4_active,
                            "IRQ latch writes do not disturb PRG window mapping");

                mapper_write(15'hC001, 8'h00);
                check_irq_state(8'd0, 1'b1, 1'b0, 1'b0,
                                                "C001 requests reload without immediately changing the counter");
                mapper_write(15'hE001, 8'h00);
                check_irq_state(8'd0, 1'b1, 1'b1, 1'b0,
                                                "E001 enables IRQs without clearing the reload request");
                ppu_a12_rise();
                check_irq_state(8'd3, 1'b0, 1'b1, 1'b0,
                                                "reload edge loads the latch and clears the reload request");
                ppu_a12_rise_with_short_repeat();
                check_irq_state(8'd2, 1'b0, 1'b1, 1'b0,
                        "qualified A12 rise decrements once and a short-low repeat is ignored");
                ppu_a12_rise();
                check_irq_state(8'd1, 1'b0, 1'b1, 1'b0,
                                                "counter remains inactive when decrement result is one");
                ppu_a12_rise();
                check_irq_state(8'd0, 1'b0, 1'b1, 1'b1,
                                                "IRQ becomes pending on the edge that decrements to zero");

                mapper_write(15'hE001, 8'h00);
                check_irq_state(8'd0, 1'b0, 1'b1, 1'b1,
                                                "E001 does not acknowledge an already-pending IRQ");
                mapper_write(15'hE000, 8'h00);
                check_irq_state(8'd0, 1'b0, 1'b0, 1'b0,
                                                "E000 disables IRQ generation and clears pending state");

                ppu_a12_rise();
                check_irq_state(8'd3, 1'b0, 1'b0, 1'b0,
                                                "zero counter reloads from the latch while IRQs are disabled");
                ppu_a12_rise();
                check_irq_state(8'd2, 1'b0, 1'b0, 1'b0,
                                                "disabled IRQ counter continues clocking");
                mapper_write(15'hE001, 8'h00);
                check_irq_state(8'd2, 1'b0, 1'b1, 1'b0,
                                                "E001 preserves a nonzero counter");
                ppu_a12_rise();
                check_irq_state(8'd1, 1'b0, 1'b1, 1'b0,
                                                "enabled nonzero counter decrements normally");
                mapper_write(15'hC001, 8'h00);
                check_irq_state(8'd1, 1'b1, 1'b1, 1'b0,
                                                "C001 records reload while the counter is nonzero");
                ppu_a12_rise();
                check_irq_state(8'd3, 1'b0, 1'b1, 1'b0,
                                                "reload overrides decrement and does not falsely assert from old value one");

                mapper_write(15'hE000, 8'h00);
                mapper_write(15'hC000, 8'h00);
                mapper_write(15'hC001, 8'h00);
                mapper_write(15'hE001, 8'h00);
                ppu_a12_rise();
                check_irq_state(8'd0, 1'b0, 1'b1, 1'b1,
                                                "reloading a zero latch asserts when the resulting counter is zero");

                mapper_write(15'hE000, 8'h00);
                mapper_write(15'hC000, 8'h01);
                mapper_write(15'hC001, 8'h00);
                ppu_a12_rise();
                check_irq_state(8'd1, 1'b0, 1'b0, 1'b0,
                                                "disabled reload edge cannot generate an IRQ");
                ppu_a12_rise();
                check_irq_state(8'd0, 1'b0, 1'b0, 1'b0,
                                                "disabled decrement-to-zero edge cannot generate an IRQ");
                ppu_a12_rise();
                check_irq_state(8'd1, 1'b0, 1'b0, 1'b0,
                                                "E000 keeps future zero-counter reloads from generating IRQs");

                // Revision A against B. A $C001 reload to 0 sets the IRQ on both.
                mapper_write(15'hC000, 8'h00);
                mapper_write(15'hC001, 8'h00);
                mapper_write(15'hE001, 8'h00);
                ppu_a12_rise();
                check_irq_state(8'd0, 1'b0, 1'b1, 1'b1, "B: $C001 reload to 0 sets the IRQ");
                check_rev_a(8'd0, 1'b1, "$C001 reload to 0 sets the IRQ");
                // The counter is 0 and reloads from a 0 latch by itself: B sets the
                // IRQ on every clock, A only after a $C001 reload request.
                mapper_write(15'hE000, 8'h00);
                mapper_write(15'hE001, 8'h00);
                ppu_a12_rise();
                check_irq_state(8'd0, 1'b0, 1'b1, 1'b1, "B: a counter at 0 reloading a 0 latch sets the IRQ");
                check_rev_a(8'd0, 1'b0, "a counter at 0 reloading a 0 latch leaves the IRQ clear");
                // A decrement to 0 sets it on both.
                mapper_write(15'hE000, 8'h00);
                mapper_write(15'hC000, 8'h02);
                mapper_write(15'hC001, 8'h00);
                mapper_write(15'hE001, 8'h00);
                ppu_a12_rise();
                check_rev_a(8'd2, 1'b0, "$C001 reload to 2");
                ppu_a12_rise();
                check_rev_a(8'd1, 1'b0, "decrement to 1");
                ppu_a12_rise();
                check_irq_state(8'd0, 1'b0, 1'b1, 1'b1, "B: decrement to 0 sets the IRQ");
                check_rev_a(8'd0, 1'b1, "decrement to 0 sets the IRQ");

                $display("PASS: nes_mapper4 MMC3 banking and IRQ timing checks (revisions A and B)");
        $finish;
    end
endmodule
`default_nettype wire
