// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_gate4_tb;
    logic clk;
    logic rst_n;
    logic [7:0] memory [0:65535];
    wire [7:0] read_data;
    logic [7:0] write_data;
    logic [15:0] address;
    logic write_enable;
    integer index;
    integer program_counter;

    // The HuC6280's zero page ($2000) and stack ($2100) are kept at $0000 and $0100 of
    // this flat memory, so the 6502-style checks of $00xx / $01xx hold.
    wire [15:0] mem_address = (address[15:9] == 7'b0010000) ? {7'd0, address[8:0]} : address;
    assign read_data = memory[mem_address];

    huc_6280_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(1'b1), .i_data(read_data),
        .i_irq1_n(1'b1), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_tiq_n(1'b1),
        .o_addr(address), .o_data(write_data), .o_write(write_enable),
        .o_sync(), .o_hsm()
    );

    always #5 clk = ~clk;
    always @(posedge clk) if (write_enable) memory[mem_address] <= write_data;

    task automatic initialize_memory;
        begin
            rst_n = 1'b0;
            for (index = 0; index < 65536; index = index + 1)
                memory[index] = 8'hEA;
            memory[16'hFFFE] = 8'h00;
            memory[16'hFFFF] = 8'h80;
            program_counter = 16'h8000;
        end
    endtask

    task automatic emit(input [7:0] value);
        begin
            memory[program_counter] = value;
            program_counter = program_counter + 1;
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
        emit(8'hA2); emit(8'h01);
        emit(8'hA9); emit(8'h55);
        emit(8'h85); emit(8'h10); emit(8'h85); emit(8'h11);
        emit(8'h8D); emit(8'h34); emit(8'h12); emit(8'h8D); emit(8'h35); emit(8'h12);
        emit(8'h64); emit(8'h10); emit(8'h74); emit(8'h10);
        emit(8'h9C); emit(8'h34); emit(8'h12); emit(8'h9E); emit(8'h34); emit(8'h12);
        emit(8'hA2); emit(8'h12); emit(8'hDA); emit(8'hA2); emit(8'h34); emit(8'hFA);
        emit(8'h8E); emit(8'h00); emit(8'h02);
        emit(8'hA0); emit(8'h56); emit(8'h5A); emit(8'hA0); emit(8'h78); emit(8'h7A);
        emit(8'h8C); emit(8'h01); emit(8'h02);
        emit(8'hA9); emit(8'h40); emit(8'h1A); emit(8'h3A);
        emit(8'h8D); emit(8'h02); emit(8'h02);
        emit(8'h80); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'h8D); emit(8'h03); emit(8'h02);
        run_cycles(380);
        if ({memory[16'h0010], memory[16'h0011], memory[16'h1234], memory[16'h1235]} !== 32'h00000000)
            $fatal(1, "STZ addressing forms failed");
        if ({memory[16'h0200], memory[16'h0201], memory[16'h0202], memory[16'h0203]} !== 32'h12564040)
            $fatal(1, "stack/INC/DEC/BRA failed");

        initialize_memory();
        memory[16'h0020] = 8'h0F;
        memory[16'h0021] = 8'hF0;
        memory[16'h1234] = 8'h0F;
        emit(8'hA9); emit(8'hF0); emit(8'h04); emit(8'h20);
        emit(8'hF0); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'h14); emit(8'h20);
        emit(8'hD0); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'h0C); emit(8'h34); emit(8'h12);
        emit(8'h1C); emit(8'h34); emit(8'h12);
        emit(8'hA2); emit(8'h01); emit(8'hA9); emit(8'h40);
        emit(8'h89); emit(8'h40); emit(8'hD0); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'h34); emit(8'h20); emit(8'h70); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'h30); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'h3C); emit(8'h33); emit(8'h12); emit(8'hF0); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'hA9); emit(8'h5A); emit(8'h8D); emit(8'h04); emit(8'h02);
        run_cycles(360);
        if (memory[16'h0020] !== 8'h0F || memory[16'h1234] !== 8'h0F || memory[16'h0204] !== 8'h5A)
            $fatal(1, "TSB/TRB/BIT failed");

        initialize_memory();
        memory[16'h0030] = 8'hFF;
        memory[16'h0031] = 8'h00;
        for (index = 0; index < 8; index = index + 1) begin
            emit(8'h07 + (index << 4)); emit(8'h30);
            emit(8'h87 + (index << 4)); emit(8'h31);
        end
        emit(8'hA9); emit(8'h5A);
        for (index = 0; index < 8; index = index + 1) begin
            emit(8'h0F + (index << 4)); emit(8'h30); emit(8'h02);
            emit(8'hA9); emit(8'hEE);
        end
        for (index = 0; index < 8; index = index + 1) begin
            emit(8'h8F + (index << 4)); emit(8'h31); emit(8'h02);
            emit(8'hA9); emit(8'hEE);
        end
        emit(8'h8D); emit(8'h05); emit(8'h02);
        emit(8'hA9); emit(8'h00);
        for (index = 0; index < 8; index = index + 1) begin
            emit(8'h0F + (index << 4)); emit(8'h31); emit(8'h01); emit(8'h1A);
            emit(8'h8F + (index << 4)); emit(8'h30); emit(8'h01); emit(8'h1A);
        end
        emit(8'h8D); emit(8'h06); emit(8'h02);
        run_cycles(900);
        if (memory[16'h0030] !== 8'h00 || memory[16'h0031] !== 8'hFF ||
            memory[16'h0205] !== 8'h5A || memory[16'h0206] !== 8'h10)
            $fatal(1, "RMB/SMB/BBR/BBS failed");

        initialize_memory();
        memory[16'h12FF] = 8'h80;
        memory[16'h1300] = 8'h80;
        memory[16'h1200] = 8'h90;
        memory[16'h1402] = 8'hA0;
        memory[16'h1403] = 8'h80;
        emit(8'hF8); emit(8'h18); emit(8'hA9); emit(8'h50); emit(8'h69); emit(8'h50);
        emit(8'h70); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'hB0); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'hF0); emit(8'h02); emit(8'hA9); emit(8'hEE);
        emit(8'h6C); emit(8'hFF); emit(8'h12);
        memory[16'h8080] = 8'hA2; memory[16'h8081] = 8'h02;
        memory[16'h8082] = 8'h7C; memory[16'h8083] = 8'h00; memory[16'h8084] = 8'h14;
        memory[16'h80A0] = 8'hA9; memory[16'h80A1] = 8'h5A;
        memory[16'h80A2] = 8'h8D; memory[16'h80A3] = 8'h07; memory[16'h80A4] = 8'h02;
        run_cycles(320);
        if (memory[16'h0207] !== 8'h5A)
            $fatal(1, "CMOS decimal flags or indirect JMP behavior failed");

        $display("[PASS] huc_6280_gate4_tb");
        $finish;
    end
endmodule : huc_6280_gate4_tb
`default_nettype wire