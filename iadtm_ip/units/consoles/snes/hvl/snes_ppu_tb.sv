// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// PPU register stub: VRAM step/remap/prefetch, CGRAM and OAM byte sequencing, access
// windows, Mode 7 multiply, open bus and the register export.
module snes_ppu_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [7:0] adr = 8'hFF;
    logic [7:0] wdat = 8'h00;
    logic wr_stb = 1'b0, rd_stb = 1'b0;
    logic vblank = 1'b0, hblank = 1'b0;
    wire [7:0] dat;
    wire hit;
    wire [415:0] regs;

    always #5 clk = ~clk;

    snes_ppu dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_adr(adr), .i_dat(wdat), .i_wr_stb(wr_stb),
        .i_rd_stb(rd_stb), .o_dat(dat), .o_hit(hit), .i_vblank(vblank), .i_hblank(hblank), .i_h(9'd100), .i_v(9'd0), .i_dot_tick(1'b0), .i_field(1'b0),
        .o_regs(regs), .o_pix_valid(), .o_x(), .o_y(), .o_main(), .o_sub(), .o_overrun()
    );

    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0h expected %0h", name, got, expected);
        end
    endtask

    // Six clocks per access, the shortest CPU bus cycle; the strobe is on the last one.
    task automatic wr(input logic [7:0] a, input logic [7:0] d);
        @(negedge clk);
        adr = a; wdat = d;
        repeat (5) @(negedge clk);
        wr_stb = 1'b1;
        @(negedge clk);
        wr_stb = 1'b0;
    endtask

    task automatic rd(input logic [7:0] a, output logic [7:0] d);
        @(negedge clk);
        adr = a;
        repeat (5) @(negedge clk);
        d = dat;
        rd_stb = 1'b1;
        @(negedge clk);
        rd_stb = 1'b0;
    endtask

    task automatic vram_wr(input logic [15:0] a, input logic [15:0] d);
        wr(8'h16, a[7:0]); wr(8'h17, a[15:8]);
        wr(8'h18, d[7:0]); wr(8'h19, d[15:8]);
    endtask

    function automatic int peek_vram(input int a);
        return (int'(dut.r_vram_hi[a]) << 8) | int'(dut.r_vram_lo[a]);
    endfunction

    logic [7:0] r, r2, r3;

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);
        check("forced blank after reset", int'(regs[7:0]), 8'h80);

        // Decode
        @(negedge clk); adr = 8'h18; #1; check("hit $2118", int'(hit), 1);
        adr = 8'h3E; #1; check("hit $213E", int'(hit), 1);
        adr = 8'h37; #1; check("no hit $2137", int'(hit), 0);
        adr = 8'h3C; #1; check("no hit $213C", int'(hit), 0);
        adr = 8'h3D; #1; check("no hit $213D", int'(hit), 0);
        adr = 8'h3F; #1; check("no hit $213F", int'(hit), 0);
        adr = 8'h40; #1; check("no hit $2140", int'(hit), 0);
        adr = 8'h80; #1; check("no hit $2180", int'(hit), 0);

        // Register export; a write outside the block changes nothing
        wr(8'h05, 8'h09); wr(8'h33, 8'h5C);
        check("BGMODE export", int'(regs[5*8 +: 8]), 8'h09);
        check("SETINI export", int'(regs[8'h33*8 +: 8]), 8'h5C);
        wr(8'h40, 8'hEE); wr(8'h34, 8'hEE);
        check("SETINI unchanged", int'(regs[8'h33*8 +: 8]), 8'h5C);

        // VRAM: VMAIN=0 steps on the low byte
        wr(8'h15, 8'h00);
        wr(8'h16, 8'h00); wr(8'h17, 8'h10);
        wr(8'h19, 8'hA1); wr(8'h18, 8'hB1);
        wr(8'h19, 8'hA2); wr(8'h18, 8'hB2);
        wr(8'h19, 8'hA3); wr(8'h18, 8'hB3);
        check("low step word 0", peek_vram(16'h1000), 16'hA1B1);
        check("low step word 1", peek_vram(16'h1001), 16'hA2B2);
        // VMAIN=$80 steps on the high byte
        wr(8'h15, 8'h80);
        vram_wr(16'h1100, 16'h1234); wr(8'h18, 8'h78); wr(8'h19, 8'h56);
        check("high step word 0", peek_vram(16'h1100), 16'h1234);
        check("high step word 1", peek_vram(16'h1101), 16'h5678);
        // Step sizes 32, 128, 128
        wr(8'h15, 8'h81); vram_wr(16'h2000, 16'h0001); wr(8'h18, 8'h02); wr(8'h19, 8'h00);
        check("step 32", peek_vram(16'h2020), 16'h0002);
        wr(8'h15, 8'h82); vram_wr(16'h2100, 16'h0003); wr(8'h18, 8'h04); wr(8'h19, 8'h00);
        check("step 128", peek_vram(16'h2180), 16'h0004);
        wr(8'h15, 8'h83); vram_wr(16'h2200, 16'h0005); wr(8'h18, 8'h06); wr(8'h19, 8'h00);
        check("step 3 = 128", peek_vram(16'h2280), 16'h0006);
        // Address bit 15 has no effect
        wr(8'h15, 8'h80); vram_wr(16'hB300, 16'h0B0B);
        check("address bit 15 ignored", peek_vram(16'h3300), 16'h0B0B);
        // Remap: rrrrrrrr YYYccccc -> rrrrrrrr cccccYYY and the 4bpp, 8bpp widths
        wr(8'h15, 8'h84); vram_wr(16'h40A3, 16'hC001);
        check("remap 1", peek_vram(15'h401D), 16'hC001);
        wr(8'h15, 8'h88); vram_wr(16'h41A3, 16'hC002);
        check("remap 2", peek_vram({6'h20, 6'h23, 3'h6} & 15'h7FFF), 16'hC002);
        wr(8'h15, 8'h8C); vram_wr(16'h4323, 16'hC003);
        check("remap 3", peek_vram({5'h10, 7'h23, 3'h6} & 15'h7FFF), 16'hC003);

        // Prefetch: the first two reads after setting VMADD return the same word
        wr(8'h15, 8'h00);
        wr(8'h16, 8'h00); wr(8'h17, 8'h10);
        rd(8'h39, r); check("read 1 low", int'(r), 8'hB1);
        rd(8'h3A, r); check("read 1 high", int'(r), 8'hA1);
        rd(8'h39, r); check("read 2 same word", int'(r), 8'hB1);
        rd(8'h39, r); check("read 3 next word", int'(r), 8'hB2);
        rd(8'h3A, r); check("low read reloaded the next word", int'(r), 8'hA3);
        check("low read address", int'(dut.r_vmadd), 16'h1003);
        // VMAIN=$80 reads step on the high byte
        wr(8'h15, 8'h80);
        wr(8'h16, 8'h00); wr(8'h17, 8'h11);
        rd(8'h39, r); rd(8'h39, r2); check("low read does not step", int'(r2), 8'h34);
        check("address held", int'(dut.r_vmadd), 16'h1100);
        rd(8'h3A, r); check("high read", int'(r), 8'h12);
        check("high read steps", int'(dut.r_vmadd), 16'h1101);
        rd(8'h3A, r); rd(8'h3A, r2);
        check("high read next", int'(r), 8'h12); check("high read next word", int'(r2), 8'h56);

        // CGRAM: write twice, read twice, shared toggle reset by CGADD
        wr(8'h21, 8'h10);
        wr(8'h22, 8'h34); wr(8'h22, 8'hD2);
        wr(8'h22, 8'h78); wr(8'h22, 8'h56);
        check("cgram bit 15 dropped", int'(dut.r_cgram[8'h10]), 15'h5234);
        check("cgram next word", int'(dut.r_cgram[8'h11]), 15'h5678);
        wr(8'h21, 8'h10);
        rd(8'h3B, r); rd(8'h3B, r2);
        check("cgram low", int'(r), 8'h34); check("cgram high", int'(r2), 8'h52);
        rd(8'h3B, r); check("cgram next low", int'(r), 8'h78);
        wr(8'h21, 8'h10);
        rd(8'h3B, r); check("CGADD resets toggle", int'(r), 8'h34);
        wr(8'h21, 8'hFF); wr(8'h22, 8'h01); wr(8'h22, 8'h02);
        check("cgram address wraps", int'(dut.r_cgadd), 0);

        // OAM: low table commits on the odd byte, high table per byte, address wraps
        wr(8'h02, 8'h03); wr(8'h03, 8'h00);
        check("OAM byte address", int'(dut.r_oam_adr), 10'h006);
        wr(8'h04, 8'h11);
        check("even byte not committed", int'(dut.r_oam_lo[3]), 0);
        wr(8'h04, 8'h22);
        check("odd byte commits word", int'(dut.r_oam_lo[3]), 16'h2211);
        wr(8'h02, 8'h03);
        rd(8'h38, r); rd(8'h38, r2);
        check("OAM read even", int'(r), 8'h11); check("OAM read odd", int'(r2), 8'h22);
        wr(8'h02, 8'h00); wr(8'h03, 8'h01);
        check("OAM high table address", int'(dut.r_oam_adr), 10'h200);
        wr(8'h04, 8'h5A); wr(8'h04, 8'hA5);
        check("high table byte 0", int'(dut.r_oam_hi[0]), 8'h5A);
        check("high table byte 1", int'(dut.r_oam_hi[1]), 8'hA5);
        wr(8'h02, 8'h00); wr(8'h03, 8'h01);
        rd(8'h38, r); check("OAM high read", int'(r), 8'h5A);
        // $220 and up mirrors the 32-byte high table; $3FF wraps to 0
        wr(8'h02, 8'h10); wr(8'h03, 8'h01);
        check("OAM mirror address", int'(dut.r_oam_adr), 10'h220);
        rd(8'h38, r); check("OAM high mirror", int'(r), 8'h5A);
        wr(8'h02, 8'hFF);
        repeat (2) rd(8'h38, r);
        check("OAM address wraps", int'(dut.r_oam_adr), 10'h000);

        // Access windows; the address still moves on a blocked write
        wr(8'h00, 8'h0F);
        wr(8'h15, 8'h80); wr(8'h16, 8'h00); wr(8'h17, 8'h50);
        wr(8'h18, 8'hEE); wr(8'h19, 8'hEE);
        check("VRAM blocked in active", peek_vram(16'h5000), 0);
        check("blocked write steps", int'(dut.r_vmadd), 16'h5001);
        hblank = 1'b1;
        wr(8'h18, 8'hEE); wr(8'h19, 8'hEE);
        check("VRAM blocked in H-blank", peek_vram(16'h5001), 0);
        wr(8'h21, 8'h40); wr(8'h22, 8'h11); wr(8'h22, 8'h22);
        check("CGRAM open in H-blank", int'(dut.r_cgram[8'h40]), 15'h2211);
        wr(8'h02, 8'h40); wr(8'h03, 8'h00);
        wr(8'h04, 8'h66); wr(8'h04, 8'h77);
        check("OAM blocked in H-blank", int'(dut.r_oam_lo[8'h40]), 0);
        hblank = 1'b0;
        wr(8'h21, 8'h41); wr(8'h22, 8'h33); wr(8'h22, 8'h44);
        check("CGRAM blocked in active", int'(dut.r_cgram[8'h41]), 0);
        check("CGRAM address moved", int'(dut.r_cgadd), 8'h42);
        // A read in active display leaves the latch alone
        rd(8'h39, r);
        check("latch held in active", int'(dut.r_vram_latch), 0);
        // OAM address reload on entering V-blank, not in forced blank
        wr(8'h02, 8'h20); wr(8'h03, 8'h00);
        wr(8'h04, 8'h01);
        check("OAM moved", int'(dut.r_oam_adr), 10'h041);
        @(negedge clk); vblank = 1'b1;
        repeat (2) @(negedge clk);
        check("OAM reload at V-blank", int'(dut.r_oam_adr), 10'h040);
        wr(8'h04, 8'h01);
        wr(8'h16, 8'h00); wr(8'h17, 8'h60);
        wr(8'h18, 8'h99); wr(8'h19, 8'h88);
        check("VRAM open in V-blank", peek_vram(16'h6000), 16'h8899);
        wr(8'h21, 8'h50); wr(8'h22, 8'h11); wr(8'h22, 8'h22);
        check("CGRAM open in V-blank", int'(dut.r_cgram[8'h50]), 15'h2211);
        wr(8'h02, 8'h50);
        wr(8'h04, 8'h33); wr(8'h04, 8'h44);
        check("OAM open in V-blank", int'(dut.r_oam_lo[8'h50]), 16'h4433);
        @(negedge clk); vblank = 1'b0;
        wr(8'h00, 8'h8F);
        wr(8'h02, 8'h20);
        wr(8'h04, 8'h01);
        @(negedge clk); vblank = 1'b1;
        repeat (2) @(negedge clk);
        check("no OAM reload in forced blank", int'(dut.r_oam_adr), 10'h041);
        @(negedge clk); vblank = 1'b0;

        // Mode 7 multiply: signed M7A x signed last byte of M7B
        wr(8'h1B, 8'h34); wr(8'h1B, 8'h12);
        wr(8'h1C, 8'hFF); wr(8'h1C, 8'hFE);
        rd(8'h34, r); rd(8'h35, r2); rd(8'h36, r3);
        check("MPY $1234 x -2", int'({r3, r2, r}), 24'hFFDB98);
        wr(8'h1B, 8'h00); wr(8'h1B, 8'h80);
        wr(8'h1C, 8'h80);
        rd(8'h34, r); rd(8'h35, r2); rd(8'h36, r3);
        check("MPY -32768 x -128", int'({r3, r2, r}), 24'h400000);
        wr(8'h1B, 8'h00); wr(8'h1B, 8'h80);
        wr(8'h1C, 8'h7F);
        rd(8'h34, r); rd(8'h35, r2); rd(8'h36, r3);
        check("MPY -32768 x 127", int'({r3, r2, r}), 24'hC08000);
        // The offsets share the latch; a different register is not M7A
        wr(8'h1F, 8'hCD); wr(8'h1B, 8'hAB);
        check("M7X feeds the latch", int'(dut.r_m7a), 16'hABCD);
        wr(8'h0D, 8'h21); wr(8'h1B, 8'h43);
        check("M7HOFS feeds the latch", int'(dut.r_m7a), 16'h4321);
        wr(8'h0E, 8'h65); wr(8'h1B, 8'h87);
        check("M7VOFS feeds the latch", int'(dut.r_m7a), 16'h8765);
        wr(8'h20, 8'hA9); wr(8'h1B, 8'hCB);
        check("M7Y feeds the latch", int'(dut.r_m7a), 16'hCBA9);
        wr(8'h0C, 8'hFF); wr(8'h1B, 8'h01);
        check("BG34NBA does not", int'(dut.r_m7a), 16'h01CB);

        // Open bus and STAT77
        wr(8'h1B, 8'h10); wr(8'h1B, 8'h00);
        wr(8'h1C, 8'h01);
        rd(8'h34, r); check("MPYL", int'(r), 8'h10);
        rd(8'h3E, r); check("STAT77 bit 4 from open bus", int'(r), 8'h11);
        rd(8'h05, r); check("write-only returns open bus", int'(r), 8'h11);
        wr(8'h1B, 8'h00); wr(8'h1B, 8'h00);
        rd(8'h34, r); check("MPYL zero", int'(r), 8'h00);
        rd(8'h3E, r); check("STAT77 bit 4 clear", int'(r), 8'h01);
        rd(8'h33, r); check("SETINI read is open bus", int'(r), 8'h01);

        $display("snes_ppu_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "snes_ppu_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
