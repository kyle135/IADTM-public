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
//                      3  BPC       breakpoint PC (R/W)
//                      5  BDA       breakpoint data address (R/W)
//                      6  TAR       branch target, captured on an exception in the delay
//                                   slot of a taken branch (Cause.BT); MTC0 ignored
//                      7  DCIC      debug control, MTC0 through the mask 0xFF80F03F;
//                                   bits 5-0 also set by dbg_status_set
//                      8  BadVAddr  captured on an address error; MTC0 ignored
//                      9  BDAM      breakpoint data address mask (R/W)
//                      11 BPCM      breakpoint PC mask (R/W)
//                      12 SR        CU3-0, BEV, SwC, IsC, IM7-0, KUo/IEo/KUp/IEp/KUc/IEc;
//                                   MTC0 writes through the mask 0xF27FFF3F
//                      13 Cause     BD, BT, CE, IP7-2 (hw_irq, read live), IP1-0
//                                   (writable), ExcCode
//                      14 EPC       MTC0 ignored
//                      15 PRId      the PRID parameter
//                  Every other number reads 0 and ignores writes (the core raises
//                  Reserved Instruction for 0-2, 4 and 10 before they get here). The
//                  breakpoint compare is in the core (mips32_1.sv), which reads BPC, BPCM,
//                  BDA, BDAM and DCIC from the o_dbg_* ports.
//
//                  Exception entry pushes the KU/IE stack (old <- previous <- current,
//                  current <- kernel with interrupts off) and vectors to 0x80000080, or
//                  0xBFC00180 with SR.BEV set; a COP0 breakpoint (exc_debug) to
//                  0x80000040 or 0xBFC00140. RFE pops it (previous -> current,
//                  old -> previous; old keeps its value). An interrupt is pending while
//                  SR.IEc is set and an IP bit is set with its IM bit.
//
//                  Reference: IDT R3000 manuals; psx-spx "COP0 - Debug Registers" (LSI
//                  LR33300 datasheet, chapter 4); the PS1 reference model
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
    input  wire          exc_bt,                // Cause.BT: in the delay slot of a taken branch
    input  wire  [D-1:0] exc_tar,               // TAR: that branch's target
    input  wire          exc_debug,             // A COP0 breakpoint: the debug vector
    output logic [D-1:0] exception_vector,      // Exception target
    output logic         exception_taken,       // Redirect the PC to exception_vector now
    //------------------------------------------//------------------------------------
    // Status outputs                           // Description(s)
    //------------------------------------------//------------------------------------
    output logic         o_user_mode,           // SR.KUc: user mode
    output logic [  3:0] o_status_cu,           // SR.CU3-0
    output logic         o_status_isc,          // SR.IsC: stores go to the cache only
    output logic         o_ip5_enabled,         // SR.IEc and SR.IM5: an R3010 trap is taken
    //------------------------------------------//------------------------------------
    // Debug registers (COP0 breakpoints)       // Description(s)
    //------------------------------------------//------------------------------------
    input  wire  [  5:0] dbg_status_set,        // DCIC bits 5-0 to set (a breakpoint matched)
    output logic [D-1:0] o_dbg_bpc,             // BPC
    output logic [D-1:0] o_dbg_bpcm,            // BPCM
    output logic [D-1:0] o_dbg_bda,             // BDA
    output logic [D-1:0] o_dbg_bdam,            // BDAM
    output logic [D-1:0] o_dbg_dcic             // DCIC
);

    localparam logic [31:0] SR_WRITE_MASK = 32'hF27F_FF3F;
    localparam logic [31:0] SR_RESET      = 32'h0040_0000;   // BEV
    localparam int          SR_BEV        = 22;
    localparam logic [31:0] DCIC_WRITE_MASK = 32'hFF80_F03F;

    logic [D-1:0] r_sr;                 // Status register
    logic         r_cause_bd;           // Cause.BD
    logic [  1:0] r_cause_ce;           // Cause.CE
    logic [  1:0] r_cause_ip;           // Cause.IP1-0 (software interrupts)
    logic [  4:0] r_cause_exccode;      // Cause.ExcCode
    logic [D-1:0] r_epc;                // EPC
    logic [D-1:0] r_badvaddr;           // BadVAddr
    logic         r_cause_bt;           // Cause.BT
    logic [D-1:0] r_tar;                // TAR
    logic [D-1:0] r_bpc, r_bpcm;        // BPC, BPCM
    logic [D-1:0] r_bda, r_bdam;        // BDA, BDAM
    logic [D-1:0] r_dcic;               // DCIC

    wire  [D-1:0] w_cause = {r_cause_bd, r_cause_bt, r_cause_ce, 12'd0, hw_irq, r_cause_ip,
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
            r_cause_bt      <= 1'b0;
            r_tar           <= '0;
        end else if (exception_req) begin
            r_epc           <= exc_epc;
            r_cause_bd      <= exc_bd;
            r_cause_bt      <= exc_bt;
            if (exc_bt) r_tar <= exc_tar;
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

    // The debug registers. A breakpoint match sets DCIC bits 5-0 (also when it traps); an
    // MTC0 to DCIC by the same instruction (one that matched without trapping) wins, as
    // DuckStation orders them. cp0_we is low on an exception.
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_bpc  <= '0;
            r_bpcm <= '0;
            r_bda  <= '0;
            r_bdam <= '0;
            r_dcic <= '0;
        end else begin
            r_dcic[5:0] <= r_dcic[5:0] | dbg_status_set;
            if (cp0_we) begin
                case (cp0_addr)
                    5'd3:  r_bpc  <= cp0_wdata;
                    5'd5:  r_bda  <= cp0_wdata;
                    5'd7:  r_dcic <= (r_dcic & ~DCIC_WRITE_MASK) | (cp0_wdata & DCIC_WRITE_MASK);
                    5'd9:  r_bdam <= cp0_wdata;
                    5'd11: r_bpcm <= cp0_wdata;
                    default: ;
                endcase
            end
        end
    end

    always_comb begin
        case (cp0_addr)
            5'd3:    cp0_rdata = r_bpc;
            5'd5:    cp0_rdata = r_bda;
            5'd6:    cp0_rdata = r_tar;
            5'd7:    cp0_rdata = r_dcic;
            5'd8:    cp0_rdata = r_badvaddr;
            5'd9:    cp0_rdata = r_bdam;
            5'd11:   cp0_rdata = r_bpcm;
            5'd12:   cp0_rdata = r_sr;
            5'd13:   cp0_rdata = w_cause;
            5'd14:   cp0_rdata = r_epc;
            5'd15:   cp0_rdata = PRID;
            default: cp0_rdata = '0;
        endcase
    end

    assign interrupt_pending = r_sr[0] && (|({hw_irq, r_cause_ip} & r_sr[15:8]));
    assign exception_vector  = {r_sr[SR_BEV] ? 32'hBFC0_0100 : 32'h8000_0000}
                             | (exc_debug ? 32'h40 : 32'h80);
    assign exception_taken   = exception_req;
    assign o_user_mode       = r_sr[1];
    assign o_status_cu       = r_sr[31:28];
    assign o_status_isc      = r_sr[16];
    assign o_ip5_enabled     = r_sr[0] && r_sr[13];
    assign o_dbg_bpc         = r_bpc;
    assign o_dbg_bpcm        = r_bpcm;
    assign o_dbg_bda         = r_bda;
    assign o_dbg_bdam        = r_bdam;
    assign o_dbg_dcic        = r_dcic;

endmodule : coprocessor_0_r3000a
`default_nettype wire
