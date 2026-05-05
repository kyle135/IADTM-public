
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     coprocessor_0
// Description:     MIPS32 System Control Coprocessor (CP0).
//
//                  Implements a 32-entry register file with special handling for the
//                  TLB management registers and the Random counter.
//
//                  TLB write operations (TLBWI/TLBWR) are signalled via cp0_tlbop:
//                    2'b00  no TLB operation
//                    2'b01  TLBWI — write TLB entry at CP0.Index
//                    2'b10  TLBWR — write TLB entry at CP0.Random, then advance Random
//
//                  The tlb_we / tlb_index / tlb_entry_* outputs are consumed by the
//                  mmu instances in the top-level CPU module.
//
//                  Completion roadmap:
//                  1) Implement architectural semantics for Status/Cause/EPC.
//                  2) Add exception-event write path with priority over MTC0.
//                  3) Add eret support hooks and control outputs.
//                  4) Add optional Count/Compare timer interrupt behavior.
//                  5) Apply per-register read-only/write-mask policy.
//---------------------------------------------------------------------------------------
import coprocessor_0_hdl_pkg::*;
`default_nettype none
module coprocessor_0
#(  //------------------------------------------//------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//------------------------------------
    parameter int D = 32,                        // Data width of coprocessor registers
    parameter int O = 5,                         // Address width of coprocessor registers
    parameter int N = 16                         // TLB entry count (must match mmu parameter)
)  (//--------------------------------------------------------------------------------
    // Global Signals                            //
    //------------------------------------------//------------------------------------
    input  wire          clk,                    // Clock signal
    input  wire          rstn,                   // Active-low reset
    //------------------------------------------//------------------------------------
    // Coprocessor 0 Register Interface          // Descriptions
    //------------------------------------------//------------------------------------
    input  wire          cp0_en,                 // COP0 instruction in EX stage
    input  wire          cp0_we,                 // MTC0 write enable
    input  wire  [O-1:0] cp0_addr,               // Register address (instruction[15:11])
    input  wire  [D-1:0] cp0_wdata,              // Write data (GPR[rt])
    output logic [D-1:0] cp0_rdata,              // Read data (for MFC0)
    output logic         cp0_ready,              // Always 1 (single-cycle)
    output logic         cp0_usable,             // Always 1
    //------------------------------------------//------------------------------------
    // TLB Operation                             // Descriptions
    //------------------------------------------//------------------------------------
    input  wire  [  1:0] cp0_tlbop,              // 2'b01=TLBWI  2'b10=TLBWR  2'b00=none
    //------------------------------------------//------------------------------------
    // TLB Management Outputs → mmu instances   // Descriptions
    //------------------------------------------//------------------------------------
    output logic         tlb_we,                 // Write-enable pulse to both MMUs
    output logic [  4:0] tlb_index,              // TLB entry index to write
    output logic [31:0]  tlb_entry_hi,           // CP0.EntryHi  value (VPN + ASID)
    output logic [31:0]  tlb_entry_lo,           // CP0.EntryLo0 value (PFN + V/D/G)
    output logic [  5:0] tlb_asid                // Current ASID (EntryHi[11:6])
);

    //-----------------------------------------------------------------------------------
    // Local Parameters — TLB entry count as 6-bit value for Random arithmetic
    //-----------------------------------------------------------------------------------
    localparam logic [5:0] TLB_N_MINUS_1 = N[5:0] - 6'd1;

    //-----------------------------------------------------------------------------------
    // Register File
    //-----------------------------------------------------------------------------------
    logic [D-1:0] cp0_regs [0:(1<<O)-1];

    //-----------------------------------------------------------------------------------
    // Register Write and Random Counter
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            for (int i = 0; i < (1<<O); i++)
                cp0_regs[i] <= '0;
            // Random initialises to N-1 so TLBWR starts at the top of the wired range
            cp0_regs[CP0_RANDOM][13:8] <= TLB_N_MINUS_1;
            cp0_ready  <= 1'b1;
            cp0_usable <= 1'b1;
        end else begin
            cp0_ready  <= 1'b1;
            cp0_usable <= 1'b1;

            // MTC0 register write
            if (cp0_en && cp0_we)
                cp0_regs[cp0_addr] <= cp0_wdata;

            // Auto-decrement Random each cycle, wrapping at Wired boundary
            if (cp0_regs[CP0_RANDOM][13:8] <= cp0_regs[CP0_WIRED][13:8])
                cp0_regs[CP0_RANDOM][13:8] <= TLB_N_MINUS_1;
            else
                cp0_regs[CP0_RANDOM][13:8] <= cp0_regs[CP0_RANDOM][13:8] - 6'd1;
        end
    end

    // MFC0 read
    always_comb
        cp0_rdata = cp0_regs[cp0_addr];

    //-----------------------------------------------------------------------------------
    // TLB Management Outputs
    // tlb_we is combinational so the mmu sees it as a one-cycle write pulse aligned
    // with the EX stage.  tlb_entry_hi/lo are the committed register values — by the
    // time TLBWI/TLBWR reaches EX, the preceding MTC0s have already written the regs.
    //-----------------------------------------------------------------------------------
    always_comb begin
        tlb_we       = cp0_en && (cp0_tlbop != 2'b00);
        tlb_entry_hi = cp0_regs[CP0_ENTRYHI];
        tlb_entry_lo = cp0_regs[CP0_ENTRYLO0];
        tlb_asid     = cp0_regs[CP0_ENTRYHI][11:6];

        // TLBWI uses CP0.Index[13:8]; TLBWR uses CP0.Random[13:8]
        if (cp0_tlbop == 2'b10)
            tlb_index = {1'b0, cp0_regs[CP0_RANDOM][13:8]};  // TLBWR
        else
            tlb_index = {1'b0, cp0_regs[CP0_INDEX][13:8]};   // TLBWI (or default)
    end

endmodule : coprocessor_0
`default_nettype wire
