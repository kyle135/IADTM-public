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

	localparam logic [CP0_ADDR_W-1:0] CP0_STATUS  = 5'd12;
	localparam logic [CP0_ADDR_W-1:0] CP0_CAUSE   = 5'd13;
	localparam logic [CP0_ADDR_W-1:0] CP0_EPC     = 5'd14;
	localparam logic [CP0_ADDR_W-1:0] CP0_PRID    = 5'd15;
endpackage : coprocessor_0_hdl_pkg
