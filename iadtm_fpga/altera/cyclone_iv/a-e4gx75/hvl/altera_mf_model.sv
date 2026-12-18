//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        altera_mf_model.sv
//  Modules:     altpll, altddio_out, altddio_bidir, dcfifo, altsyncram (behavioural,
//               simulation only)
//
//  Description:
//      Stand-ins for the altera_mf megafunctions that the A-E4GX gx75_bringup_top uses,
//      for its bench in Verilator (VER-068), which cannot elaborate altera_mf. Same names,
//      ports and the parameters the board's RTL sets; a configuration the model does not
//      implement stops the simulation ($fatal). Timescale 1 ns.
//
//        altpll       clk[k] = inclk[0] x clkk_multiply_by / clkk_divide_by, 50 % duty,
//                     delayed by clkk_phase_shift (ps). Edges are placed at absolute
//                     times from the first inclk rising edge after areset, so outputs
//                     do not drift from one another. locked rises 32 inclk cycles after
//                     areset falls. Dynamic phase shift (Cyclone IV): a phasestep pulse,
//                     seen at a scanclk rising edge, moves the counter phasecounterselect
//                     names (3'b010 + k: C k) by vco_phase_shift_step ps, later for
//                     phaseupdown 1; phasedone goes low on the next scanclk edge and
//                     high two edges later, when the step has been applied.
//        altddio_out  datain_h and datain_l taken at the outclock rising edge; dataout is
//                     datain_h while outclock is high and datain_l while it is low. oe is
//                     taken at the rising edge with oe_reg "REGISTERED".
//        altddio_bidir the same output path on padio, plus dataout_h = padio at the
//                     inclock rising edge and dataout_l = padio at the falling edge
//                     before it, both shown from the rising edge (altera_mf altddio_in).
//        dcfifo       lpm_showahead "ON" only. Pointers cross through three stages of
//                     the other clock, so rdempty and wrfull lag as in the part. A write
//                     while full or a read while empty is ignored, as with the checking
//                     on, and also reported: the user logic should never try.
//        altsyncram   "BIDIR_DUAL_PORT", unregistered outputs, registered addresses: q
//                     shows the word at the address taken at the last clock edge, new
//                     data for a write through the same port.
//
//      Failures print "[FAIL] <module>: ..." and count in the instance's `errors`.
//      Not modelled: clear and set ports other than dcfifo's aclr, clock enables tied
//      off by the RTL, ECC, byte enables of altsyncram (the RTL ties them to 1).
//
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module altpll
#(  parameter string  bandwidth_type           = "AUTO",
    parameter int     clk0_divide_by           = 1,  parameter int clk0_multiply_by = 1,
    parameter int     clk0_duty_cycle          = 50, parameter string clk0_phase_shift = "0",
    parameter int     clk1_divide_by           = 1,  parameter int clk1_multiply_by = 1,
    parameter int     clk1_duty_cycle          = 50, parameter string clk1_phase_shift = "0",
    parameter int     clk2_divide_by           = 1,  parameter int clk2_multiply_by = 1,
    parameter int     clk2_duty_cycle          = 50, parameter string clk2_phase_shift = "0",
    parameter string  compensate_clock         = "CLK0",
    parameter int     inclk0_input_frequency   = 40000,         // ps
    parameter string  intended_device_family   = "Cyclone IV GX",
    parameter string  lpm_type                 = "altpll",
    parameter string  operation_mode           = "NORMAL",
    parameter string  pll_type                 = "AUTO",
    parameter string  vco_frequency_control    = "AUTO",
    parameter int     vco_phase_shift_step     = 0,             // ps
    parameter string  port_areset              = "PORT_UNUSED",
    parameter string  port_inclk0              = "PORT_USED",
    parameter string  port_locked              = "PORT_UNUSED",
    parameter string  port_phasecounterselect  = "PORT_UNUSED",
    parameter string  port_phasedone           = "PORT_UNUSED",
    parameter string  port_phasestep           = "PORT_UNUSED",
    parameter string  port_phaseupdown         = "PORT_UNUSED",
    parameter string  port_scanclk             = "PORT_UNUSED",
    parameter string  port_clk0                = "PORT_USED",
    parameter string  port_clk1                = "PORT_UNUSED",
    parameter string  port_clk2                = "PORT_UNUSED",
    parameter string  port_clk3                = "PORT_UNUSED",
    parameter string  port_clk4                = "PORT_UNUSED",
    parameter int     width_clock              = 5,
    parameter int     width_phasecounterselect = 3)
(   input  wire [1:0]                          inclk,
    input  wire                                areset,
    output logic [width_clock-1:0]             clk = '0,
    output logic                               locked = 1'b0,
    input  wire [width_phasecounterselect-1:0] phasecounterselect,
    input  wire                                phasestep,
    input  wire                                phaseupdown,
    input  wire                                scanclk,
    output logic                               phasedone = 1'b1);
    localparam real IN_NS = inclk0_input_frequency / 1000.0;
    int      errors = 0;
    realtime r_t0;
    logic    r_run = 1'b0;
    int      r_lock = 0;
    real     r_ph [3];                          // Phase of C0-C2, ns (static plus steps)
    int      r_steps [3];                       // Dynamic steps applied
    logic    r_step_prev = 1'b0;
    int      r_pd_cnt = 0;

    function automatic real ps_to_ns(input string s);
        return real'(s.atoi()) / 1000.0;
    endfunction
    initial begin
        if (clk0_duty_cycle != 50 || clk1_duty_cycle != 50 || clk2_duty_cycle != 50)
            $fatal(1, "altpll model: 50 %% duty only");
        if (port_clk3 == "PORT_USED" || port_clk4 == "PORT_USED")
            $fatal(1, "altpll model: clk3 and clk4 are not modelled");
        r_ph[0] = ps_to_ns(clk0_phase_shift);
        r_ph[1] = ps_to_ns(clk1_phase_shift);
        r_ph[2] = ps_to_ns(clk2_phase_shift);
        r_steps = '{0, 0, 0};
    end

    always @(posedge inclk[0] or posedge areset)
        if (areset) begin r_run <= 1'b0; r_lock <= 0; locked <= 1'b0; end
        else begin
            if (!r_run) begin r_t0 = $realtime; r_run <= 1'b1; end
            if (r_lock < 32) r_lock <= r_lock + 1;
            else             locked <= 1'b1;
        end

    // Output k: edge n at t0 + phase + n x half period; level high after even edges
    task automatic run_clock(input int k, input int mult, input int div);
        real     h = IN_NS * div / mult / 2.0;
        longint  n = 0;
        realtime t;
        forever begin
            wait (r_run);
            t = r_t0 + r_ph[k] + real'(r_steps[k]) * vco_phase_shift_step / 1000.0 + h * real'(n);
            if (t < $realtime) begin n++; continue; end   // a step moved the edge earlier
            #(t - $realtime);
            if (!r_run) begin n = 0; clk[k] = 1'b0; continue; end
            // a step may have moved this edge later while waiting: recompute
            t = r_t0 + r_ph[k] + real'(r_steps[k]) * vco_phase_shift_step / 1000.0 + h * real'(n);
            if (t > $realtime + 0.0005) continue;
            clk[k] = (n % 2 == 0);
            n++;
        end
    endtask
    initial fork
        run_clock(0, clk0_multiply_by, clk0_divide_by);
        if (port_clk1 == "PORT_USED") run_clock(1, clk1_multiply_by, clk1_divide_by);
        if (port_clk2 == "PORT_USED") run_clock(2, clk2_multiply_by, clk2_divide_by);
    join

    // Dynamic phase stepping
    int r_c;                                    // Counter being stepped
    always @(posedge scanclk) begin
        r_step_prev <= phasestep;
        if (r_pd_cnt != 0) begin
            r_pd_cnt <= r_pd_cnt - 1;
            if (r_pd_cnt == 1) phasedone <= 1'b1;
        end
        else if (phasestep && !r_step_prev && port_phasestep == "PORT_USED") begin
            r_c = int'(phasecounterselect) - 2;
            if (vco_frequency_control != "MANUAL_PHASE" || r_c < 0 || r_c > 2)
                $fatal(1, "altpll model: phase step on counter select %b", phasecounterselect);
            r_steps[r_c] = r_steps[r_c] + (phaseupdown ? 1 : -1);
            phasedone  <= 1'b0;
            r_pd_cnt   <= 2;
        end
    end
endmodule : altpll

module altddio_out
#(  parameter int    width                  = 1,
    parameter string intended_device_family = "Cyclone IV GX",
    parameter string lpm_type               = "altddio_out",
    parameter string oe_reg                 = "UNREGISTERED",
    parameter string power_up_high          = "OFF",
    parameter string extend_oe_disable      = "OFF",
    parameter string invert_output          = "OFF")
(   input  wire [width-1:0] datain_h, datain_l,
    input  wire             outclock, outclocken, oe, aclr, aset, sclr, sset,
    output wire [width-1:0] dataout,
    output wire [width-1:0] oe_out);
    logic [width-1:0] r_h = '0, r_l = '0;
    logic             r_oe = 1'b0;
    initial if (extend_oe_disable != "OFF" || invert_output != "OFF" || power_up_high != "OFF")
        $fatal(1, "altddio_out model: extend_oe_disable, invert_output and power_up_high are not modelled");
    always @(posedge outclock)
        if (outclocken) begin r_h <= datain_h; r_l <= datain_l; r_oe <= oe; end
    wire w_oe = (oe_reg == "REGISTERED") ? r_oe : oe;
    assign dataout = w_oe ? (outclock ? r_h : r_l) : {width{1'bz}};
    assign oe_out  = {width{w_oe}};
    wire unused = &{1'b0, aclr, aset, sclr, sset};
endmodule : altddio_out

module altddio_bidir
#(  parameter int    width                    = 1,
    parameter string intended_device_family   = "Cyclone IV GX",
    parameter string lpm_type                 = "altddio_bidir",
    parameter string oe_reg                   = "UNREGISTERED",
    parameter string implement_input_in_lcell = "OFF",
    parameter string power_up_high            = "OFF",
    parameter string extend_oe_disable        = "OFF")
(   input  wire [width-1:0] datain_h, datain_l,
    input  wire             outclock, outclocken, oe, inclock, inclocken, aclr, aset, sclr, sset,
    output logic [width-1:0] dataout_h = '0,
    output logic [width-1:0] dataout_l = '0,
    inout  wire [width-1:0] padio,
    output wire [width-1:0] combout, dqsundelayedout, oe_out);
    logic [width-1:0] r_h = '0, r_l = '0, r_fall = '0;
    logic             r_oe = 1'b0;
    initial if (extend_oe_disable != "OFF" || power_up_high != "OFF")
        $fatal(1, "altddio_bidir model: extend_oe_disable and power_up_high are not modelled");
    always @(posedge outclock)
        if (outclocken) begin r_h <= datain_h; r_l <= datain_l; r_oe <= oe; end
    wire w_oe = (oe_reg == "REGISTERED") ? r_oe : oe;
    assign padio   = w_oe ? (outclock ? r_h : r_l) : {width{1'bz}};
    assign oe_out  = {width{w_oe}};
    assign combout = padio;
    assign dqsundelayedout = padio;
    always @(negedge inclock) if (inclocken) r_fall <= padio;
    always @(posedge inclock) if (inclocken) begin dataout_h <= padio; dataout_l <= r_fall; end
    wire unused = &{1'b0, aclr, aset, sclr, sset};
endmodule : altddio_bidir

module dcfifo
#(  parameter string intended_device_family = "Cyclone IV GX",
    parameter string lpm_type               = "dcfifo",
    parameter int    lpm_numwords           = 16,
    parameter int    lpm_width              = 8,
    parameter int    lpm_widthu             = 4,
    parameter string lpm_showahead          = "OFF",
    parameter string overflow_checking      = "ON",
    parameter string underflow_checking     = "ON",
    parameter string use_eab                = "ON",
    parameter int    rdsync_delaypipe       = 4,
    parameter int    wrsync_delaypipe       = 4,
    parameter string write_aclr_synch       = "OFF",
    parameter string read_aclr_synch        = "OFF")
(   input  wire                  aclr,
    input  wire                  wrclk, wrreq,
    input  wire [lpm_width-1:0]  data,
    output wire                  wrfull, wrempty,
    output wire [lpm_widthu-1:0] wrusedw,
    input  wire                  rdclk, rdreq,
    output wire [lpm_width-1:0]  q,
    output wire                  rdempty, rdfull,
    output wire [lpm_widthu-1:0] rdusedw,
    output wire [1:0]            eccstatus);
    int             errors = 0;
    logic [lpm_width-1:0] mem [lpm_numwords];
    int             r_wp = 0, r_rp = 0;         // Pointers, counting every word
    int             r_wp_s [3], r_rp_s [3];     // ... seen by the other clock
    initial begin
        if (lpm_showahead != "ON") $fatal(1, "dcfifo model: lpm_showahead ON only");
        r_wp_s = '{0, 0, 0}; r_rp_s = '{0, 0, 0};
    end
    always @(posedge wrclk or posedge aclr)
        if (aclr) begin r_wp <= 0; r_rp_s <= '{0, 0, 0}; end
        else begin
            r_rp_s <= '{r_rp, r_rp_s[0], r_rp_s[1]};
            if (wrreq) begin
                if (r_wp - r_rp_s[2] >= lpm_numwords) begin
                    errors++;
                    $display("[FAIL] dcfifo %m: write while full (t=%0t)", $time);
                end
                else begin
                    mem[r_wp % lpm_numwords] <= data;
                    r_wp <= r_wp + 1;
                end
            end
        end
    always @(posedge rdclk or posedge aclr)
        if (aclr) begin r_rp <= 0; r_wp_s <= '{0, 0, 0}; end
        else begin
            r_wp_s <= '{r_wp, r_wp_s[0], r_wp_s[1]};
            if (rdreq) begin
                if (r_rp == r_wp_s[2]) begin
                    errors++;
                    $display("[FAIL] dcfifo %m: read while empty (t=%0t)", $time);
                end
                else r_rp <= r_rp + 1;
            end
        end
    assign q       = mem[r_rp % lpm_numwords];
    assign rdempty = (r_rp == r_wp_s[2]);
    assign rdfull  = (r_wp_s[2] - r_rp >= lpm_numwords);
    assign rdusedw = lpm_widthu'(r_wp_s[2] - r_rp);
    assign wrfull  = (r_wp - r_rp_s[2] >= lpm_numwords);
    assign wrempty = (r_wp == r_rp_s[2]);
    assign wrusedw = lpm_widthu'(r_wp - r_rp_s[2]);
    assign eccstatus = 2'b00;
endmodule : dcfifo

module altsyncram
#(  parameter string intended_device_family             = "Cyclone IV GX",
    parameter string lpm_type                           = "altsyncram",
    parameter string operation_mode                     = "SINGLE_PORT",
    parameter int    width_a = 8, parameter int widthad_a = 1, parameter int numwords_a = 2,
    parameter int    width_b = 8, parameter int widthad_b = 1, parameter int numwords_b = 2,
    parameter int    width_byteena_a = 1, parameter int width_byteena_b = 1,
    parameter string outdata_reg_a                      = "UNREGISTERED",
    parameter string outdata_reg_b                      = "UNREGISTERED",
    parameter string address_reg_b                      = "CLOCK1",
    parameter string indata_reg_b                       = "CLOCK1",
    parameter string wrcontrol_wraddress_reg_b          = "CLOCK1",
    parameter string read_during_write_mode_mixed_ports = "DONT_CARE",
    parameter string read_during_write_mode_port_a      = "NEW_DATA_NO_NBE_READ",
    parameter string read_during_write_mode_port_b      = "NEW_DATA_NO_NBE_READ",
    parameter string power_up_uninitialized             = "FALSE",
    parameter string ram_block_type                     = "AUTO",
    parameter string clock_enable_input_a               = "BYPASS",
    parameter string clock_enable_input_b               = "BYPASS",
    parameter string clock_enable_output_a              = "BYPASS",
    parameter string clock_enable_output_b              = "BYPASS")
(   input  wire                       clock0, clock1,
    input  wire [widthad_a-1:0]       address_a,
    input  wire [widthad_b-1:0]       address_b,
    input  wire                       wren_a, wren_b, rden_a, rden_b,
    input  wire [width_a-1:0]         data_a,
    input  wire [width_b-1:0]         data_b,
    output wire [width_a-1:0]         q_a,
    output wire [width_b-1:0]         q_b,
    input  wire                       aclr0, aclr1, addressstall_a, addressstall_b,
    input  wire [width_byteena_a-1:0] byteena_a,
    input  wire [width_byteena_b-1:0] byteena_b,
    input  wire                       clocken0, clocken1, clocken2, clocken3,
    output wire [2:0]                 eccstatus);
    logic [width_a-1:0]   mem [numwords_a];
    logic [widthad_a-1:0] r_a = '0;
    logic [widthad_b-1:0] r_b = '0;
    initial begin
        if (operation_mode != "BIDIR_DUAL_PORT" || width_a != width_b || numwords_a != numwords_b ||
            outdata_reg_a != "UNREGISTERED" || outdata_reg_b != "UNREGISTERED" || address_reg_b != "CLOCK1")
            $fatal(1, "altsyncram model: only the mailbox's configuration is modelled");
        for (int i = 0; i < numwords_a; i++) mem[i] = '0;
    end
    always @(posedge clock0) begin
        r_a <= address_a;
        if (wren_a) mem[address_a] = data_a;
    end
    always @(posedge clock1) begin
        r_b <= address_b;
        if (wren_b) mem[address_b] = data_b;
    end
    assign q_a = mem[r_a];
    assign q_b = mem[r_b];
    assign eccstatus = 3'b000;
    wire unused = &{1'b0, rden_a, rden_b, aclr0, aclr1, addressstall_a, addressstall_b,
                    byteena_a, byteena_b, clocken0, clocken1, clocken2, clocken3};
endmodule : altsyncram

`default_nettype wire
