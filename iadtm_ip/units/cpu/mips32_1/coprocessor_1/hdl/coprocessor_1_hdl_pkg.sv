//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     coprocessor_1_hdl_pkg
// Description:     Common CP1 constants used by the coprocessor_1 stub.
//---------------------------------------------------------------------------------------
package coprocessor_1_hdl_pkg;
    parameter int D = 32;
    parameter int O = 5;
    parameter int FPR_COUNT = 32;

    //-------------------------------------------------------------------------
    // CP1 register-map constants for FPU register file views.
    // These map logical floating-point registers F0..F31.
    //-------------------------------------------------------------------------
    localparam logic [O-1:0] CP1_F0  = 5'd0;
    localparam logic [O-1:0] CP1_F1  = 5'd1;
    localparam logic [O-1:0] CP1_F2  = 5'd2;
    localparam logic [O-1:0] CP1_F3  = 5'd3;
    localparam logic [O-1:0] CP1_F4  = 5'd4;
    localparam logic [O-1:0] CP1_F5  = 5'd5;
    localparam logic [O-1:0] CP1_F6  = 5'd6;
    localparam logic [O-1:0] CP1_F7  = 5'd7;
    localparam logic [O-1:0] CP1_F8  = 5'd8;
    localparam logic [O-1:0] CP1_F9  = 5'd9;
    localparam logic [O-1:0] CP1_F10 = 5'd10;
    localparam logic [O-1:0] CP1_F11 = 5'd11;
    localparam logic [O-1:0] CP1_F12 = 5'd12;
    localparam logic [O-1:0] CP1_F13 = 5'd13;
    localparam logic [O-1:0] CP1_F14 = 5'd14;
    localparam logic [O-1:0] CP1_F15 = 5'd15;
    localparam logic [O-1:0] CP1_F16 = 5'd16;
    localparam logic [O-1:0] CP1_F17 = 5'd17;
    localparam logic [O-1:0] CP1_F18 = 5'd18;
    localparam logic [O-1:0] CP1_F19 = 5'd19;
    localparam logic [O-1:0] CP1_F20 = 5'd20;
    localparam logic [O-1:0] CP1_F21 = 5'd21;
    localparam logic [O-1:0] CP1_F22 = 5'd22;
    localparam logic [O-1:0] CP1_F23 = 5'd23;
    localparam logic [O-1:0] CP1_F24 = 5'd24;
    localparam logic [O-1:0] CP1_F25 = 5'd25;
    localparam logic [O-1:0] CP1_F26 = 5'd26;
    localparam logic [O-1:0] CP1_F27 = 5'd27;
    localparam logic [O-1:0] CP1_F28 = 5'd28;
    localparam logic [O-1:0] CP1_F29 = 5'd29;
    localparam logic [O-1:0] CP1_F30 = 5'd30;
    localparam logic [O-1:0] CP1_F31 = 5'd31;

    //-------------------------------------------------------------------------
    // FCSR logical structure constants for future IEEE-754 compliance work.
    //-------------------------------------------------------------------------
    localparam int CP1_FCSR_FCC_LSB = 23; // Condition-code bits (implementation-dependent subset)
    localparam int CP1_FCSR_FCC_MSB = 31;
    localparam int CP1_FCSR_CE_LSB  = 12; // Cause Enable / exception mask region (project-defined)
    localparam int CP1_FCSR_CE_MSB  = 17;
    localparam int CP1_FCSR_FLAG_LSB= 2;  // Sticky exception flags region
    localparam int CP1_FCSR_FLAG_MSB= 6;
endpackage : coprocessor_1_hdl_pkg
