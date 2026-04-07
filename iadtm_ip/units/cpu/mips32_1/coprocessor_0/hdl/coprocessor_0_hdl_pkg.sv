//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     coprocessor_0_hdl_pkg
// Description:     Common CP0 constants used by the coprocessor_0 stub.
//---------------------------------------------------------------------------------------
package coprocessor_0_hdl_pkg;
	parameter int D = 32;
	parameter int CP0_ADDR_W = 5;

	//-------------------------------------------------------------------------
	// CP0 register index map (MIPS32 privileged resource architecture).
	// Not every register is required for the current core, but this full map
	// gives a stable foundation for incremental implementation.
	//-------------------------------------------------------------------------
	localparam logic [CP0_ADDR_W-1:0] CP0_INDEX     = 5'd0;
	localparam logic [CP0_ADDR_W-1:0] CP0_RANDOM    = 5'd1;
	localparam logic [CP0_ADDR_W-1:0] CP0_ENTRYLO0  = 5'd2;
	localparam logic [CP0_ADDR_W-1:0] CP0_ENTRYLO1  = 5'd3;
	localparam logic [CP0_ADDR_W-1:0] CP0_CONTEXT   = 5'd4;
	localparam logic [CP0_ADDR_W-1:0] CP0_PAGEMASK  = 5'd5;
	localparam logic [CP0_ADDR_W-1:0] CP0_WIRED     = 5'd6;
	localparam logic [CP0_ADDR_W-1:0] CP0_BADVADDR  = 5'd8;
	localparam logic [CP0_ADDR_W-1:0] CP0_COUNT     = 5'd9;
	localparam logic [CP0_ADDR_W-1:0] CP0_ENTRYHI   = 5'd10;
	localparam logic [CP0_ADDR_W-1:0] CP0_COMPARE   = 5'd11;
	localparam logic [CP0_ADDR_W-1:0] CP0_STATUS    = 5'd12;
	localparam logic [CP0_ADDR_W-1:0] CP0_CAUSE     = 5'd13;
	localparam logic [CP0_ADDR_W-1:0] CP0_EPC       = 5'd14;
	localparam logic [CP0_ADDR_W-1:0] CP0_PRID      = 5'd15;
	localparam logic [CP0_ADDR_W-1:0] CP0_CONFIG    = 5'd16;
	localparam logic [CP0_ADDR_W-1:0] CP0_LLADDR    = 5'd17;
	localparam logic [CP0_ADDR_W-1:0] CP0_WATCHLO   = 5'd18;
	localparam logic [CP0_ADDR_W-1:0] CP0_WATCHHI   = 5'd19;
	localparam logic [CP0_ADDR_W-1:0] CP0_XCONTEXT  = 5'd20;
	localparam logic [CP0_ADDR_W-1:0] CP0_FRAMEMASK = 5'd21;
	localparam logic [CP0_ADDR_W-1:0] CP0_DIAGNOSTIC= 5'd22;
	localparam logic [CP0_ADDR_W-1:0] CP0_DEBUG     = 5'd23;
	localparam logic [CP0_ADDR_W-1:0] CP0_DEPC      = 5'd24;
	localparam logic [CP0_ADDR_W-1:0] CP0_PERFCNT   = 5'd25;
	localparam logic [CP0_ADDR_W-1:0] CP0_ERRCTL    = 5'd26;
	localparam logic [CP0_ADDR_W-1:0] CP0_CACHEERR  = 5'd27;
	localparam logic [CP0_ADDR_W-1:0] CP0_TAGLO     = 5'd28;
	localparam logic [CP0_ADDR_W-1:0] CP0_TAGHI     = 5'd29;
	localparam logic [CP0_ADDR_W-1:0] CP0_ERROREPC  = 5'd30;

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
	localparam int CP0_STATUS_BEV_BIT     = 22;   // Bootstrap exception vectors

	//-------------------------------------------------------------------------
	// CP0 Cause register bit positions (selected fields)
	//-------------------------------------------------------------------------
	localparam int CP0_CAUSE_EXCCODE_LSB  = 2;    // Exception code [6:2]
	localparam int CP0_CAUSE_EXCCODE_MSB  = 6;
	localparam int CP0_CAUSE_IP_LSB       = 8;    // Interrupt pending [15:8]
	localparam int CP0_CAUSE_IP_MSB       = 15;
	localparam int CP0_CAUSE_IV_BIT       = 23;   // Interrupt vector select
	localparam int CP0_CAUSE_BD_BIT       = 31;   // Exception in branch-delay slot

	//-------------------------------------------------------------------------
	// Exception code values for CP0.Cause.ExcCode (illustrative subset).
	//-------------------------------------------------------------------------
	localparam logic [4:0] CP0_EXC_INT    = 5'd0;   // Interrupt
	localparam logic [4:0] CP0_EXC_ADEL   = 5'd4;   // Address error load/fetch
	localparam logic [4:0] CP0_EXC_ADES   = 5'd5;   // Address error store
	localparam logic [4:0] CP0_EXC_SYS    = 5'd8;   // Syscall
	localparam logic [4:0] CP0_EXC_BP     = 5'd9;   // Breakpoint
	localparam logic [4:0] CP0_EXC_RI     = 5'd10;  // Reserved instruction
	localparam logic [4:0] CP0_EXC_OV     = 5'd12;  // Arithmetic overflow
	localparam logic [4:0] CP0_EXC_TRAP   = 5'd13;  // Trap
	localparam logic [4:0] CP0_EXC_FPE    = 5'd15;  // Floating-point exception
endpackage : coprocessor_0_hdl_pkg
