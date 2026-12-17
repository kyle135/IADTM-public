// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_gate11_tb;
    logic clk;
    logic rst_n;
    logic [7:0] rom [0:8191];
    logic [7:0] result_memory [0:8191];
    logic [7:0] read_data;
    logic [7:0] external_read_data;
    logic [7:0] write_data;
    logic [15:0] logical_address;
    logic [20:0] physical_address;
    logic write_enable;
    logic sync;
    logic mpr_write;
    logic [7:0] mpr_mask;
    logic [7:0] mpr_wdata;
    logic [7:0] mpr_rdata;
    logic psg_cs;
    logic timer_cs;
    logic gpio_cs;
    logic [7:0] psg_read_data;
    logic [7:0] timer_read_data;
    logic [7:0] gpio_read_data;
    logic [7:0] gpo;
    logic [9:0] audio;
    logic tiq_n;
    logic timer_irq_ack;
    integer index;
    integer program_counter;
    integer cycle_count;

    assign psg_cs = (physical_address[20:10] == 11'h7FA);
    assign timer_cs = (physical_address[20:10] == 11'h7FB);
    assign gpio_cs = (physical_address[20:10] == 11'h7FC);

    always_comb begin
        case (physical_address[20:13])
            8'h00: external_read_data = rom[physical_address[12:0]];
            8'hA0: external_read_data = result_memory[physical_address[12:0]];
            default: external_read_data = 8'hEA;
        endcase
        if (psg_cs)
            read_data = psg_read_data;
        else if (timer_cs)
            read_data = timer_read_data;
        else if (gpio_cs)
            read_data = gpio_read_data;
        else
            read_data = external_read_data;
    end

    huc_6280_core u_core (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(1'b1), .i_data(read_data),
        .i_irq1_n(1'b1), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_tiq_n(tiq_n),
        .i_mpr_rdata(mpr_rdata), .o_addr(logical_address), .o_data(write_data),
        .o_write(write_enable), .o_sync(sync), .o_hsm(), .o_mpr_write(mpr_write),
        .o_mpr_mask(mpr_mask), .o_mpr_wdata(mpr_wdata), .o_tiq_ack(timer_irq_ack)
    );

    huc_6280_mmu u_mmu (
        .i_clk(clk), .i_rst_n(rst_n), .i_logical_addr(logical_address),
        .i_mpr_write(mpr_write), .i_mpr_mask(mpr_mask), .i_mpr_wdata(mpr_wdata),
        .o_mpr_rdata(mpr_rdata), .o_physical_addr(physical_address),
        .o_cer_n(), .o_ce7_n(), .o_cek_n()
    );

    huc_6280_timer #(.PRESCALE_CYCLES(4)) u_timer (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(timer_cs), .i_write(write_enable),
        .i_addr(physical_address[0]), .i_wdata(write_data),
        .i_irq_ack(timer_irq_ack), .o_rdata(timer_read_data), .o_tiq_n(tiq_n)
    );

    huc_6280_psg u_psg (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(psg_cs), .i_write(write_enable),
        .i_addr(physical_address[3:0]), .i_wdata(write_data),
        .o_rdata(psg_read_data), .o_audio(audio)
    );

    huc_6280_gpio u_gpio (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(gpio_cs), .i_write(write_enable),
        .i_wdata(write_data), .i_gpi(8'h3C), .o_rdata(gpio_read_data), .o_gpo(gpo)
    );

    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (write_enable && !psg_cs && !timer_cs && !gpio_cs &&
            physical_address[20:13] == 8'hA0)
            result_memory[physical_address[12:0]] <= write_data;
    end

    task automatic emit(input [7:0] value);
        begin
            rom[program_counter & 16'h1FFF] = value;
            program_counter = program_counter + 1;
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        for (index = 0; index < 8192; index = index + 1) begin
            rom[index] = 8'hEA;
            result_memory[index] = 8'h00;
        end
        rom[13'h1FFE] = 8'h00;
        rom[13'h1FFF] = 8'h80;
        rom[13'h1FFA] = 8'h00;
        rom[13'h1FFB] = 8'h90;

        program_counter = 16'h8000;
        emit(8'hA9); emit(8'hFF);                         // LDA #$FF
        emit(8'h53); emit(8'h01);                         // TAM #$01
        emit(8'hA9); emit(8'hA0);                         // LDA #$A0
        emit(8'h53); emit(8'h02);                         // TAM #$02
        emit(8'hA9); emit(8'hA5);                         // LDA #$A5
        emit(8'h8D); emit(8'h00); emit(8'h10);            // STA $1000
        emit(8'hAD); emit(8'h00); emit(8'h10);            // LDA $1000
        emit(8'h8D); emit(8'h00); emit(8'h20);            // STA $2000
        emit(8'hA9); emit(8'h00);                         // PSG channel 0
        emit(8'h8D); emit(8'h00); emit(8'h08);
        emit(8'hA9); emit(8'hC0);                         // Enable DDA
        emit(8'h8D); emit(8'h04); emit(8'h08);
        emit(8'hA9); emit(8'h05);                         // DDA sample
        emit(8'h8D); emit(8'h06); emit(8'h08);
        emit(8'hA9); emit(8'h01);                         // Timer reload 1
        emit(8'h8D); emit(8'h00); emit(8'h0C);
        emit(8'h8D); emit(8'h01); emit(8'h0C);            // Start timer
        emit(8'h58);                                      // CLI
        emit(8'hEA);
        emit(8'h4C); emit(program_counter[7:0]); emit(program_counter[15:8]);

        program_counter = 16'h9000;
        emit(8'hA9); emit(8'h00);
        emit(8'h8D); emit(8'h01); emit(8'h0C);            // Stop timer
        emit(8'h8D); emit(8'h03); emit(8'h14);            // Acknowledge TIQ
        emit(8'hA9); emit(8'h77);
        emit(8'h8D); emit(8'h01); emit(8'h20);            // Pass marker
        emit(8'h40);                                      // RTI

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        for (cycle_count = 0; cycle_count < 500; cycle_count = cycle_count + 1) begin
            @(posedge clk);
            if (result_memory[1] === 8'h77) begin
                #1;
                if (gpo !== 8'hA5 || result_memory[0] !== 8'h3C)
                    $fatal(1, "GPIO translated access failed");
                if (audio !== 10'd5)
                    $fatal(1, "PSG translated access failed");
                if (!tiq_n)
                    $fatal(1, "timer TIQ acknowledge failed");
                $display("[PASS] huc_6280_gate11_tb");
                $finish;
                // $finish need not stop this block at once (Verilator runs on), so leave the loop.
                break;
            end
        end
        if (cycle_count == 500)
            $fatal(1, "Gate 11 timeout at logical=%04h physical=%05h", logical_address,
               physical_address);
    end
endmodule : huc_6280_gate11_tb
`default_nettype wire
