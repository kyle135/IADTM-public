// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_gate8_tb;
    logic clk;
    logic rst_n;
    logic rdy;
    logic irq1_n;
    logic irq2_n;
    logic nmi_n;
    logic tiq_n;
    logic [7:0] memory [0:65535];
    wire [7:0] read_data;
    logic [7:0] write_data;
    logic [15:0] address;
    logic write_enable;
    logic sync;
    integer index;
    integer scenario;
    integer interrupt_order;
    logic interrupt_armed;

    // The HuC6280's zero page ($2000) and stack ($2100) are kept at $0000 and $0100 of
    // this flat memory, so the 6502-style checks of $00xx / $01xx hold.
    wire [15:0] mem_address = (address[15:9] == 7'b0010000) ? {7'd0, address[8:0]} : address;
    assign read_data = memory[mem_address];

    huc_6280_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(rdy), .i_data(read_data),
        .i_irq1_n(irq1_n), .i_irq2_n(irq2_n), .i_nmi_n(nmi_n), .i_tiq_n(tiq_n),
        .o_addr(address), .o_data(write_data), .o_write(write_enable),
        .o_sync(sync), .o_hsm()
    );

    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (write_enable)
            memory[mem_address] <= write_data;

        case (scenario)
            1: begin
                if (sync && address == 16'h8001 && !interrupt_armed) begin
                    irq1_n <= 1'b0;
                    interrupt_armed <= 1'b1;
                end
                if (write_enable && address == 16'h0200)
                    irq1_n <= 1'b1;
            end
            2: begin
                if (sync && address == 16'h8001 && !interrupt_armed) begin
                    nmi_n <= 1'b0;
                    tiq_n <= 1'b0;
                    irq1_n <= 1'b0;
                    irq2_n <= 1'b0;
                    interrupt_armed <= 1'b1;
                end
                if (write_enable && address >= 16'h0210 && address <= 16'h0213) begin
                    if (address != 16'h0210 + interrupt_order)
                        $fatal(1, "interrupt priority failed at order %0d", interrupt_order);
                    interrupt_order <= interrupt_order + 1;
                    case (address)
                        16'h0210: nmi_n <= 1'b1;
                        16'h0211: tiq_n <= 1'b1;
                        16'h0212: irq1_n <= 1'b1;
                        16'h0213: irq2_n <= 1'b1;
                        default: begin end
                    endcase
                end
            end
            3: begin
                if (sync && address == 16'h8006 && !interrupt_armed) begin
                    irq1_n <= 1'b0;
                    interrupt_armed <= 1'b1;
                end
                if (write_enable && address == 16'h0222)
                    irq1_n <= 1'b1;
            end
            4: begin
                if (write_enable && address == 16'h3000 && !interrupt_armed) begin
                    irq1_n <= 1'b0;
                    interrupt_armed <= 1'b1;
                end
                if (write_enable && address == 16'h0230)
                    irq1_n <= 1'b1;
            end
            default: begin end
        endcase
    end

    task automatic initialize_memory(input integer selected_scenario);
        begin
            rst_n = 1'b0;
            rdy = 1'b1;
            irq1_n = 1'b1;
            irq2_n = 1'b1;
            nmi_n = 1'b1;
            tiq_n = 1'b1;
            scenario = selected_scenario;
            interrupt_order = 0;
            interrupt_armed = 1'b0;
            for (index = 0; index < 65536; index = index + 1)
                memory[index] = 8'hEA;
            memory[16'hFFFE] = 8'h00;
            memory[16'hFFFF] = 8'h80;
        end
    endtask

    task automatic set_vector(input [15:0] vector_address, input [15:0] target);
        begin
            memory[vector_address] = target[7:0];
            memory[vector_address + 1] = target[15:8];
        end
    endtask

    task automatic load_handler(input [15:0] handler, input [15:0] marker, input [7:0] value);
        begin
            memory[handler] = 8'hA9; memory[handler + 1] = value;
            memory[handler + 2] = 8'h8D;
            memory[handler + 3] = marker[7:0]; memory[handler + 4] = marker[15:8];
            memory[handler + 5] = 8'h40;
        end
    endtask

    task automatic start_and_run(input integer cycles);
        begin
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (cycles) @(posedge clk);
            #1;
        end
    endtask

    initial begin
        clk = 1'b0;

        initialize_memory(1);
        set_vector(16'hFFF8, 16'h9000);
        memory[16'h8000] = 8'h58;
        memory[16'h8001] = 8'hEA;
        memory[16'h8002] = 8'hA9; memory[16'h8003] = 8'h55;
        memory[16'h8004] = 8'h8D; memory[16'h8005] = 8'h01; memory[16'h8006] = 8'h02;
        load_handler(16'h9000, 16'h0200, 8'h11);
        start_and_run(220);
        if (memory[16'h0200] !== 8'h11 || memory[16'h0201] !== 8'h55)
            $fatal(1, "IRQ1 vector or RTI failed");
        if (memory[16'h01FD] !== 8'h80 || memory[16'h01FC] !== 8'h02 ||
            memory[16'h01FB][4] !== 1'b0)
            $fatal(1, "IRQ1 stack frame failed");

        initialize_memory(2);
        set_vector(16'hFFFC, 16'h9000);
        set_vector(16'hFFFA, 16'h9100);
        set_vector(16'hFFF8, 16'h9200);
        set_vector(16'hFFF6, 16'h9300);
        memory[16'h8000] = 8'h58;
        memory[16'h8001] = 8'hEA;
        load_handler(16'h9000, 16'h0210, 8'h10);
        load_handler(16'h9100, 16'h0211, 8'h20);
        memory[16'h9105] = 8'h8D; memory[16'h9106] = 8'h03; memory[16'h9107] = 8'h14;
        memory[16'h9108] = 8'h40;
        load_handler(16'h9200, 16'h0212, 8'h30);
        load_handler(16'h9300, 16'h0213, 8'h40);
        start_and_run(500);
        if (interrupt_order !== 4)
            $fatal(1, "not all interrupt sources were serviced");

        initialize_memory(3);
        set_vector(16'hFFF8, 16'h9000);
        memory[16'h8000] = 8'hA9; memory[16'h8001] = 8'h02;
        memory[16'h8002] = 8'h8D; memory[16'h8003] = 8'h02; memory[16'h8004] = 8'h14;
        memory[16'h8005] = 8'h58;
        memory[16'h8006] = 8'hAD; memory[16'h8007] = 8'h02; memory[16'h8008] = 8'h14;
        memory[16'h8009] = 8'h8D; memory[16'h800A] = 8'h20; memory[16'h800B] = 8'h02;
        memory[16'h800C] = 8'hAD; memory[16'h800D] = 8'h03; memory[16'h800E] = 8'h14;
        memory[16'h800F] = 8'h8D; memory[16'h8010] = 8'h21; memory[16'h8011] = 8'h02;
        memory[16'h8012] = 8'hA9; memory[16'h8013] = 8'h00;
        memory[16'h8014] = 8'h8D; memory[16'h8015] = 8'h02; memory[16'h8016] = 8'h14;
        memory[16'h8017] = 8'hEA;
        load_handler(16'h9000, 16'h0222, 8'h66);
        start_and_run(350);
        if (memory[16'h0220] !== 8'h02 || memory[16'h0221][1] !== 1'b1 ||
            memory[16'h0222] !== 8'h66)
            $fatal(1, "IRQ mask/status registers failed");

        initialize_memory(4);
        set_vector(16'hFFF8, 16'h9000);
        memory[16'h1000] = 8'h11; memory[16'h1001] = 8'h22;
        memory[16'h1002] = 8'h33; memory[16'h1003] = 8'h44;
        memory[16'h8000] = 8'h58;
        memory[16'h8001] = 8'h73;
        memory[16'h8002] = 8'h00; memory[16'h8003] = 8'h10;
        memory[16'h8004] = 8'h00; memory[16'h8005] = 8'h30;
        memory[16'h8006] = 8'h04; memory[16'h8007] = 8'h00;
        memory[16'h8008] = 8'hA9; memory[16'h8009] = 8'h5A;
        memory[16'h800A] = 8'h8D; memory[16'h800B] = 8'h31; memory[16'h800C] = 8'h02;
        load_handler(16'h9000, 16'h0230, 8'h77);
        start_and_run(300);
        if ({memory[16'h3000], memory[16'h3001], memory[16'h3002], memory[16'h3003]} !== 32'h11223344 ||
            memory[16'h0230] !== 8'h77 || memory[16'h0231] !== 8'h5A)
            $fatal(1, "block transfer interrupt resume failed: data=%02h%02h%02h%02h irq=%02h main=%02h",
                   memory[16'h3000], memory[16'h3001], memory[16'h3002], memory[16'h3003],
                   memory[16'h0230], memory[16'h0231]);

        initialize_memory(5);
        set_vector(16'hFFFC, 16'h9000);
        load_handler(16'h9000, 16'h0240, 8'h88);
        memory[16'h8000] = 8'hEA;
        memory[16'h8001] = 8'hEA;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        wait (sync && address == 16'h8001);
        @(negedge clk);
        rdy = 1'b0;
        nmi_n = 1'b0;
        @(posedge clk);
        @(negedge clk);
        nmi_n = 1'b1;
        repeat (5) begin
            @(posedge clk);
            #1;
            if (!sync || address !== 16'h8001)
                $fatal(1, "RDY did not hold opcode fetch");
        end
        rdy = 1'b1;
        repeat (80) @(posedge clk);
        if (memory[16'h0240] !== 8'h88)
            $fatal(1, "NMI pulse was lost during RDY stall");

        $display("[PASS] huc_6280_gate8_tb");
        $finish;
    end
endmodule : huc_6280_gate8_tb
`default_nettype wire