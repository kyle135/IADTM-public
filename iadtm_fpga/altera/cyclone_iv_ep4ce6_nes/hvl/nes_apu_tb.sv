`timescale 1ns/1ps
`default_nettype none

module nes_apu_tb;
    logic clk;
    logic rstn;
    logic [15:0] cpu_addr;
    logic cpu_rd_wr_n;
    logic [7:0] cpu_wdata;
    logic [7:0] cpu_rdata;
    logic [7:0] joypad1;
    logic [7:0] joypad2;
    logic ppu_vblank;
    logic [7:0] ppu_data_in;
    logic [7:0] ppu_data_underlay;
    logic cpu_nmi_n;
    logic [7:0] ppu_ctrl;
    logic [7:0] ppu_mask;
    logic [7:0] ppu_scroll_x;
    logic [7:0] ppu_scroll_y;
    logic [7:0] ppu_addr_hi;
    logic [7:0] ppu_addr_lo;
    logic [7:0] ppu_data_out;
    logic ppu_data_wr;
    logic ppu_oam_wr;
    logic [7:0] ppu_oam_addr;
    logic [7:0] ppu_oam_data;
    logic apu_beep;
    logic [7:0] apu_level;

    nes_cpu_map dut (
        .i_clk(clk),
        .i_rstn(rstn),
        .i_cpu_addr(cpu_addr),
        .i_cpu_rd_wr_n(cpu_rd_wr_n),
        .i_cpu_wdata(cpu_wdata),
        .o_cpu_rdata(cpu_rdata),
        .i_joypad1_buttons(joypad1),
        .i_joypad2_buttons(joypad2),
        .i_ppu_vblank(ppu_vblank),
        .i_ppu_data_in(ppu_data_in),
        .i_ppu_data_underlay(ppu_data_underlay),
        .o_cpu_nmi_n(cpu_nmi_n),
        .o_ppu_ctrl(ppu_ctrl),
        .o_ppu_mask(ppu_mask),
        .o_ppu_scroll_x(ppu_scroll_x),
        .o_ppu_scroll_y(ppu_scroll_y),
        .o_ppu_addr_hi(ppu_addr_hi),
        .o_ppu_addr_lo(ppu_addr_lo),
        .o_ppu_data_out(ppu_data_out),
        .o_ppu_data_wr(ppu_data_wr),
        .o_ppu_oam_wr(ppu_oam_wr),
        .o_ppu_oam_addr(ppu_oam_addr),
        .o_ppu_oam_data(ppu_oam_data),
        .o_apu_beep(apu_beep),
        .o_apu_level(apu_level)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic cpu_write(input logic [15:0] addr, input logic [7:0] data);
        begin
            cpu_addr = addr;
            cpu_wdata = data;
            cpu_rd_wr_n = 1'b0;
            @(posedge clk);
            #1;
            cpu_rd_wr_n = 1'b1;
        end
    endtask

    task automatic cpu_read(input logic [15:0] addr, output logic [7:0] data);
        begin
            cpu_addr = addr;
            cpu_rd_wr_n = 1'b1;
            #1;
            data = cpu_rdata;
        end
    endtask

    task automatic wait_for_toggle(input int max_cycles, output bit toggled);
        logic last_value;
        begin
            toggled = 1'b0;
            last_value = apu_beep;
            for (int idx = 0; idx < max_cycles; idx = idx + 1) begin
                @(posedge clk);
                #1;
                if (apu_beep !== last_value) begin
                    toggled = 1'b1;
                    break;
                end
            end
        end
    endtask

    task automatic check_eq8(input logic [7:0] got, input logic [7:0] exp, input [511:0] msg);
        begin
            if (got !== exp) begin
                $fatal(1, "FAIL: %0s got=%02h exp=%02h", msg, got, exp);
            end
        end
    endtask

    initial begin
        logic [7:0] status;
        bit seen_toggle;

        rstn = 1'b0;
        cpu_addr = 16'h0000;
        cpu_rd_wr_n = 1'b1;
        cpu_wdata = 8'h00;
        joypad1 = 8'h00;
        joypad2 = 8'h00;
        ppu_vblank = 1'b0;
        ppu_data_in = 8'h00;
        ppu_data_underlay = 8'h00;

        repeat (3) @(posedge clk);
        rstn = 1'b1;
        @(posedge clk);
        #1;

        cpu_write(16'h4000, 8'h30);
        cpu_write(16'h4002, 8'h01);
        cpu_write(16'h4003, 8'h00);
        cpu_write(16'h4004, 8'h20);
        cpu_write(16'h4006, 8'h03);
        cpu_write(16'h4007, 8'h00);
        cpu_write(16'h4008, 8'h80);
        cpu_write(16'h400A, 8'h02);
        cpu_write(16'h400B, 8'h00);
        cpu_write(16'h400C, 8'h20);
        cpu_write(16'h400E, 8'h01);
        cpu_write(16'h400F, 8'h00);
        cpu_write(16'h4010, 8'h40);
        cpu_write(16'h4011, 8'h01);
        cpu_write(16'h4012, 8'h02);
        cpu_write(16'h4013, 8'h00);
        cpu_write(16'h4015, 8'h1F);
        cpu_write(16'h4017, 8'h80);

        cpu_read(16'h4015, status);
        check_eq8(status & 8'h1F, 8'h1F, "apu status bits reflect enabled channels");

        wait_for_toggle(2048, seen_toggle);
        if (!seen_toggle) begin
            $fatal(1, "FAIL: audio beep did not toggle after enabling APU channels");
        end

        if (apu_level == 8'h00) begin
            $fatal(1, "FAIL: audio mix stayed at zero after enabling channels");
        end

        $display("PASS: nes_apu cpu-visible register and audio bring-up checks");
        $finish;
    end

endmodule
