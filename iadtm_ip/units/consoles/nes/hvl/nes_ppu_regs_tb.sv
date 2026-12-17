// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_ppu_regs_tb;

    reg        clk;
    reg        rst_n;
    reg        cpu_rd;
    reg        cpu_wr;
    reg  [2:0] cpu_reg_addr;
    reg  [7:0] cpu_wdata;
    reg  [7:0] cpu_open_bus;
    reg        ppu_vblank;
    reg        ppu_sprite0_hit;
    reg        ppu_sprite_overflow;
    reg  [7:0] ppu_data_in;
    reg  [7:0] ppu_data_underlay;

    wire [7:0] cpu_rdata;
    wire       nmi_n;
    wire [7:0] ppu_ctrl;
    wire [7:0] ppu_mask;
    wire [7:0] oam_addr;
    wire [7:0] oam_data;
    wire [7:0] ppu_scroll_x;
    wire [7:0] ppu_scroll_y;
    wire [7:0] ppu_addr_hi;
    wire [7:0] ppu_addr_lo;
    wire [7:0] ppu_data_out;
    wire       ppu_data_wr;
    wire       oam_wr;

    nes_ppu_regs dut (
        .i_clk              (clk),
        .i_rst_n             (rst_n),
        .i_cpu_rd           (cpu_rd),
        .i_cpu_wr           (cpu_wr),
        .i_cpu_reg_adr      (cpu_reg_addr),
        .i_cpu_wdat         (cpu_wdata),
        .i_cpu_open_bus     (cpu_open_bus),
        .i_ppu_vblank       (ppu_vblank),
        .i_ppu_vbl_first_dot(1'b0),
        .i_ppu_vblend_first_dot(1'b0),
        .i_ppu_sprite0_hit  (ppu_sprite0_hit),
        .i_ppu_sprite_overflow(ppu_sprite_overflow),
        .i_ppu_dat_in       (ppu_data_in),
        .i_ppu_dat_underlay (ppu_data_underlay),
        .o_cpu_rdat         (cpu_rdata),
        .o_nmi_n            (nmi_n),
        .o_ppu_ctrl         (ppu_ctrl),
        .o_ppu_mask         (ppu_mask),
        .o_oam_adr          (oam_addr),
        .o_oam_dat          (oam_data),
        .o_ppu_scroll_x     (ppu_scroll_x),
        .o_ppu_scroll_y     (ppu_scroll_y),
        .o_ppu_adr_hi       (ppu_addr_hi),
        .o_ppu_adr_lo       (ppu_addr_lo),
        .o_ppu_dat_out      (ppu_data_out),
        .o_ppu_dat_wr       (ppu_data_wr),
        .o_oam_wr           (oam_wr),
        .i_dma_oam_wr(1'b0), .i_dma_oam_adr(8'h00), .i_dma_oam_dat(8'h00)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic cpu_write_reg(input [2:0] reg_addr, input [7:0] value);
        begin
            cpu_reg_addr = reg_addr;
            cpu_wdata    = value;
            cpu_wr       = 1'b1;
            cpu_rd       = 1'b0;
            @(posedge clk);
            #1;
            cpu_wr = 1'b0;
        end
    endtask

    task automatic cpu_read_reg(input [2:0] reg_addr, output [7:0] value);
        begin
            cpu_reg_addr = reg_addr;
            cpu_wr       = 1'b0;
            cpu_rd       = 1'b1;
            #1;
            value = cpu_rdata;
            @(posedge clk);
            #1;
            cpu_rd = 1'b0;
        end
    endtask

    task automatic check_eq8(input [7:0] got, input [7:0] exp, input [511:0] msg);
        begin
            if (got !== exp)
                $fatal(1, "FAIL: %0s got=%02h exp=%02h", msg, got, exp);
        end
    endtask

    task automatic check_eq1(input got, input exp, input [511:0] msg);
        begin
            if (got !== exp)
                $fatal(1, "FAIL: %0s got=%0d exp=%0d", msg, got, exp);
        end
    endtask

    reg [7:0] read_val;
    initial begin
        cpu_rd           = 1'b0;
        cpu_wr           = 1'b0;
        cpu_reg_addr     = 3'd0;
        cpu_wdata        = 8'h00;
        cpu_open_bus     = 8'h15;
        ppu_vblank       = 1'b0;
        ppu_sprite0_hit  = 1'b0;
        ppu_sprite_overflow = 1'b0;
        ppu_data_in      = 8'h00;
        ppu_data_underlay= 8'h00;
        rst_n             = 1'b0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // $2000/$2001 write path
        cpu_write_reg(3'd0, 8'h84);
        cpu_write_reg(3'd1, 8'h1E);
        check_eq8(ppu_ctrl, 8'h84, "PPUCTRL write");
        check_eq8(ppu_mask, 8'h1E, "PPUMASK write");

        // Reads from write-only PPU ports return the PPU's decay register (its own open
        // bus, loaded by the last PPU write: $1E above), not the CPU's open bus.
        cpu_open_bus = 8'hA6;
        cpu_read_reg(3'd0, read_val);
        check_eq8(read_val, 8'h1E, "write-only PPU register read returns the PPU decay value");
        cpu_open_bus = 8'h15;

        // $2005 scroll latch pair + latch reset on $2002 read.
        cpu_write_reg(3'd5, 8'h12);
        cpu_write_reg(3'd5, 8'h34);
        check_eq8(ppu_scroll_x, 8'h12, "PPUSCROLL X first write");
        check_eq8(ppu_scroll_y, 8'h34, "PPUSCROLL Y second write");

        cpu_write_reg(3'd5, 8'h56); // would normally be X if latch reset
        cpu_read_reg(3'd2, read_val); // reset latches
        cpu_write_reg(3'd5, 8'h78);
        check_eq8(ppu_scroll_x, 8'h78, "PPUSCROLL latch reset on PPUSTATUS read");

        // $2006 address latch pair. $2005 and $2006 share one write toggle, and the single
        // $2005 write above left it set: reset it first.
        cpu_read_reg(3'd2, read_val);
        cpu_write_reg(3'd6, 8'h3F);
        cpu_write_reg(3'd6, 8'h10);
        check_eq8(ppu_addr_hi, 8'h3F, "PPUADDR high write");
        check_eq8(ppu_addr_lo, 8'h10, "PPUADDR low write");

        // $2007 write pulse and +1 increment when PPUCTRL[2]=0.
        cpu_write_reg(3'd0, 8'h00);
        cpu_write_reg(3'd6, 8'h20);
        cpu_write_reg(3'd6, 8'h00);
        cpu_write_reg(3'd7, 8'hAA);
        check_eq8(ppu_data_out, 8'hAA, "PPUDATA write data");
        check_eq1(ppu_data_wr, 1'b1, "PPUDATA write pulse asserted");
        @(posedge clk);
        #1;
        check_eq8(ppu_addr_hi, 8'h20, "PPUDATA +1 increment high");
        check_eq8(ppu_addr_lo, 8'h01, "PPUDATA +1 increment low");

        // +32 increment when PPUCTRL[2]=1.
        cpu_write_reg(3'd0, 8'h04);
        cpu_write_reg(3'd7, 8'hBB);
        @(posedge clk);
        #1;
        check_eq8(ppu_addr_hi, 8'h20, "PPUDATA +32 increment high");
        check_eq8(ppu_addr_lo, 8'h21, "PPUDATA +32 increment low");

        // PPUSTATUS behavior and NMI policy.
        cpu_write_reg(3'd0, 8'h80);
        ppu_sprite0_hit = 1'b1;
        ppu_sprite_overflow = 1'b1;
        ppu_vblank = 1'b1;
        @(posedge clk);
        #1;
        check_eq1(nmi_n, 1'b0, "NMI active when ctrl[7]=1 and vblank set");
        cpu_write_reg(3'd2, 8'h15);                  // decay register low bits = 1_0101
        cpu_read_reg(3'd2, read_val);
        check_eq8(read_val, 8'hF5, "PPUSTATUS shows vblank/sprite status and decay-value low bits");
        // The read clears the flag at the end of its cycle, and NMI drops with it.
        check_eq1(nmi_n, 1'b1, "PPUSTATUS read clears vblank and releases NMI");
        @(posedge clk);
        #1;
        cpu_read_reg(3'd2, read_val);
        check_eq8(read_val, 8'h75, "PPUSTATUS read clears vblank but preserves sprite/open-bus bits");

        // PPUDATA read buffering (non-palette): first read returns old buffer.
        ppu_vblank = 1'b0;
        cpu_write_reg(3'd0, 8'h00);
        cpu_write_reg(3'd6, 8'h20);
        cpu_write_reg(3'd6, 8'h00);
        ppu_data_in = 8'h11;
        cpu_read_reg(3'd7, read_val);
        check_eq8(read_val, 8'h00, "PPUDATA first non-palette read is buffered");
        ppu_data_in = 8'h22;
        cpu_read_reg(3'd7, read_val);
        check_eq8(read_val, 8'h11, "PPUDATA second non-palette read returns prior data");

        // Palette read bypasses buffer and returns direct value.
        cpu_write_reg(3'd6, 8'h3F);
        cpu_write_reg(3'd6, 8'h00);
        ppu_data_in = 8'h33;
        ppu_data_underlay = 8'h44;
        cpu_write_reg(3'd2, 8'hC0);                  // load the decay register (a $2002 write)
        cpu_read_reg(3'd7, read_val);
        check_eq8(read_val, 8'hF3, "palette read takes its high bits from the decay value");

        $display("PASS: nes_ppu_regs directed semantics checks");
        $finish;
    end

endmodule

`default_nettype wire
