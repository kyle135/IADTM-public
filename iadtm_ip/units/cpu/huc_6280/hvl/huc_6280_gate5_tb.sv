// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_gate5_tb;
    logic clk;
    logic rst_n;
    logic [7:0] memory [0:65535];
    wire [7:0] read_data;
    logic [7:0] write_data;
    logic [15:0] address;
    logic write_enable;
    logic hsm;
    logic high_speed_seen;
    integer index;

    // The HuC6280's zero page ($2000) and stack ($2100) are kept at $0000 and $0100 of
    // this flat memory, so the 6502-style checks of $00xx / $01xx hold.
    wire [15:0] mem_address = (address[15:9] == 7'b0010000) ? {7'd0, address[8:0]} : address;
    assign read_data = memory[mem_address];

    huc_6280_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(1'b1), .i_data(read_data),
        .i_irq1_n(1'b1), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_tiq_n(1'b1),
        .o_addr(address), .o_data(write_data), .o_write(write_enable),
        .o_sync(), .o_hsm(hsm)
    );

    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (write_enable)
            memory[mem_address] <= write_data;
        if (hsm)
            high_speed_seen <= 1'b1;
    end

    task automatic initialize_memory;
        begin
            rst_n = 1'b0;
            high_speed_seen = 1'b0;
            for (index = 0; index < 65536; index = index + 1)
                memory[index] = 8'hEA;
            memory[16'hFFFE] = 8'h00;
            memory[16'hFFFF] = 8'h80;
        end
    endtask

    task automatic run_cycles(input integer cycles);
        begin
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (cycles) @(posedge clk);
            #1;
        end
    endtask

    initial begin
        clk = 1'b0;

        initialize_memory();
        memory[16'h0010] = 8'h05;
        memory[16'h8000] = 8'hA2; memory[16'h8001] = 8'h10;
        memory[16'h8002] = 8'hA9; memory[16'h8003] = 8'hAA;
        memory[16'h8004] = 8'h18;
        memory[16'h8005] = 8'hF4;
        memory[16'h8006] = 8'h69; memory[16'h8007] = 8'h03;
        memory[16'h8008] = 8'h8D; memory[16'h8009] = 8'h00; memory[16'h800A] = 8'h02;
        memory[16'h800B] = 8'hA5; memory[16'h800C] = 8'h10;
        memory[16'h800D] = 8'h8D; memory[16'h800E] = 8'h01; memory[16'h800F] = 8'h02;
        memory[16'h8010] = 8'hA9; memory[16'h8011] = 8'h10;
        memory[16'h8012] = 8'hF4; memory[16'h8013] = 8'hEA;
        memory[16'h8014] = 8'h18; memory[16'h8015] = 8'h69; memory[16'h8016] = 8'h01;
        memory[16'h8017] = 8'h8D; memory[16'h8018] = 8'h02; memory[16'h8019] = 8'h02;
        run_cycles(190);
        if (memory[16'h0200] !== 8'hAA || memory[16'h0201] !== 8'h08 ||
            memory[16'h0202] !== 8'h11 || memory[16'h0010] !== 8'h08)
            $fatal(1, "SET consumption failed");

        initialize_memory();
        memory[16'h8000] = 8'hA9; memory[16'h8001] = 8'h11;
        memory[16'h8002] = 8'hA2; memory[16'h8003] = 8'h22;
        memory[16'h8004] = 8'hA0; memory[16'h8005] = 8'h33;
        memory[16'h8006] = 8'h22;
        memory[16'h8007] = 8'h8D; memory[16'h8008] = 8'h00; memory[16'h8009] = 8'h02;
        memory[16'h800A] = 8'h8E; memory[16'h800B] = 8'h01; memory[16'h800C] = 8'h02;
        memory[16'h800D] = 8'h42;
        memory[16'h800E] = 8'h8D; memory[16'h800F] = 8'h02; memory[16'h8010] = 8'h02;
        memory[16'h8011] = 8'h8C; memory[16'h8012] = 8'h03; memory[16'h8013] = 8'h02;
        memory[16'h8014] = 8'h02;
        memory[16'h8015] = 8'h8E; memory[16'h8016] = 8'h04; memory[16'h8017] = 8'h02;
        memory[16'h8018] = 8'h8C; memory[16'h8019] = 8'h05; memory[16'h801A] = 8'h02;
        memory[16'h801B] = 8'h62;
        memory[16'h801C] = 8'h8D; memory[16'h801D] = 8'h06; memory[16'h801E] = 8'h02;
        memory[16'h801F] = 8'h82;
        memory[16'h8020] = 8'h8E; memory[16'h8021] = 8'h07; memory[16'h8022] = 8'h02;
        memory[16'h8023] = 8'hC2;
        memory[16'h8024] = 8'h8C; memory[16'h8025] = 8'h08; memory[16'h8026] = 8'h02;
        memory[16'h8027] = 8'hD4;
        memory[16'h8028] = 8'hEA;
        memory[16'h8029] = 8'h54;
        memory[16'h802A] = 8'h03; memory[16'h802B] = 8'h41;
        memory[16'h802C] = 8'h13; memory[16'h802D] = 8'h42;
        memory[16'h802E] = 8'h23; memory[16'h802F] = 8'h43;
        memory[16'h8030] = 8'h44; memory[16'h8031] = 8'h07;
        memory[16'h8032] = 8'hA9; memory[16'h8033] = 8'h55;
        memory[16'h8034] = 8'h8D; memory[16'h8035] = 8'h09; memory[16'h8036] = 8'h02;
        memory[16'h8037] = 8'h80; memory[16'h8038] = 8'h06;
        memory[16'h8039] = 8'hA9; memory[16'h803A] = 8'h77;
        memory[16'h803B] = 8'h8D; memory[16'h803C] = 8'h0A; memory[16'h803D] = 8'h02;
        memory[16'h803E] = 8'h60;
        run_cycles(400);
        if ({memory[16'h0200], memory[16'h0201], memory[16'h0202], memory[16'h0203],
             memory[16'h0204], memory[16'h0205]} !== 48'h221133222211)
            $fatal(1, "swap instructions failed");
        if ({memory[16'h0206], memory[16'h0207], memory[16'h0208]} !== 24'h000000)
            $fatal(1, "clear instructions failed");
        if (!high_speed_seen || hsm)
            $fatal(1, "CSH/CSL failed: seen=%b final=%b", high_speed_seen, hsm);
        if (memory[16'h0000] !== 8'h41 || memory[16'h0002] !== 8'h42 || memory[16'h0003] !== 8'h43)
            $fatal(1, "ST0/ST1/ST2 failed");
        if (memory[16'h0209] !== 8'h55 || memory[16'h020A] !== 8'h77)
            $fatal(1, "BSR/RTS failed");

        initialize_memory();
        memory[16'h0010] = 8'hC0;
        memory[16'h1234] = 8'hC0;
        memory[16'h8000] = 8'hA2; memory[16'h8001] = 8'h01;
        memory[16'h8002] = 8'h83; memory[16'h8003] = 8'h80; memory[16'h8004] = 8'h10;
        memory[16'h8005] = 8'h30; memory[16'h8006] = 8'h02;
        memory[16'h8007] = 8'hA9; memory[16'h8008] = 8'hEE;
        memory[16'h8009] = 8'hA3; memory[16'h800A] = 8'h01; memory[16'h800B] = 8'h0F;
        memory[16'h800C] = 8'hF0; memory[16'h800D] = 8'h02;
        memory[16'h800E] = 8'hA9; memory[16'h800F] = 8'hEE;
        memory[16'h8010] = 8'h93; memory[16'h8011] = 8'h40; memory[16'h8012] = 8'h34; memory[16'h8013] = 8'h12;
        memory[16'h8014] = 8'h70; memory[16'h8015] = 8'h02;
        memory[16'h8016] = 8'hA9; memory[16'h8017] = 8'hEE;
        memory[16'h8018] = 8'hB3; memory[16'h8019] = 8'h01; memory[16'h801A] = 8'h33; memory[16'h801B] = 8'h12;
        memory[16'h801C] = 8'hF0; memory[16'h801D] = 8'h02;
        memory[16'h801E] = 8'hA9; memory[16'h801F] = 8'hEE;
        memory[16'h8020] = 8'hA9; memory[16'h8021] = 8'h5A;
        memory[16'h8022] = 8'h8D; memory[16'h8023] = 8'h0B; memory[16'h8024] = 8'h02;
        run_cycles(260);
        if (memory[16'h020B] !== 8'h5A || memory[16'h0010] !== 8'hC0 || memory[16'h1234] !== 8'hC0)
            $fatal(1, "TST addressing/flags failed");

        $display("[PASS] huc_6280_gate5_tb");
        $finish;
    end
endmodule : huc_6280_gate5_tb
`default_nettype wire