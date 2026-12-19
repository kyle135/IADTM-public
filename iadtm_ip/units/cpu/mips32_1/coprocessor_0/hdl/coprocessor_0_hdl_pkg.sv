//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     coprocessor_0_hdl_pkg
// Description:     Common CP0 constants used by coprocessor_0.
//                  Defines the 8-bit {rd, sel} register-address composite,
//                  named composite constants for every architecturally
//                  defined register, Status/Cause field positions, and the
//                  exception-code values used by the exception controller.
//---------------------------------------------------------------------------------------
package coprocessor_0_hdl_pkg;
	parameter int D = 32;
	// CP0 addressing is the MIPS32r2 {rd[4:0], sel[2:0]} composite,
	// extracted by the decoder from {i_instr[15:11], i_instr[2:0]}.
	parameter int CP0_ADDR_W = 8;

	//-------------------------------------------------------------------------
	// CP0 register index map (MIPS32r2 privileged resource architecture).
	// Each constant is the 8-bit {rd, sel} composite that the DUT compares
	// cp0_addr against. Naming convention: CP0_<name> = {5'd<rd>, 3'd<sel>}.
	// Not every register is implemented in the DUT — entries below mark a
	// stable foundation for incremental implementation.
	//-------------------------------------------------------------------------
	localparam logic [CP0_ADDR_W-1:0] CP0_INDEX      = {5'd0,  3'd0};  // 8'h00
	localparam logic [CP0_ADDR_W-1:0] CP0_RANDOM     = {5'd1,  3'd0};  // 8'h08
	localparam logic [CP0_ADDR_W-1:0] CP0_ENTRYLO0   = {5'd2,  3'd0};  // 8'h10
	localparam logic [CP0_ADDR_W-1:0] CP0_ENTRYLO1   = {5'd3,  3'd0};  // 8'h18
	localparam logic [CP0_ADDR_W-1:0] CP0_CONTEXT    = {5'd4,  3'd0};  // 8'h20
	localparam logic [CP0_ADDR_W-1:0] CP0_PAGEMASK   = {5'd5,  3'd0};  // 8'h28
	localparam logic [CP0_ADDR_W-1:0] CP0_WIRED      = {5'd6,  3'd0};  // 8'h30
	localparam logic [CP0_ADDR_W-1:0] CP0_BADVADDR   = {5'd8,  3'd0};  // 8'h40
	localparam logic [CP0_ADDR_W-1:0] CP0_COUNT      = {5'd9,  3'd0};  // 8'h48
	localparam logic [CP0_ADDR_W-1:0] CP0_ENTRYHI    = {5'd10, 3'd0};  // 8'h50
	localparam logic [CP0_ADDR_W-1:0] CP0_COMPARE    = {5'd11, 3'd0};  // 8'h58
	localparam logic [CP0_ADDR_W-1:0] CP0_STATUS     = {5'd12, 3'd0};  // 8'h60
	localparam logic [CP0_ADDR_W-1:0] CP0_INTCTL     = {5'd12, 3'd1};  // 8'h61
	localparam logic [CP0_ADDR_W-1:0] CP0_SRSCTL     = {5'd12, 3'd2};  // 8'h62  (FEAT-051 step 4)
	localparam logic [CP0_ADDR_W-1:0] CP0_SRSMAP     = {5'd12, 3'd3};  // 8'h63  (FEAT-051 step 4)
	localparam logic [CP0_ADDR_W-1:0] CP0_HWRENA     = {5'd7,  3'd0};  // 8'h38  (FEAT-051 step 5): RDHWR enables [3:0]
	localparam logic [CP0_ADDR_W-1:0] CP0_CAUSE      = {5'd13, 3'd0};  // 8'h68
	localparam logic [CP0_ADDR_W-1:0] CP0_EPC        = {5'd14, 3'd0};  // 8'h70
	localparam logic [CP0_ADDR_W-1:0] CP0_PRID       = {5'd15, 3'd0};  // 8'h78
	localparam logic [CP0_ADDR_W-1:0] CP0_EBASE      = {5'd15, 3'd1};  // 8'h79
	localparam logic [CP0_ADDR_W-1:0] CP0_CONFIG     = {5'd16, 3'd0};  // 8'h80
	localparam logic [CP0_ADDR_W-1:0] CP0_CONFIG1    = {5'd16, 3'd1};  // 8'h81  (FEAT-044)
	localparam logic [CP0_ADDR_W-1:0] CP0_CONFIG2    = {5'd16, 3'd2};  // 8'h82  (FEAT-051 step 4)
	localparam logic [CP0_ADDR_W-1:0] CP0_CONFIG3    = {5'd16, 3'd3};  // 8'h83  (FEAT-051 step 4)
	localparam logic [CP0_ADDR_W-1:0] CP0_LLADDR     = {5'd17, 3'd0};  // 8'h88
	localparam logic [CP0_ADDR_W-1:0] CP0_WATCHLO    = {5'd18, 3'd0};  // 8'h90
	localparam logic [CP0_ADDR_W-1:0] CP0_WATCHHI    = {5'd19, 3'd0};  // 8'h98
	localparam logic [CP0_ADDR_W-1:0] CP0_XCONTEXT   = {5'd20, 3'd0};  // 8'hA0
	localparam logic [CP0_ADDR_W-1:0] CP0_FRAMEMASK  = {5'd21, 3'd0};  // 8'hA8
	localparam logic [CP0_ADDR_W-1:0] CP0_DIAGNOSTIC = {5'd22, 3'd0};  // 8'hB0
	localparam logic [CP0_ADDR_W-1:0] CP0_DEBUG      = {5'd23, 3'd0};  // 8'hB8
	localparam logic [CP0_ADDR_W-1:0] CP0_DEPC       = {5'd24, 3'd0};  // 8'hC0
	localparam logic [CP0_ADDR_W-1:0] CP0_PERFCNT    = {5'd25, 3'd0};  // 8'hC8
	localparam logic [CP0_ADDR_W-1:0] CP0_PERFCTL0   = {5'd25, 3'd0};  // 8'hC8  PerfCtl0 (FEAT-026)
	localparam logic [CP0_ADDR_W-1:0] CP0_PERFCNT0   = {5'd25, 3'd1};  // 8'hC9  PerfCnt0
	localparam logic [CP0_ADDR_W-1:0] CP0_PERFCTL1   = {5'd25, 3'd2};  // 8'hCA  PerfCtl1
	localparam logic [CP0_ADDR_W-1:0] CP0_PERFCNT1   = {5'd25, 3'd3};  // 8'hCB  PerfCnt1
	localparam logic [CP0_ADDR_W-1:0] CP0_ERRCTL     = {5'd26, 3'd0};  // 8'hD0
	localparam logic [CP0_ADDR_W-1:0] CP0_CACHEERR   = {5'd27, 3'd0};  // 8'hD8
	localparam logic [CP0_ADDR_W-1:0] CP0_TAGLO      = {5'd28, 3'd0};  // 8'hE0
	localparam logic [CP0_ADDR_W-1:0] CP0_TAGHI      = {5'd29, 3'd0};  // 8'hE8
	localparam logic [CP0_ADDR_W-1:0] CP0_ERROREPC   = {5'd30, 3'd0};  // 8'hF0

	//-------------------------------------------------------------------------
	// CP0 Status register bit positions (selected fields used in this project)
	//-------------------------------------------------------------------------
	localparam int CP0_STATUS_IE_BIT      = 0;    // Global interrupt enable
	localparam int CP0_STATUS_EXL_BIT     = 1;    // Exception level
	localparam int CP0_STATUS_ERL_BIT     = 2;    // Error level
	localparam int CP0_STATUS_KSU_LSB     = 3;    // Privilege mode field [4:3]
	localparam int CP0_STATUS_KSU_MSB     = 4;
	localparam int CP0_STATUS_IM_LSB      = 8;    // Interrupt mask [15:8]
	localparam int CP0_STATUS_IM_MSB      = 15;
	localparam int CP0_STATUS_NMI_BIT     = 19;   // Entry through the reset vector was an NMI (FEAT-051 step 4)
	localparam int CP0_STATUS_SR_BIT      = 20;   // Entry through the reset vector was a soft reset (FEAT-051 step 4)
	localparam int CP0_STATUS_TS_BIT      = 21;   // TLB shutdown: a Machine Check was taken (FEAT-051 step 3)
	localparam int CP0_STATUS_BEV_BIT     = 22;   // Bootstrap exception vectors
	localparam int CP0_STATUS_FR_BIT      = 26;   // FPU register mode: 1 = 64-bit FPRs

	//-------------------------------------------------------------------------
	// CP0 Cause register bit positions (selected fields)
	//-------------------------------------------------------------------------
	localparam int CP0_CAUSE_EXCCODE_LSB  = 2;    // Exception code [6:2]
	localparam int CP0_CAUSE_EXCCODE_MSB  = 6;
	localparam int CP0_CAUSE_IP_LSB       = 8;    // Interrupt pending [15:8]
	localparam int CP0_CAUSE_IP_MSB       = 15;
	localparam int CP0_CAUSE_TI_BIT       = 30;   // Timer interrupt (Count == Compare)
	localparam int CP0_CAUSE_IV_BIT       = 23;   // Interrupt vector select
	localparam int CP0_CAUSE_WP_BIT       = 22;   // Watch deferred while EXL or ERL was set (FEAT-051 step 5)
	localparam int CP0_CAUSE_BD_BIT       = 31;   // Exception in branch-delay slot

	//-------------------------------------------------------------------------
	// Exception code values for CP0.Cause.ExcCode (illustrative subset).
	//-------------------------------------------------------------------------
	localparam logic [4:0] CP0_EXC_INT    = 5'd0;   // Interrupt
	localparam logic [4:0] CP0_EXC_MOD    = 5'd1;   // TLB modified (store to D=0)
	localparam logic [4:0] CP0_EXC_TLBL   = 5'd2;   // TLB miss/invalid on load/fetch
	localparam logic [4:0] CP0_EXC_TLBS   = 5'd3;   // TLB miss/invalid on store
	localparam logic [4:0] CP0_EXC_ADEL   = 5'd4;   // Address error load/fetch
	localparam logic [4:0] CP0_EXC_ADES   = 5'd5;   // Address error store
	localparam logic [4:0] CP0_EXC_IBE    = 5'd6;   // Bus error on instruction fetch
	localparam logic [4:0] CP0_EXC_DBE    = 5'd7;   // Bus error on data access
	localparam logic [4:0] CP0_EXC_SYS    = 5'd8;   // Syscall
	localparam logic [4:0] CP0_EXC_BP     = 5'd9;   // Breakpoint
	localparam logic [4:0] CP0_EXC_RI     = 5'd10;  // Reserved instruction
	localparam logic [4:0] CP0_EXC_CPU    = 5'd11;  // Coprocessor unusable
	localparam logic [4:0] CP0_EXC_OV     = 5'd12;  // Arithmetic overflow
	localparam logic [4:0] CP0_EXC_TRAP   = 5'd13;  // Trap
	localparam logic [4:0] CP0_EXC_FPE    = 5'd15;  // Floating-point exception
	localparam logic [4:0] CP0_EXC_WATCH  = 5'd23;  // Watch: WatchLo/WatchHi matched a fetch, load or store (FEAT-051 step 5)
	localparam logic [4:0] CP0_EXC_MCHECK = 5'd24;  // Machine Check: a TLB write would make two entries match

	//-------------------------------------------------------------------------
	// Exception-vector geometry (MIPS32r2 PRA §6.4)
	// Final vector = BASE + OFFSET where:
	//   BASE   = Status.BEV ? 32'hBFC0_0200 : {EBase[31:12], 12'h000}
	//   OFFSET depends on (BEV, IV, kind):
	//     TLB-refill    : 0x000
	//     Interrupt + IV: 0x200 (vectored mode, Status.BEV=0 & Cause.IV=1)
	//     General       : 0x180
	//   Exception-vector BASE when Status.BEV=1 differs from EBase:
	//     TLB-refill    : 0xBFC0_0200
	//     General/Int   : 0xBFC0_0200 + offset (per spec §6.4: BEV vectors)
	// The reset vector 0xBFC0_0000 is owned by program_counter, not CP0.
	//-------------------------------------------------------------------------
	localparam logic [31:0] CP0_BEV_VECTOR_BASE   = 32'hBFC0_0200;
	// Reset, soft reset and NMI share the reset vector (FEAT-051 step 4)
	localparam logic [31:0] CP0_RESET_VECTOR      = 32'hBFC0_0000;
	localparam logic [11:0] CP0_OFFSET_TLBREFILL  = 12'h000;
	localparam logic [11:0] CP0_OFFSET_GENERAL    = 12'h180;
	localparam logic [11:0] CP0_OFFSET_INTERRUPT  = 12'h200;

	//-------------------------------------------------------------------------
	// Vectored interrupts (FEAT-051 step 4, MIPS32 PRA Vol III 6.1.1.2 and 9.15)
	//   IntCtl {12,1}: IPTI [31:29] = 7 and IPPCI [28:26] = 7 (the timer and the
	//   performance-counter interrupt are ORed onto IP7, hw_irq[5]); VS [9:5] is the
	//   only writable field. With Cause.IV = 1, Status.BEV = 0 and VS != 0 an
	//   interrupt vectors to EBase + 0x200 + VN * (VS << 5).
	//   Config2 {16,2}: M = 1 (Config3 follows), no L2 or L3 cache.
	//   Config3 {16,3}: VInt = 1 (bit 5), VEIC (bit 6) = EIC_ENABLE, M = 0.
	//-------------------------------------------------------------------------
	localparam logic [31:0] CP0_INTCTL_RO       = 32'hFC00_0000;
	localparam logic [31:0] CP0_INTCTL_WMASK    = 32'h0000_03E0;
	localparam int          CP0_INTCTL_VS_LSB   = 5;
	localparam int          CP0_INTCTL_VS_MSB   = 9;
	localparam logic [31:0] CP0_CONFIG2_VALUE   = 32'h8000_0000;
	localparam logic [31:0] CP0_CONFIG3_VALUE   = 32'h0000_0020;
	localparam logic [31:0] CP0_CONFIG3_VEIC    = 32'h0000_0040;
	localparam logic [31:0] CP0_CONFIG3_SP      = 32'h0000_0010; // 1 KB pages (PageGrain)

	//-------------------------------------------------------------------------
	// Shadow register sets (FEAT-051 step 4, MIPS32 PRA 9.x SRSCtl / SRSMap)
	//   SRSCtl {12,2}: HSS [29:26] = SHADOW_SETS - 1 (read-only), EICSS [21:18]
	//   (read-only: the controller's set, 0 without EIC), ESS [15:12] and PSS [9:6] writable,
	//   CSS [3:0] read-only. SRSMap {12,3}: SSV7..SSV0, four bits each, the set a
	//   vectored interrupt VN switches to. Fields hold only the bits a set number
	//   needs; with SHADOW_SETS = 1 both registers read 0.
	//-------------------------------------------------------------------------
	localparam int          CP0_SRSCTL_HSS_LSB  = 26;
	localparam int          CP0_SRSCTL_EICSS_LSB = 18;
	localparam int          CP0_SRSCTL_ESS_LSB  = 12;
	localparam int          CP0_SRSCTL_PSS_LSB  = 6;
	localparam int          CP0_SRSCTL_CSS_LSB  = 0;

	//-------------------------------------------------------------------------
	// Identification and configuration (FEAT-044)
	//   PRId {15,0}: CompanyID [23:16] 0x49 ('I', IADTM: not a MIPS-assigned
	//   company), ProcessorID [15:8] 0x01 (mips32_1), Revision [7:0] 0x01.
	//   Config {16,0}: K0 [2:0] is writable; 2 makes kseg0 uncached. It resets
	//   to 3 (cacheable), the behaviour before Config existed.
	//-------------------------------------------------------------------------
	localparam logic [31:0] CP0_PRID_VALUE        = 32'h0049_0101;
	localparam logic [2:0]  CP0_CONFIG_K0_RESET   = 3'd3;
	localparam logic [2:0]  CP0_CONFIG_K0_UNCACHED = 3'd2;
endpackage : coprocessor_0_hdl_pkg
