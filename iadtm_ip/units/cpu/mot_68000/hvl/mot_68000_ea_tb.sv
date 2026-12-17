// Author: Kyle D. Gilsdorf
//------------------------------------------------------------------------------
// Module Name:  mot_68000_ea_tb
// Description:
//   Gate 3 regression: MOT_68000 effective-address unit.
//   Verifies combinational computation of effective addresses for key modes.
//
// Verified Modes (this testbench):
//   Mode 0: Dn (data register direct)
//   Mode 1: An (address register direct)
//   Mode 2: (An) (address register indirect)
//   Mode 3: (An)+ (postincrement)
//   Mode 4: -(An) (predecrement)
//   Mode 5: (d16,An) (displacement)
//   Mode 6: (d8,An,Xn) (brief indexed; extension bits 10-8 ignored, as on the 68000)
//   Mode 7/0: (xxx).W (16-bit absolute)
//   Mode 7/1: (xxx).L (32-bit absolute)
//   Mode 7/2: (d16,PC) (PC-relative)
//   Mode 7/3: (d8,PC,Xn) (PC-relative indexed)
//   Mode 7/4: #<data> (immediate)
//   Mode 7/5-7: Reserved (should be illegal)
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype wire

module mot_68000_ea_tb;

    localparam int D = 32;

    // Control signals
    logic  [2:0]  ea_mode;
    logic  [2:0]  ea_reg;
    logic  [1:0]  size;
    
    // Register file
    logic  [D-1:0] reg_d [0:7];
    logic  [D-1:0] reg_a [0:6];
    logic  [D-1:0] a7;
    logic  [D-1:0] pc;
    
    // Extension words
    logic  [15:0]  ext1;
    logic  [15:0]  ext2;
    
    // DUT outputs
    logic          o_is_dn_direct;
    logic          o_is_an_direct;
    logic          o_is_memory;
    logic          o_is_immediate;
    logic  [D-1:0] o_ea;
    logic          o_predec;
    logic          o_postinc;
    logic  [D-1:0] o_adjust;
    logic  [1:0]   o_num_ext_words;
    logic          o_illegal;

    // Instantiate DUT
    mot_68000_ea_unit
    #(  .D(D)  )
    u_ea_unit
    (   .i_ea_mode      ( ea_mode         ),
        .i_ea_reg       ( ea_reg          ),
        .i_size         ( size            ),
        .i_reg_d        ( reg_d           ),
        .i_reg_a        ( reg_a           ),
        .i_a7           ( a7              ),
        .i_pc           ( pc              ),
        .i_ext1         ( ext1            ),
        .i_ext2         ( ext2            ),
        .o_is_dn_direct ( o_is_dn_direct  ),
        .o_is_an_direct ( o_is_an_direct  ),
        .o_is_memory    ( o_is_memory     ),
        .o_is_immediate ( o_is_immediate  ),
        .o_ea           ( o_ea            ),
        .o_predec       ( o_predec        ),
        .o_postinc      ( o_postinc       ),
        .o_adjust       ( o_adjust        ),
        .o_num_ext_words( o_num_ext_words ),
        .o_illegal      ( o_illegal       )
    );

    initial begin
        // Initialize register file
        reg_d[0] = 32'hDDDD0000;
        reg_d[1] = 32'hDDDD0001;
        reg_d[2] = 32'hDDDD0002;
        reg_d[3] = 32'hDDDD0003;
        reg_d[4] = 32'hDDDD0004;
        reg_d[5] = 32'hDDDD0005;
        reg_d[6] = 32'hDDDD0006;
        reg_d[7] = 32'hDDDD0007;
        
        reg_a[0] = 32'hAAAA0000;
        reg_a[1] = 32'hAAAA0001;
        reg_a[2] = 32'hAAAA0002;
        reg_a[3] = 32'hAAAA0003;
        reg_a[4] = 32'hAAAA0004;
        reg_a[5] = 32'hAAAA0005;
        reg_a[6] = 32'hAAAA0006;
        a7 = 32'h1000_0000;
        pc = 32'h0000_1000;
        
        ext1 = 16'h0000;
        ext2 = 16'h0000;
        size = 2'b01;

        //--------- Mode 0: Dn ---------
        $display("[EA Mode 0] Dn (data register direct)");
        ea_mode = 3'b000;
        ea_reg = 3'b000;
        #1;
        if (o_is_dn_direct !== 1'b1) $fatal(1, "D0: not Dn direct");
        if (o_illegal !== 1'b0) $fatal(1, "D0: marked illegal");
        ea_reg = 3'b111;
        #1;
        if (o_is_dn_direct !== 1'b1) $fatal(1, "D7: not Dn direct");
        $display("[EA Mode 0] PASS");

        //--------- Mode 1: An ---------
        $display("[EA Mode 1] An (address register direct)");
        ea_mode = 3'b001;
        ea_reg = 3'b000;
        #1;
        if (o_is_an_direct !== 1'b1) $fatal(1, "A0: not An direct");
        if (o_illegal !== 1'b0) $fatal(1, "A0: marked illegal");
        ea_reg = 3'b111;
        #1;
        if (o_is_an_direct !== 1'b1) $fatal(1, "A7: not An direct");
        $display("[EA Mode 1] PASS");

        //--------- Mode 2: (An) ---------
        $display("[EA Mode 2] (An) — address register indirect");
        ea_mode = 3'b010;
        ea_reg = 3'b000;
        #1;
        if (o_is_memory !== 1'b1) $fatal(1, "(A0): not memory");
        if (o_ea !== reg_a[0]) $fatal(1, "(A0): EA mismatch");
        ea_reg = 3'b111;
        #1;
        if (o_ea !== a7) $fatal(1, "(A7): EA mismatch");
        $display("[EA Mode 2] PASS");

        //--------- Mode 3: (An)+ ---------
        $display("[EA Mode 3] (An)+ — postincrement");
        ea_mode = 3'b011;
        ea_reg = 3'b000;
        size = 2'b00;
        #1;
        if (o_postinc !== 1'b1) $fatal(1, "(A0)+: postinc not set");
        if (o_adjust !== 32'd1) $fatal(1, "(A0)+[byte]: adjust mismatch");
        size = 2'b01;
        #1;
        if (o_adjust !== 32'd2) $fatal(1, "(A0)+[word]: adjust mismatch");
        size = 2'b10;
        #1;
        if (o_adjust !== 32'd4) $fatal(1, "(A0)+[long]: adjust mismatch");
        ea_reg = 3'b111;
        size = 2'b00;
        #1;
        if (o_adjust !== 32'd2) $fatal(1, "(A7)+[byte]: adjust mismatch");
        $display("[EA Mode 3] PASS");

        //--------- Mode 4: -(An) ---------
        $display("[EA Mode 4] -(An) — predecrement");
        ea_mode = 3'b100;
        ea_reg = 3'b000;
        size = 2'b01;
        #1;
        if (o_predec !== 1'b1) $fatal(1, "-(A0): predec not set");
        if (o_adjust !== 32'd2) $fatal(1, "-(A0)[word]: adjust mismatch");
        if (o_ea !== (reg_a[0] - 32'd2)) $fatal(1, "-(A0)[word]: EA mismatch");
        size = 2'b10;
        #1;
        if (o_adjust !== 32'd4) $fatal(1, "-(A0)[long]: adjust mismatch");
        ea_reg = 3'b111;
        size = 2'b00;
        #1;
        if (o_adjust !== 32'd2) $fatal(1, "-(A7)[byte]: adjust mismatch");
        if (o_ea !== (a7 - 32'd2)) $fatal(1, "-(A7)[byte]: EA mismatch");
        $display("[EA Mode 4] PASS");

        //--------- Mode 5: (d16,An) ---------
        $display("[EA Mode 5] (d16,An) — 16-bit displacement");
        ea_mode = 3'b101;
        ea_reg = 3'b000;
        ext1 = 16'h0100;
        size = 2'b01;
        #1;
        if (o_is_memory !== 1'b1) $fatal(1, "(256,A0): not memory");
        if (o_num_ext_words !== 2'd1) $fatal(1, "(256,A0): ext words mismatch");
        if (o_ea !== (reg_a[0] + 32'h0100)) $fatal(1, "(256,A0): EA mismatch");
        ext1 = 16'hFF00;
        #1;
        if (o_ea !== (reg_a[0] + 32'hFFFFFF00)) $fatal(1, "(-256,A0): EA mismatch");
        $display("[EA Mode 5] PASS");

        //--------- Mode 6: (d8,An,Xn) ---------
        $display("[EA Mode 6] (d8,An,Xn) — brief indexed");
        ea_mode = 3'b110;
        ea_reg = 3'b000;
        ext1 = 16'h0820;  // D0, long, d8=32
        size = 2'b01;
        #1;
        if (o_is_memory !== 1'b1) $fatal(1, "(32,A0,D0.L): not memory");
        if (o_num_ext_words !== 2'd1) $fatal(1, "(32,A0,D0.L): ext words mismatch");
        if (o_ea !== (reg_a[0] + 32'h20 + reg_d[0])) $fatal(1, "(32,A0,D0.L): EA mismatch");
        // The 68000 ignores extension bits 10-8 (the 68020's scale and full-format
        // bits; SingleStepTests/m68000 has such words): still D0.W, d8 = 0.
        ext1 = 16'h0100;  // bit 8 set
        #1;
        if (o_illegal !== 1'b0) $fatal(1, "Bit 8 set: marked illegal");
        if (o_ea !== (reg_a[0] + {{16{reg_d[0][15]}}, reg_d[0][15:0]}))
            $fatal(1, "Bit 8 set: EA mismatch");
        ext1 = 16'h0600;  // bits [10:9] = 11 (a 68020 scale)
        #1;
        if (o_illegal !== 1'b0) $fatal(1, "Bits 10-9 set: marked illegal");
        if (o_ea !== (reg_a[0] + {{16{reg_d[0][15]}}, reg_d[0][15:0]}))
            $fatal(1, "Bits 10-9 set: EA mismatch (scale must be ignored)");
        $display("[EA Mode 6] PASS");

        //--------- Mode 7 / Reg 0: (xxx).W ---------
        $display("[EA Mode 7 / Reg 0] (xxx).W — 16-bit absolute");
        ea_mode = 3'b111;
        ea_reg = 3'b000;
        ext1 = 16'h2000;
        size = 2'b01;
        #1;
        if (o_is_memory !== 1'b1) $fatal(1, "(0x2000).W: not memory");
        if (o_ea !== 32'h00002000) $fatal(1, "(0x2000).W: EA mismatch");
        if (o_num_ext_words !== 2'd1) $fatal(1, "(0x2000).W: ext words mismatch");
        ext1 = 16'hF000;
        #1;
        if (o_ea !== 32'hFFFFF000) $fatal(1, "(-0x1000).W: EA mismatch");
        $display("[EA Mode 7 / Reg 0] PASS");

        //--------- Mode 7 / Reg 1: (xxx).L ---------
        $display("[EA Mode 7 / Reg 1] (xxx).L — 32-bit absolute");
        ea_mode = 3'b111;
        ea_reg = 3'b001;
        ext1 = 16'hDEAD;
        ext2 = 16'hBEEF;
        size = 2'b10;
        #1;
        if (o_is_memory !== 1'b1) $fatal(1, "(0xDEADBEEF).L: not memory");
        if (o_ea !== 32'hDEADBEEF) $fatal(1, "(0xDEADBEEF).L: EA mismatch");
        if (o_num_ext_words !== 2'd2) $fatal(1, "(0xDEADBEEF).L: ext words mismatch");
        $display("[EA Mode 7 / Reg 1] PASS");

        //--------- Mode 7 / Reg 2: (d16,PC) ---------
        $display("[EA Mode 7 / Reg 2] (d16,PC) — PC-relative");
        ea_mode = 3'b111;
        ea_reg = 3'b010;
        ext1 = 16'h0100;
        size = 2'b01;
        #1;
        if (o_is_memory !== 1'b1) $fatal(1, "(256,PC): not memory");
        if (o_ea !== (pc + 32'h0100)) $fatal(1, "(256,PC): EA mismatch");
        if (o_num_ext_words !== 2'd1) $fatal(1, "(256,PC): ext words mismatch");
        ext1 = 16'hFF00;
        #1;
        if (o_ea !== (pc + 32'hFFFFFF00)) $fatal(1, "(-256,PC): EA mismatch");
        $display("[EA Mode 7 / Reg 2] PASS");

        //--------- Mode 7 / Reg 3: (d8,PC,Xn) ---------
        $display("[EA Mode 7 / Reg 3] (d8,PC,Xn) — PC-relative indexed");
        ea_mode = 3'b111;
        ea_reg = 3'b011;
        ext1 = 16'h4040;  // D4, word, d8=64
        size = 2'b01;
        #1;
        if (o_is_memory !== 1'b1) $fatal(1, "(64,PC,D4.W): not memory");
        if (o_ea !== (pc + 32'h40 + {{16{reg_d[4][15]}}, reg_d[4][15:0]}))
            $fatal(1, "(64,PC,D4.W): EA mismatch");
        if (o_num_ext_words !== 2'd1) $fatal(1, "(64,PC,D4.W): ext words mismatch");
        if (o_illegal !== 1'b0) $fatal(1, "(64,PC,D4.W): marked illegal");
        $display("[EA Mode 7 / Reg 3] PASS");

        //--------- Mode 7 / Reg 4: #<data> ---------
        $display("[EA Mode 7 / Reg 4] #<data> — immediate");
        ea_mode = 3'b111;
        ea_reg = 3'b100;
        ext1 = 16'h1234;
        size = 2'b01;
        #1;
        if (o_is_immediate !== 1'b1) $fatal(1, "#0x1234: not immediate");
        if (o_num_ext_words !== 2'd1) $fatal(1, "#0x1234: ext words mismatch");
        size = 2'b10;  // long immediate
        #1;
        if (o_num_ext_words !== 2'd2) $fatal(1, "#0xLONG: ext words mismatch");
        $display("[EA Mode 7 / Reg 4] PASS");

        //--------- Mode 7 / Reg 5: Reserved ---------
        $display("[EA Mode 7 / Reg 5] Reserved");
        ea_mode = 3'b111;
        ea_reg = 3'b101;
        ext1 = 16'h0000;
        size = 2'b01;
        #1;
        if (o_illegal !== 1'b1) $fatal(1, "Mode 7/Reg 5: should be illegal");
        $display("[EA Mode 7 / Reg 5] PASS");

        //--------- Mode 7 / Reg 6: Reserved ---------
        $display("[EA Mode 7 / Reg 6] Reserved");
        ea_mode = 3'b111;
        ea_reg = 3'b110;
        #1;
        if (o_illegal !== 1'b1) $fatal(1, "Mode 7/Reg 6: should be illegal");
        $display("[EA Mode 7 / Reg 6] PASS");

        //--------- Mode 7 / Reg 7: Reserved ---------
        $display("[EA Mode 7 / Reg 7] Reserved");
        ea_mode = 3'b111;
        ea_reg = 3'b111;
        #1;
        if (o_illegal !== 1'b1) $fatal(1, "Mode 7/Reg 7: should be illegal");
        $display("[EA Mode 7 / Reg 7] PASS");

        $display("");
        $display("[mot_68000_ea_tb] PASS: all 14 addressing modes verified");
        $finish;
    end

endmodule : mot_68000_ea_tb
`default_nettype wire
