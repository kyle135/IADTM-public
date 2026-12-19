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
    reg        vbl_first_dot;
    reg  [4:0] scroll_ev = 5'd0;
    wire [14:0] ppu_v;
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
        .i_ppu_vbl_first_dot(vbl_first_dot),
        .i_ppu_vblend_first_dot(1'b0), .i_ppu_scroll_ev(scroll_ev),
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
        .o_ppu_v            (ppu_v),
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

    task automatic check_v(input [14:0] exp, input [511:0] msg);
        if (ppu_v !== exp)
            $fatal(1, "FAIL: %0s v=%04h exp=%04h", msg, ppu_v, exp);
        if ({ppu_addr_hi, ppu_addr_lo} !== {2'b00, exp[13:0]})
            $fatal(1, "FAIL: %0s PPUDATA address=%02h%02h exp=%04h", msg, ppu_addr_hi, ppu_addr_lo, exp[13:0]);
    endtask

    // One CPU cycle in which the 2C02's dots do this to v: {rendering, vertical copy,
    // horizontal copy, Y step, coarse X step}
    task automatic dots(input [4:0] ev);
        scroll_ev = ev;
        @(posedge clk); #1;
        scroll_ev = {ev[4], 4'b0000};
    endtask

    // v = value, through $2006 (which cannot set bit 14) while not rendering
    task automatic set_v(input [13:0] value);
        reg [7:0] ignored;
        scroll_ev = 5'd0;
        cpu_read_reg(3'd2, ignored);
        cpu_write_reg(3'd6, {2'b00, value[13:8]});
        cpu_write_reg(3'd6, value[7:0]);
    endtask

    reg [7:0] read_val;
    initial begin
        cpu_rd           = 1'b0;
        cpu_wr           = 1'b0;
        cpu_reg_addr     = 3'd0;
        cpu_wdata        = 8'h00;
        cpu_open_bus     = 8'h15;
        ppu_vblank       = 1'b0;
        vbl_first_dot    = 1'b0;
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

        // $2002 read against the vblank set (2C02 scanline 241 dot 1; nesdev "PPU frame
        // timing"). A read one PPU clock before the set reads 0, and the flag and NMI never
        // come that frame; a read on the set's clock or one after reads 1, clears the flag
        // and suppresses the NMI; reads further off are ordinary. In this model the read
        // takes the flag as it stood at the start of its CPU cycle, and i_ppu_vbl_first_dot
        // says the set fell on the first of the cycle's three dots.
        cpu_write_reg(3'd0, 8'h80);                  // NMI enabled
        ppu_vblank = 1'b0;
        @(posedge clk); #1;
        cpu_read_reg(3'd2, read_val);                // flag clear

        // (a) The set on the first dot of a $2002 read cycle: one clock after the read.
        cpu_reg_addr = 3'd2; cpu_rd = 1'b1;
        ppu_vblank = 1'b1; vbl_first_dot = 1'b1;
        #1;
        check_eq1(cpu_rdata[7], 1'b0, "$2002 read one clock before the vblank set reads 0");
        check_eq1(nmi_n, 1'b1, "$2002 read one clock before the set: no NMI in its cycle");
        @(posedge clk); #1;
        cpu_rd = 1'b0;
        repeat (4) begin
            check_eq1(nmi_n, 1'b1, "$2002 read one clock before the set suppresses the NMI");
            @(posedge clk); #1;
        end
        cpu_read_reg(3'd2, read_val);
        check_eq1(read_val[7], 1'b0, "$2002 read one clock before the set: the flag never sets");
        ppu_vblank = 1'b0; vbl_first_dot = 1'b0;
        @(posedge clk); #1;

        // (b) The set later in a $2002 read cycle: the read was two or more clocks early.
        cpu_reg_addr = 3'd2; cpu_rd = 1'b1;
        ppu_vblank = 1'b1; vbl_first_dot = 1'b0;
        #1;
        check_eq1(cpu_rdata[7], 1'b0, "$2002 read two clocks before the set reads 0");
        @(posedge clk); #1;
        cpu_rd = 1'b0;
        #1;
        check_eq1(nmi_n, 1'b0, "$2002 read two clocks before the set: the NMI comes");
        cpu_read_reg(3'd2, read_val);
        check_eq1(read_val[7], 1'b1, "$2002 read two clocks before the set: the flag sets");
        ppu_vblank = 1'b0;
        @(posedge clk); #1;
        cpu_read_reg(3'd2, read_val);

        // (c) The set late in one cycle, a $2002 read in the next: on the set's clock or
        // one after. It reads 1 and clears the flag, and the NMI never asserts.
        ppu_vblank = 1'b1; vbl_first_dot = 1'b0;
        #1;
        check_eq1(nmi_n, 1'b1, "vblank set late in a cycle: no NMI in that cycle yet");
        @(posedge clk); #1;
        cpu_reg_addr = 3'd2; cpu_rd = 1'b1;
        #1;
        check_eq1(cpu_rdata[7], 1'b1, "$2002 read just after the set reads 1");
        check_eq1(nmi_n, 1'b1, "$2002 read just after the set suppresses the NMI");
        @(posedge clk); #1;
        cpu_rd = 1'b0;
        repeat (3) begin
            check_eq1(nmi_n, 1'b1, "$2002 read just after the set: the NMI stays off");
            @(posedge clk); #1;
        end
        cpu_read_reg(3'd2, read_val);
        check_eq1(read_val[7], 1'b0, "$2002 read just after the set cleared the flag");
        ppu_vblank = 1'b0;
        @(posedge clk); #1;

        // (d) The set on a cycle's first dot with no read: NMI in that same cycle, and a
        // $2002 read in the next cycle reads 1 (too late to suppress it).
        ppu_vblank = 1'b1; vbl_first_dot = 1'b1;
        #1;
        check_eq1(nmi_n, 1'b0, "vblank set on a cycle's first dot: NMI in that cycle");
        @(posedge clk); #1;
        cpu_read_reg(3'd2, read_val);
        check_eq1(read_val[7], 1'b1, "$2002 read after an early set reads 1");
        ppu_vblank = 1'b0; vbl_first_dot = 1'b0;
        @(posedge clk); #1;

        // The second $2006 write copies all of t to v, and $2000 (t[11:10]) and the second
        // $2005 write (fine Y in t[14:12], coarse Y in t[9:5]) write t as well: with no first
        // $2006 write in between they reach the PPUDATA address (ppu_read_buffer TEST_VADDR).
        cpu_read_reg(3'd2, read_val);                // w = 0
        cpu_write_reg(3'd0, 8'h03);                  // t[11:10] = 3
        cpu_write_reg(3'd5, 8'h20);                  // coarse X 4 (w = 1)
        cpu_write_reg(3'd5, 8'h0A);                  // fine Y 2, coarse Y 1 (w = 0)
        cpu_write_reg(3'd5, 8'h20);                  // w = 1
        cpu_write_reg(3'd6, 8'h24);                  // second write: v = t = $2C24
        check_eq8(ppu_addr_hi, 8'h2C, "second $2006 write copies t[13:8] set by $2000 and $2005");
        check_eq8(ppu_addr_lo, 8'h24, "second $2006 write sets t[7:0]");

        // v as the 2C02's scroll counter (nesdev "PPU scrolling"). The dots' own steps:
        set_v(14'h201F);
        check_v(15'h201F, "v set through $2006");
        dots(5'b10001); check_v(15'h2400, "coarse X wraps from 31 into the other nametable");
        dots(5'b10001); check_v(15'h2401, "coarse X steps");
        dots(5'b10010); check_v(15'h3401, "fine Y steps");
        dots(5'b10010);
        check_v(15'h4401, "fine Y carries into v bit 14, which the address does not have");
        repeat (3) dots(5'b10010);
        check_v(15'h7401, "fine Y reaches 7");
        dots(5'b10010); check_v(15'h0421, "fine Y wraps and coarse Y steps");
        set_v(14'h03A5);                             // coarse Y 29
        repeat (8) dots(5'b10010);
        check_v(15'h0805, "coarse Y wraps after row 29 into the other nametable");
        set_v(14'h03E5);                             // coarse Y 31: a scroll into the attributes
        repeat (8) dots(5'b10010);
        check_v(15'h0005, "coarse Y wraps after row 31 without changing nametable");

        // The copies from t: $2000 = nametable 2, $2005 = X $5D, Y $C6. Coarse X 11 and
        // nametable bit 0; then fine Y 6, coarse Y 24 and nametable bit 1.
        set_v(14'h0400);
        cpu_write_reg(3'd0, 8'h02);
        cpu_write_reg(3'd5, 8'h5D);
        cpu_write_reg(3'd5, 8'hC6);
        check_v(15'h0400, "$2000 and $2005 leave v alone");
        dots(5'b10100); check_v(15'h000B, "dot 257 copies the horizontal bits");
        dots(5'b11000); check_v(15'h6B0B, "dots 280-304 copy the vertical bits");

        // $2007 while rendering steps coarse X and Y together, for a read or a write and
        // whatever PPUCTRL bit 2 says.
        for (int inc32 = 0; inc32 < 2; inc32++) begin
            cpu_write_reg(3'd0, {5'd0, 1'(inc32), 2'b00});
            set_v(14'h2C45);
            scroll_ev = 5'b10000;
            cpu_write_reg(3'd7, 8'h99);
            check_eq1(ppu_data_wr, 1'b1, "$2007 write strobe while rendering");
            check_v(15'h2C45, "the strobe's cycle still has the address written to");
            @(posedge clk); #1;
            check_v(15'h3C46, "$2007 write while rendering steps coarse X and Y");
            cpu_read_reg(3'd7, read_val);
            @(posedge clk); #1;
            check_v(15'h4C47, "$2007 read while rendering steps coarse X and Y");
            repeat (2) @(posedge clk);
            #1;
            check_v(15'h4C47, "one access, one step");
        end
        // It does not step a counter twice with the dots' own step.
        set_v(14'h2C45);
        scroll_ev = 5'b10000;
        cpu_read_reg(3'd7, read_val);
        dots(5'b10001); check_v(15'h3C46, "$2007 on the dots' coarse X step: one step of each");
        cpu_read_reg(3'd7, read_val);
        dots(5'b10011); check_v(15'h4C47, "$2007 on the dots' steps of both: one step of each");
        // And with rendering off it is +1 and +32 again.
        set_v(14'h2C45);
        cpu_write_reg(3'd0, 8'h04);
        cpu_read_reg(3'd7, read_val);
        @(posedge clk); #1;
        check_v(15'h2C65, "$2007 with rendering off adds 32");

        $display("PASS: nes_ppu_regs directed semantics checks");
        $finish;
    end

endmodule

`default_nettype wire
