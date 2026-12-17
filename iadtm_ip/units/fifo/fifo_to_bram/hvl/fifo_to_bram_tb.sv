// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
module fifo_to_bram_tb;

    localparam integer A = 8;
    localparam integer D = 8;
    localparam integer N = 4;
    localparam integer B = D / 8;

    reg              clk;
    reg              rst_n;
    reg              arm;
    reg  [D-1:0]     fifo_rdata;
    reg              fifo_empty;
    reg  [D-1:0]     bram_rdata;

    wire             done;
    wire             fifo_rena;
    wire [A-1:0]     bram_addr;
    wire [D-1:0]     bram_wdata;
    wire             bram_ena;
    wire [B-1:0]     bram_wena;

    integer pass_count;
    integer fail_count;
    integer i;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    fifo_to_bram #(.A(A),.D(D),.N(N)) u_dut (
        .clk        (clk       ),
        .rst_n       (rst_n      ),
        .arm        (arm       ),
        .done       (done      ),
        .fifo_rena  (fifo_rena ),
        .fifo_rdata (fifo_rdata),
        .fifo_empty (fifo_empty),
        .bram_addr  (bram_addr ),
        .bram_wdata (bram_wdata),
        .bram_rdata (bram_rdata),
        .bram_ena   (bram_ena  ),
        .bram_wena  (bram_wena )
    );

    task check_eq;
        input [127:0] lbl;
        input [31:0]  got;
        input [31:0]  exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=%0d exp=%0d", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : %0d", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_bit;
        input [127:0] lbl;
        input         got;
        input         exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=%b exp=%b", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : %b", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // Simulated FIFO: produces 4 bytes 0x11, 0x22, 0x33, 0x44
    reg [D-1:0] fifo_mem [0:3];
    reg [2:0]   fifo_rd_ptr;

    initial begin
        fifo_mem[0] = 8'h11;
        fifo_mem[1] = 8'h22;
        fifo_mem[2] = 8'h33;
        fifo_mem[3] = 8'h44;
    end

    // Track writes from DUT
    reg [D-1:0] bram_shadow [0:255];
    integer     bram_wr_count;

    initial begin
        pass_count   = 0;
        fail_count   = 0;
        arm          = 1'b0;
        fifo_rdata   = {D{1'b0}};
        fifo_empty   = 1'b1;
        bram_rdata   = {D{1'b0}};
        rst_n         = 1'b0;
        bram_wr_count = 0;
        for (i = 0; i < 256; i = i + 1) bram_shadow[i] = {D{1'b0}};

        // T1 - Reset
        @(negedge clk); rst_n = 1'b0;
        repeat (4) @(posedge clk); #1;
        check_bit("T1_done_reset",   done, 1'b0);
        check_bit("T1_rena_reset",   fifo_rena, 1'b0);
        check_bit("T1_bram_ena_rst", bram_ena,  1'b0);

        // Release reset
        @(negedge clk); rst_n = 1'b1;
        repeat (2) @(posedge clk); #1;

        // T2 - Unarmed: no activity even with data
        fifo_empty = 1'b0;
        fifo_rdata = 8'hAA;
        @(posedge clk); #1;
        check_bit("T2_rena_unarmed", fifo_rena, 1'b0);
        check_bit("T2_done_unarmed", done,       1'b0);

        // T3 - Armed: transfer N=4 bytes
        arm        = 1'b1;
        fifo_empty = 1'b0;
        fifo_rd_ptr = 0;
        // Model FIFO data
        fifo_rdata = fifo_mem[0];
        for (i = 0; i < N; i = i + 1) begin
            @(posedge clk);
            // Capture write this cycle
            if (bram_ena) begin
                bram_shadow[bram_addr] = bram_wdata;
                bram_wr_count = bram_wr_count + 1;
            end
            #1;
            // Present next FIFO word
            if (i + 1 < N)
                fifo_rdata = fifo_mem[i+1];
            else
                fifo_empty = 1'b1;
        end
        // Let done propagate
        repeat (2) @(posedge clk); #1;
        check_bit("T3_done_raised",     done,         1'b1);
        check_eq ("T3_wr_count",        bram_wr_count, N);
        check_eq ("T3_bram_data_0",     bram_shadow[0], 8'h11);
        check_eq ("T3_bram_data_1",     bram_shadow[1], 8'h22);
        check_eq ("T3_bram_data_2",     bram_shadow[2], 8'h33);
        check_eq ("T3_bram_data_3",     bram_shadow[3], 8'h44);

        // T4 - Disarm resets done and address
        @(negedge clk); arm = 1'b0;
        @(posedge clk); #1;
        check_bit("T4_done_cleared",    done,     1'b0);
        check_eq ("T4_addr_reset",      bram_addr, {A{1'b0}});

        // T5 - FIFO empty: no transfer even when armed
        @(negedge clk);
        arm        = 1'b1;
        fifo_empty = 1'b1;
        @(posedge clk); #1;
        check_bit("T5_rena_when_empty", fifo_rena, 1'b0);
        check_bit("T5_done_stays_low",  done,       1'b0);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule
