//alt_c3gxb_reconfig BASE_PORT_WIDTH=4 CBX_SINGLE_OUTPUT_FILE="ON" DEVICE_FAMILY="Cyclone IV GX" ENABLE_BUF_CAL="TRUE" ENABLE_CHL_ADDR_FOR_ANALOG_CTRL="FALSE" NUMBER_OF_CHANNELS=4 NUMBER_OF_RECONFIG_PORTS=1 READ_BASE_PORT_WIDTH=4 RECONFIG_FROMGXB_WIDTH=5 RECONFIG_TOGXB_WIDTH=4 TX_PREEMP_PORT_WIDTH=5 busy data_valid error offset_cancellation_reset read reconfig_clk reconfig_fromgxb reconfig_mode_sel reconfig_togxb tx_preemp tx_preemp_out tx_vodctrl tx_vodctrl_out write_all
//VERSION_BEGIN 18.0 cbx_alt_c3gxb_reconfig 2018:04:18:06:50:44:SJ cbx_alt_cal 2018:04:18:06:50:44:SJ cbx_alt_dprio 2018:04:18:06:50:44:SJ cbx_altera_syncram_nd_impl 2018:04:18:06:50:44:SJ cbx_altsyncram 2018:04:18:06:50:44:SJ cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_lpm_counter 2018:04:18:06:50:44:SJ cbx_lpm_decode 2018:04:18:06:50:44:SJ cbx_lpm_mux 2018:04:18:06:50:44:SJ cbx_lpm_shiftreg 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ cbx_stratixiii 2018:04:18:06:50:44:SJ cbx_stratixv 2018:04:18:06:50:44:SJ cbx_util_mgl 2018:04:18:06:50:44:SJ  VERSION_END
// synthesis VERILOG_INPUT_VERSION VERILOG_2001
// altera message_off 10463



// Copyright (C) 2018  Intel Corporation. All rights reserved.
//  Your use of Intel Corporation's design tools, logic functions 
//  and other software and tools, and its AMPP partner logic 
//  functions, and any output files from any of the foregoing 
//  (including device programming or simulation files), and any 
//  associated documentation or information are expressly subject 
//  to the terms and conditions of the Intel Program License 
//  Subscription Agreement, the Intel Quartus Prime License Agreement,
//  the Intel FPGA IP License Agreement, or other applicable license
//  agreement, including, without limitation, that your use is for
//  the sole purpose of programming logic devices manufactured by
//  Intel and sold by Intel or its authorized distributors.  Please
//  refer to the applicable agreement for further details.




//alt_dprio address_width=16 CBX_SINGLE_OUTPUT_FILE="ON" device_family="Cyclone IV GX" quad_address_width=9 address busy datain dataout dpclk dpriodisable dprioin dprioload dprioout quad_address rden reset wren wren_data
//VERSION_BEGIN 18.0 cbx_alt_dprio 2018:04:18:06:50:44:SJ cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_lpm_counter 2018:04:18:06:50:44:SJ cbx_lpm_decode 2018:04:18:06:50:44:SJ cbx_lpm_shiftreg 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ  VERSION_END


//lpm_compare CBX_SINGLE_OUTPUT_FILE="ON" DEVICE_FAMILY="Cyclone IV GX" LPM_WIDTH=6 aeb agb dataa datab
//VERSION_BEGIN 18.0 cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ  VERSION_END


//lpm_compare CBX_SINGLE_OUTPUT_FILE="ON" DEVICE_FAMILY="Cyclone IV GX" LPM_WIDTH=6 ageb alb dataa datab
//VERSION_BEGIN 18.0 cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ  VERSION_END


//lpm_compare CBX_SINGLE_OUTPUT_FILE="ON" DEVICE_FAMILY="Cyclone IV GX" LPM_WIDTH=6 aeb dataa datab
//VERSION_BEGIN 18.0 cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ  VERSION_END

//synthesis_resources = 
//synopsys translate_off
`timescale 1 ps / 1 ps
//synopsys translate_on
module  gx75_gxb_reconfig_cmpr_hv8
	( 
	aeb,
	dataa,
	datab) /* synthesis synthesis_clearbox=1 */;
	output   aeb;
	input   [5:0]  dataa;
	input   [5:0]  datab;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_off
`endif
	tri0   [5:0]  dataa;
	tri0   [5:0]  datab;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_on
`endif

	wire  [0:0]  aeb_result_wire;
	wire  [0:0]  aneb_result_wire;
	wire  [14:0]  data_wire;
	wire  eq_wire;

	assign
		aeb = eq_wire,
		aeb_result_wire = (~ aneb_result_wire),
		aneb_result_wire = ((data_wire[0] | data_wire[1]) | data_wire[2]),
		data_wire = {datab[5], dataa[5], datab[4], dataa[4], datab[3], dataa[3], datab[2], dataa[2], datab[1], dataa[1], datab[0], dataa[0], ((data_wire[11] ^ data_wire[12]) | (data_wire[13] ^ data_wire[14])), ((data_wire[7] ^ data_wire[8]) | (data_wire[9] ^ data_wire[10])), ((data_wire[3] ^ data_wire[4]) | (data_wire[5] ^ data_wire[6]))},
		eq_wire = aeb_result_wire;
endmodule //gx75_gxb_reconfig_cmpr_hv8


//lpm_counter CBX_SINGLE_OUTPUT_FILE="ON" DEVICE_FAMILY="Cyclone IV GX" lpm_port_updown="PORT_UNUSED" lpm_width=6 clock cnt_en q sclr
//VERSION_BEGIN 18.0 cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_lpm_counter 2018:04:18:06:50:44:SJ cbx_lpm_decode 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ  VERSION_END

//synthesis_resources = lut 6 reg 6 
//synopsys translate_off
`timescale 1 ps / 1 ps
//synopsys translate_on
module  gx75_gxb_reconfig_cntr_lbc
	( 
	clock,
	cnt_en,
	q,
	sclr) /* synthesis synthesis_clearbox=1 */;
	input   clock;
	input   cnt_en;
	output   [5:0]  q;
	input   sclr;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_off
`endif
	tri1   cnt_en;
	tri0   sclr;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_on
`endif

	wire  [0:0]   wire_counter_comb_bita_0combout;
	wire  [0:0]   wire_counter_comb_bita_1combout;
	wire  [0:0]   wire_counter_comb_bita_2combout;
	wire  [0:0]   wire_counter_comb_bita_3combout;
	wire  [0:0]   wire_counter_comb_bita_4combout;
	wire  [0:0]   wire_counter_comb_bita_5combout;
	wire  [0:0]   wire_counter_comb_bita_0cout;
	wire  [0:0]   wire_counter_comb_bita_1cout;
	wire  [0:0]   wire_counter_comb_bita_2cout;
	wire  [0:0]   wire_counter_comb_bita_3cout;
	wire  [0:0]   wire_counter_comb_bita_4cout;
	wire	[5:0]	wire_counter_reg_bit_d;
	wire	[5:0]	wire_counter_reg_bit_asdata;
	reg	[5:0]	counter_reg_bit;
	wire	[5:0]	wire_counter_reg_bit_ena;
	wire	[5:0]	wire_counter_reg_bit_sload;
	wire  aclr_actual;
	wire clk_en;
	wire [5:0]  data;
	wire  external_cin;
	wire  [5:0]  s_val;
	wire  [5:0]  safe_q;
	wire sload;
	wire sset;
	wire  updown_dir;

	cycloneiv_lcell_comb   counter_comb_bita_0
	( 
	.cin(external_cin),
	.combout(wire_counter_comb_bita_0combout[0:0]),
	.cout(wire_counter_comb_bita_0cout[0:0]),
	.dataa(counter_reg_bit[0]),
	.datab(updown_dir),
	.datad(1'b1),
	.datac(1'b0)
	);
	defparam
		counter_comb_bita_0.lut_mask = 16'h5A90,
		counter_comb_bita_0.sum_lutc_input = "cin",
		counter_comb_bita_0.lpm_type = "cycloneiv_lcell_comb";
	cycloneiv_lcell_comb   counter_comb_bita_1
	( 
	.cin(wire_counter_comb_bita_0cout[0:0]),
	.combout(wire_counter_comb_bita_1combout[0:0]),
	.cout(wire_counter_comb_bita_1cout[0:0]),
	.dataa(counter_reg_bit[1]),
	.datab(updown_dir),
	.datad(1'b1),
	.datac(1'b0)
	);
	defparam
		counter_comb_bita_1.lut_mask = 16'h5A90,
		counter_comb_bita_1.sum_lutc_input = "cin",
		counter_comb_bita_1.lpm_type = "cycloneiv_lcell_comb";
	cycloneiv_lcell_comb   counter_comb_bita_2
	( 
	.cin(wire_counter_comb_bita_1cout[0:0]),
	.combout(wire_counter_comb_bita_2combout[0:0]),
	.cout(wire_counter_comb_bita_2cout[0:0]),
	.dataa(counter_reg_bit[2]),
	.datab(updown_dir),
	.datad(1'b1),
	.datac(1'b0)
	);
	defparam
		counter_comb_bita_2.lut_mask = 16'h5A90,
		counter_comb_bita_2.sum_lutc_input = "cin",
		counter_comb_bita_2.lpm_type = "cycloneiv_lcell_comb";
	cycloneiv_lcell_comb   counter_comb_bita_3
	( 
	.cin(wire_counter_comb_bita_2cout[0:0]),
	.combout(wire_counter_comb_bita_3combout[0:0]),
	.cout(wire_counter_comb_bita_3cout[0:0]),
	.dataa(counter_reg_bit[3]),
	.datab(updown_dir),
	.datad(1'b1),
	.datac(1'b0)
	);
	defparam
		counter_comb_bita_3.lut_mask = 16'h5A90,
		counter_comb_bita_3.sum_lutc_input = "cin",
		counter_comb_bita_3.lpm_type = "cycloneiv_lcell_comb";
	cycloneiv_lcell_comb   counter_comb_bita_4
	( 
	.cin(wire_counter_comb_bita_3cout[0:0]),
	.combout(wire_counter_comb_bita_4combout[0:0]),
	.cout(wire_counter_comb_bita_4cout[0:0]),
	.dataa(counter_reg_bit[4]),
	.datab(updown_dir),
	.datad(1'b1),
	.datac(1'b0)
	);
	defparam
		counter_comb_bita_4.lut_mask = 16'h5A90,
		counter_comb_bita_4.sum_lutc_input = "cin",
		counter_comb_bita_4.lpm_type = "cycloneiv_lcell_comb";
	cycloneiv_lcell_comb   counter_comb_bita_5
	( 
	.cin(wire_counter_comb_bita_4cout[0:0]),
	.combout(wire_counter_comb_bita_5combout[0:0]),
	.cout(),
	.dataa(counter_reg_bit[5]),
	.datab(updown_dir),
	.datad(1'b1),
	.datac(1'b0)
	);
	defparam
		counter_comb_bita_5.lut_mask = 16'h5A90,
		counter_comb_bita_5.sum_lutc_input = "cin",
		counter_comb_bita_5.lpm_type = "cycloneiv_lcell_comb";
	// synopsys translate_off
	initial
		counter_reg_bit[0:0] = 0;
	// synopsys translate_on
	always @ ( posedge clock or  posedge aclr_actual)
		if (aclr_actual == 1'b1) counter_reg_bit[0:0] <= 1'b0;
		else if  (wire_counter_reg_bit_ena[0:0] == 1'b1) 
			if (wire_counter_reg_bit_sload[0:0] == 1'b1) counter_reg_bit[0:0] <= wire_counter_reg_bit_asdata[0:0];
			else  counter_reg_bit[0:0] <= wire_counter_reg_bit_d[0:0];
	// synopsys translate_off
	initial
		counter_reg_bit[1:1] = 0;
	// synopsys translate_on
	always @ ( posedge clock or  posedge aclr_actual)
		if (aclr_actual == 1'b1) counter_reg_bit[1:1] <= 1'b0;
		else if  (wire_counter_reg_bit_ena[1:1] == 1'b1) 
			if (wire_counter_reg_bit_sload[1:1] == 1'b1) counter_reg_bit[1:1] <= wire_counter_reg_bit_asdata[1:1];
			else  counter_reg_bit[1:1] <= wire_counter_reg_bit_d[1:1];
	// synopsys translate_off
	initial
		counter_reg_bit[2:2] = 0;
	// synopsys translate_on
	always @ ( posedge clock or  posedge aclr_actual)
		if (aclr_actual == 1'b1) counter_reg_bit[2:2] <= 1'b0;
		else if  (wire_counter_reg_bit_ena[2:2] == 1'b1) 
			if (wire_counter_reg_bit_sload[2:2] == 1'b1) counter_reg_bit[2:2] <= wire_counter_reg_bit_asdata[2:2];
			else  counter_reg_bit[2:2] <= wire_counter_reg_bit_d[2:2];
	// synopsys translate_off
	initial
		counter_reg_bit[3:3] = 0;
	// synopsys translate_on
	always @ ( posedge clock or  posedge aclr_actual)
		if (aclr_actual == 1'b1) counter_reg_bit[3:3] <= 1'b0;
		else if  (wire_counter_reg_bit_ena[3:3] == 1'b1) 
			if (wire_counter_reg_bit_sload[3:3] == 1'b1) counter_reg_bit[3:3] <= wire_counter_reg_bit_asdata[3:3];
			else  counter_reg_bit[3:3] <= wire_counter_reg_bit_d[3:3];
	// synopsys translate_off
	initial
		counter_reg_bit[4:4] = 0;
	// synopsys translate_on
	always @ ( posedge clock or  posedge aclr_actual)
		if (aclr_actual == 1'b1) counter_reg_bit[4:4] <= 1'b0;
		else if  (wire_counter_reg_bit_ena[4:4] == 1'b1) 
			if (wire_counter_reg_bit_sload[4:4] == 1'b1) counter_reg_bit[4:4] <= wire_counter_reg_bit_asdata[4:4];
			else  counter_reg_bit[4:4] <= wire_counter_reg_bit_d[4:4];
	// synopsys translate_off
	initial
		counter_reg_bit[5:5] = 0;
	// synopsys translate_on
	always @ ( posedge clock or  posedge aclr_actual)
		if (aclr_actual == 1'b1) counter_reg_bit[5:5] <= 1'b0;
		else if  (wire_counter_reg_bit_ena[5:5] == 1'b1) 
			if (wire_counter_reg_bit_sload[5:5] == 1'b1) counter_reg_bit[5:5] <= wire_counter_reg_bit_asdata[5:5];
			else  counter_reg_bit[5:5] <= wire_counter_reg_bit_d[5:5];
	assign
		wire_counter_reg_bit_asdata = ({6{(~ sclr)}} & (({6{sset}} & s_val) | ({6{(~ sset)}} & data))),
		wire_counter_reg_bit_d = {wire_counter_comb_bita_5combout[0:0], wire_counter_comb_bita_4combout[0:0], wire_counter_comb_bita_3combout[0:0], wire_counter_comb_bita_2combout[0:0], wire_counter_comb_bita_1combout[0:0], wire_counter_comb_bita_0combout[0:0]};
	assign
		wire_counter_reg_bit_ena = {6{(clk_en & (((sclr | sset) | sload) | cnt_en))}},
		wire_counter_reg_bit_sload = {6{((sclr | sset) | sload)}};
	assign
		aclr_actual = 1'b0,
		clk_en = 1'b1,
		data = {6{1'b0}},
		external_cin = 1'b1,
		q = safe_q,
		s_val = {6{1'b1}},
		safe_q = counter_reg_bit,
		sload = 1'b0,
		sset = 1'b0,
		updown_dir = 1'b1;
endmodule //gx75_gxb_reconfig_cntr_lbc


//lpm_decode CBX_SINGLE_OUTPUT_FILE="ON" DEVICE_FAMILY="Cyclone IV GX" LPM_DECODES=8 LPM_WIDTH=3 data eq
//VERSION_BEGIN 18.0 cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_lpm_decode 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ  VERSION_END

//synthesis_resources = lut 8 
//synopsys translate_off
`timescale 1 ps / 1 ps
//synopsys translate_on
module  gx75_gxb_reconfig_decode_gd9
	( 
	data,
	eq) /* synthesis synthesis_clearbox=1 */;
	input   [2:0]  data;
	output   [7:0]  eq;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_off
`endif
	tri0   [2:0]  data;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_on
`endif

	wire  [2:0]  data_wire;
	wire  [7:0]  eq_node;
	wire  [7:0]  eq_wire;
	wire  [3:0]  w_anode1137w;
	wire  [3:0]  w_anode1155w;
	wire  [3:0]  w_anode1166w;
	wire  [3:0]  w_anode1177w;
	wire  [3:0]  w_anode1188w;
	wire  [3:0]  w_anode1199w;
	wire  [3:0]  w_anode1210w;
	wire  [3:0]  w_anode1221w;

	assign
		data_wire = data,
		eq = eq_node,
		eq_node = eq_wire[7:0],
		eq_wire = {w_anode1221w[3], w_anode1210w[3], w_anode1199w[3], w_anode1188w[3], w_anode1177w[3], w_anode1166w[3], w_anode1155w[3], w_anode1137w[3]},
		w_anode1137w = {(w_anode1137w[2] & (~ data_wire[2])), (w_anode1137w[1] & (~ data_wire[1])), (w_anode1137w[0] & (~ data_wire[0])), 1'b1},
		w_anode1155w = {(w_anode1155w[2] & (~ data_wire[2])), (w_anode1155w[1] & (~ data_wire[1])), (w_anode1155w[0] & data_wire[0]), 1'b1},
		w_anode1166w = {(w_anode1166w[2] & (~ data_wire[2])), (w_anode1166w[1] & data_wire[1]), (w_anode1166w[0] & (~ data_wire[0])), 1'b1},
		w_anode1177w = {(w_anode1177w[2] & (~ data_wire[2])), (w_anode1177w[1] & data_wire[1]), (w_anode1177w[0] & data_wire[0]), 1'b1},
		w_anode1188w = {(w_anode1188w[2] & data_wire[2]), (w_anode1188w[1] & (~ data_wire[1])), (w_anode1188w[0] & (~ data_wire[0])), 1'b1},
		w_anode1199w = {(w_anode1199w[2] & data_wire[2]), (w_anode1199w[1] & (~ data_wire[1])), (w_anode1199w[0] & data_wire[0]), 1'b1},
		w_anode1210w = {(w_anode1210w[2] & data_wire[2]), (w_anode1210w[1] & data_wire[1]), (w_anode1210w[0] & (~ data_wire[0])), 1'b1},
		w_anode1221w = {(w_anode1221w[2] & data_wire[2]), (w_anode1221w[1] & data_wire[1]), (w_anode1221w[0] & data_wire[0]), 1'b1};
endmodule //gx75_gxb_reconfig_decode_gd9

//synthesis_resources = lut 36 reg 108 
//synopsys translate_off
`timescale 1 ps / 1 ps
//synopsys translate_on
(* ALTERA_ATTRIBUTE = {"{-to addr_shift_reg[31]} DPRIO_INTERFACE_REG=ON;{-to wr_out_data_shift_reg[31]} DPRIO_INTERFACE_REG=ON;{-to rd_out_data_shift_reg[13]} DPRIO_INTERFACE_REG=ON;{-to in_data_shift_reg[0]} DPRIO_INTERFACE_REG=ON;{-to startup_cntr[0]} DPRIO_INTERFACE_REG=ON;{-to startup_cntr[1]} DPRIO_INTERFACE_REG=ON;{-to startup_cntr[2]} DPRIO_INTERFACE_REG=ON"} *)
module  gx75_gxb_reconfig_alt_dprio_mkk
	( 
	address,
	busy,
	datain,
	dataout,
	dpclk,
	dpriodisable,
	dprioin,
	dprioload,
	dprioout,
	quad_address,
	rden,
	reset,
	wren,
	wren_data) /* synthesis synthesis_clearbox=1 */;
	input   [15:0]  address;
	output   busy;
	input   [15:0]  datain;
	output   [15:0]  dataout;
	input   dpclk;
	output   dpriodisable;
	output   dprioin;
	output   dprioload;
	input   dprioout;
	input   [8:0]  quad_address;
	input   rden;
	input   reset;
	input   wren;
	input   wren_data;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_off
`endif
	tri0   [15:0]  datain;
	tri0   rden;
	tri0   reset;
	tri0   wren;
	tri0   wren_data;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_on
`endif

	(* ALTERA_ATTRIBUTE = {"PRESERVE_REGISTER=ON;POWER_UP_LEVEL=LOW"} *)
	reg	[31:0]	addr_shift_reg;
	(* ALTERA_ATTRIBUTE = {"PRESERVE_REGISTER=ON;POWER_UP_LEVEL=LOW"} *)
	reg	[15:0]	in_data_shift_reg;
	(* ALTERA_ATTRIBUTE = {"PRESERVE_REGISTER=ON;POWER_UP_LEVEL=LOW"} *)
	reg	[15:0]	rd_out_data_shift_reg;
	wire	[2:0]	wire_startup_cntr_d;
	(* ALTERA_ATTRIBUTE = {"PRESERVE_REGISTER=ON;POWER_UP_LEVEL=LOW"} *)
	reg	[2:0]	startup_cntr;
	wire	[2:0]	wire_startup_cntr_ena;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	[2:0]	state_mc_reg;
	(* ALTERA_ATTRIBUTE = {"PRESERVE_REGISTER=ON;POWER_UP_LEVEL=LOW"} *)
	reg	[31:0]	wr_out_data_shift_reg;
	reg	wire_pre_amble_cmpr_aeb_int;
	reg	wire_pre_amble_cmpr_agb_int;
	wire	wire_pre_amble_cmpr_aeb;
	wire	wire_pre_amble_cmpr_agb;
	wire	[5:0]	wire_pre_amble_cmpr_dataa;
	wire	[5:0]	wire_pre_amble_cmpr_datab;
	reg	wire_rd_data_output_cmpr_alb_int;
	wire	wire_rd_data_output_cmpr_ageb;
	wire	wire_rd_data_output_cmpr_alb;
	wire	[5:0]	wire_rd_data_output_cmpr_dataa;
	wire	[5:0]	wire_rd_data_output_cmpr_datab;
	wire  wire_state_mc_cmpr_aeb;
	wire  [5:0]   wire_state_mc_counter_q;
	wire  [7:0]   wire_state_mc_decode_eq;
	wire	wire_dprioin_mux_dataout;
	wire  busy_state;
	wire  idle_state;
	wire  rd_addr_done;
	wire  rd_addr_state;
	wire  rd_data_done;
	wire  rd_data_input_state;
	wire  rd_data_output_state;
	wire  rd_data_state;
	wire rdinc;
	wire  read_state;
	wire  s0_to_0;
	wire  s0_to_1;
	wire  s1_to_0;
	wire  s1_to_1;
	wire  s2_to_0;
	wire  s2_to_1;
	wire  startup_done;
	wire  startup_idle;
	wire  wr_addr_done;
	wire  wr_addr_state;
	wire  wr_data_done;
	wire  wr_data_state;
	wire  write_state;

	// synopsys translate_off
	initial
		addr_shift_reg = 0;
	// synopsys translate_on
	always @ ( posedge dpclk or  posedge reset)
		if (reset == 1'b1) addr_shift_reg <= 32'b0;
		else
			if (wire_pre_amble_cmpr_aeb == 1'b1) addr_shift_reg <= {{2{{2{1'b0}}}}, 1'b0, quad_address[8:0], 2'b10, address};
			else  addr_shift_reg <= {addr_shift_reg[30:0], 1'b0};
	// synopsys translate_off
	initial
		in_data_shift_reg = 0;
	// synopsys translate_on
	always @ ( posedge dpclk or  posedge reset)
		if (reset == 1'b1) in_data_shift_reg <= 16'b0;
		else if  (rd_data_input_state == 1'b1)   in_data_shift_reg <= {in_data_shift_reg[14:0], dprioout};
	// synopsys translate_off
	initial
		rd_out_data_shift_reg = 0;
	// synopsys translate_on
	always @ ( posedge dpclk or  posedge reset)
		if (reset == 1'b1) rd_out_data_shift_reg <= 16'b0;
		else
			if (wire_pre_amble_cmpr_aeb == 1'b1) rd_out_data_shift_reg <= {{2{1'b0}}, {2{1'b1}}, 1'b0, quad_address, 2'b10};
			else  rd_out_data_shift_reg <= {rd_out_data_shift_reg[14:0], 1'b0};
	// synopsys translate_off
	initial
		startup_cntr[0:0] = 0;
	// synopsys translate_on
	always @ ( posedge dpclk)
		if (wire_startup_cntr_ena[0:0] == 1'b1) 
			if (reset == 1'b1) startup_cntr[0:0] <= 1'b0;
			else  startup_cntr[0:0] <= wire_startup_cntr_d[0:0];
	// synopsys translate_off
	initial
		startup_cntr[1:1] = 0;
	// synopsys translate_on
	always @ ( posedge dpclk)
		if (wire_startup_cntr_ena[1:1] == 1'b1) 
			if (reset == 1'b1) startup_cntr[1:1] <= 1'b0;
			else  startup_cntr[1:1] <= wire_startup_cntr_d[1:1];
	// synopsys translate_off
	initial
		startup_cntr[2:2] = 0;
	// synopsys translate_on
	always @ ( posedge dpclk)
		if (wire_startup_cntr_ena[2:2] == 1'b1) 
			if (reset == 1'b1) startup_cntr[2:2] <= 1'b0;
			else  startup_cntr[2:2] <= wire_startup_cntr_d[2:2];
	assign
		wire_startup_cntr_d = {(startup_cntr[2] ^ (startup_cntr[1] & startup_cntr[0])), (startup_cntr[0] ^ startup_cntr[1]), (~ startup_cntr[0])};
	assign
		wire_startup_cntr_ena = {3{((((rden | wren) | rdinc) | (~ startup_idle)) & (~ startup_done))}};
	// synopsys translate_off
	initial
		state_mc_reg = 0;
	// synopsys translate_on
	always @ ( posedge dpclk or  posedge reset)
		if (reset == 1'b1) state_mc_reg <= 3'b0;
		else  state_mc_reg <= {(s2_to_1 | (((~ s2_to_0) & (~ s2_to_1)) & state_mc_reg[2])), (s1_to_1 | (((~ s1_to_0) & (~ s1_to_1)) & state_mc_reg[1])), (s0_to_1 | (((~ s0_to_0) & (~ s0_to_1)) & state_mc_reg[0]))};
	// synopsys translate_off
	initial
		wr_out_data_shift_reg = 0;
	// synopsys translate_on
	always @ ( posedge dpclk or  posedge reset)
		if (reset == 1'b1) wr_out_data_shift_reg <= 32'b0;
		else
			if (wire_pre_amble_cmpr_aeb == 1'b1) wr_out_data_shift_reg <= {{2{1'b0}}, 2'b01, 1'b0, quad_address[8:0], 2'b10, datain};
			else  wr_out_data_shift_reg <= {wr_out_data_shift_reg[30:0], 1'b0};
	always @(wire_pre_amble_cmpr_dataa or wire_pre_amble_cmpr_datab)
	begin
		if (wire_pre_amble_cmpr_dataa == wire_pre_amble_cmpr_datab) 
			begin
				wire_pre_amble_cmpr_aeb_int = 1'b1;
			end
		else
			begin
				wire_pre_amble_cmpr_aeb_int = 1'b0;
			end
		if (wire_pre_amble_cmpr_dataa > wire_pre_amble_cmpr_datab) 
			begin
				wire_pre_amble_cmpr_agb_int = 1'b1;
			end
		else
			begin
				wire_pre_amble_cmpr_agb_int = 1'b0;
			end
	end
	assign
		wire_pre_amble_cmpr_aeb = wire_pre_amble_cmpr_aeb_int,
		wire_pre_amble_cmpr_agb = wire_pre_amble_cmpr_agb_int;
	assign
		wire_pre_amble_cmpr_dataa = wire_state_mc_counter_q,
		wire_pre_amble_cmpr_datab = 6'b011111;
	always @(wire_rd_data_output_cmpr_dataa or wire_rd_data_output_cmpr_datab)
	begin
		if (wire_rd_data_output_cmpr_dataa < wire_rd_data_output_cmpr_datab) 
			begin
				wire_rd_data_output_cmpr_alb_int = 1'b1;
			end
		else
			begin
				wire_rd_data_output_cmpr_alb_int = 1'b0;
			end
	end
	assign
		wire_rd_data_output_cmpr_alb = wire_rd_data_output_cmpr_alb_int,
		wire_rd_data_output_cmpr_ageb = !wire_rd_data_output_cmpr_alb_int;
	assign
		wire_rd_data_output_cmpr_dataa = wire_state_mc_counter_q,
		wire_rd_data_output_cmpr_datab = 6'b110000;
	gx75_gxb_reconfig_cmpr_hv8   state_mc_cmpr
	( 
	.aeb(wire_state_mc_cmpr_aeb),
	.dataa(wire_state_mc_counter_q),
	.datab({6{1'b1}}));
	gx75_gxb_reconfig_cntr_lbc   state_mc_counter
	( 
	.clock(dpclk),
	.cnt_en((write_state | read_state)),
	.q(wire_state_mc_counter_q),
	.sclr(reset));
	gx75_gxb_reconfig_decode_gd9   state_mc_decode
	( 
	.data(state_mc_reg),
	.eq(wire_state_mc_decode_eq));
	or(wire_dprioin_mux_dataout, ((((((wr_addr_state | rd_addr_state) & addr_shift_reg[31]) & wire_pre_amble_cmpr_agb) | ((~ wire_pre_amble_cmpr_agb) & (wr_addr_state | rd_addr_state))) | (((wr_data_state & wr_out_data_shift_reg[31]) & wire_pre_amble_cmpr_agb) | ((~ wire_pre_amble_cmpr_agb) & wr_data_state))) | (((rd_data_output_state & rd_out_data_shift_reg[15]) & wire_pre_amble_cmpr_agb) | ((~ wire_pre_amble_cmpr_agb) & rd_data_output_state))), ~(((write_state | rd_addr_state) | rd_data_output_state)));
	assign
		busy = busy_state,
		busy_state = (write_state | read_state),
		dataout = in_data_shift_reg,
		dpriodisable = (~ (startup_cntr[2] & (startup_cntr[0] | startup_cntr[1]))),
		dprioin = wire_dprioin_mux_dataout,
		dprioload = (~ ((startup_cntr[0] ^ startup_cntr[1]) & (~ startup_cntr[2]))),
		idle_state = wire_state_mc_decode_eq[0],
		rd_addr_done = (rd_addr_state & wire_state_mc_cmpr_aeb),
		rd_addr_state = (wire_state_mc_decode_eq[5] & startup_done),
		rd_data_done = (rd_data_state & wire_state_mc_cmpr_aeb),
		rd_data_input_state = (wire_rd_data_output_cmpr_ageb & rd_data_state),
		rd_data_output_state = (wire_rd_data_output_cmpr_alb & rd_data_state),
		rd_data_state = (wire_state_mc_decode_eq[7] & startup_done),
		rdinc = 1'b0,
		read_state = (rd_addr_state | rd_data_state),
		s0_to_0 = ((wr_data_state & wr_data_done) | (rd_data_state & rd_data_done)),
		s0_to_1 = (((idle_state & (wren | ((~ wren) & ((rden | rdinc) | wren_data)))) | (wr_addr_state & wr_addr_done)) | (rd_addr_state & rd_addr_done)),
		s1_to_0 = (((wr_data_state & wr_data_done) | (rd_data_state & rd_data_done)) | (idle_state & (wren | (((~ wren) & (~ wren_data)) & rden)))),
		s1_to_1 = (((idle_state & ((~ wren) & (rdinc | wren_data))) | (wr_addr_state & wr_addr_done)) | (rd_addr_state & rd_addr_done)),
		s2_to_0 = ((((wr_addr_state & wr_addr_done) | (wr_data_state & wr_data_done)) | (rd_data_state & rd_data_done)) | (idle_state & (wren | wren_data))),
		s2_to_1 = ((idle_state & (((~ wren) & (~ wren_data)) & (rdinc | rden))) | (rd_addr_state & rd_addr_done)),
		startup_done = ((startup_cntr[2] & (~ startup_cntr[0])) & startup_cntr[1]),
		startup_idle = ((~ startup_cntr[0]) & (~ (startup_cntr[2] ^ startup_cntr[1]))),
		wr_addr_done = (wr_addr_state & wire_state_mc_cmpr_aeb),
		wr_addr_state = (wire_state_mc_decode_eq[1] & startup_done),
		wr_data_done = (wr_data_state & wire_state_mc_cmpr_aeb),
		wr_data_state = (wire_state_mc_decode_eq[3] & startup_done),
		write_state = (wr_addr_state | wr_data_state);
endmodule //gx75_gxb_reconfig_alt_dprio_mkk


//lpm_compare CBX_SINGLE_OUTPUT_FILE="ON" DEVICE_FAMILY="Cyclone IV GX" LPM_WIDTH=2 aeb dataa datab
//VERSION_BEGIN 18.0 cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ  VERSION_END

//synthesis_resources = 
//synopsys translate_off
`timescale 1 ps / 1 ps
//synopsys translate_on
module  gx75_gxb_reconfig_cmpr_dv8
	( 
	aeb,
	dataa,
	datab) /* synthesis synthesis_clearbox=1 */;
	output   aeb;
	input   [1:0]  dataa;
	input   [1:0]  datab;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_off
`endif
	tri0   [1:0]  dataa;
	tri0   [1:0]  datab;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_on
`endif

	wire  [0:0]  aeb_result_wire;
	wire  [0:0]  aneb_result_wire;
	wire  [3:0]  data_wire;
	wire  eq_wire;

	assign
		aeb = eq_wire,
		aeb_result_wire = (~ aneb_result_wire),
		aneb_result_wire = ((data_wire[0] ^ data_wire[1]) | (data_wire[2] ^ data_wire[3])),
		data_wire = {datab[1], dataa[1], datab[0], dataa[0]},
		eq_wire = aeb_result_wire;
endmodule //gx75_gxb_reconfig_cmpr_dv8


//lpm_counter CBX_SINGLE_OUTPUT_FILE="ON" DEVICE_FAMILY="Cyclone IV GX" lpm_modulus=4 lpm_port_updown="PORT_UNUSED" lpm_width=2 clock cnt_en q
//VERSION_BEGIN 18.0 cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_lpm_counter 2018:04:18:06:50:44:SJ cbx_lpm_decode 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ  VERSION_END

//synthesis_resources = lut 2 reg 2 
//synopsys translate_off
`timescale 1 ps / 1 ps
//synopsys translate_on
module  gx75_gxb_reconfig_cntr_v6d
	( 
	clock,
	cnt_en,
	q) /* synthesis synthesis_clearbox=1 */;
	input   clock;
	input   cnt_en;
	output   [1:0]  q;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_off
`endif
	tri1   cnt_en;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_on
`endif

	wire  [0:0]   wire_counter_comb_bita_0combout;
	wire  [0:0]   wire_counter_comb_bita_1combout;
	wire  [0:0]   wire_counter_comb_bita_0cout;
	wire	[1:0]	wire_counter_reg_bit_d;
	wire	[1:0]	wire_counter_reg_bit_asdata;
	reg	[1:0]	counter_reg_bit;
	wire	[1:0]	wire_counter_reg_bit_ena;
	wire	[1:0]	wire_counter_reg_bit_sload;
	wire  aclr_actual;
	wire clk_en;
	wire [1:0]  data;
	wire  external_cin;
	wire  [1:0]  s_val;
	wire  [1:0]  safe_q;
	wire sclr;
	wire sload;
	wire sset;
	wire  updown_dir;

	cycloneiv_lcell_comb   counter_comb_bita_0
	( 
	.cin(external_cin),
	.combout(wire_counter_comb_bita_0combout[0:0]),
	.cout(wire_counter_comb_bita_0cout[0:0]),
	.dataa(counter_reg_bit[0]),
	.datab(updown_dir),
	.datad(1'b1),
	.datac(1'b0)
	);
	defparam
		counter_comb_bita_0.lut_mask = 16'h5A90,
		counter_comb_bita_0.sum_lutc_input = "cin",
		counter_comb_bita_0.lpm_type = "cycloneiv_lcell_comb";
	cycloneiv_lcell_comb   counter_comb_bita_1
	( 
	.cin(wire_counter_comb_bita_0cout[0:0]),
	.combout(wire_counter_comb_bita_1combout[0:0]),
	.cout(),
	.dataa(counter_reg_bit[1]),
	.datab(updown_dir),
	.datad(1'b1),
	.datac(1'b0)
	);
	defparam
		counter_comb_bita_1.lut_mask = 16'h5A90,
		counter_comb_bita_1.sum_lutc_input = "cin",
		counter_comb_bita_1.lpm_type = "cycloneiv_lcell_comb";
	// synopsys translate_off
	initial
		counter_reg_bit[0:0] = 0;
	// synopsys translate_on
	always @ ( posedge clock or  posedge aclr_actual)
		if (aclr_actual == 1'b1) counter_reg_bit[0:0] <= 1'b0;
		else if  (wire_counter_reg_bit_ena[0:0] == 1'b1) 
			if (wire_counter_reg_bit_sload[0:0] == 1'b1) counter_reg_bit[0:0] <= wire_counter_reg_bit_asdata[0:0];
			else  counter_reg_bit[0:0] <= wire_counter_reg_bit_d[0:0];
	// synopsys translate_off
	initial
		counter_reg_bit[1:1] = 0;
	// synopsys translate_on
	always @ ( posedge clock or  posedge aclr_actual)
		if (aclr_actual == 1'b1) counter_reg_bit[1:1] <= 1'b0;
		else if  (wire_counter_reg_bit_ena[1:1] == 1'b1) 
			if (wire_counter_reg_bit_sload[1:1] == 1'b1) counter_reg_bit[1:1] <= wire_counter_reg_bit_asdata[1:1];
			else  counter_reg_bit[1:1] <= wire_counter_reg_bit_d[1:1];
	assign
		wire_counter_reg_bit_asdata = ({2{(~ sclr)}} & (({2{sset}} & s_val) | ({2{(~ sset)}} & data))),
		wire_counter_reg_bit_d = {wire_counter_comb_bita_1combout[0:0], wire_counter_comb_bita_0combout[0:0]};
	assign
		wire_counter_reg_bit_ena = {2{(clk_en & (((sclr | sset) | sload) | cnt_en))}},
		wire_counter_reg_bit_sload = {2{((sclr | sset) | sload)}};
	assign
		aclr_actual = 1'b0,
		clk_en = 1'b1,
		data = {2{1'b0}},
		external_cin = 1'b1,
		q = safe_q,
		s_val = {2{1'b1}},
		safe_q = counter_reg_bit,
		sclr = 1'b0,
		sload = 1'b0,
		sset = 1'b0,
		updown_dir = 1'b1;
endmodule //gx75_gxb_reconfig_cntr_v6d


//lpm_decode CBX_SINGLE_OUTPUT_FILE="ON" DEVICE_FAMILY="Cyclone IV GX" LPM_DECODES=4 LPM_WIDTH=2 data eq
//VERSION_BEGIN 18.0 cbx_cycloneii 2018:04:18:06:50:44:SJ cbx_lpm_add_sub 2018:04:18:06:50:44:SJ cbx_lpm_compare 2018:04:18:06:50:44:SJ cbx_lpm_decode 2018:04:18:06:50:44:SJ cbx_mgl 2018:04:18:07:37:08:SJ cbx_nadder 2018:04:18:06:50:44:SJ cbx_stratix 2018:04:18:06:50:44:SJ cbx_stratixii 2018:04:18:06:50:44:SJ  VERSION_END

//synthesis_resources = lut 4 
//synopsys translate_off
`timescale 1 ps / 1 ps
//synopsys translate_on
module  gx75_gxb_reconfig_decode_bd9
	( 
	data,
	eq) /* synthesis synthesis_clearbox=1 */;
	input   [1:0]  data;
	output   [3:0]  eq;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_off
`endif
	tri0   [1:0]  data;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_on
`endif

	wire  [1:0]  data_wire;
	wire  [3:0]  eq_node;
	wire  [3:0]  eq_wire;
	wire  [2:0]  w_anode1262w;
	wire  [2:0]  w_anode1276w;
	wire  [2:0]  w_anode1285w;
	wire  [2:0]  w_anode1294w;

	assign
		data_wire = data,
		eq = eq_node,
		eq_node = eq_wire[3:0],
		eq_wire = {w_anode1294w[2], w_anode1285w[2], w_anode1276w[2], w_anode1262w[2]},
		w_anode1262w = {(w_anode1262w[1] & (~ data_wire[1])), (w_anode1262w[0] & (~ data_wire[0])), 1'b1},
		w_anode1276w = {(w_anode1276w[1] & (~ data_wire[1])), (w_anode1276w[0] & data_wire[0]), 1'b1},
		w_anode1285w = {(w_anode1285w[1] & data_wire[1]), (w_anode1285w[0] & (~ data_wire[0])), 1'b1},
		w_anode1294w = {(w_anode1294w[1] & data_wire[1]), (w_anode1294w[0] & data_wire[0]), 1'b1};
endmodule //gx75_gxb_reconfig_decode_bd9

//synthesis_resources = alt_cal_c3gxb 1 lut 50 reg 166 
//synopsys translate_off
`timescale 1 ps / 1 ps
//synopsys translate_on
(* ALTERA_ATTRIBUTE = {"{-to address_pres_reg[11]} DPRIO_CHANNEL_NUM=11;{-to address_pres_reg[10]} DPRIO_CHANNEL_NUM=10;{-to address_pres_reg[9]} DPRIO_CHANNEL_NUM=9;{-to address_pres_reg[8]} DPRIO_CHANNEL_NUM=8;{-to address_pres_reg[7]} DPRIO_CHANNEL_NUM=7;{-to address_pres_reg[6]} DPRIO_CHANNEL_NUM=6;{-to address_pres_reg[5]} DPRIO_CHANNEL_NUM=5;{-to address_pres_reg[4]} DPRIO_CHANNEL_NUM=4;{-to address_pres_reg[3]} DPRIO_CHANNEL_NUM=3;{-to address_pres_reg[2]} DPRIO_CHANNEL_NUM=2;{-to address_pres_reg[1]} DPRIO_CHANNEL_NUM=1;{-to address_pres_reg[0]} DPRIO_CHANNEL_NUM=0"} *)
module  gx75_gxb_reconfig
	( 
	busy,
	data_valid,
	error,
	offset_cancellation_reset,
	read,
	reconfig_clk,
	reconfig_fromgxb,
	reconfig_mode_sel,
	reconfig_togxb,
	tx_preemp,
	tx_preemp_out,
	tx_vodctrl,
	tx_vodctrl_out,
	write_all) /* synthesis synthesis_clearbox=1 */;
	output   busy;
	output   data_valid;
	output   error;
	input   offset_cancellation_reset;
	input   read;
	input   reconfig_clk;
	input   [4:0]  reconfig_fromgxb;
	input   [2:0]  reconfig_mode_sel;
	output   [3:0]  reconfig_togxb;
	input   [19:0]  tx_preemp;
	output   [19:0]  tx_preemp_out;
	input   [11:0]  tx_vodctrl;
	output   [11:0]  tx_vodctrl_out;
	input   write_all;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_off
`endif
	tri0   offset_cancellation_reset;
	tri0   read;
	tri0   [2:0]  reconfig_mode_sel;
	tri0   [19:0]  tx_preemp;
	tri0   [11:0]  tx_vodctrl;
	tri0   write_all;
`ifndef ALTERA_RESERVED_QIS
// synopsys translate_on
`endif

	wire  wire_calibration_c3gxb_busy;
	wire  [15:0]   wire_calibration_c3gxb_dprio_addr;
	wire  [15:0]   wire_calibration_c3gxb_dprio_dataout;
	wire  wire_calibration_c3gxb_dprio_rden;
	wire  wire_calibration_c3gxb_dprio_wren;
	wire  [8:0]   wire_calibration_c3gxb_quad_addr;
	wire  wire_calibration_c3gxb_retain_addr;
	wire  wire_dprio_busy;
	wire  [15:0]   wire_dprio_dataout;
	wire  wire_dprio_dpriodisable;
	wire  wire_dprio_dprioin;
	wire  wire_dprio_dprioload;
	(* ALTERA_ATTRIBUTE = {"PRESERVE_REGISTER=ON"} *)
	reg	[11:0]	address_pres_reg;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	data_valid_reg;
	wire	wire_data_valid_reg_ena;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	dprio_pulse_reg;
	wire	wire_dprio_pulse_reg_ena;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	read_addr_reg;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	[2:0]	reconf_mode_sel_reg;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	[1:0]	state_mc_reg;
	wire	[19:0]	wire_tx_preemphasisctrl_1stposttap_reg_d;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	[19:0]	tx_preemphasisctrl_1stposttap_reg;
	wire	[19:0]	wire_tx_preemphasisctrl_1stposttap_reg_ena;
	wire	[11:0]	wire_tx_vodctrl_reg_d;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	[11:0]	tx_vodctrl_reg;
	wire	[11:0]	wire_tx_vodctrl_reg_ena;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	wr_addr_inc_reg;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	wr_rd_pulse_reg;
	wire	wire_wr_rd_pulse_reg_ena;
	wire	wire_wr_rd_pulse_reg_sclr;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	wren_data_reg;
	wire	wire_wren_data_reg_clrn;
	wire	wire_wren_data_reg_ena;
	(* ALTERA_ATTRIBUTE = {"POWER_UP_LEVEL=LOW"} *)
	reg	write_addr_reg;
	wire  wire_addr_cmpr_aeb;
	wire  [1:0]   wire_addr_cntr_q;
	wire  [3:0]   wire_chl_addr_decode_eq;
	wire  [7:0]   wire_reconf_mode_dec_eq;
	wire  [15:0]  a2gr_dprio_addr;
	wire  [15:0]  a2gr_dprio_data;
	wire  a2gr_dprio_rden;
	wire  a2gr_dprio_wren;
	wire  a2gr_dprio_wren_data;
	wire  bonded_skip;
	wire  busy_state;
	wire  cal_busy;
	wire  [2:0]  cal_channel_address;
	wire  [2:0]  cal_channel_address_out;
	wire  [15:0]  cal_dprio_address;
	wire  [0:0]  cal_dprioout_wire;
	wire  [8:0]  cal_quad_address;
	wire  [3:0]  cal_testbuses;
	wire  [1:0]  channel_address;
	wire  [1:0]  channel_address_out;
	wire  [3:0]  channel_valid;
	wire  chl_addr_inc;
	wire  [15:0]  dprio_datain;
	wire  [15:0]  dprio_datain_64_67;
	wire  [15:0]  dprio_datain_68_6B;
	wire  [15:0]  dprio_datain_preemp1t;
	wire  [15:0]  dprio_datain_vodctrl;
	wire  dprio_pulse;
	wire  en_read_trigger;
	wire  en_write_trigger;
	wire  header_proc;
	wire  idle_state;
	wire  illegal_rd_mode_type;
	wire  illegal_wr_mode_type;
	wire  is_analog_control;
	wire  is_central_pcs;
	wire  is_illegal_reg_d;
	wire  is_illegal_reg_out;
	wire  is_protected_bit;
	wire  is_rcxpat_chnl_en_ch;
	wire  is_tier_1;
	wire  is_tier_2;
	wire  mif_reconfig_done;
	wire  [8:0]  quad_address;
	wire  [8:0]  quad_address_out;
	wire  rd_pulse;
	wire  read_addr_inc;
	wire  [15:0]  read_address;
	wire  read_done;
	wire  read_state;
	wire  read_word_done;
	wire  read_word_preemp_1t_data_valid;
	wire  read_word_vodctrl_data_valid;
	wire  [15:0]  reconfig_datain;
	wire  reconfig_reset_all;
	wire  reset_addr_done;
	wire  reset_reconf_addr;
	wire  reset_system;
	wire  rx_reconfig;
	wire  s0_to_0;
	wire  s0_to_1;
	wire  s0_to_2;
	wire  s1_to_0;
	wire  s1_to_1;
	wire  s2_to_0;
	wire  [1:0]  state_mc_reg_in;
	wire  tx_reconfig;
	wire  wr_pulse;
	wire  write_addr_inc;
	wire  [15:0]  write_address;
	wire  write_all_int;
	wire  write_done;
	wire  write_happened;
	wire  write_skip;
	wire  write_state;
	wire  write_word_64_67_data_valid;
	wire  write_word_68_6B_data_valid;
	wire  write_word_done;
	wire  write_word_preemp1t_data_valid;
	wire  write_word_vodctrl_data_valid;

	alt_cal_c3gxb   calibration_c3gxb
	( 
	.busy(wire_calibration_c3gxb_busy),
	.cal_error(),
	.clock(reconfig_clk),
	.dprio_addr(wire_calibration_c3gxb_dprio_addr),
	.dprio_busy(wire_dprio_busy),
	.dprio_datain(wire_dprio_dataout),
	.dprio_dataout(wire_calibration_c3gxb_dprio_dataout),
	.dprio_rden(wire_calibration_c3gxb_dprio_rden),
	.dprio_wren(wire_calibration_c3gxb_dprio_wren),
	.quad_addr(wire_calibration_c3gxb_quad_addr),
	.remap_addr(address_pres_reg),
	.reset((offset_cancellation_reset | reconfig_reset_all)),
	.retain_addr(wire_calibration_c3gxb_retain_addr),
	.testbuses(cal_testbuses)
	`ifndef FORMAL_VERIFICATION
	// synopsys translate_off
	`endif
	,
	.start(1'b0)
	`ifndef FORMAL_VERIFICATION
	// synopsys translate_on
	`endif
	);
	defparam
		calibration_c3gxb.channel_address_width = 2,
		calibration_c3gxb.number_of_channels = 4,
		calibration_c3gxb.sim_model_mode = "FALSE",
		calibration_c3gxb.lpm_type = "alt_cal_c3gxb";
	gx75_gxb_reconfig_alt_dprio_mkk   dprio
	( 
	.address((({16{wire_calibration_c3gxb_busy}} & cal_dprio_address) | ({16{(~ wire_calibration_c3gxb_busy)}} & a2gr_dprio_addr))),
	.busy(wire_dprio_busy),
	.datain((({16{wire_calibration_c3gxb_busy}} & wire_calibration_c3gxb_dprio_dataout) | ({16{(~ wire_calibration_c3gxb_busy)}} & a2gr_dprio_data))),
	.dataout(wire_dprio_dataout),
	.dpclk(reconfig_clk),
	.dpriodisable(wire_dprio_dpriodisable),
	.dprioin(wire_dprio_dprioin),
	.dprioload(wire_dprio_dprioload),
	.dprioout(cal_dprioout_wire),
	.quad_address(quad_address_out),
	.rden(((wire_calibration_c3gxb_busy & wire_calibration_c3gxb_dprio_rden) | ((~ wire_calibration_c3gxb_busy) & a2gr_dprio_rden))),
	.reset(reconfig_reset_all),
	.wren(((wire_calibration_c3gxb_busy & wire_calibration_c3gxb_dprio_wren) | ((~ wire_calibration_c3gxb_busy) & a2gr_dprio_wren))),
	.wren_data(((wire_calibration_c3gxb_busy & wire_calibration_c3gxb_retain_addr) | ((~ wire_calibration_c3gxb_busy) & a2gr_dprio_wren_data))));
	// synopsys translate_off
	initial
		address_pres_reg = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) address_pres_reg <= 12'b0;
		else  address_pres_reg <= {(({9{cal_busy}} & cal_quad_address) | ({9{(~ cal_busy)}} & quad_address)), ((cal_busy & cal_channel_address[2]) | ((~ cal_busy) & is_central_pcs)), ((cal_busy & cal_channel_address[1]) | ((~ cal_busy) & (channel_address[1] | is_central_pcs))), ((cal_busy & cal_channel_address[0]) | ((~ cal_busy) & channel_address[0]))};
	// synopsys translate_off
	initial
		data_valid_reg = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) data_valid_reg <= 1'b0;
		else if  (wire_data_valid_reg_ena == 1'b1)   data_valid_reg <= (~ (is_illegal_reg_out | reset_system));
	assign
		wire_data_valid_reg_ena = (read_state | write_state);
	// synopsys translate_off
	initial
		dprio_pulse_reg = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) dprio_pulse_reg <= 1'b0;
		else if  (wire_dprio_pulse_reg_ena == 1'b1)   dprio_pulse_reg <= wire_dprio_busy;
	assign
		wire_dprio_pulse_reg_ena = (read_state | write_state);
	// synopsys translate_off
	initial
		read_addr_reg = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) read_addr_reg <= 1'b0;
		else if  (read_addr_inc == 1'b1) 
			if (reset_system == 1'b1) read_addr_reg <= 1'b0;
			else  read_addr_reg <= (~ read_addr_reg);
	// synopsys translate_off
	initial
		reconf_mode_sel_reg = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) reconf_mode_sel_reg <= 3'b0;
		else  reconf_mode_sel_reg <= reconfig_mode_sel;
	// synopsys translate_off
	initial
		state_mc_reg = 2'b00;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) state_mc_reg <= 2'b0;
		else  state_mc_reg <= state_mc_reg_in;
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[0:0] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[0:0] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[0:0] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[0:0] <= wire_tx_preemphasisctrl_1stposttap_reg_d[0:0];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[1:1] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[1:1] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[1:1] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[1:1] <= wire_tx_preemphasisctrl_1stposttap_reg_d[1:1];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[2:2] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[2:2] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[2:2] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[2:2] <= wire_tx_preemphasisctrl_1stposttap_reg_d[2:2];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[3:3] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[3:3] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[3:3] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[3:3] <= wire_tx_preemphasisctrl_1stposttap_reg_d[3:3];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[4:4] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[4:4] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[4:4] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[4:4] <= wire_tx_preemphasisctrl_1stposttap_reg_d[4:4];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[5:5] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[5:5] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[5:5] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[5:5] <= wire_tx_preemphasisctrl_1stposttap_reg_d[5:5];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[6:6] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[6:6] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[6:6] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[6:6] <= wire_tx_preemphasisctrl_1stposttap_reg_d[6:6];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[7:7] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[7:7] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[7:7] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[7:7] <= wire_tx_preemphasisctrl_1stposttap_reg_d[7:7];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[8:8] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[8:8] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[8:8] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[8:8] <= wire_tx_preemphasisctrl_1stposttap_reg_d[8:8];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[9:9] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[9:9] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[9:9] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[9:9] <= wire_tx_preemphasisctrl_1stposttap_reg_d[9:9];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[10:10] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[10:10] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[10:10] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[10:10] <= wire_tx_preemphasisctrl_1stposttap_reg_d[10:10];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[11:11] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[11:11] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[11:11] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[11:11] <= wire_tx_preemphasisctrl_1stposttap_reg_d[11:11];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[12:12] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[12:12] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[12:12] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[12:12] <= wire_tx_preemphasisctrl_1stposttap_reg_d[12:12];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[13:13] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[13:13] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[13:13] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[13:13] <= wire_tx_preemphasisctrl_1stposttap_reg_d[13:13];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[14:14] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[14:14] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[14:14] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[14:14] <= wire_tx_preemphasisctrl_1stposttap_reg_d[14:14];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[15:15] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[15:15] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[15:15] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[15:15] <= wire_tx_preemphasisctrl_1stposttap_reg_d[15:15];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[16:16] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[16:16] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[16:16] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[16:16] <= wire_tx_preemphasisctrl_1stposttap_reg_d[16:16];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[17:17] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[17:17] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[17:17] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[17:17] <= wire_tx_preemphasisctrl_1stposttap_reg_d[17:17];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[18:18] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[18:18] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[18:18] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[18:18] <= wire_tx_preemphasisctrl_1stposttap_reg_d[18:18];
	// synopsys translate_off
	initial
		tx_preemphasisctrl_1stposttap_reg[19:19] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_preemphasisctrl_1stposttap_reg[19:19] <= 1'b0;
		else if  (wire_tx_preemphasisctrl_1stposttap_reg_ena[19:19] == 1'b1)   tx_preemphasisctrl_1stposttap_reg[19:19] <= wire_tx_preemphasisctrl_1stposttap_reg_d[19:19];
	assign
		wire_tx_preemphasisctrl_1stposttap_reg_d = {(({5{read_state}} & {((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & ((~ wire_dprio_dataout[13]) | (wire_dprio_dataout[13] & (~ wire_dprio_dataout[12])))), ((((~ wire_dprio_dataout[15]) & wire_dprio_dataout[14]) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]), ((((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) | ((~ wire_dprio_dataout[15]) & wire_dprio_dataout[11])) & wire_dprio_dataout[13]) & (~ wire_dprio_dataout[12])), (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[13])) & wire_dprio_dataout[12]), (((((~ wire_dprio_dataout[15]) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]) | (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[13])) & wire_dprio_dataout[11])) | (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]))}) | ({5{write_state}} & tx_preemp[19:15])), (({5{read_state}} & {((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & ((~ wire_dprio_dataout[13]) | (wire_dprio_dataout[13] & (~ wire_dprio_dataout[12])))), ((((~ wire_dprio_dataout[15]) & wire_dprio_dataout[14]) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]), ((((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) | ((~ wire_dprio_dataout[15]) & wire_dprio_dataout[11])) & wire_dprio_dataout[13]) & (~ wire_dprio_dataout[12])), (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[13])) & wire_dprio_dataout[12]), (((((~ wire_dprio_dataout[15]) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]) | (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[13])) & wire_dprio_dataout[11])) | (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]))}) | ({5{write_state}} & tx_preemp[14:10])), (({5{read_state}} & {((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & ((~ wire_dprio_dataout[13]) | (wire_dprio_dataout[13] & (~ wire_dprio_dataout[12]
)))), ((((~ wire_dprio_dataout[15]) & wire_dprio_dataout[14]) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]), ((((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) | ((~ wire_dprio_dataout[15]) & wire_dprio_dataout[11])) & wire_dprio_dataout[13]) & (~ wire_dprio_dataout[12])), (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[13])) & wire_dprio_dataout[12]), (((((~ wire_dprio_dataout[15]) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]) | (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[13])) & wire_dprio_dataout[11])) | (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]))}) | ({5{write_state}} & tx_preemp[9:5])), (({5{read_state}} & {((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & ((~ wire_dprio_dataout[13]) | (wire_dprio_dataout[13] & (~ wire_dprio_dataout[12])))), ((((~ wire_dprio_dataout[15]) & wire_dprio_dataout[14]) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]), ((((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) | ((~ wire_dprio_dataout[15]) & wire_dprio_dataout[11])) & wire_dprio_dataout[13]) & (~ wire_dprio_dataout[12])), (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[13])) & wire_dprio_dataout[12]), (((((~ wire_dprio_dataout[15]) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]) | (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[13])) & wire_dprio_dataout[11])) | (((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) & (~ wire_dprio_dataout[12])) & wire_dprio_dataout[11]))}) | ({5{write_state}} & tx_preemp[4:0]))};
	assign
		wire_tx_preemphasisctrl_1stposttap_reg_ena = {{5{(((read_word_preemp_1t_data_valid & read_state) | (write_word_preemp1t_data_valid & write_state)) & channel_valid[3])}}, {5{(((read_word_preemp_1t_data_valid & read_state) | (write_word_preemp1t_data_valid & write_state)) & channel_valid[2])}}, {5{(((read_word_preemp_1t_data_valid & read_state) | (write_word_preemp1t_data_valid & write_state)) & channel_valid[1])}}, {5{(((read_word_preemp_1t_data_valid & read_state) | (write_word_preemp1t_data_valid & write_state)) & channel_valid[0])}}};
	// synopsys translate_off
	initial
		tx_vodctrl_reg[0:0] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[0:0] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[0:0] == 1'b1)   tx_vodctrl_reg[0:0] <= wire_tx_vodctrl_reg_d[0:0];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[1:1] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[1:1] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[1:1] == 1'b1)   tx_vodctrl_reg[1:1] <= wire_tx_vodctrl_reg_d[1:1];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[2:2] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[2:2] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[2:2] == 1'b1)   tx_vodctrl_reg[2:2] <= wire_tx_vodctrl_reg_d[2:2];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[3:3] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[3:3] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[3:3] == 1'b1)   tx_vodctrl_reg[3:3] <= wire_tx_vodctrl_reg_d[3:3];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[4:4] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[4:4] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[4:4] == 1'b1)   tx_vodctrl_reg[4:4] <= wire_tx_vodctrl_reg_d[4:4];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[5:5] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[5:5] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[5:5] == 1'b1)   tx_vodctrl_reg[5:5] <= wire_tx_vodctrl_reg_d[5:5];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[6:6] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[6:6] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[6:6] == 1'b1)   tx_vodctrl_reg[6:6] <= wire_tx_vodctrl_reg_d[6:6];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[7:7] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[7:7] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[7:7] == 1'b1)   tx_vodctrl_reg[7:7] <= wire_tx_vodctrl_reg_d[7:7];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[8:8] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[8:8] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[8:8] == 1'b1)   tx_vodctrl_reg[8:8] <= wire_tx_vodctrl_reg_d[8:8];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[9:9] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[9:9] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[9:9] == 1'b1)   tx_vodctrl_reg[9:9] <= wire_tx_vodctrl_reg_d[9:9];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[10:10] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[10:10] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[10:10] == 1'b1)   tx_vodctrl_reg[10:10] <= wire_tx_vodctrl_reg_d[10:10];
	// synopsys translate_off
	initial
		tx_vodctrl_reg[11:11] = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) tx_vodctrl_reg[11:11] <= 1'b0;
		else if  (wire_tx_vodctrl_reg_ena[11:11] == 1'b1)   tx_vodctrl_reg[11:11] <= wire_tx_vodctrl_reg_d[11:11];
	assign
		wire_tx_vodctrl_reg_d = {(({3{read_state}} & {((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) | (wire_dprio_dataout[15] & wire_dprio_dataout[13])), (((~ wire_dprio_dataout[15]) & wire_dprio_dataout[14]) | (wire_dprio_dataout[14] & wire_dprio_dataout[13])), wire_dprio_dataout[13]}) | ({3{write_state}} & tx_vodctrl[11:9])), (({3{read_state}} & {((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) | (wire_dprio_dataout[15] & wire_dprio_dataout[13])), (((~ wire_dprio_dataout[15]) & wire_dprio_dataout[14]) | (wire_dprio_dataout[14] & wire_dprio_dataout[13])), wire_dprio_dataout[13]}) | ({3{write_state}} & tx_vodctrl[8:6])), (({3{read_state}} & {((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) | (wire_dprio_dataout[15] & wire_dprio_dataout[13])), (((~ wire_dprio_dataout[15]) & wire_dprio_dataout[14]) | (wire_dprio_dataout[14] & wire_dprio_dataout[13])), wire_dprio_dataout[13]}) | ({3{write_state}} & tx_vodctrl[5:3])), (({3{read_state}} & {((wire_dprio_dataout[15] & (~ wire_dprio_dataout[14])) | (wire_dprio_dataout[15] & wire_dprio_dataout[13])), (((~ wire_dprio_dataout[15]) & wire_dprio_dataout[14]) | (wire_dprio_dataout[14] & wire_dprio_dataout[13])), wire_dprio_dataout[13]}) | ({3{write_state}} & tx_vodctrl[2:0]))};
	assign
		wire_tx_vodctrl_reg_ena = {{3{(((read_word_vodctrl_data_valid & read_state) | (write_word_vodctrl_data_valid & write_state)) & channel_valid[3])}}, {3{(((read_word_vodctrl_data_valid & read_state) | (write_word_vodctrl_data_valid & write_state)) & channel_valid[2])}}, {3{(((read_word_vodctrl_data_valid & read_state) | (write_word_vodctrl_data_valid & write_state)) & channel_valid[1])}}, {3{(((read_word_vodctrl_data_valid & read_state) | (write_word_vodctrl_data_valid & write_state)) & channel_valid[0])}}};
	// synopsys translate_off
	initial
		wr_addr_inc_reg = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) wr_addr_inc_reg <= 1'b0;
		else  wr_addr_inc_reg <= (wr_pulse | (((~ wr_pulse) & (~ rd_pulse)) & wr_addr_inc_reg));
	// synopsys translate_off
	initial
		wr_rd_pulse_reg = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) wr_rd_pulse_reg <= 1'b0;
		else if  (wire_wr_rd_pulse_reg_ena == 1'b1) 
			if (wire_wr_rd_pulse_reg_sclr == 1'b1) wr_rd_pulse_reg <= 1'b0;
			else  wr_rd_pulse_reg <= (~ wr_rd_pulse_reg);
	assign
		wire_wr_rd_pulse_reg_ena = (dprio_pulse & (~ read_state)),
		wire_wr_rd_pulse_reg_sclr = (((reset_system | (is_tier_1 & mif_reconfig_done)) | reset_addr_done) | is_illegal_reg_out);
	// synopsys translate_off
	initial
		wren_data_reg = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  negedge wire_wren_data_reg_clrn)
		if (wire_wren_data_reg_clrn == 1'b0) wren_data_reg <= 1'b0;
		else if  (wire_wren_data_reg_ena == 1'b1)   wren_data_reg <= rd_pulse;
	assign
		wire_wren_data_reg_ena = (rd_pulse & is_tier_1),
		wire_wren_data_reg_clrn = (~ (write_done | reconfig_reset_all));
	// synopsys translate_off
	initial
		write_addr_reg = 0;
	// synopsys translate_on
	always @ ( posedge reconfig_clk or  posedge reconfig_reset_all)
		if (reconfig_reset_all == 1'b1) write_addr_reg <= 1'b0;
		else if  (write_addr_inc == 1'b1)   write_addr_reg <= (~ write_addr_reg);
	gx75_gxb_reconfig_cmpr_dv8   addr_cmpr
	( 
	.aeb(wire_addr_cmpr_aeb),
	.dataa(wire_addr_cntr_q),
	.datab({2{1'b1}}));
	gx75_gxb_reconfig_cntr_v6d   addr_cntr
	( 
	.clock(reconfig_clk),
	.cnt_en((chl_addr_inc & is_analog_control)),
	.q(wire_addr_cntr_q));
	gx75_gxb_reconfig_decode_bd9   chl_addr_decode
	( 
	.data(wire_addr_cntr_q),
	.eq(wire_chl_addr_decode_eq));
	gx75_gxb_reconfig_decode_gd9   reconf_mode_dec
	( 
	.data(reconf_mode_sel_reg),
	.eq(wire_reconf_mode_dec_eq));
	assign
		a2gr_dprio_addr = ((write_address & {16{write_state}}) | (read_address & {16{read_state}})),
		a2gr_dprio_data = ((dprio_datain & {16{(~ header_proc)}}) & {16{write_state}}),
		a2gr_dprio_rden = rd_pulse,
		a2gr_dprio_wren = ((wr_pulse & (~ wren_data_reg)) & (~ is_analog_control)),
		a2gr_dprio_wren_data = (wr_pulse & (wren_data_reg | is_analog_control)),
		bonded_skip = 1'b0,
		busy = (busy_state | cal_busy),
		busy_state = (read_state | write_state),
		cal_busy = wire_calibration_c3gxb_busy,
		cal_channel_address = wire_calibration_c3gxb_dprio_addr[14:12],
		cal_channel_address_out = address_pres_reg[2:0],
		cal_dprio_address = {wire_calibration_c3gxb_dprio_addr[15], cal_channel_address_out, wire_calibration_c3gxb_dprio_addr[11:0]},
		cal_dprioout_wire = {reconfig_fromgxb[0]},
		cal_quad_address = wire_calibration_c3gxb_quad_addr,
		cal_testbuses = {reconfig_fromgxb[4:1]},
		channel_address = wire_addr_cntr_q[1:0],
		channel_address_out = (address_pres_reg[1:0] & {2{(~ ((address_pres_reg[2] & address_pres_reg[1]) & address_pres_reg[0]))}}),
		channel_valid = wire_chl_addr_decode_eq,
		chl_addr_inc = ((read_state & dprio_pulse) | ((write_state & dprio_pulse) & write_happened)),
		data_valid = (data_valid_reg & idle_state),
		dprio_datain = ((((((dprio_datain_vodctrl & {16{write_word_vodctrl_data_valid}}) | (dprio_datain_preemp1t & {16{write_word_preemp1t_data_valid}})) | (dprio_datain_64_67 & {16{write_word_64_67_data_valid}})) | (dprio_datain_68_6B & {16{write_word_68_6B_data_valid}})) & {16{is_analog_control}}) | ({16{(is_tier_1 | is_tier_2)}} & reconfig_datain)),
		dprio_datain_64_67 = {16{1'b0}},
		dprio_datain_68_6B = {16{1'b0}},
		dprio_datain_preemp1t = {(((({5{channel_valid[0]}} & {((tx_preemp[4] & (~ tx_preemp[3])) & ((~ tx_preemp[2]) | (tx_preemp[2] & (~ tx_preemp[1])))), ((((~ tx_preemp[4]) & tx_preemp[3]) & (~ tx_preemp[1])) & tx_preemp[0]), ((((tx_preemp[4] & (~ tx_preemp[3])) | ((~ tx_preemp[4]) & tx_preemp[0])) & tx_preemp[2]) & (~ tx_preemp[1])), (((tx_preemp[4] & (~ tx_preemp[3])) & (~ tx_preemp[2])) & tx_preemp[1]), (((((~ tx_preemp[4]) & (~ tx_preemp[1])) & tx_preemp[0]) | (((tx_preemp[4] & (~ tx_preemp[3])) & (~ tx_preemp[2])) & tx_preemp[0])) | (((tx_preemp[4] & (~ tx_preemp[3])) & (~ tx_preemp[1])) & tx_preemp[0]))}) | ({5{channel_valid[1]}} & {((tx_preemp[9] & (~ tx_preemp[8])) & ((~ tx_preemp[7]) | (tx_preemp[7] & (~ tx_preemp[6])))), ((((~ tx_preemp[9]) & tx_preemp[8]) & (~ tx_preemp[6])) & tx_preemp[5]), ((((tx_preemp[9] & (~ tx_preemp[8])) | ((~ tx_preemp[9]) & tx_preemp[5])) & tx_preemp[7]) & (~ tx_preemp[6])), (((tx_preemp[9] & (~ tx_preemp[8])) & (~ tx_preemp[7])) & tx_preemp[6]), (((((~ tx_preemp[9]) & (~ tx_preemp[6])) & tx_preemp[5]) | (((tx_preemp[9] & (~ tx_preemp[8])) & (~ tx_preemp[7])) & tx_preemp[5])) | (((tx_preemp[9] & (~ tx_preemp[8])) & (~ tx_preemp[6])) & tx_preemp[5]))})) | ({5{channel_valid[2]}} & {((tx_preemp[14] & (~ tx_preemp[13])) & ((~ tx_preemp[12]) | (tx_preemp[12] & (~ tx_preemp[11])))), ((((~ tx_preemp[14]) & tx_preemp[13]) & (~ tx_preemp[11])) & tx_preemp[10]), ((((tx_preemp[14] & (~ tx_preemp[13])) | ((~ tx_preemp[14]) & tx_preemp[10])) & tx_preemp[12]) & (~ tx_preemp[11])), (((tx_preemp[14] & (~ tx_preemp[13])) & (~ tx_preemp[12])) & tx_preemp[11]), (((((~ tx_preemp[14]) & (~ tx_preemp[11])) & tx_preemp[10]) | (((tx_preemp[14] & (~ tx_preemp[13])) & (~ tx_preemp[12])) & tx_preemp[10])) | (((tx_preemp[14] & (~ tx_preemp[13])) & (~ tx_preemp[11])) & tx_preemp[10]))})) | ({5{channel_valid[3]}} & {((tx_preemp[19] & (~ tx_preemp[18])) & ((~ tx_preemp[17]) | (tx_preemp[17] & (~ tx_preemp[16])))), ((((~ tx_preemp[19]) & tx_preemp[18]) & (~ tx_preemp[16])) & tx_preemp[15]), ((((tx_preemp[19] & 
(~ tx_preemp[18])) | ((~ tx_preemp[19]) & tx_preemp[15])) & tx_preemp[17]) & (~ tx_preemp[16])), (((tx_preemp[19] & (~ tx_preemp[18])) & (~ tx_preemp[17])) & tx_preemp[16]), (((((~ tx_preemp[19]) & (~ tx_preemp[16])) & tx_preemp[15]) | (((tx_preemp[19] & (~ tx_preemp[18])) & (~ tx_preemp[17])) & tx_preemp[15])) | (((tx_preemp[19] & (~ tx_preemp[18])) & (~ tx_preemp[16])) & tx_preemp[15]))})), wire_dprio_dataout[10:0]},
		dprio_datain_vodctrl = {(((({3{channel_valid[0]}} & {((tx_vodctrl[2] & (~ tx_vodctrl[1])) | (tx_vodctrl[2] & tx_vodctrl[0])), (((~ tx_vodctrl[2]) & tx_vodctrl[1]) | (tx_vodctrl[1] & tx_vodctrl[0])), tx_vodctrl[0]}) | ({3{channel_valid[1]}} & {((tx_vodctrl[5] & (~ tx_vodctrl[4])) | (tx_vodctrl[5] & tx_vodctrl[3])), (((~ tx_vodctrl[5]) & tx_vodctrl[4]) | (tx_vodctrl[4] & tx_vodctrl[3])), tx_vodctrl[3]})) | ({3{channel_valid[2]}} & {((tx_vodctrl[8] & (~ tx_vodctrl[7])) | (tx_vodctrl[8] & tx_vodctrl[6])), (((~ tx_vodctrl[8]) & tx_vodctrl[7]) | (tx_vodctrl[7] & tx_vodctrl[6])), tx_vodctrl[6]})) | ({3{channel_valid[3]}} & {((tx_vodctrl[11] & (~ tx_vodctrl[10])) | (tx_vodctrl[11] & tx_vodctrl[9])), (((~ tx_vodctrl[11]) & tx_vodctrl[10]) | (tx_vodctrl[10] & tx_vodctrl[9])), tx_vodctrl[9]})), wire_dprio_dataout[12:0]},
		dprio_pulse = ((dprio_pulse_reg ^ wire_dprio_busy) & (~ wire_dprio_busy)),
		en_read_trigger = ((illegal_rd_mode_type & (~ rx_reconfig)) | tx_reconfig),
		en_write_trigger = ((illegal_wr_mode_type & (~ rx_reconfig)) | tx_reconfig),
		header_proc = 1'b0,
		idle_state = ((~ state_mc_reg[0:0]) & (~ state_mc_reg[1:1])),
		illegal_rd_mode_type = ((~ reconfig_mode_sel[2]) & ((~ reconfig_mode_sel[1]) & (~ reconfig_mode_sel[0]))),
		illegal_wr_mode_type = ((~ reconfig_mode_sel[2]) & (~ (reconfig_mode_sel[1] & (~ reconfig_mode_sel[0])))),
		is_analog_control = wire_reconf_mode_dec_eq[0],
		is_central_pcs = 1'b0,
		is_illegal_reg_d = 1'b0,
		is_illegal_reg_out = 1'b0,
		is_protected_bit = 1'b0,
		is_rcxpat_chnl_en_ch = 1'b0,
		is_tier_1 = 1'b0,
		is_tier_2 = 1'b0,
		mif_reconfig_done = 1'b0,
		quad_address = {9{1'b0}},
		quad_address_out = address_pres_reg[11:3],
		rd_pulse = ((((((~ dprio_pulse) & (~ write_done)) & (~ wr_rd_pulse_reg)) & (write_state & (((~ header_proc) & (~ reset_reconf_addr)) & ((~ is_tier_1) | (is_tier_1 & (((is_rcxpat_chnl_en_ch | write_skip) | bonded_skip) | is_protected_bit)))))) | ((read_state & (~ dprio_pulse)) & (~ read_done))) & (~ is_illegal_reg_d)),
		read_addr_inc = ((wire_addr_cmpr_aeb & read_state) & dprio_pulse),
		read_address = {1'b0, address_pres_reg[2], channel_address_out, 2'b10, {6{1'b0}}, {3{1'b0}}, read_addr_reg},
		read_done = (((read_word_done & read_addr_inc) | (is_illegal_reg_out & read_state)) | reset_system),
		read_state = (state_mc_reg[0:0] & (~ state_mc_reg[1:1])),
		read_word_done = (dprio_pulse & read_word_preemp_1t_data_valid),
		read_word_preemp_1t_data_valid = read_addr_reg,
		read_word_vodctrl_data_valid = (~ read_addr_reg),
		reconfig_datain = {16{1'b0}},
		reconfig_reset_all = 1'b0,
		reconfig_togxb = {wire_calibration_c3gxb_busy, wire_dprio_dprioload, wire_dprio_dpriodisable, wire_dprio_dprioin},
		reset_addr_done = reconfig_reset_all,
		reset_reconf_addr = 1'b0,
		reset_system = 1'b0,
		rx_reconfig = 1'b1,
		s0_to_0 = ((idle_state & write_all_int) | read_done),
		s0_to_1 = (((idle_state & (read & en_read_trigger)) & (~ write_state)) & (~ write_all_int)),
		s0_to_2 = 1'b0,
		s1_to_0 = (((idle_state & (read & en_read_trigger)) & (~ write_state)) | write_done),
		s1_to_1 = (idle_state & write_all_int),
		s2_to_0 = 1'b0,
		state_mc_reg_in = {((s0_to_2 | s1_to_1) | ((((~ s2_to_0) & (~ s1_to_1)) & (~ s1_to_0)) & state_mc_reg[1])), ((s0_to_2 | s0_to_1) | ((((~ s2_to_0) & (~ s0_to_1)) & (~ s0_to_0)) & state_mc_reg[0]))},
		tx_preemp_out = tx_preemphasisctrl_1stposttap_reg,
		tx_reconfig = 1'b1,
		tx_vodctrl_out = tx_vodctrl_reg,
		wr_pulse = ((((write_state & (~ dprio_pulse)) & (~ write_done)) & ((wr_rd_pulse_reg & ((~ is_tier_1) | ((is_tier_1 & (~ header_proc)) & (((is_rcxpat_chnl_en_ch | write_skip) | bonded_skip) | is_protected_bit)))) | ((is_tier_1 & (~ header_proc)) & ((((~ is_rcxpat_chnl_en_ch) & (~ write_skip)) & (~ bonded_skip)) & (~ is_protected_bit))))) & (~ is_illegal_reg_d)),
		write_addr_inc = (((wire_addr_cmpr_aeb & write_state) & dprio_pulse) & write_happened),
		write_address = {1'b0, address_pres_reg[2], channel_address_out, 2'b10, {6{1'b0}}, {3{1'b0}}, write_addr_reg},
		write_all_int = (write_all & en_write_trigger),
		write_done = ((((write_word_done & write_addr_inc) & write_happened) | (is_illegal_reg_out & write_state)) | reset_system),
		write_happened = wr_addr_inc_reg,
		write_skip = 1'b0,
		write_state = ((~ state_mc_reg[0:0]) & state_mc_reg[1:1]),
		write_word_64_67_data_valid = 1'b0,
		write_word_68_6B_data_valid = 1'b0,
		write_word_done = (dprio_pulse & write_word_preemp1t_data_valid),
		write_word_preemp1t_data_valid = write_addr_reg,
		write_word_vodctrl_data_valid = (~ write_addr_reg);
endmodule //gx75_gxb_reconfig
//VALID FILE
