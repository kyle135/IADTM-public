//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     coprocessor_0_r3000a
// Description:     mips32_1's coprocessor 0 in the R3000A mode (R3000A = 1, FEAT-051 step 6),
//                  for a core without a TLB (TLB_ENABLE = 0), as the PS1's CW33300 is.
//                  mips32_1 instantiates it in place of coprocessor_0, so the default build
//                  carries none of this logic.
//
//                  Registers, addressed by rd alone (the sel field is ignored):
//                      8  BadVAddr  captured on an address error; MTC0 ignored
//                      12 SR        CU3-0, BEV, SwC, IsC, IM7-0, KUo/IEo/KUp/IEp/KUc/IEc;
//                                   MTC0 writes through the mask 0xF27FFF3F
//                      13 Cause     BD, CE, IP7-2 (hw_irq, read live), IP1-0 (writable),
//                                   ExcCode
//                      14 EPC       MTC0 ignored
//                      15 PRId      the PRID parameter
//                  Every other number reads 0 and ignores writes (the CW33300's debug
//                  registers 3, 5, 6, 7, 9 and 11 among them).
//
//                  Exception entry pushes the KU/IE stack (old <- previous <- current,
//                  current <- kernel with interrupts off) and vectors to 0x80000080, or
//                  0xBFC00180 with SR.BEV set. RFE pops it (previous -> current,
//                  old -> previous; old keeps its value). An interrupt is pending while
//                  SR.IEc is set and an IP bit is set with its IM bit.
//
//                  Reference: IDT R3000 manuals; the PS1 reference model
//                  (consoles/ps1/sw/tools/ps1_mips_ref.py), which follows DuckStation.
//---------------------------------------------------------------------------------------
`default_nettype none
module coprocessor_0_r3000a
#(  //------------------------------------------//------------------------------------
    // Parameters                               // Description(s)
    //------------------------------------------//------------------------------------
    parameter int          D    = 32,           // Data width
    parameter logic [31:0] PRID = 32'h0000_0230 // PRId read value (R3000A Rev 3.0)
)  (//------------------------------------------//------------------------------------
    // Global signals                           // Description(s)
    //------------------------------------------//------------------------------------
    input  wire          i_clk,                 // Core clock
    input  wire          i_rst_n,               // Active-low reset
    //------------------------------------------//------------------------------------
    // MFC0 / MTC0 / RFE                        // Description(s)
    //------------------------------------------//------------------------------------
    input  wire          cp0_we,                // MTC0 commits this cycle
    input  wire  [  4:0] cp0_addr,              // Register number (rd) of the COP0 instruction in EX
    input  wire  [D-1:0] cp0_wdata,             // MTC0 data (GPR[rt])
    output logic [D-1:0] cp0_rdata,             // MFC0 data for cp0_addr (combinational)
    input  wire          rfe_req,               // RFE commits this cycle
    //------------------------------------------//------------------------------------
    // Interrupts                               // Description(s)
    //------------------------------------------//------------------------------------
    input  wire  [  5:0] hw_irq,                // Interrupt lines -> Cause.IP7-2
    output logic         interrupt_pending,     // An enabled interrupt is pending
    //------------------------------------------//------------------------------------
    // Exception entry                          // Description(s)
    //------------------------------------------//------------------------------------
    input  wire          exception_req,         // Take an exception this cycle
    input  wire  [  4:0] exc_code,              // Cause.ExcCode
    input  wire  [  1:0] exc_ce,                // Cause.CE (Coprocessor Unusable)
    input  wire  [D-1:0] exc_epc,               // EPC (the branch when in a delay slot)
    input  wire          exc_bd,                // Cause.BD
    input  wire          exc_bad_vaddr_we,      // Capture exc_bad_vaddr in BadVAddr
    input  wire  [D-1:0] exc_bad_vaddr,         // Faulting address
    output logic [D-1:0] exception_vector,      // Exception target
    output logic         exception_taken,       // Redirect the PC to exception_vector now
    //------------------------------------------//------------------------------------
    // Status outputs                           // Description(s)
    //------------------------------------------//------------------------------------
    output logic         o_user_mode,           // SR.KUc: user mode
    output logic [  3:0] o_status_cu,           // SR.CU3-0
    output logic         o_status_isc           // SR.IsC: stores go to the cache only
);

    localparam logic [31:0] SR_WRITE_MASK = 32'hF27F_FF3F;
    localparam logic [31:0] SR_RESET      = 32'h0040_0000;   // BEV
    localparam int          SR_BEV        = 22;

    logic [D-1:0] r_sr;                 // Status register
    logic         r_cause_bd;           // Cause.BD
    logic [  1:0] r_cause_ce;           // Cause.CE
    logic [  1:0] r_cause_ip;           // Cause.IP1-0 (software interrupts)
    logic [  4:0] r_cause_exccode;      // Cause.ExcCode
    logic [D-1:0] r_epc;                // EPC
    logic [D-1:0] r_badvaddr;           // BadVAddr

    wire  [D-1:0] w_cause = {r_cause_bd, 1'b0, r_cause_ce, 12'd0, hw_irq, r_cause_ip,
                             1'b0, r_cause_exccode, 2'b00};

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_sr            <= SR_RESET;
            r_cause_bd      <= 1'b0;
            r_cause_ce      <= 2'd0;
            r_cause_ip      <= 2'd0;
            r_cause_exccode <= 5'd0;
            r_epc           <= '0;
            r_badvaddr      <= '0;
        end else if (exception_req) begin
            r_epc           <= exc_epc;
            r_cause_bd      <= exc_bd;
            r_cause_ce      <= exc_ce;
            r_cause_exccode <= exc_code;
            if (exc_bad_vaddr_we) r_badvaddr <= exc_bad_vaddr;
            r_sr[5:0]       <= {r_sr[3:0], 2'b00};
        end else if (rfe_req) begin
            r_sr[3:0]       <= r_sr[5:2];
        end else if (cp0_we) begin
            case (cp0_addr)
                5'd12: r_sr       <= (r_sr & ~SR_WRITE_MASK) | (cp0_wdata & SR_WRITE_MASK);
                5'd13: r_cause_ip <= cp0_wdata[9:8];
                default: ;                      // read-only or absent
            endcase
        end
    end

    always_comb begin
        case (cp0_addr)
            5'd8:    cp0_rdata = r_badvaddr;
            5'd12:   cp0_rdata = r_sr;
            5'd13:   cp0_rdata = w_cause;
            5'd14:   cp0_rdata = r_epc;
            5'd15:   cp0_rdata = PRID;
            default: cp0_rdata = '0;
        endcase
    end

    assign interrupt_pending = r_sr[0] && (|({hw_irq, r_cause_ip} & r_sr[15:8]));
    assign exception_vector  = r_sr[SR_BEV] ? 32'hBFC0_0180 : 32'h8000_0080;
    assign exception_taken   = exception_req;
    assign o_user_mode       = r_sr[1];
    assign o_status_cu       = r_sr[31:28];
    assign o_status_isc      = r_sr[16];

endmodule : coprocessor_0_r3000a
`default_nettype wire
