//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_coprocessor
// Description:  Tests the CP0 and CP1 coprocessor data-transfer instructions.
//
//               Instructions exercised:
//                 MTC0  $rt, $cp0_rd  — GPR[$rt] → CP0[rd, sel=0]
//                 MFC0  $rt, $cp0_rd  — CP0[rd, sel=0] → GPR[$rt]
//                 MTC1  $rt, $fs      — GPR[$rt] → FPR[$fs]
//                 MFC1  $rt, $fs      — FPR[$fs] → GPR[$rt]
//                 CFC1  $rt, $fs      — CP1 ctrl reg[$fs] → GPR[$rt]
//                 CTC1  $rt, $fs      — GPR[$rt] → CP1 ctrl reg[$fs]
//
//               Instruction encodings (all 32-bit I-type variants):
//
//               COP0 instructions   [31:26]=6'h10:
//                 MFC0: {6'h10, 5'd0,  rt[4:0], cp0_rd[4:0], 8'd0, sel[2:0]}
//                 MTC0: {6'h10, 5'd4,  rt[4:0], cp0_rd[4:0], 8'd0, sel[2:0]}
//               (The [25:21] field = sub-opcode: 0→MFC0, 4→MTC0)
//
//               COP1 instructions   [31:26]=6'h11:
//                 MFC1: {6'h11, 5'd0,  rt[4:0], fs[4:0], 11'd0}
//                 MTC1: {6'h11, 5'd4,  rt[4:0], fs[4:0], 11'd0}
//                 CFC1: {6'h11, 5'd2,  rt[4:0], fs[4:0], 11'd0}
//                 CTC1: {6'h11, 5'd6,  rt[4:0], fs[4:0], 11'd0}
//
//               CP0 registers used:
//                 Reg  9, sel 0 — Count  (safe: free-running counter, always writable)
//                 Reg 15, sel 0 — PRId   (safe: read-only in real hardware; written
//                                         here purely to exercise the path)
//
//               CP1 registers used:
//                 FPR  0 ($f0)   — general-purpose floating-point register
//                 FCSR (ctrl 31) — Floating-Point Control/Status Register
//                 FIR  (ctrl  0) — FP Implementation/Revision (read-only)
//
//               NOTE: MIPS32 requires at least one intervening instruction
//               between MTC0/CTC1 and the dependent MFC0/CFC1 (load-use
//               hazard).  Two NOPs are inserted to satisfy this without
//               relying on hardware stall logic.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_COPROCESSOR__SVH
    `define __MIPS32_1_SEQUENCE_COPROCESSOR__SVH
class mips32_1_sequence_coprocessor extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_coprocessor this_type_t;
    `uvm_object_utils(mips32_1_sequence_coprocessor)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0200; // Reset / boot vector

    // COP0/COP1 sub-opcode encodings  ([25:21] field)
    localparam logic [4:0] MF_SUBOP  = 5'd0;   // Move From (MFC0 / MFC1)
    localparam logic [4:0] CF_SUBOP  = 5'd2;   // Control From  (CFC1)
    localparam logic [4:0] MT_SUBOP  = 5'd4;   // Move To   (MTC0 / MTC1)
    localparam logic [4:0] CT_SUBOP  = 5'd6;   // Control To    (CTC1)

    // CP0 register addresses (rd[4:0])
    localparam logic [4:0] CP0_COUNT  = 5'd9;  // Count register
    localparam logic [4:0] CP0_PRID   = 5'd15; // Processor ID

    // CP1 FPR / ctrl register addresses (fs[4:0])
    localparam logic [4:0] CP1_F0    = 5'd0;   // FPR $f0
    localparam logic [4:0] CP1_FIR   = 5'd0;   // FP Implementation/Revision ctrl reg
    localparam logic [4:0] CP1_FCSR  = 5'd31;  // FP Control/Status ctrl reg

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_coprocessor");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin
        // Status.CU1, with BEV and ERL kept: the CP1 instructions below need it, or they take
        // Coprocessor Unusable (BUG-055). The NOP covers the MTC0-to-Status hazard.
        program_mem.push_back({LUI_OP,   5'd0, 5'd1, 16'h2040});    // $1 = 0x20400000
        program_mem.push_back({ORI_OP,   5'd1, 5'd1, 16'h0004});    // $1 = 0x20400004
        program_mem.push_back({6'h10, 5'd4, 5'd1, 5'd12, 11'd0});   // MTC0 $1, Status
        program_mem.push_back(32'h0000_0000);

        // ---- CP0: MTC0 / MFC0 round-trip on Count register -----------------

        // $1 = 0xDEAD_CAFE  (test pattern to write into CP0)
        program_mem.push_back({LUI_OP,   5'd0, 5'd1, 16'hDEAD});    // $1 = 0xDEAD0000
        program_mem.push_back({ORI_OP,   5'd1, 5'd1, 16'hCAFE});    // $1 = 0xDEADCAFE

        // MTC0  $1, $Count (reg=9, sel=0)
        // {COP0_OP=6'h10, MT_SUBOP=5'd4, rt=$1, rd=CP0_COUNT, 11'd0}
        program_mem.push_back({6'h10, MT_SUBOP, 5'd1, CP0_COUNT, 11'd0}); // CP0.Count = $1

        // Two hazard NOPs (MTC0 → MFC0 load-use latency)
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);

        // MFC0  $2, $Count (reg=9, sel=0)   →  $2 = CP0.Count
        // {COP0_OP=6'h10, MF_SUBOP=5'd0, rt=$2, rd=CP0_COUNT, 11'd0}
        program_mem.push_back({6'h10, MF_SUBOP, 5'd2, CP0_COUNT, 11'd0}); // $2 = CP0.Count

        // MFC0  $3, $PRId  (reg=15, sel=0)  →  $3 = processor ID (read-only)
        program_mem.push_back({6'h10, MF_SUBOP, 5'd3, CP0_PRID, 11'd0});  // $3 = CP0.PRId

        // ---- CP1: MTC1 / MFC1 round-trip on $f0 ----------------------------

        // $4 = 0x3F80_0000  (IEEE-754 single: 1.0)
        program_mem.push_back({LUI_OP,  5'd0, 5'd4, 16'h3F80});    // $4 = 0x3F800000

        // MTC1  $4, $f0  →  FPR[0] = $4
        // {COP1_OP=6'h11, MT_SUBOP=5'd4, rt=$4, fs=$f0=5'd0, 11'd0}
        program_mem.push_back({6'h11, MT_SUBOP, 5'd4, CP1_F0, 11'd0}); // FPR[0] = $4

        // Two hazard NOPs
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);

        // MFC1  $5, $f0  →  $5 = FPR[0]
        // {COP1_OP=6'h11, MF_SUBOP=5'd0, rt=$5, fs=$f0=5'd0, 11'd0}
        program_mem.push_back({6'h11, MF_SUBOP, 5'd5, CP1_F0, 11'd0}); // $5 = FPR[0]

        // ---- CP1: CFC1 read from FIR (ctrl reg 0) -------------------------

        // CFC1  $6, $f0 (ctrl 0 = FIR)  →  $6 = FP Implementation register
        // {COP1_OP=6'h11, CF_SUBOP=5'd2, rt=$6, fs=CP1_FIR=5'd0, 11'd0}
        program_mem.push_back({6'h11, CF_SUBOP, 5'd6, CP1_FIR, 11'd0}); // $6 = FIR

        // ---- CP1: CTC1 / CFC1 round-trip on FCSR (ctrl reg 31) -----------

        // $7 = 0x0100_0000  (FCSR test pattern: FZ=0, no exceptions, RM=0)
        program_mem.push_back({LUI_OP,  5'd0, 5'd7, 16'h0100});    // $7 = 0x01000000

        // CTC1  $7, $f31 (ctrl 31 = FCSR)  →  FCSR = $7
        // {COP1_OP=6'h11, CT_SUBOP=5'd6, rt=$7, fs=CP1_FCSR=5'd31, 11'd0}
        program_mem.push_back({6'h11, CT_SUBOP, 5'd7, CP1_FCSR, 11'd0}); // FCSR = $7

        // Two hazard NOPs
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);

        // CFC1  $8, $f31 (ctrl 31 = FCSR)  →  $8 = FCSR
        // {COP1_OP=6'h11, CF_SUBOP=5'd2, rt=$8, fs=CP1_FCSR=5'd31, 11'd0}
        program_mem.push_back({6'h11, CF_SUBOP, 5'd8, CP1_FCSR, 11'd0}); // $8 = FCSR

        // Trailing NOP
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
        item.run_cycles = program_mem.size() * 4 + 30;
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_coprocessor
`endif // __MIPS32_1_SEQUENCE_COPROCESSOR__SVH
