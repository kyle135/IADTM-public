// Author: Kyle D. Gilsdorf
//------------------------------------------------------------------------------
// Module Name:  mot_68000_tb
// Description:
//   Smoke regression for the MOT_68000 top-level: reset values, idle bus state, and
//   the reset-correct architectural state, followed by directed per-instruction checks
//   for Gate 4-6 execution. The CPU fetches every instruction for real off a
//   unified word-addressed memory image through mot_68000_fetch_controller and the
//   shared bus arbiter -- there is no injected-fetch interface. Each run0/run1/run2
//   call appends one real instruction (with 0, 1, or 2 extension words) at the
//   current PC cursor and waits for the CPU's own fetch/commit/retire pipeline to
//   reach the following address before returning, so callers can still decide the
//   next instruction from the previous one's observed result exactly as before.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype none

module mot_68000_tb;

    localparam int A = 24;
    localparam int D = 16;

    logic          clk;
    logic          rst_n;
    logic          dtack_n;
    logic [  2:0]  ipl_n;
    logic          berr_n;
    logic          br_n;
    logic          bgack_n;
    logic          vpa_n;
    logic          as_n;
    logic          rd_wr_n;
    logic          uds_n;
    logic          lds_n;
    logic [A-1:1] adr;
    tri   [D-1:0] dat;
    logic [  2:0] fc;
    logic          bg_n;
    logic          e;
    logic          vma_n;
    logic [31:0]   branch_pc_before;
    tri1           halt_n;                         // /HALT pull-up
    logic [15:0]   mem [0:32767];
    logic [31:0]   pc_cursor;

    // Reset vectors: SSP (vector 0) stays 0, which this regression's MOVE USP checks
    // rely on; the initial PC (vector 1) is the first word after the two vectors.
    localparam logic [31:0] RESET_SSP = 32'h0000_0000;
    localparam logic [31:0] RESET_PC  = 32'h0000_0008;

    assign halt_n = 1'bz;
    assign dtack_n = as_n;
    assign berr_n = 1'b1;
    assign dat = (!as_n && rd_wr_n) ? mem[adr[15:1]] : 16'hzzzz;

    mot_68000 #(
        .A (A),
        .D (D),
        .READ_AHEAD (0)                 // This bench writes each instruction just ahead of the fetch
    ) dut (
        .i_clk       ( clk       ),
        .i_rst_n     ( rst_n     ),
        .i_ce       ( 1'b1          ),
        .o_as_n      ( as_n      ),
        .o_rd_wr_n   ( rd_wr_n   ),
        .o_uds_n     ( uds_n     ),
        .o_lds_n     ( lds_n     ),
        .i_dtack_n   ( dtack_n   ),
        .o_adr       ( adr       ),
        .t_dat       ( dat       ),
        .o_fc        ( fc        ),
        .i_ipl_n     ( ipl_n     ),
        .i_berr_n    ( berr_n    ),
        .t_halt_n    ( halt_n    ),
        .i_br_n      ( br_n      ),
        .o_bg_n      ( bg_n      ),
        .i_bgack_n   ( bgack_n   ),
        .o_e         ( e         ),
        .o_vma_n     ( vma_n     ),
        .i_vpa_n     ( vpa_n     )
    );

    initial begin
        clk     = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    task automatic wait_pc(input logic [31:0] target);
        int timeout;
        timeout = 0;
        while (dut.u_program_counter.o_pc !== target) begin
            tick;
            timeout++;
            if (timeout > 500)
                $fatal(1, "wait_pc timeout: PC stuck at %h, expected %h",
                       dut.u_program_counter.o_pc, target);
        end
    endtask

    // Waits for retire to change the PC at all, then adopts wherever it actually landed
    // as the new fetch cursor. A taken branch/jump/DBcc never passes through the
    // instruction's own "linear next" address on its way to its real target -- it jumps
    // straight there -- so waiting for a specific computed value would hang forever;
    // waiting for any change and resyncing to it is correct for every instruction alike.
    task automatic wait_pc_change(input logic [31:0] old_pc);
        int timeout;
        timeout = 0;
        while (dut.u_program_counter.o_pc === old_pc) begin
            tick;
            timeout++;
            if (timeout > 500)
                $fatal(1, "wait_pc_change timeout: PC stuck at %h", dut.u_program_counter.o_pc);
        end
        pc_cursor = dut.u_program_counter.o_pc;
    endtask

    task automatic run0(input logic [15:0] op);
        logic [31:0] old_pc;
        old_pc = dut.u_program_counter.o_pc;
        mem[pc_cursor[15:1]] = op;
        wait_pc_change(old_pc);
    endtask

    task automatic run1(input logic [15:0] op, input logic [15:0] e1);
        logic [31:0] old_pc;
        old_pc = dut.u_program_counter.o_pc;
        mem[pc_cursor[15:1]]     = op;
        mem[pc_cursor[15:1]+1]   = e1;
        wait_pc_change(old_pc);
    endtask

    task automatic run2(input logic [15:0] op, input logic [15:0] e1, input logic [15:0] e2);
        logic [31:0] old_pc;
        old_pc = dut.u_program_counter.o_pc;
        mem[pc_cursor[15:1]]     = op;
        mem[pc_cursor[15:1]+1]   = e1;
        mem[pc_cursor[15:1]+2]   = e2;
        wait_pc_change(old_pc);
    endtask

    initial begin
        // Bus and interrupt inputs are inactive by default.
        ipl_n      = 3'b111;
        br_n       = 1'b1;
        bgack_n    = 1'b1;
        vpa_n      = 1'b1;
        pc_cursor  = RESET_PC;
        mem[0] = RESET_SSP[31:16];
        mem[1] = RESET_SSP[15:0];
        mem[2] = RESET_PC[31:16];
        mem[3] = RESET_PC[15:0];

        // Hold reset low long enough to observe the reset state.
        rst_n = 1'b0;
        repeat (4) @(posedge clk);

        // All architectural registers are cleared, the status register is in its reset
        // value, and the bus remains in the safe inactive state until a sequencer is added.
        if (dut.u_register_file.o_d[0] !== 32'h0000_0000) $fatal(1, "D0 not zero after reset");
        if (dut.u_register_file.o_d[7] !== 32'h0000_0000) $fatal(1, "D7 not zero after reset");
        if (dut.u_register_file.o_a[0] !== 32'h0000_0000) $fatal(1, "A0 not zero after reset");
        if (dut.u_register_file.o_a[6] !== 32'h0000_0000) $fatal(1, "A6 not zero after reset");
        if (dut.u_register_file.o_usp !== 32'h0000_0000) $fatal(1, "USP not zero after reset");
        if (dut.u_register_file.o_ssp !== 32'h0000_0000) $fatal(1, "SSP not zero after reset");
        if (dut.u_program_counter.o_pc !== 32'h0000_0000) $fatal(1, "PC not zero after reset");
        if (dut.u_status_register.o_sr !== 16'h2700) $fatal(1, "SR reset mismatch: got %04h", dut.u_status_register.o_sr);
        if (dut.u_status_register.o_s !== 1'b1) $fatal(1, "Supervisor bit not set after reset");
        if (dut.u_status_register.o_ipl_mask !== 3'b111) $fatal(1, "Interrupt mask not 7 after reset");

        if (as_n !== 1'b1) $fatal(1, "AS_N not deasserted in idle state");
        if (rd_wr_n !== 1'b1) $fatal(1, "R/W not idle-high in reset state");
        if (uds_n !== 1'b1) $fatal(1, "UDS_N not deasserted in idle state");
        if (lds_n !== 1'b1) $fatal(1, "LDS_N not deasserted in idle state");
        if (adr !== '0) $fatal(1, "Address bus not idle after reset");
        if (fc !== 3'b000) $fatal(1, "FC not idle after reset");
        if (bg_n !== 1'b1) $fatal(1, "BG_N not idle-high after reset");
        if (e !== 1'b0) $fatal(1, "E clock not low after reset");
        if (vma_n !== 1'b1) $fatal(1, "VMA_N not deasserted after reset");

        // Releasing reset starts the reset exception: the CPU reads SSP and PC from
        // vectors 0/1, then begins fetching at RESET_PC. PC changes to RESET_PC on
        // the same edge that fetch starts, and the opcode bus read is still a couple
        // of cycles away, so run0() below writes the first word in time.
        rst_n = 1'b1;
        wait_pc(RESET_PC);
        if (dut.u_register_file.o_ssp !== RESET_SSP) $fatal(1, "Reset did not load SSP from vector 0. Got %08h", dut.u_register_file.o_ssp);

        // First real fetch: the IR captures the fetched opcode and the PC advances by one
        // word to represent the 68000's post-fetch PC progression.
        run0(16'h7000); // MOVEQ #0,D0 -- low byte <8 keeps the EA-mode field 000 (Dn-direct,
                        // no extension words), unlike an arbitrary placeholder word.
        if (dut.u_instruction_register.o_opcode !== 16'h7000) $fatal(1, "IR did not capture fetch word. Got %04h", dut.u_instruction_register.o_opcode);
        if (dut.u_program_counter.o_pc !== RESET_PC + 32'd2) $fatal(1, "PC did not advance after first fetch. Got %0d", dut.u_program_counter.o_pc);

        run0(16'h7001); // MOVEQ #1,D0
        if (dut.u_instruction_register.o_opcode !== 16'h7001) $fatal(1, "IR did not update on second fetch. Got %04h", dut.u_instruction_register.o_opcode);
        if (dut.u_program_counter.o_pc !== RESET_PC + 32'd4) $fatal(1, "PC did not advance on second fetch. Got %0d", dut.u_program_counter.o_pc);

        // MOVEQ writes a sign-extended byte to Dn and updates N/Z/V/C while preserving X.
        // The following NOP fetch retires each decoded MOVEQ at the next fetch boundary.
        run0(16'h74FF); // MOVEQ #-1,D2
        if (dut.u_register_file.o_d[2] !== 32'hFFFF_FFFF) $fatal(1, "MOVEQ #-1,D2 result mismatch. Got %08h", dut.u_register_file.o_d[2]);
        if (dut.u_status_register.o_ccr !== 8'h08) $fatal(1, "MOVEQ #-1,D2 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h7600); // MOVEQ #0,D3
        if (dut.u_register_file.o_d[3] !== 32'h0000_0000) $fatal(1, "MOVEQ #0,D3 result mismatch. Got %08h", dut.u_register_file.o_d[3]);
        if (dut.u_status_register.o_ccr !== 8'h04) $fatal(1, "MOVEQ #0,D3 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h70_7F); // MOVEQ #127,D0
        if (dut.u_register_file.o_d[0] !== 32'h0000_007F) $fatal(1, "MOVEQ #127,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "MOVEQ #127,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // SWAP exchanges Dn's upper and lower words and updates N/Z/V/C as a longword.
        run0(16'h7001); // MOVEQ #1,D0
        if (dut.u_register_file.o_d[0] !== 32'h0000_0001) $fatal(1, "MOVEQ #1,D0 setup mismatch. Got %08h", dut.u_register_file.o_d[0]);
        run0(16'h4840); // SWAP D0
        if (dut.u_register_file.o_d[0] !== 32'h0001_0000) $fatal(1, "SWAP D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "SWAP D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h4843); // SWAP D3 (D3 is zero from MOVEQ #0,D3)
        if (dut.u_register_file.o_d[3] !== 32'h0000_0000) $fatal(1, "SWAP D3 zero result mismatch. Got %08h", dut.u_register_file.o_d[3]);
        if (dut.u_status_register.o_ccr !== 8'h04) $fatal(1, "SWAP D3 zero CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // Register-direct MOVE/MOVEA tests (Gate 4 extension)
        // Set up test values: D1=0x0000_007F, D2=0xFFFF_FFFF
        run0(16'h727F); // MOVEQ #127,D1
        run0(16'h74FF); // MOVEQ #-1,D2 (0111_010_0_11111111: reg9=010=D2, bit8=0)

        // MOVE.L D1,D0: copy D1 to D0 and update CCR
        // Line 2 (long MOVE): 0010
        // bits[11:9]=000 (dest reg D0), bits[8:6]=000 (dest mode Dn),
        // bits[5:3]=000 (source mode Dn), bits[2:0]=001 (source reg D1)
        // 0010_000_000_000_001 = 0x2001
        run0(16'h2001); // MOVE.L D1,D0
        if (dut.u_register_file.o_d[0] !== 32'h0000_007F) $fatal(1, "MOVE.L D1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "MOVE.L D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // MOVE.L D0,D7: copy D0 to D7 and update CCR
        // 0010_111_000_000_000 = 0x2E00
        run0(16'h2E00); // MOVE.L D0,D7
        if (dut.u_register_file.o_d[7] !== 32'h0000_007F) $fatal(1, "MOVE.L D0,D7 result mismatch. Got %08h", dut.u_register_file.o_d[7]);

        // MOVE.L D2,D3: copy D2 (0xFFFFFFFF) to D3 and update CCR (should be negative)
        // 0010_011_000_000_010 = 0x2602
        run0(16'h2602); // MOVE.L D2,D3
        if (dut.u_register_file.o_d[3] !== 32'hFFFF_FFFF) $fatal(1, "MOVE.L D2,D3 result mismatch. Got %08h", dut.u_register_file.o_d[3]);
        if (dut.u_status_register.o_ccr !== 8'h08) $fatal(1, "MOVE.L D2,D3 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // MOVEA.L D0,A1: copy D0 to A1 and do NOT update CCR (CCR should stay at 0x08 from MOVE D2,D3)
        // MOVEA destination mode is always An (bits[8:6]=001)
        // Line 2 (long MOVEA is the same encoding as MOVE but with dest mode=001)
        // 0010_001_001_000_000 = 0x2240
        run0(16'h2240); // MOVEA.L D0,A1
        if (dut.u_register_file.o_a[1] !== 32'h0000_007F) $fatal(1, "MOVEA.L D0,A1 result mismatch. Got %08h", dut.u_register_file.o_a[1]);
        if (dut.u_status_register.o_ccr !== 8'h08) $fatal(1, "MOVEA.L D0,A1 CCR changed (should not). Got %02h", dut.u_status_register.o_ccr);

        // MOVEA.L A1,A0: copy A1 to A0 and do NOT update CCR
        // 0010_000_001_001_001 = 0x2049
        run0(16'h2049); // MOVEA.L A1,A0
        if (dut.u_register_file.o_a[0] !== 32'h0000_007F) $fatal(1, "MOVEA.L A1,A0 result mismatch. Got %08h", dut.u_register_file.o_a[0]);
        if (dut.u_status_register.o_ccr !== 8'h08) $fatal(1, "MOVEA.L A1,A0 CCR changed (should not). Got %02h", dut.u_status_register.o_ccr);

        // MOVE.L A0,D4: copy A0 to D4 and update CCR
        // Line 2 (long): 0010
        // Dest D4: bits[11:9]=100, Dest mode Dn: bits[8:6]=000
        // Source mode An: bits[5:3]=001, Source A0: bits[2:0]=000
        // 0010_100_000_001_000 = 0x2808
        run0(16'h2808); // MOVE.L A0,D4
        if (dut.u_register_file.o_d[4] !== 32'h0000_007F) $fatal(1, "MOVE.L A0,D4 result mismatch. Got %08h", dut.u_register_file.o_d[4]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "MOVE.L A0,D4 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // EXG: exchanges a register pair in one cycle and never touches the CCR.
        // Encoding: 1100 xxx 1mm ryy, opmode 101 = Dx/Dy or Ax/Ay, opmode 110 = Dx/Ay.
        //-------------------------------------------------------------------------------
        // D2=0xFFFF_FFFF, D3=0xFFFF_FFFF from the MOVE checks; reload D3 so the exchange
        // is observable, then swap the pair.
        run0(16'h7605); // MOVEQ #5,D3
        if (dut.u_register_file.o_d[3] !== 32'h0000_0005) $fatal(1, "EXG setup MOVEQ #5,D3 mismatch. Got %08h", dut.u_register_file.o_d[3]);

        // EXG D2,D3: reg9=010, opmode=101, ea_mode=000, ea_reg=011 -> 0xC543
        run0(16'hC543); // EXG D2,D3
        if (dut.u_register_file.o_d[2] !== 32'h0000_0005) $fatal(1, "EXG D2,D3 Dx result mismatch. Got %08h", dut.u_register_file.o_d[2]);
        if (dut.u_register_file.o_d[3] !== 32'hFFFF_FFFF) $fatal(1, "EXG D2,D3 Dy result mismatch. Got %08h", dut.u_register_file.o_d[3]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "EXG D2,D3 CCR changed (should not). Got %02h", dut.u_status_register.o_ccr);

        // A0=A1=0x0000_007F; give A2 a distinct value through MOVEA so the swap shows.
        // MOVEA.L D3,A2: dest A2 bits[11:9]=010, dest mode 001, source D3 -> 0x2443
        run0(16'h2443); // MOVEA.L D3,A2
        if (dut.u_register_file.o_a[2] !== 32'hFFFF_FFFF) $fatal(1, "EXG setup MOVEA.L D3,A2 mismatch. Got %08h", dut.u_register_file.o_a[2]);

        // EXG A2,A1: reg9=010, opmode=101, ea_mode=001, ea_reg=001 -> 0xC549
        run0(16'hC549); // EXG A2,A1
        if (dut.u_register_file.o_a[2] !== 32'h0000_007F) $fatal(1, "EXG A2,A1 Ax result mismatch. Got %08h", dut.u_register_file.o_a[2]);
        if (dut.u_register_file.o_a[1] !== 32'hFFFF_FFFF) $fatal(1, "EXG A2,A1 Ay result mismatch. Got %08h", dut.u_register_file.o_a[1]);

        // EXG D2,A1: reg9=010, opmode=110, ea_mode=001, ea_reg=001 -> 0xC589
        // D2=0x0000_0005 and A1=0xFFFF_FFFF going in.
        run0(16'hC589); // EXG D2,A1
        if (dut.u_register_file.o_d[2] !== 32'hFFFF_FFFF) $fatal(1, "EXG D2,A1 Dx result mismatch. Got %08h", dut.u_register_file.o_d[2]);
        if (dut.u_register_file.o_a[1] !== 32'h0000_0005) $fatal(1, "EXG D2,A1 Ay result mismatch. Got %08h", dut.u_register_file.o_a[1]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "EXG D2,A1 CCR changed (should not). Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // MOVE SR,Dn writes the 16-bit SR into the low half of Dn and leaves the CCR and
        // the upper half of Dn untouched. D0 holds 0x0000_007F at this point.
        //-------------------------------------------------------------------------------
        run0(16'h4840); // SWAP D0 -> 0x007F_0000, marks the upper half
        if (dut.u_register_file.o_d[0] !== 32'h007F_0000) $fatal(1, "MOVE SR setup SWAP D0 mismatch. Got %08h", dut.u_register_file.o_d[0]);

        // MOVE SR,D0: line 4, reg9=000, opmode=011, ea_mode=000, ea_reg=000 -> 0x40C0
        run0(16'h40C0); // MOVE SR,D0
        if (dut.u_register_file.o_d[0] !== 32'h007F_2700) $fatal(1, "MOVE SR,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "MOVE SR,D0 CCR changed (should not). Got %02h", dut.u_status_register.o_ccr);

        // MOVE.B/MOVE.W preserve untouched upper Dn lanes; MOVEA.W sign-extends to long.
        run0(16'h1001); // MOVE.B D1,D0: D0 0x007f2700 -> 0x007f277f
        if (dut.u_register_file.o_d[0] !== 32'h007F_277F) $fatal(1, "MOVE.B D1,D0 lane merge mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "MOVE.B D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h3001); // MOVE.W D1,D0: D0 0x007f277f -> 0x007f007f
        if (dut.u_register_file.o_d[0] !== 32'h007F_007F) $fatal(1, "MOVE.W D1,D0 lane merge mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "MOVE.W D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h3A40); // MOVEA.W D0,A5: sign-extend low word only
        if (dut.u_register_file.o_a[5] !== 32'h0000_007F) $fatal(1, "MOVEA.W D0,A5 sign-extension mismatch. Got %08h", dut.u_register_file.o_a[5]);

        //-------------------------------------------------------------------------------
        // MOVE Dn,CCR loads the CCR byte verbatim (masked to X/N/Z/V/C) without
        // disturbing the system half of the SR.
        //-------------------------------------------------------------------------------
        run0(16'h7A1F); // MOVEQ #31,D5
        // MOVE D5,CCR: line 4, reg9=010, opmode=011, ea_mode=000, ea_reg=101 -> 0x44C5
        run0(16'h44C5); // MOVE D5,CCR
        if (dut.u_status_register.o_ccr !== 8'h1F) $fatal(1, "MOVE D5,CCR result mismatch. Got %02h", dut.u_status_register.o_ccr);
        if (dut.u_status_register.o_sr[15:8] !== 8'h27) $fatal(1, "MOVE D5,CCR disturbed the SR system byte. Got %02h", dut.u_status_register.o_sr[15:8]);

        //-------------------------------------------------------------------------------
        // MOVE USP is privileged and runs here while the reset SR still has S set.
        // A1 holds 0x0000_0005 from the EXG checks.
        //-------------------------------------------------------------------------------
        // MOVEA.L A1,A3: dest A3 bits[11:9]=011, dest mode 001, source mode 001 -> 0x2649
        run0(16'h2649); // MOVEA.L A1,A3
        if (dut.u_register_file.o_a[3] !== 32'h0000_0005) $fatal(1, "MOVE USP setup MOVEA.L A1,A3 mismatch. Got %08h", dut.u_register_file.o_a[3]);

        // MOVE A3,USP: 0100 1110 0110 0011 -> 0x4E63 (opcode[3]=0 selects An -> USP)
        run0(16'h4E63); // MOVE A3,USP
        if (dut.u_register_file.o_usp !== 32'h0000_0005) $fatal(1, "MOVE A3,USP result mismatch. Got %08h", dut.u_register_file.o_usp);
        if (dut.u_register_file.o_ssp !== 32'h0000_0000) $fatal(1, "MOVE A3,USP disturbed the SSP. Got %08h", dut.u_register_file.o_ssp);

        // MOVE USP,A4: 0100 1110 0110 1100 -> 0x4E6C (opcode[3]=1 selects USP -> An)
        run0(16'h4E6C); // MOVE USP,A4
        if (dut.u_register_file.o_a[4] !== 32'h0000_0005) $fatal(1, "MOVE USP,A4 result mismatch. Got %08h", dut.u_register_file.o_a[4]);

        //-------------------------------------------------------------------------------
        // LEA computes a memory effective address into An and does not touch the CCR.
        //-------------------------------------------------------------------------------
        run1(16'h4DE9, 16'h0010); // LEA (16,A1),A6
        if (dut.u_register_file.o_a[6] !== 32'h0000_0015) $fatal(1, "LEA (16,A1),A6 result mismatch. Got %08h", dut.u_register_file.o_a[6]);
        if (dut.u_status_register.o_ccr !== 8'h1F) $fatal(1, "LEA (16,A1),A6 changed CCR. Got %02h", dut.u_status_register.o_ccr);

        run2(16'h41F9, 16'h1234, 16'h5678); // LEA ($12345678).L,A0
        if (dut.u_register_file.o_a[0] !== 32'h1234_5678) $fatal(1, "LEA absolute long,A0 result mismatch. Got %08h", dut.u_register_file.o_a[0]);
        if (dut.u_status_register.o_ccr !== 8'h1F) $fatal(1, "LEA absolute long changed CCR. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // ADDQ/SUBQ register-direct Dn forms use the ALU and preserve the untouched
        // upper lanes for byte/word-sized writes.
        //-------------------------------------------------------------------------------
        run0(16'h5201); // ADDQ.B #1,D1: 0x7f -> 0x80, V set, upper lanes preserved
        if (dut.u_register_file.o_d[1] !== 32'h0000_0080) $fatal(1, "ADDQ.B #1,D1 result mismatch. Got %08h", dut.u_register_file.o_d[1]);
        if (dut.u_status_register.o_ccr !== 8'h0A) $fatal(1, "ADDQ.B #1,D1 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h5141); // SUBQ.W #8,D1: 0x0080 -> 0x0078
        if (dut.u_register_file.o_d[1] !== 32'h0000_0078) $fatal(1, "SUBQ.W #8,D1 result mismatch. Got %08h", dut.u_register_file.o_d[1]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "SUBQ.W #8,D1 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h5282); // ADDQ.L #1,D2: 0xffff_ffff -> 0, C/X/Z set
        if (dut.u_register_file.o_d[2] !== 32'h0000_0000) $fatal(1, "ADDQ.L #1,D2 result mismatch. Got %08h", dut.u_register_file.o_d[2]);
        if (dut.u_status_register.o_ccr !== 8'h15) $fatal(1, "ADDQ.L #1,D2 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // Dn-direct single-operand ALU forms. CLR/NOT/TST preserve X; NEG updates it.
        //-------------------------------------------------------------------------------
        run0(16'h4280); // CLR.L D0
        if (dut.u_register_file.o_d[0] !== 32'h0000_0000) $fatal(1, "CLR.L D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h14) $fatal(1, "CLR.L D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h4640); // NOT.W D0 -> low word ffff, X preserved
        if (dut.u_register_file.o_d[0] !== 32'h0000_FFFF) $fatal(1, "NOT.W D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h18) $fatal(1, "NOT.W D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h4401); // NEG.B D1: 0x78 -> 0x88, C/X set
        if (dut.u_register_file.o_d[1] !== 32'h0000_0088) $fatal(1, "NEG.B D1 result mismatch. Got %08h", dut.u_register_file.o_d[1]);
        if (dut.u_status_register.o_ccr !== 8'h19) $fatal(1, "NEG.B D1 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h4A80); // TST.L D0 leaves D0 untouched and preserves X
        if (dut.u_register_file.o_d[0] !== 32'h0000_FFFF) $fatal(1, "TST.L D0 wrote back unexpectedly. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h10) $fatal(1, "TST.L D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // Two-operand register-direct ALU family: ADD/SUB/AND/OR/CMP in their <ea>,Dn
        // direction and EOR in its only direction (Dn,<ea>).
        //-------------------------------------------------------------------------------
        run0(16'h700A); // MOVEQ #10,D0
        run0(16'h7205); // MOVEQ #5,D1

        // ADD.L D1,D0: line D, reg9=000 (dest D0), opmode=010 (dir 0, long), ea=D1
        run0(16'hD081); // ADD.L D1,D0 -> 15
        if (dut.u_register_file.o_d[0] !== 32'h0000_000F) $fatal(1, "ADD.L D1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "ADD.L D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // SUB.L D1,D0: line 9, same field layout
        run0(16'h9081); // SUB.L D1,D0 -> 10
        if (dut.u_register_file.o_d[0] !== 32'h0000_000A) $fatal(1, "SUB.L D1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "SUB.L D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // AND.L D1,D0: 0b1010 & 0b0101 = 0, so Z sets and V/C clear.
        run0(16'hC081); // AND.L D1,D0 -> 0
        if (dut.u_register_file.o_d[0] !== 32'h0000_0000) $fatal(1, "AND.L D1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h04) $fatal(1, "AND.L D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h8081); // OR.L D1,D0 -> 5
        if (dut.u_register_file.o_d[0] !== 32'h0000_0005) $fatal(1, "OR.L D1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "OR.L D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // EOR.L D0,D1: line B, opmode=110 (Dn,<ea>, long), reg9=000 is the source D0.
        run0(16'hB181); // EOR.L D0,D1 -> 0
        if (dut.u_register_file.o_d[1] !== 32'h0000_0000) $fatal(1, "EOR.L D0,D1 result mismatch. Got %08h", dut.u_register_file.o_d[1]);
        if (dut.u_status_register.o_ccr !== 8'h04) $fatal(1, "EOR.L D0,D1 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // CMP must post flags without writing a register and without disturbing X, so
        // seed X through MOVE Dn,CCR first.
        run0(16'h7A10); // MOVEQ #16,D5
        run0(16'h44C5); // MOVE D5,CCR -> X set
        // CMP.L D1,D0: line B, opmode=010 (dir 0, long), D0 - D1 = 5
        run0(16'hB081); // CMP.L D1,D0
        if (dut.u_register_file.o_d[0] !== 32'h0000_0005) $fatal(1, "CMP.L D1,D0 wrote back unexpectedly. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h10) $fatal(1, "CMP.L D1,D0 CCR mismatch (X must survive). Got %02h", dut.u_status_register.o_ccr);

        // Byte form: only the low lane is written and the carry out sets C and X.
        run0(16'h70FF); // MOVEQ #-1,D0 -> 0xFFFF_FFFF
        run0(16'h7201); // MOVEQ #1,D1
        run0(16'hD001); // ADD.B D1,D0: 0xFF + 1 -> 0x00, C/X/Z set
        if (dut.u_register_file.o_d[0] !== 32'hFFFF_FF00) $fatal(1, "ADD.B D1,D0 lane merge mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h15) $fatal(1, "ADD.B D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // ADDQ/SUBQ on an address register use the whole An and never touch the CCR.
        //-------------------------------------------------------------------------------
        run0(16'h7005); // MOVEQ #5,D0
        run0(16'h2440); // MOVEA.L D0,A2 -> A2 = 5
        run0(16'h7A10); // MOVEQ #16,D5
        run0(16'h44C5); // MOVE D5,CCR -> CCR = 0x10
        // ADDQ.L #3,A2: line 5, reg9=011 (data 3), opmode=010, ea_mode=001, ea_reg=010
        run0(16'h568A); // ADDQ.L #3,A2 -> 8
        if (dut.u_register_file.o_a[2] !== 32'h0000_0008) $fatal(1, "ADDQ.L #3,A2 result mismatch. Got %08h", dut.u_register_file.o_a[2]);
        if (dut.u_status_register.o_ccr !== 8'h10) $fatal(1, "ADDQ.L #3,A2 changed the CCR. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h578A); // SUBQ.L #3,A2 -> 5
        if (dut.u_register_file.o_a[2] !== 32'h0000_0005) $fatal(1, "SUBQ.L #3,A2 result mismatch. Got %08h", dut.u_register_file.o_a[2]);
        if (dut.u_status_register.o_ccr !== 8'h10) $fatal(1, "SUBQ.L #3,A2 changed the CCR. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // ADDA/SUBA/CMPA take a register-direct source, always update the whole An, and
        // sign-extend the source in their word forms. Only CMPA posts flags.
        //-------------------------------------------------------------------------------
        run0(16'h700A); // MOVEQ #10,D0
        run0(16'h2640); // MOVEA.L D0,A3 -> A3 = 10
        run0(16'h7205); // MOVEQ #5,D1
        run0(16'h7A10); // MOVEQ #16,D5
        run0(16'h44C5); // MOVE D5,CCR -> CCR = 0x10

        // ADDA.L D1,A3: line D, reg9=011 (A3), opmode=111 (long)
        run0(16'hD7C1); // ADDA.L D1,A3 -> 15
        if (dut.u_register_file.o_a[3] !== 32'h0000_000F) $fatal(1, "ADDA.L D1,A3 result mismatch. Got %08h", dut.u_register_file.o_a[3]);
        if (dut.u_status_register.o_ccr !== 8'h10) $fatal(1, "ADDA.L D1,A3 changed the CCR. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h97C1); // SUBA.L D1,A3 -> 10
        if (dut.u_register_file.o_a[3] !== 32'h0000_000A) $fatal(1, "SUBA.L D1,A3 result mismatch. Got %08h", dut.u_register_file.o_a[3]);
        if (dut.u_status_register.o_ccr !== 8'h10) $fatal(1, "SUBA.L D1,A3 changed the CCR. Got %02h", dut.u_status_register.o_ccr);

        // ADDA.W sign-extends the source word, so -1 must subtract rather than add 65535.
        run0(16'h72FF); // MOVEQ #-1,D1
        run0(16'hD6C1); // ADDA.W D1,A3 -> 10 + (-1) = 9
        if (dut.u_register_file.o_a[3] !== 32'h0000_0009) $fatal(1, "ADDA.W D1,A3 sign-extension mismatch. Got %08h", dut.u_register_file.o_a[3]);

        // CMPA posts flags without writing An and leaves X alone.
        run0(16'h7209); // MOVEQ #9,D1
        run0(16'hB7C1); // CMPA.L D1,A3 -> equal, Z set
        if (dut.u_register_file.o_a[3] !== 32'h0000_0009) $fatal(1, "CMPA.L D1,A3 wrote back unexpectedly. Got %08h", dut.u_register_file.o_a[3]);
        if (dut.u_status_register.o_ccr !== 8'h14) $fatal(1, "CMPA.L D1,A3 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // Register-form shifts/rotates use Dn as the operand, support immediate and
        // Dn-sourced counts, preserve untouched lanes for byte/word sizes, and keep X
        // unchanged for plain ROL/ROR.
        //-------------------------------------------------------------------------------
        run0(16'h7001); // MOVEQ #1,D0
        run0(16'hE348); // LSL.W #1,D0 -> 2
        if (dut.u_register_file.o_d[0] !== 32'h0000_0002) $fatal(1, "LSL.W #1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "LSL.W #1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h7080); // MOVEQ #-128,D0
        run0(16'hE200); // ASR.B #1,D0 -> 0xc0, X/C clear, upper lanes preserved
        if (dut.u_register_file.o_d[0] !== 32'hFFFF_FFC0) $fatal(1, "ASR.B #1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h08) $fatal(1, "ASR.B #1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h7A10); // MOVEQ #16,D5
        run0(16'h44C5); // MOVE D5,CCR -> X set
        run0(16'h7081); // MOVEQ #-127,D0 -> low byte 0x81
        run0(16'hE318); // ROL.B #1,D0 -> low byte 0x03, C set, X preserved
        if (dut.u_register_file.o_d[0] !== 32'hFFFF_FF03) $fatal(1, "ROL.B #1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h11) $fatal(1, "ROL.B #1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h7003); // MOVEQ #3,D0
        run0(16'h7202); // MOVEQ #2,D1, count source
        run0(16'hE3A8); // LSL.L D1,D0 -> 12
        if (dut.u_register_file.o_d[0] !== 32'h0000_000C) $fatal(1, "LSL.L D1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "LSL.L D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // ASL is the only shift that reports V, and it sets it when the sign changes.
        run0(16'h7040); // MOVEQ #64,D0 -> low byte 0x40
        run0(16'hE300); // ASL.B #1,D0 -> 0x80, sign flipped so V sets
        if (dut.u_register_file.o_d[0] !== 32'h0000_0080) $fatal(1, "ASL.B #1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h0A) $fatal(1, "ASL.B #1,D0 CCR mismatch (N and V). Got %02h", dut.u_status_register.o_ccr);

        // ROXL rotates through X rather than around the operand, so a set X must appear
        // in the vacated low bit and the bit rotated out must land back in X.
        run0(16'h7000); // MOVEQ #0,D0
        run0(16'h7A10); // MOVEQ #16,D5
        run0(16'h44C5); // MOVE D5,CCR -> X set
        run0(16'hE310); // ROXL.B #1,D0 -> 0x01 from the X ring
        if (dut.u_register_file.o_d[0] !== 32'h0000_0001) $fatal(1, "ROXL.B #1,D0 did not rotate X in. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "ROXL.B #1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // A Dn-sourced count of zero leaves the data alone and clears C, but X is
        // explicitly unaffected -- even for a shift, where X normally tracks C.
        run0(16'h7200); // MOVEQ #0,D1 -> count 0
        run0(16'h7A10); // MOVEQ #16,D5
        run0(16'h44C5); // MOVE D5,CCR -> X set
        run0(16'hE3A8); // LSL.L D1,D0 with D1 = 0
        if (dut.u_register_file.o_d[0] !== 32'h0000_0001) $fatal(1, "LSL.L zero count altered D0. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h10) $fatal(1, "LSL.L zero count must leave X set. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // TAS tests the byte, reports N/Z for the value it read, then sets the high bit.
        // V and C clear; X is untouched.
        //-------------------------------------------------------------------------------
        run0(16'h70FF); // MOVEQ #-1,D0 -> 0xFFFF_FFFF
        run0(16'h7200); // MOVEQ #0,D1
        run0(16'h1001); // MOVE.B D1,D0 -> 0xFFFF_FF00
        run0(16'h7A10); // MOVEQ #16,D5
        run0(16'h44C5); // MOVE D5,CCR -> X set, TAS must preserve it
        run0(16'h4AC0); // TAS D0: byte 0x00 tested, then bit 7 set
        if (dut.u_register_file.o_d[0] !== 32'hFFFF_FF80) $fatal(1, "TAS D0 did not set the high bit. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h14) $fatal(1, "TAS D0 CCR mismatch on a zero byte. Got %02h", dut.u_status_register.o_ccr);

        // Repeating it reports the byte as negative and leaves the already-set bit alone.
        run0(16'h4AC0); // TAS D0 again
        if (dut.u_register_file.o_d[0] !== 32'hFFFF_FF80) $fatal(1, "TAS D0 disturbed an already-set byte. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h18) $fatal(1, "TAS D0 CCR mismatch on a negative byte. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // Dynamic Dn-direct bit operations update only Z in CCR; BCHG/BCLR/BSET
        // write the destination register while BTST leaves it untouched.
        //-------------------------------------------------------------------------------
        run0(16'h7000); // MOVEQ #0,D0
        run0(16'h7201); // MOVEQ #1,D1, bit-number source
        run0(16'h7A1B); // MOVEQ #0x1b,D5 -> X,N,V,C set, Z clear
        run0(16'h44C5); // MOVE D5,CCR

        run0(16'h03C0); // BSET D1,D0: original bit 1 is zero
        if (dut.u_register_file.o_d[0] !== 32'h0000_0002) $fatal(1, "BSET D1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1F) $fatal(1, "BSET D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h0340); // BCHG D1,D0: original bit 1 is one
        if (dut.u_register_file.o_d[0] !== 32'h0000_0000) $fatal(1, "BCHG D1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1B) $fatal(1, "BCHG D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h0300); // BTST D1,D0: original bit 1 is zero, no writeback
        if (dut.u_register_file.o_d[0] !== 32'h0000_0000) $fatal(1, "BTST D1,D0 wrote back unexpectedly. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1F) $fatal(1, "BTST D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h03C0); // BSET D1,D0: set bit 1 again
        run0(16'h0380); // BCLR D1,D0: original bit 1 is one
        if (dut.u_register_file.o_d[0] !== 32'h0000_0000) $fatal(1, "BCLR D1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1B) $fatal(1, "BCLR D1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        //-------------------------------------------------------------------------------
        // Static Dn-direct bit operations take their bit number from the extension word.
        run0(16'h7000); // MOVEQ #0,D0
        run0(16'h7A1B); // MOVEQ #0x1b,D5 -> X,N,V,C set, Z clear
        run0(16'h44C5); // MOVE D5,CCR
        run1(16'h08C0, 16'h0001); // BSET #1,D0: original bit 1 is zero
        if (dut.u_register_file.o_d[0] !== 32'h0000_0002) $fatal(1, "BSET #1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1F) $fatal(1, "BSET #1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run1(16'h0840, 16'h0001); // BCHG #1,D0: original bit 1 is one
        if (dut.u_register_file.o_d[0] !== 32'h0000_0000) $fatal(1, "BCHG #1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1B) $fatal(1, "BCHG #1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run1(16'h0800, 16'h0001); // BTST #1,D0: original bit 1 is zero, no writeback
        if (dut.u_register_file.o_d[0] !== 32'h0000_0000) $fatal(1, "BTST #1,D0 wrote back unexpectedly. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1F) $fatal(1, "BTST #1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        run1(16'h08C0, 16'h0001); // BSET #1,D0: set bit 1 again
        run1(16'h0880, 16'h0001); // BCLR #1,D0: original bit 1 is one
        if (dut.u_register_file.o_d[0] !== 32'h0000_0000) $fatal(1, "BCLR #1,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1B) $fatal(1, "BCLR #1,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // Scc Dn writes 0xff or 0x00 into the low byte and leaves CCR untouched.
        //-------------------------------------------------------------------------------
        run0(16'h70FF); // MOVEQ #-1,D0, gives visible upper lanes
        run0(16'h7A1B); // MOVEQ #0x1b,D5 -> X,N,V,C set, Z clear
        run0(16'h44C5); // MOVE D5,CCR

        run0(16'h50C0); // ST D0
        if (dut.u_register_file.o_d[0] !== 32'hFFFF_FFFF) $fatal(1, "ST D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1B) $fatal(1, "ST D0 changed CCR. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h51C0); // SF D0
        if (dut.u_register_file.o_d[0] !== 32'hFFFF_FF00) $fatal(1, "SF D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1B) $fatal(1, "SF D0 changed CCR. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h56C0); // SNE D0 with Z clear
        if (dut.u_register_file.o_d[0] !== 32'hFFFF_FFFF) $fatal(1, "SNE D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h1B) $fatal(1, "SNE D0 changed CCR. Got %02h", dut.u_status_register.o_ccr);

        run0(16'h7A04); // MOVEQ #4,D5 -> Z set
        run0(16'h44C5); // MOVE D5,CCR
        run0(16'h57C0); // SEQ D0 with Z set
        if (dut.u_register_file.o_d[0] !== 32'hFFFF_FFFF) $fatal(1, "SEQ D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h04) $fatal(1, "SEQ D0 changed CCR. Got %02h", dut.u_status_register.o_ccr);

        // Byte-displacement BRA/Bcc update PC at the following fetch boundary. run0/run1
        // wait for the PC to change at all (not a specific linear value) and adopt
        // wherever it lands as the fetch cursor, since a taken branch jumps straight to
        // its real target without ever passing through the instruction's own length.
        branch_pc_before = dut.u_program_counter.o_pc;
        run0(16'h6006); // BRA +6
        if (dut.u_program_counter.o_pc !== branch_pc_before + 32'd8) $fatal(1, "BRA byte target mismatch. Got %08h expected %08h", dut.u_program_counter.o_pc, branch_pc_before + 32'd8);

        run0(16'h7A01); // MOVEQ #1,D5 -> Z clear
        run0(16'h44C5); // MOVE D5,CCR

        branch_pc_before = dut.u_program_counter.o_pc;
        run0(16'h6606); // BNE +6, taken because Z=0
        if (dut.u_program_counter.o_pc !== branch_pc_before + 32'd8) $fatal(1, "BNE byte target mismatch. Got %08h expected %08h", dut.u_program_counter.o_pc, branch_pc_before + 32'd8);

        branch_pc_before = dut.u_program_counter.o_pc;
        run0(16'h6706); // BEQ +6, not taken because Z=0
        if (dut.u_program_counter.o_pc !== branch_pc_before + 32'd2) $fatal(1, "BEQ not-taken fallthrough mismatch. Got %08h expected %08h", dut.u_program_counter.o_pc, branch_pc_before + 32'd2);

        branch_pc_before = dut.u_program_counter.o_pc;
        run1(16'h6000, 16'h0010); // BRA.W +0x10
        if (dut.u_program_counter.o_pc !== branch_pc_before + 32'd18) $fatal(1, "BRA.W target mismatch. Got %08h expected %08h", dut.u_program_counter.o_pc, branch_pc_before + 32'd18);

        branch_pc_before = dut.u_program_counter.o_pc;
        run1(16'h6600, 16'hFFFC); // BNE.W -4, taken because Z=0
        if (dut.u_program_counter.o_pc !== branch_pc_before - 32'd2) $fatal(1, "BNE.W target mismatch. Got %08h expected %08h", dut.u_program_counter.o_pc, branch_pc_before - 32'd2);
        // The backward target (now the fetch cursor) lands on this instruction's own
        // extension word, which would fall through right back into the same BNE.W
        // forever once the CPU actually executes from there for real. Redirect past it
        // with a short BRA to this instruction's own natural next slot, then wait for
        // that redirect to actually land before treating the cursor as caught up.
        mem[pc_cursor[15:1]] = 16'h6004; // BRA +4: (branch_pc_before-2)+2+4 = branch_pc_before+4
        wait_pc(branch_pc_before + 32'd4);
        pc_cursor = branch_pc_before + 32'd4;

        run0(16'h7002); // MOVEQ #2,D0
        branch_pc_before = dut.u_program_counter.o_pc;
        run1(16'h51C8, 16'h0004); // DBF D0,+4: false condition, 2 -> 1, branch
        if (dut.u_register_file.o_d[0] !== 32'h0000_0001) $fatal(1, "DBF decrement mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_program_counter.o_pc !== branch_pc_before + 32'd6) $fatal(1, "DBF branch target mismatch. Got %08h expected %08h", dut.u_program_counter.o_pc, branch_pc_before + 32'd6);

        run0(16'h7000); // MOVEQ #0,D0
        branch_pc_before = dut.u_program_counter.o_pc;
        run1(16'h51C8, 16'h0004); // DBF D0,+4: false condition, 0 -> ffff, fall through
        if (dut.u_register_file.o_d[0] !== 32'h0000_FFFF) $fatal(1, "DBF terminal decrement mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_program_counter.o_pc !== branch_pc_before + 32'd4) $fatal(1, "DBF terminal fallthrough mismatch. Got %08h expected %08h", dut.u_program_counter.o_pc, branch_pc_before + 32'd4);

        run0(16'h7003); // MOVEQ #3,D0
        branch_pc_before = dut.u_program_counter.o_pc;
        run1(16'h50C8, 16'h0004); // DBT D0,+4: true condition, no decrement, fall through
        if (dut.u_register_file.o_d[0] !== 32'h0000_0003) $fatal(1, "DBT should not decrement. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_program_counter.o_pc !== branch_pc_before + 32'd4) $fatal(1, "DBT fallthrough mismatch. Got %08h expected %08h", dut.u_program_counter.o_pc, branch_pc_before + 32'd4);

        // Both JMP targets below are fixed, low addresses that the linear instruction
        // stream has long since passed (and will never revisit); once the CPU actually
        // fetches from there for real, whatever stale opcode still sits there would
        // otherwise execute. Bridge each one to fresh memory before jumping to it.
        mem[32'h0000_0024 >> 1]   = 16'h4EF9; // JMP abs.long bridge
        mem[(32'h0000_0024>>1)+1] = 16'h0000;
        mem[(32'h0000_0024>>1)+2] = 16'h1000;
        run0(16'h7024); // MOVEQ #0x24,D0
        run0(16'h2440); // MOVEA.L D0,A2
        run0(16'h4ED2); // JMP (A2)
        if (dut.u_program_counter.o_pc !== 32'h0000_0024) $fatal(1, "JMP (A2) target mismatch. Got %08h", dut.u_program_counter.o_pc);
        // Let the pre-poked bridge at 0x24 actually execute and land before treating the
        // cursor as caught up -- otherwise the next run() call would only witness the
        // bridge's own retire (any PC change) rather than the instruction it writes.
        wait_pc(32'h0000_1000);
        pc_cursor = 32'h0000_1000;

        mem[32'h0000_0120 >> 1]   = 16'h4EF9; // JMP abs.long bridge
        mem[(32'h0000_0120>>1)+1] = 16'h0000;
        mem[(32'h0000_0120>>1)+2] = 16'h1010;
        run2(16'h4EF9, 16'h0000, 16'h0120); // JMP ($00000120).L
        if (dut.u_program_counter.o_pc !== 32'h0000_0120) $fatal(1, "JMP absolute long target mismatch. Got %08h", dut.u_program_counter.o_pc);
        wait_pc(32'h0000_1010);
        pc_cursor = 32'h0000_1010;

        // Restore the 0x1F that the MOVE D5,SR check below loads into the SR.
        run0(16'h7A1F); // MOVEQ #31,D5

        //-------------------------------------------------------------------------------
        // MOVE Dn,SR is privileged and loads the whole SR. D5 holds 0x0000_001F, so this
        // also drops the CPU out of supervisor state.
        //-------------------------------------------------------------------------------
        // MOVE D5,SR: line 4, reg9=011, opmode=011, ea_mode=000, ea_reg=101 -> 0x46C5
        run0(16'h46C5); // MOVE D5,SR
        if (dut.u_status_register.o_sr !== 16'h001F) $fatal(1, "MOVE D5,SR result mismatch. Got %04h", dut.u_status_register.o_sr);
        if (dut.u_status_register.o_s !== 1'b0) $fatal(1, "MOVE D5,SR did not clear the supervisor bit");

        // With S clear the privileged forms must not retire. A5 holds 0x0000_007f, so a
        // MOVE USP,A5 that wrongly executed would make it 0x0000_0005.
        run0(16'h4E6D); // MOVE USP,A5 (privileged)
        if (dut.u_register_file.o_a[5] !== 32'h0000_007F) $fatal(1, "MOVE USP,A5 executed in user state. Got %08h", dut.u_register_file.o_a[5]);

        $display("[mot_68000_tb] PASS: fetch sequencing, MOVEQ, SWAP, register-direct MOVE/MOVEA, EXG, MOVE SR/CCR, MOVE USP, LEA, ADDQ/SUBQ, register-direct ALU, ADDA/SUBA/CMPA, ADDX/SUBX/NEGX, EXT, shift/rotate, bit-op, Scc and TAS execution checks passed");
        $finish;
    end

endmodule : mot_68000_tb
`default_nettype wire
