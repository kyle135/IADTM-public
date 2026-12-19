// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_oam_tb;
    logic clk;
    logic rst_n;
    logic cpu_rd;
    logic cpu_wr;
    logic [2:0] cpu_reg_addr;
    logic [7:0] cpu_wdata;
    logic ppu_vblank;
    logic [7:0] ppu_data_in;
    logic [7:0] ppu_data_underlay;
    logic [7:0] cpu_rdata;
    logic nmi_n;
    logic [7:0] ppu_ctrl;
    logic [7:0] ppu_mask;
    logic [7:0] oam_addr;
    logic [7:0] oam_data;
    logic [7:0] ppu_scroll_x;
    logic [7:0] ppu_scroll_y;
    logic [7:0] ppu_addr_hi;
    logic [7:0] ppu_addr_lo;
    logic [7:0] ppu_data_out;
    logic ppu_data_wr;
    logic oam_wr;

    nes_ppu_regs dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cpu_rd(cpu_rd),
        .i_cpu_wr(cpu_wr),
        .i_cpu_reg_adr(cpu_reg_addr),
        .i_cpu_wdat(cpu_wdata),
        .i_cpu_open_bus(8'h00),
        .i_ppu_vblank(ppu_vblank),
        .i_ppu_vbl_first_dot(1'b0),
        .i_ppu_vblend_first_dot(1'b0), .i_ppu_scroll_ev(5'd0),
        .i_ppu_sprite0_hit(1'b0),
        .i_ppu_sprite_overflow(1'b0),
        .i_ppu_dat_in(ppu_data_in),
        .i_ppu_dat_underlay(ppu_data_underlay),
        .o_cpu_rdat(cpu_rdata),
        .o_nmi_n(nmi_n),
        .o_ppu_ctrl(ppu_ctrl),
        .o_ppu_mask(ppu_mask),
        .o_oam_adr(oam_addr),
        .o_oam_dat(oam_data),
        .o_ppu_scroll_x(ppu_scroll_x),
        .o_ppu_scroll_y(ppu_scroll_y),
        .o_ppu_adr_hi(ppu_addr_hi),
        .o_ppu_adr_lo(ppu_addr_lo),
        .o_ppu_dat_out(ppu_data_out),
        .o_ppu_dat_wr(ppu_data_wr),
        .o_oam_wr(oam_wr),
        .i_dma_oam_wr(1'b0), .i_dma_oam_adr(8'h00), .i_dma_oam_dat(8'h00)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check_eq8(input logic [7:0] got, input logic [7:0] exp, input [511:0] msg);
        begin
            if (got !== exp) begin
                $fatal(1, "FAIL: %0s got=%02h exp=%02h", msg, got, exp);
            end
        end
    endtask

    task automatic cpu_write_reg(input logic [2:0] reg_addr, input logic [7:0] value);
        begin
            cpu_reg_addr = reg_addr;
            cpu_wdata = value;
            cpu_wr = 1'b1;
            cpu_rd = 1'b0;
            @(posedge clk);
            #1;
            cpu_wr = 1'b0;
        end
    endtask

    task automatic cpu_read_reg(input logic [2:0] reg_addr, output logic [7:0] value);
        begin
            cpu_reg_addr = reg_addr;
            cpu_rd = 1'b1;
            cpu_wr = 1'b0;
            @(posedge clk);
            #1;
            value = cpu_rdata;
            cpu_rd = 1'b0;
        end
    endtask

    logic [7:0] read_val;

    initial begin
        rst_n = 1'b0;
        cpu_rd = 1'b0;
        cpu_wr = 1'b0;
        cpu_reg_addr = 3'd0;
        cpu_wdata = 8'h00;
        ppu_vblank = 1'b0;
        ppu_data_in = 8'h00;
        ppu_data_underlay = 8'h00;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;

        // OAMADDR write sets the starting address.
        cpu_write_reg(3'd3, 8'h40);
        check_eq8(oam_addr, 8'h40, "OAMADDR write sets address");

        // OAMDATA write stores data and auto-increments OAMADDR.
        cpu_write_reg(3'd4, 8'h11);
        check_eq8(oam_data, 8'h11, "OAMDATA write stores value");
        // The strobe carries the written address; OAMADDR steps on the next clock.
        check_eq8(oam_addr, 8'h40, "OAMDATA write strobe carries the written address");
        check_eq8({7'b0, oam_wr}, 8'h01, "OAMDATA write pulses OAM write strobe");
        @(posedge clk); #1;
        check_eq8(oam_addr, 8'h41, "OAMDATA write increments address");

        cpu_write_reg(3'd4, 8'h22);
        check_eq8(oam_data, 8'h22, "second OAMDATA write updates value");
        check_eq8(oam_addr, 8'h41, "second OAMDATA write strobe carries its address");
        check_eq8({7'b0, oam_wr}, 8'h01, "second OAMDATA write pulses OAM write strobe");
        @(posedge clk); #1;
        check_eq8(oam_addr, 8'h42, "second OAMDATA write increments address again");

        // OAMDATA reads return the byte at the current OAMADDR without incrementing it.
        cpu_write_reg(3'd3, 8'h41);
        cpu_read_reg(3'd4, read_val);
        check_eq8(read_val, 8'h22, "OAMDATA read returns last written value");
        check_eq8(oam_addr, 8'h41, "OAMDATA read leaves address unchanged");

        // OAMADDR can be repositioned independently for the next byte write.
        cpu_write_reg(3'd3, 8'hFE);
        check_eq8(oam_addr, 8'hFE, "OAMADDR can be repositioned");
        cpu_write_reg(3'd4, 8'hA5);
        @(posedge clk); #1;
        check_eq8(oam_addr, 8'hFF, "OAMDATA increments at page end");
        // Back-to-back writes (a read-modify-write's two write cycles) use the stepped
        // address for the second one.
        cpu_write_reg(3'd3, 8'h10);
        cpu_write_reg(3'd4, 8'h5A);
        cpu_write_reg(3'd4, 8'hA5);
        check_eq8(oam_addr, 8'h11, "second back-to-back OAMDATA write uses the stepped address");
        @(posedge clk); #1;
        check_eq8(oam_addr, 8'h12, "back-to-back OAMDATA writes step OAMADDR twice");
        cpu_write_reg(3'd3, 8'h10);
        cpu_read_reg(3'd4, read_val);
        check_eq8(read_val, 8'h5A, "first back-to-back write landed at OAMADDR");
        cpu_write_reg(3'd3, 8'h11);
        cpu_read_reg(3'd4, read_val);
        check_eq8(read_val, 8'hA5, "second back-to-back write landed at OAMADDR + 1");

        // Memory-backed OAM reads must return the value at the current OAMADDR,
        // not the last byte written globally. This catches the stub behavior that
        // only remembered a single register instead of backing storage.
        cpu_write_reg(3'd3, 8'h00);
        cpu_write_reg(3'd4, 8'h11);
        cpu_write_reg(3'd3, 8'h01);
        cpu_write_reg(3'd4, 8'h22);
        cpu_write_reg(3'd3, 8'h00);
        cpu_read_reg(3'd4, read_val);
        check_eq8(read_val, 8'h11, "OAMDATA read returns current memory cell at OAMADDR");
        cpu_write_reg(3'd3, 8'h01);
        cpu_read_reg(3'd4, read_val);
        check_eq8(read_val, 8'h22, "OAMDATA read returns the second stored byte without aliasing");

        $display("PASS: nes_oam directed register semantics checks");
        $finish;
    end

endmodule
