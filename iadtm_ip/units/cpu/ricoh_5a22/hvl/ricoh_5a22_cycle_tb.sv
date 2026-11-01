`timescale 1ns/1ps
`default_nettype none

module ricoh_5a22_cycle_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic rdy = 1'b1;
    logic nmi_n = 1'b1;
    logic [7:0] data_in;
    wire [7:0] data_out;
    wire [23:0] address;
    wire rwb;
    wire vda;
    wire vpa;
    wire vpb;
    wire mlb;
    wire mx;
    wire emulation;

    logic [7:0] memory [0:65535];
    int cycle = 0;
    int dp_zero_fetch = -1;
    int dp_zero_read = -1;
    int dp_zero_x_fetch = -1;
    int dp_zero_x_read = -1;
    int dp_offset_fetch = -1;
    int dp_offset_read = -1;
    int dp_offset_x_fetch = -1;
    int dp_offset_x_read = -1;
    int bne_not_fetch = -1;
    int bne_not_next_fetch = -1;
    int bne_taken_fetch = -1;
    int bne_taken_target_fetch = -1;
    int bne_cross_fetch = -1;
    int bne_cross_target_fetch = -1;
    int nmi_vector_low = -1;
    int nmi_vector_high = -1;
    int rmw_read_cycle = -1;
    int rmw_write_cycle = -1;
    int branch_rdy_stalls = 0;
    logic [23:0] branch_rdy_address;
    logic [7:0] dp_zero_value = 8'h00;
    logic [7:0] dp_offset_value = 8'h00;
    logic [7:0] dp_zero_x_value = 8'h00;
    logic [7:0] dp_offset_x_value = 8'h00;

    always #5 clk = ~clk;
    assign data_in = memory[address[15:0]];

    rico_5a22 dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_be(1'b1),
        .i_rdy(rdy),
        .i_irq_n(1'b1),
        .i_nmi_n(nmi_n),
        .i_abort_n(1'b1),
        .i_dat(data_in),
        .o_dat(data_out),
        .o_adr(address),
        .o_rd_wr_n(rwb),
        .o_vda(vda),
        .o_vpa(vpa),
        .o_vp_n(vpb),
        .o_ml_n(mlb),
        .o_mx(mx),
        .o_e(emulation)
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            cycle = 0;
        end else begin
            if (dut.u_core.r_state == 5'd3 && address == 24'h00800A && (!vda || !vpa || !rwb))
                $fatal(1, "opcode fetch must assert VDA and VPA");
            if (dut.u_core.r_state == 5'd4 && address == 24'h00800B && (vda || !vpa || !rwb))
                $fatal(1, "direct-page operand fetch must assert VPA only");
            if (dut.u_core.r_state == 5'd9
                && (address == 24'h000010 || address == 24'h000011) && (!vda || vpa || !rwb))
                $fatal(1, "direct-page data read must assert VDA only");
            if (!vpb && address != 24'h00FFFC && address != 24'h00FFFD) begin
                if (!vda || vpa || !rwb)
                    $fatal(1, "interrupt vector read must assert VDA only");
                if (address == 24'h00FFEA)
                    nmi_vector_low = cycle;
                else if (address == 24'h00FFEB)
                    nmi_vector_high = cycle;
                else
                    $fatal(1, "unexpected VPB vector address %06h", address);
            end
            if (nmi_vector_high >= 0 && vda && address == 24'h000010 && rwb) begin
                if (mlb)
                    $fatal(1, "RMW data read must assert MLB");
                rmw_read_cycle = cycle;
            end
            if (nmi_vector_high >= 0 && vda && address == 24'h000010 && !rwb) begin
                if (mlb)
                    $fatal(1, "RMW data write must assert MLB");
                rmw_write_cycle = cycle;
            end
            if (bne_cross_fetch >= 0 && cycle == bne_cross_fetch + 1
                && (address != 24'h0080F3 || vda || !vpa || !rwb))
                $fatal(1, "branch displacement fetch must assert VPA only");
            if (bne_cross_fetch >= 0 && cycle == bne_cross_fetch + 2 && (vda || vpa))
                $fatal(1, "branch page-cross penalty cycle must have invalid VDA/VPA");
            if (dp_offset_fetch >= 0 && cycle == dp_offset_fetch + 2 && (vda || vpa))
                $fatal(1, "D misalignment penalty cycle must have invalid VDA/VPA");
            if (vpa && vda && rwb && address == 24'h00800A)
                dp_zero_fetch = cycle;
            if (vda && !vpa && rwb && address == 24'h000010) begin
                if (dp_zero_x_fetch >= 0 && dp_zero_x_read < 0) begin
                    dp_zero_x_read = cycle;
                    dp_zero_x_value = data_in;
                end else if (dp_zero_read < 0) begin
                    dp_zero_read = cycle;
                    dp_zero_value = data_in;
                end
            end
            if (vpa && vda && rwb && address == 24'h008016)
                dp_offset_fetch = cycle;
            if (vda && !vpa && rwb && address == 24'h000011) begin
                if (dp_offset_x_fetch >= 0 && dp_offset_x_read < 0) begin
                    dp_offset_x_read = cycle;
                    dp_offset_x_value = data_in;
                end else if (dp_offset_read < 0) begin
                    dp_offset_read = cycle;
                    dp_offset_value = data_in;
                end
            end
            if (vpa && vda && rwb && address == 24'h00800C)
                dp_zero_x_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h008018)
                dp_offset_x_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h00801C)
                bne_not_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h00801E)
                bne_not_next_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h008020)
                bne_taken_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h008024)
                bne_taken_target_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h0080F2)
                bne_cross_fetch = cycle;
            if (vpa && vda && rwb && address == 24'h008100)
                bne_cross_target_fetch = cycle;
            cycle = cycle + 1;
        end
    end

    always @(posedge clk) begin
        if (rst_n && vda && !rwb)
            memory[address[15:0]] <= data_out;
    end

    initial begin
        foreach (memory[index]) memory[index] = 8'hEA;
        memory[16'hFFFC] = 8'h00;
        memory[16'hFFFD] = 8'h80;
        memory[16'hFFEA] = 8'h00;
        memory[16'hFFEB] = 8'h90;
        memory[16'h0010] = 8'hA1;
        memory[16'h0011] = 8'hB2;

        memory[16'h8000] = 8'h18; // CLC
        memory[16'h8001] = 8'hFB; // XCE: enter native mode
        memory[16'h8002] = 8'hC2; // REP #$20: 16-bit accumulator
        memory[16'h8003] = 8'h20;
        memory[16'h8004] = 8'hA9; // LDA #$0000; TCD: D = 0
        memory[16'h8005] = 8'h00;
        memory[16'h8006] = 8'h00;
        memory[16'h8007] = 8'h5B;
        memory[16'h8008] = 8'hE2; // SEP #$20: 8-bit accumulator
        memory[16'h8009] = 8'h20;
        memory[16'h800A] = 8'hA5; // LDA $10 with D = 0
        memory[16'h800B] = 8'h10;
        memory[16'h800C] = 8'hB5; // LDA $10,X with D = 0
        memory[16'h800D] = 8'h10;
        memory[16'h800E] = 8'hC2; // REP #$20; LDA #$0001; TCD: D = 1
        memory[16'h800F] = 8'h20;
        memory[16'h8010] = 8'hA9;
        memory[16'h8011] = 8'h01;
        memory[16'h8012] = 8'h00;
        memory[16'h8013] = 8'h5B;
        memory[16'h8014] = 8'hE2; // SEP #$20
        memory[16'h8015] = 8'h20;
        memory[16'h8016] = 8'hA5; // LDA $10 with D = 1
        memory[16'h8017] = 8'h10;
        memory[16'h8018] = 8'hB5; // LDA $10,X with D = 1
        memory[16'h8019] = 8'h10;
        memory[16'h801A] = 8'hA9; // LDA #$00 makes Z=1
        memory[16'h801B] = 8'h00;
        memory[16'h801C] = 8'hD0; // BNE not taken: two cycles
        memory[16'h801D] = 8'h02;
        memory[16'h801E] = 8'hA9; // LDA #$01 makes Z=0
        memory[16'h801F] = 8'h01;
        memory[16'h8020] = 8'hD0; // BNE taken within the same page
        memory[16'h8021] = 8'h02;
        memory[16'h8022] = 8'hEA; // skipped
        memory[16'h8023] = 8'hEA; // skipped
        memory[16'h8024] = 8'h4C; // JMP $80F0
        memory[16'h8025] = 8'hF0;
        memory[16'h8026] = 8'h80;
        memory[16'h80F0] = 8'hA9; // LDA #$01 makes Z=0
        memory[16'h80F1] = 8'h01;
        memory[16'h80F2] = 8'hD0; // BNE across a page to $8100
        memory[16'h80F3] = 8'h0C;
        memory[16'h8100] = 8'hEA; // NOP at branch target; allow NMI sampling
        memory[16'h8101] = 8'hDB; // STP after the NMI boundary
        memory[16'h9000] = 8'h0E; // ASL $0010: check MLB on RMW read/write
        memory[16'h9001] = 8'h10;
        memory[16'h9002] = 8'h00;
        memory[16'h9003] = 8'hDB; // STP after the RMW test

        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        wait (dp_zero_read >= 0 && dp_zero_x_read >= 0
           && dp_offset_read >= 0 && dp_offset_x_read >= 0
           && bne_not_next_fetch >= 0 && bne_taken_target_fetch >= 0
           && bne_cross_target_fetch >= 0);
          @(negedge clk);
          nmi_n = 1'b0;
          @(negedge clk);
          nmi_n = 1'b1;
          wait (nmi_vector_low >= 0 && nmi_vector_high >= 0);
        wait (rmw_read_cycle >= 0 && rmw_write_cycle >= 0);
        #1;

        if (dp_zero_read - dp_zero_fetch != 2)
            $fatal(1, "D=0 direct-page LDA used %0d cycles, expected 3",
                   dp_zero_read - dp_zero_fetch + 1);
        if (dp_zero_x_read - dp_zero_x_fetch != 3)
            $fatal(1, "D=0 direct-page indexed LDA used %0d cycles, expected 4",
                   dp_zero_x_read - dp_zero_x_fetch + 1);
        if (dp_offset_read - dp_offset_fetch != 3)
            $fatal(1, "D low byte nonzero direct-page LDA used %0d cycles, expected 4",
                   dp_offset_read - dp_offset_fetch + 1);
        if (dp_offset_x_read - dp_offset_x_fetch != 4)
            $fatal(1, "D low byte nonzero direct-page indexed LDA used %0d cycles, expected 5",
                   dp_offset_x_read - dp_offset_x_fetch + 1);
        if (bne_not_next_fetch - bne_not_fetch != 2)
            $fatal(1, "not-taken BNE used %0d cycles, expected 2",
                   bne_not_next_fetch - bne_not_fetch);
        if (bne_taken_target_fetch - bne_taken_fetch != 3)
            $fatal(1, "taken same-page BNE used %0d cycles, expected 3",
                   bne_taken_target_fetch - bne_taken_fetch);
        if (bne_cross_target_fetch - bne_cross_fetch != 6)
            $fatal(1, "page-cross BNE used %0d cycles, expected 6 including RDY waits",
                   bne_cross_target_fetch - bne_cross_fetch);
        if (branch_rdy_stalls != 2)
            $fatal(1, "branch penalty observed %0d RDY wait cycles, expected 2",
                   branch_rdy_stalls);
        if (nmi_vector_high - nmi_vector_low != 1)
            $fatal(1, "native NMI vector reads were not consecutive cycles");
        if (rmw_write_cycle - rmw_read_cycle != 2)
            $fatal(1, "RMW MLB phases were separated by %0d cycles, expected 2",
                   rmw_write_cycle - rmw_read_cycle);
        if (memory[16'h0010] != 8'h42)
            $fatal(1, "ASL RMW stored %02h, expected 42", memory[16'h0010]);
        if (dp_zero_value != 8'hA1 || dp_zero_x_value != 8'hA1
            || dp_offset_value != 8'hB2 || dp_offset_x_value != 8'hB2)
            $fatal(1, "direct-page reads returned %02h/%02h and %02h/%02h",
                   dp_zero_value, dp_zero_x_value, dp_offset_value, dp_offset_x_value);

        $display("[ricoh_5a22_cycle_tb] RESULT: PASS (dp, branch, RDY, NMI VPB, RMW MLB)");
        $finish;
    end

    initial begin
        wait (rst_n && dut.u_core.r_state == 5'd23);
        @(negedge clk);
        branch_rdy_address = address;
        rdy = 1'b0;
        repeat (2) begin
            @(posedge clk);
            if (dut.u_core.r_state != 5'd23 || address != branch_rdy_address || vda || vpa)
                $fatal(1, "RDY wait failed to hold the branch penalty bus/state");
            branch_rdy_stalls = branch_rdy_stalls + 1;
        end
        @(negedge clk);
        rdy = 1'b1;
    end

    initial begin
        #100000;
        $fatal(1, "timeout waiting for direct-page accesses");
    end
endmodule

`default_nettype wire