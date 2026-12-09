//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_r2
// Description:  MIPS32 Release 2 instructions (FEAT-051 step 2): ROTR, ROTRV,
//               EXT, INS, WSBH, SEB, SEH, DI, EI, EHB, JR.HB and JALR.HB, with
//               back-to-back uses so their results are forwarded. WAIT needs an
//               interrupt to end it and is covered by mips32_1_r2_tb instead.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_R2__SVH
    `define __MIPS32_1_SEQUENCE_R2__SVH
class mips32_1_sequence_r2 extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_r2 this_type_t;
    `uvm_object_utils(mips32_1_sequence_r2)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0200; // Reset vector

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_r2");
        super.new(name);
    endfunction : new

    // Encoders
    function automatic logic [31:0] rotr(input logic [4:0] rd, rt, sa);
        return {SPECIAL_OP, 5'd1, rt, rd, sa, SRL_FUNC};
    endfunction
    function automatic logic [31:0] rotrv(input logic [4:0] rd, rt, rs);
        return {SPECIAL_OP, rs, rt, rd, 5'd1, SRLV_FUNC};
    endfunction
    function automatic logic [31:0] ext(input logic [4:0] rt, rs, pos, size_m1);
        return {SPECIAL3_OP, rs, rt, size_m1, pos, 6'h00};
    endfunction
    function automatic logic [31:0] ins(input logic [4:0] rt, rs, pos, msb);
        return {SPECIAL3_OP, rs, rt, msb, pos, 6'h04};
    endfunction
    function automatic logic [31:0] bshfl(input logic [4:0] rd, rt, sel);
        return {SPECIAL3_OP, 5'd0, rt, rd, sel, BSHFL_FUNC};
    endfunction
    function automatic logic [31:0] di_ei(input logic [4:0] rt, input logic sc);
        return {6'h10, 5'b01011, rt, 5'd12, 5'd0, sc, 5'd0};
    endfunction
    function automatic logic [31:0] li_hi(input logic [4:0] rt, input logic [15:0] v);
        return {LUI_OP, 5'd0, rt, v};
    endfunction
    function automatic logic [31:0] ori(input logic [4:0] rt, rs, input logic [15:0] v);
        return {ORI_OP, rs, rt, v};
    endfunction

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    int          jr_at;
    int          jalr_at;
    begin
        // Operands: $1 = 0x12345678, $2 = 0x800000F1
        program_mem.push_back(li_hi(5'd1, 16'h1234));
        program_mem.push_back(ori(5'd1, 5'd1, 16'h5678));
        program_mem.push_back(li_hi(5'd2, 16'h8000));
        program_mem.push_back(ori(5'd2, 5'd2, 16'h00F1));

        // Rotates; a plain SRL still shifts
        program_mem.push_back(rotr(5'd3, 5'd1, 5'd8));                      // 0x78123456
        program_mem.push_back(rotr(5'd4, 5'd2, 5'd0));                      // unchanged
        program_mem.push_back(rotr(5'd5, 5'd2, 5'd31));                     // rotate by 31
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd6, 16'd4});
        program_mem.push_back(rotrv(5'd7, 5'd1, 5'd6));                     // by 4 (forwarded $6)
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd6, 16'd36});
        program_mem.push_back(rotrv(5'd8, 5'd2, 5'd6));                     // 36 & 31 = 4
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd2, 5'd9, 5'd4, SRL_FUNC}); // SRL: 0x0800000F
        program_mem.push_back(rotr(5'd9, 5'd9, 5'd1));                      // forwarded input

        // EXT
        program_mem.push_back(ext(5'd10, 5'd1, 5'd4,  5'd7));               // $1[11:4]
        program_mem.push_back(ext(5'd11, 5'd2, 5'd0,  5'd31));              // whole word
        program_mem.push_back(ext(5'd12, 5'd2, 5'd31, 5'd0));               // bit 31
        program_mem.push_back(ext(5'd12, 5'd12, 5'd0, 5'd0));               // forwarded rs

        // INS: rt is a source too
        program_mem.push_back({SPECIAL_OP, 5'd2, 5'd0, 5'd13, 5'd0, ADDU_FUNC}); // $13 = $2
        program_mem.push_back(ins(5'd13, 5'd1, 5'd8,  5'd15));              // $13[15:8] = $1[7:0]
        program_mem.push_back({SPECIAL_OP, 5'd2, 5'd0, 5'd14, 5'd0, ADDU_FUNC}); // $14 = $2
        program_mem.push_back(ins(5'd14, 5'd0, 5'd0,  5'd15));              // clear $14[15:0]
        program_mem.push_back(ins(5'd14, 5'd1, 5'd28, 5'd31));              // forwarded rt
        program_mem.push_back(ins(5'd13, 5'd1, 5'd0,  5'd31));              // whole word

        // WSBH, SEB, SEH
        program_mem.push_back(bshfl(5'd15, 5'd1, 5'h02));                   // 0x34127856
        program_mem.push_back(bshfl(5'd16, 5'd2, 5'h10));                   // 0xFFFFFFF1
        program_mem.push_back(bshfl(5'd17, 5'd1, 5'h18));                   // 0x00005678
        program_mem.push_back(bshfl(5'd18, 5'd1, 5'h10));                   // 0x00000078
        program_mem.push_back(bshfl(5'd19, 5'd2, 5'h18));                   // 0x000000F1
        program_mem.push_back(ext(5'd20, 5'd15, 5'd8, 5'd15));              // forwarded WSBH
        program_mem.push_back(bshfl(5'd21, 5'd20, 5'h18));                  // forwarded EXT

        // DI / EI: rt gets Status, then IE takes sc. Status.ERL is set from reset, so
        // enabling interrupts takes none. DI to $0 changes only Status.
        program_mem.push_back(di_ei(5'd22, 1'b1));                          // EI  $22
        program_mem.push_back(di_ei(5'd23, 1'b0));                          // DI  $23 (IE was 1)
        program_mem.push_back(di_ei(5'd0,  1'b1));                          // EI  $0
        program_mem.push_back(32'h0000_00C0);                               // EHB
        program_mem.push_back({6'h10, 5'd0, 5'd24, 5'd12, 11'd0});          // MFC0 $24, Status
        program_mem.push_back(di_ei(5'd25, 1'b0));                          // DI  $25
        program_mem.push_back({6'h10, 5'd0, 5'd26, 5'd12, 11'd0});          // MFC0 $26, Status

        // JR.HB and JALR.HB to kseg1 addresses (the PC's segment)
        jr_at = program_mem.size();
        program_mem.push_back(li_hi(5'd27, 16'hBFC0));
        program_mem.push_back(ori(5'd27, 5'd27, 16'(BASE_ADDR + 4 * (jr_at + 6))));
        program_mem.push_back({SPECIAL_OP, 5'd27, 5'd0, 5'd0, 5'b10000, JR_FUNC});   // JR.HB $27
        program_mem.push_back(bshfl(5'd28, 5'd2, 5'h10));                   // delay slot: SEB
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd10, 16'h0BAD});           // skipped
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd10, 16'h0BAD});           // skipped
        program_mem.push_back(rotr(5'd29, 5'd28, 5'd4));                    // target
        jalr_at = program_mem.size();
        program_mem.push_back(li_hi(5'd27, 16'hBFC0));
        program_mem.push_back(ori(5'd27, 5'd27, 16'(BASE_ADDR + 4 * (jalr_at + 4))));
        program_mem.push_back({SPECIAL_OP, 5'd27, 5'd0, 5'd30, 5'b10000, JALR_FUNC}); // JALR.HB $30, $27
        program_mem.push_back(ext(5'd31, 5'd1, 5'd16, 5'd15));              // delay slot: EXT
        program_mem.push_back({SPECIAL_OP, 5'd30, 5'd31, 5'd11, 5'd0, ADDU_FUNC}); // target: uses both

        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);

        //---------------------------------------------------------------------
        // Load instructions into driver's IMEM
        //---------------------------------------------------------------------
        addr = BASE_ADDR;
        foreach (program_mem[i]) begin
            item = mips32_1_sequence_item::type_id::create("item");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = addr;
            item.data    = program_mem[i];
            finish_item(item);
            addr = addr + 4;
        end

        //---------------------------------------------------------------------
        // Execute program
        //---------------------------------------------------------------------
        item = mips32_1_sequence_item::type_id::create("run_item");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 4 + 40;
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_r2
`endif // __MIPS32_1_SEQUENCE_R2__SVH
