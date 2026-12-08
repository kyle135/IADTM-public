//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_ddr2_pll.sv
//  Module:      gx75_ddr2_pll
//  Description:
//      DDR2 clocks from the 25 MHz oscillator, VCO 1200 MHz:
//        c0  150 MHz, 0 degrees    (controller, CK, DQS)
//        c1  150 MHz, 270 degrees  (write DQ and DM: a quarter cycle early)
//        c2  150 MHz, read capture; its phase moves in steps of 1/8 VCO period
//            (104 ps, 64 steps per cycle) through the dynamic phase-shift ports
//
//      Stepping: the phase stepper in this module moves c2 one step at a time
//      toward i_phase_target (0..63, in steps after lock) on i_scanclk, and
//      reports the step count reached in o_phase. Cyclone IV PLL dynamic phase
//      shift: phasecounterselect 3'b100 selects C2; each phasestep pulse is held
//      for two scanclk cycles and the PLL answers with phasedone low, then high.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_ddr2_pll
(   input  wire       i_clk_25m,                // 25 MHz reference
    input  wire       i_areset,                 // Asynchronous reset (active high)
    input  wire       i_scanclk,                // Phase-step clock (<= 100 MHz)
    input  wire [5:0] i_phase_target,           // Wanted c2 step (quasi-static)
    output wire       o_clk0,                   // 150 MHz
    output wire       o_clk270,                 // 150 MHz, 270 degrees
    output wire       o_clk_cap,                // 150 MHz, stepped phase
    output wire       o_locked,                 // PLL locked
    output reg  [5:0] o_phase = 6'd0,           // c2 steps applied since lock
    output wire       o_phase_busy              // Stepping in progress
);

    wire [4:0] w_clk;
    wire       w_phasedone;
    reg        r_phasestep = 1'b0;
    reg        r_updown    = 1'b1;
    reg  [2:0] r_st        = 3'd0;
    reg  [3:0] r_to        = 4'd0;            // phasedone wait timeout
    reg  [1:0] r_lock_s    = 2'd0;
    reg  [5:0] r_target_s1 = 6'd0, r_target_s2 = 6'd0;

    altpll
    #(  .bandwidth_type          ( "AUTO"           ),
        .clk0_divide_by          ( 1                ),
        .clk0_duty_cycle         ( 50               ),
        .clk0_multiply_by        ( 6                ),
        .clk0_phase_shift        ( "0"              ),
        .clk1_divide_by          ( 1                ),
        .clk1_duty_cycle         ( 50               ),
        .clk1_multiply_by        ( 6                ),
        .clk1_phase_shift        ( "5000"           ),
        .clk2_divide_by          ( 1                ),
        .clk2_duty_cycle         ( 50               ),
        .clk2_multiply_by        ( 6                ),
        .clk2_phase_shift        ( "0"              ),
        .compensate_clock        ( "CLK0"           ),
        .inclk0_input_frequency  ( 40000            ),
        .intended_device_family  ( "Cyclone IV GX"  ),
        .lpm_type                ( "altpll"         ),
        .operation_mode          ( "NORMAL"         ),
        .pll_type                ( "AUTO"           ),
        .vco_frequency_control   ( "MANUAL_PHASE"   ),
        .vco_phase_shift_step    ( 104              ),
        .port_areset             ( "PORT_USED"      ),
        .port_inclk0             ( "PORT_USED"      ),
        .port_locked             ( "PORT_USED"      ),
        .port_phasecounterselect ( "PORT_USED"      ),
        .port_phasedone          ( "PORT_USED"      ),
        .port_phasestep          ( "PORT_USED"      ),
        .port_phaseupdown        ( "PORT_USED"      ),
        .port_scanclk            ( "PORT_USED"      ),
        .port_clk0               ( "PORT_USED"      ),
        .port_clk1               ( "PORT_USED"      ),
        .port_clk2               ( "PORT_USED"      ),
        .port_clk3               ( "PORT_UNUSED"    ),
        .port_clk4               ( "PORT_UNUSED"    ),
        .width_clock             ( 5                ),
        .width_phasecounterselect( 3                ))
    u_pll
    (   .inclk              ( {1'b0, i_clk_25m} ),
        .areset             ( i_areset          ),
        .clk                ( w_clk             ),
        .locked             ( o_locked          ),
        .phasecounterselect ( 3'b100            ),
        .phasestep          ( r_phasestep       ),
        .phaseupdown        ( r_updown          ),
        .scanclk            ( i_scanclk         ),
        .phasedone          ( w_phasedone       ));

    assign o_clk0       = w_clk[0];
    assign o_clk270     = w_clk[1];
    assign o_clk_cap    = w_clk[2];
    assign o_phase_busy = (r_st != 3'd0) | (o_phase != r_target_s2);

    // Phase stepper (scanclk domain). The target crosses from the host's domain
    // as a quasi-static value; it is sampled twice and must be set before use.
    always @(posedge i_scanclk) begin
        r_lock_s    <= {r_lock_s[0], o_locked};
        r_target_s1 <= i_phase_target;
        r_target_s2 <= r_target_s1;
        if (!r_lock_s[1]) begin
            r_st        <= 3'd0;
            r_phasestep <= 1'b0;
            o_phase     <= 6'd0;
        end
        else begin
            case (r_st)
                3'd0: if (o_phase != r_target_s2) begin
                          r_updown    <= 1'b1;          // Always step later (wraps at 64)
                          r_phasestep <= 1'b1;
                          r_st        <= 3'd1;
                      end
                3'd1: r_st <= 3'd2;                     // phasestep held two cycles
                3'd2: begin r_phasestep <= 1'b0; r_to <= 4'd0; r_st <= 3'd3; end
                3'd3: begin                             // PLL busy (or a missed pulse)
                          r_to <= r_to + 4'd1;
                          if (!w_phasedone || (&r_to)) r_st <= 3'd4;
                      end
                3'd4: if (w_phasedone) begin            // Step applied
                          o_phase <= o_phase + 6'd1;
                          r_st    <= 3'd0;
                      end
                default: r_st <= 3'd0;
            endcase
        end
    end

endmodule : gx75_ddr2_pll
`default_nettype wire
