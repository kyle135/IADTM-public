// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module mos_6502_integration_tb;
    localparam int A = 16;
    localparam int D = 8;
    localparam int MAX_CYCLES = 128;

    reg clk;
    reg rst_n;
    reg m2;
    reg irq_n;
    reg nmi_n;

    wire [D-1:0] dat_i;
    wire [D-1:0] dat_o;
    wire [A-1:0] adr_o;
    wire rd_wr_n_o;

    reg [7:0] mem [0:65535];
    integer i;
    integer cycle_count;
    integer fails;
    integer milestone;
    integer done;
    integer saw_target_write;

    mos_6502 #(.A(A), .D(D)) dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_phi1(1'b0),
        .i_m2_ext(m2),
        .i_irq_n(irq_n),
        .i_nmi_n(nmi_n),
        .i_ready_n(1'b1),
        .i_so_n(1'b1),
        .i_dat(dat_i),
        .o_dat(dat_o),
        .o_adr(adr_o),
        .o_rd_wr_n(rd_wr_n_o),
        .o_sync(),
        .o_phi2_stopped()
    );

    assign dat_i = mem[adr_o];

    always @(posedge clk) begin
        if (!rd_wr_n_o) begin
            if (adr_o == 16'h00FF && dat_o == 8'h42)
                saw_target_write = 1;
            mem[adr_o] <= dat_o;
        end
    end

    always #5 clk = ~clk;

    task automatic check_milestones;
        begin
            case (milestone)
                0: if (adr_o == 16'h8000) milestone = 1; // LDA opcode
                1: if (adr_o == 16'h8001) milestone = 2; // immediate operand
                2: if (adr_o == 16'h8002) milestone = 3; // STA opcode
                3: if (adr_o == 16'h8003) milestone = 4; // STA low byte
                4: if (adr_o == 16'h8004) milestone = 5; // STA high byte
                default: begin end
            endcase
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        m2 = 1'b1;
        irq_n = 1'b1;
        nmi_n = 1'b1;

        cycle_count = 0;
        fails = 0;
        milestone = 0;
        done = 0;
        saw_target_write = 0;

        for (i = 0; i < 65536; i = i + 1)
            mem[i] = 8'hEA;

        // Program selected by the reset vector:
        //   LDA #$42
        //   STA $00FF
        mem[16'hFFFC] = 8'h00;
        mem[16'hFFFD] = 8'h80;
        mem[16'h8000] = 8'hA9;
        mem[16'h8001] = 8'h42;
        mem[16'h8002] = 8'h8D;
        mem[16'h8003] = 8'hFF;
        mem[16'h8004] = 8'h00;

        #20;
        rst_n = 1'b1;

        // $finish need not stop this block at once (Verilator runs on), so the
        // loop also ends on done and the timeout report is skipped once it is set.
        while ((cycle_count < MAX_CYCLES) && !done) begin
            @(posedge clk);
            cycle_count = cycle_count + 1;
            #1;

            check_milestones();

            if (saw_target_write) begin
                if (milestone < 5) begin
                    fails = fails + 1;
                    $display("FAIL: write occurred before full address-flow milestones (milestone=%0d)", milestone);
                end

                if (mem[16'h00FF] !== 8'h42) begin
                    fails = fails + 1;
                    $display("FAIL: mem[00FF] expected 42, got %02h", mem[16'h00FF]);
                end

                if (fails == 0)
                    $display("[PASS] mos_6502_integration_tb");
                else
                    $display("[FAIL] mos_6502_integration_tb: %0d failures", fails);

                done = 1;
                $finish(fails == 0 ? 0 : 1);
            end
        end

        if (!done) begin
            fails = fails + 1;
            $display("FAIL: timeout after %0d cycles (milestone=%0d, adr=%04h a=%02h)",
                     MAX_CYCLES, milestone, adr_o, dut.w_reg_a_q);
            $display("[FAIL] mos_6502_integration_tb: %0d failures", fails);
            done = 1;
            $finish(1);
        end
    end

    // Independent watchdog so simulation cannot hang silently if clock edges stall.
    initial begin
        #100000;
        if (!done) begin
            $display("FAIL: watchdog timeout (no completion), cycle_count=%0d milestone=%0d adr=%04h", cycle_count, milestone, adr_o);
            $finish(1);
        end
    end
endmodule

`default_nettype wire
