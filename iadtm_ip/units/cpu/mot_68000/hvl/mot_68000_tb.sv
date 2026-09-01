//------------------------------------------------------------------------------
// Module Name:  mot_68000_tb
// Description:
//   Smoke regression for the MOT_68000 top-level skeleton. Verifies reset values,
//   idle bus state, and the reset-correct architectural state established in the
//   Gate 1 / Gate 2 implementation.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype wire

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
    logic [D-1:0] dat;
    logic [  2:0] fc;
    logic          bg_n;
    logic          e;
    logic          vma_n;
    logic [15:0]   fetch_word;
    logic          fetch_en;
    logic [15:0]   ext1;
    logic [15:0]   ext2;
    tri            halt_n;

    // The DUT keeps the bus in a neutral idle state until a future sequencer drives it.
    assign halt_n = 1'bz;

    mot_68000 #(
        .A (A),
        .D (D)
    ) dut (
        .i_clk       ( clk       ),
        .i_rst_n     ( rst_n     ),
        .i_fetch_en  ( fetch_en  ),
        .i_fetch_word( fetch_word),
        .i_ext1      ( ext1      ),
        .i_ext2      ( ext2      ),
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

    task automatic fetch_word_pulse(input logic [15:0] word_in);
        begin
            fetch_word = word_in;
            fetch_en   = 1'b1;
            @(posedge clk);
            #1;
            fetch_en = 1'b0;
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        integer i;

        // Bus and interrupt inputs are inactive by default.
        dtack_n    = 1'b1;
        ipl_n      = 3'b111;
        berr_n     = 1'b1;
        br_n       = 1'b1;
        bgack_n    = 1'b1;
        vpa_n      = 1'b1;
        fetch_word = 16'h0000;
        fetch_en   = 1'b0;
        ext1       = 16'h0000;
        ext2       = 16'h0000;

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

        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // First real fetch: the IR captures the fetched opcode and the PC advances by one
        // word to represent the 68000's post-fetch PC progression.
        fetch_word_pulse(16'hA9A9);
        #1;
        if (dut.u_instruction_register.o_opcode !== 16'hA9A9) $fatal(1, "IR did not capture fetch word. Got %04h", dut.u_instruction_register.o_opcode);
        if (dut.u_program_counter.o_pc !== 32'd2) $fatal(1, "PC did not advance after first fetch. Got %0d", dut.u_program_counter.o_pc);

        fetch_word_pulse(16'h1234);
        #1;
        if (dut.u_instruction_register.o_opcode !== 16'h1234) $fatal(1, "IR did not update on second fetch. Got %04h", dut.u_instruction_register.o_opcode);
        if (dut.u_program_counter.o_pc !== 32'd4) $fatal(1, "PC did not advance on second fetch. Got %0d", dut.u_program_counter.o_pc);

        // MOVEQ writes a sign-extended byte to Dn and updates N/Z/V/C while preserving X.
        // The following NOP fetch retires each decoded MOVEQ at the next fetch boundary.
        fetch_word_pulse(16'h74FF); // MOVEQ #-1,D2
        fetch_word_pulse(16'h4E71); // NOP
        #1;
        if (dut.u_register_file.o_d[2] !== 32'hFFFF_FFFF) $fatal(1, "MOVEQ #-1,D2 result mismatch. Got %08h", dut.u_register_file.o_d[2]);
        if (dut.u_status_register.o_ccr !== 8'h08) $fatal(1, "MOVEQ #-1,D2 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        fetch_word_pulse(16'h7600); // MOVEQ #0,D3
        fetch_word_pulse(16'h4E71); // NOP
        #1;
        if (dut.u_register_file.o_d[3] !== 32'h0000_0000) $fatal(1, "MOVEQ #0,D3 result mismatch. Got %08h", dut.u_register_file.o_d[3]);
        if (dut.u_status_register.o_ccr !== 8'h04) $fatal(1, "MOVEQ #0,D3 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        fetch_word_pulse(16'h70_7F); // MOVEQ #127,D0
        fetch_word_pulse(16'h4E71);  // NOP
        #1;
        if (dut.u_register_file.o_d[0] !== 32'h0000_007F) $fatal(1, "MOVEQ #127,D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "MOVEQ #127,D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        // SWAP exchanges Dn's upper and lower words and updates N/Z/V/C as a longword.
        fetch_word_pulse(16'h7001); // MOVEQ #1,D0
        fetch_word_pulse(16'h4E71); // NOP
        #1;
        if (dut.u_register_file.o_d[0] !== 32'h0000_0001) $fatal(1, "MOVEQ #1,D0 setup mismatch. Got %08h", dut.u_register_file.o_d[0]);
        fetch_word_pulse(16'h4840); // SWAP D0
        #1;
        if (dut.w_dec_is_swap !== 1'b1) $fatal(1, "SWAP D0 did not decode as SWAP");
        if (dut.w_dec_ea_reg !== 3'b000) $fatal(1, "SWAP D0 selected wrong register");
        if (dut.w_move_data !== 32'h0000_0001) $fatal(1, "SWAP D0 source mismatch. Got %08h", dut.w_move_data);
        if (dut.w_move_swap_result !== 32'h0001_0000) $fatal(1, "SWAP D0 datapath mismatch. Got %08h", dut.w_move_swap_result);
        fetch_word_pulse(16'h4E71); // NOP
        #1;
        if (dut.u_register_file.o_d[0] !== 32'h0001_0000) $fatal(1, "SWAP D0 result mismatch. Got %08h", dut.u_register_file.o_d[0]);
        if (dut.u_status_register.o_ccr !== 8'h00) $fatal(1, "SWAP D0 CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        fetch_word_pulse(16'h4843); // SWAP D3 (D3 is zero from MOVEQ #0,D3)
        fetch_word_pulse(16'h4E71); // NOP
        #1;
        if (dut.u_register_file.o_d[3] !== 32'h0000_0000) $fatal(1, "SWAP D3 zero result mismatch. Got %08h", dut.u_register_file.o_d[3]);
        if (dut.u_status_register.o_ccr !== 8'h04) $fatal(1, "SWAP D3 zero CCR mismatch. Got %02h", dut.u_status_register.o_ccr);

        fetch_en = 1'b0;
        $display("[mot_68000_tb] PASS: fetch sequencing, MOVEQ, and SWAP execution checks passed");
        $finish;
    end

endmodule : mot_68000_tb
`default_nettype wire
