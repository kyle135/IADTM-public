//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   fixed_point_alu
// Modeling:    Structural
// Description: Top-level combinational ALU wrapper that instantiates all
//              fixed-point integration wrappers and multiplexes a primary
//              result bus plus operation-specific flags based on i_operation.
//
//              i_operation mapping:
//                4'h0 : add/subtract result
//                4'h1 : multiply low D bits
//                4'h2 : multiply high D bits
//                4'h3 : divide quotient
//                4'h4 : divide remainder
//                4'h5 : shift/rotate result
//                4'h6 : count leading zeros (zero-extended)
//                4'h7 : count leading ones  (zero-extended)
//                4'h8 : compare flags (bit2=gt, bit1=eq, bit0=lt)
//
//              Packed single output format:
//                o_opcode_out[D+3:D]   = flags[3:0] (N,Z,C,V)
//                o_opcode_out[D-1:0]   = selected result
//
// Date:        2026-06-20
//-----------------------------------------------------------------------------
`default_nettype wire
module fixed_point_alu
#(  //------------------------------------------//---------------------------------------
	// Parameter(s)                             // Description(s)
	//------------------------------------------//---------------------------------------
	parameter int D = 32,                       // Datapath width in bits
	parameter int S = $clog2(D),                // Shift amount width in bits
	parameter int C = $clog2(D+1),              // Leading-count width in bits (0..D)
	parameter int R = 2 * D                     // Multiply result width in bits
)  (//------------------------------------------//---------------------------------------
	// Control(s)                               // Direction, Size & Description(s)
	//------------------------------------------//---------------------------------------
	input  wire [3:0]   i_operation,            // ALU operation select
	input  wire         i_subtract,             // 0=add, 1=subtract
	input  wire         i_carry_in,             // Carry-in for add / borrow control
	input  wire         i_signed_unsigned,      // 0=unsigned, 1=signed for supported ops
	input  wire         i_shift_direction,      // 0=left, 1=right
	input  wire [S-1:0] i_shift_amount,         // Shift amount
	input  wire [1:0]   i_shift_type,           // 00=logical, 01=arithmetic, 10=rotate
	//------------------------------------------//---------------------------------------
	// Input(s)                                 // Direction, Size & Description(s)
	//------------------------------------------//---------------------------------------
	input  wire [D-1:0] i_a,                    // Operand A
	input  wire [D-1:0] i_b,                    // Operand B
	//------------------------------------------//---------------------------------------
	// Output(s)                                // Direction, Size & Description(s)
	//------------------------------------------//---------------------------------------
	output wire [D+3:0] o_opcode_out,           // Packed {NZCV[3:0], result[D-1:0]}
	output reg  [D-1:0] o_result,               // Primary ALU result
	output wire [R-1:0] o_multiply_result,      // Full multiply product
	output wire [D-1:0] o_divide_quotient,      // Divide quotient
	output wire [D-1:0] o_divide_remainder,     // Divide remainder
	output wire         o_add_sub_carry_out,    // Add/Sub carry/overflow output
	output wire         o_compare_gt,           // Compare greater-than
	output wire         o_compare_eq,           // Compare equal
	output wire         o_compare_lt,           // Compare less-than
	output wire [C-1:0] o_count_leading_zeros,  // Leading-zero count
	output wire [C-1:0] o_count_leading_ones    // Leading-one count
);

	//-----------------------------------------------------------------------------------
	// Local Parameters
	//-----------------------------------------------------------------------------------
	localparam logic [3:0] ALU_OP_ADD_SUB = 4'h0;
	localparam logic [3:0] ALU_OP_MUL_LO  = 4'h1;
	localparam logic [3:0] ALU_OP_MUL_HI  = 4'h2;
	localparam logic [3:0] ALU_OP_DIV_Q   = 4'h3;
	localparam logic [3:0] ALU_OP_DIV_R   = 4'h4;
	localparam logic [3:0] ALU_OP_SHIFT   = 4'h5;
	localparam logic [3:0] ALU_OP_CLZ     = 4'h6;
	localparam logic [3:0] ALU_OP_CLO     = 4'h7;
	localparam logic [3:0] ALU_OP_COMPARE = 4'h8;

	//-----------------------------------------------------------------------------------
	// Local Nets
	//-----------------------------------------------------------------------------------
	wire [D-1:0] t_add_sub_result;
	wire [D-1:0] t_shift_result;
	wire [D-1:0] t_compare_encoded;
	wire [D-1:0] t_clz_extended;
	wire [D-1:0] t_clo_extended;
	reg  [  3:0] t_flags_nzcv;
	wire         t_add_sub_overflow;

	//-----------------------------------------------------------------------------------
	// Continuous Assignments and Combinational Logic
	//-----------------------------------------------------------------------------------
	assign t_compare_encoded = {{(D-3){1'b0}}, o_compare_gt, o_compare_eq, o_compare_lt};
	assign t_clz_extended    = {{(D-C){1'b0}}, o_count_leading_zeros};
	assign t_clo_extended    = {{(D-C){1'b0}}, o_count_leading_ones};
	assign t_add_sub_overflow = i_subtract ?
		((i_a[D-1] ^ i_b[D-1]) & (t_add_sub_result[D-1] ^ i_a[D-1])) :
		((~(i_a[D-1] ^ i_b[D-1])) & (t_add_sub_result[D-1] ^ i_a[D-1]));
	assign o_opcode_out       = {t_flags_nzcv, o_result};

	always @(*) begin : p_result_and_flag_mux
		o_result = {D{1'b0}};
		t_flags_nzcv = 4'b0000;
		case (i_operation)
			ALU_OP_ADD_SUB: begin
				o_result = t_add_sub_result;
				t_flags_nzcv = {t_add_sub_result[D-1], (t_add_sub_result == {D{1'b0}}), o_add_sub_carry_out, t_add_sub_overflow};
			end
			ALU_OP_MUL_LO: begin
				o_result = o_multiply_result[D-1:0];
				t_flags_nzcv = {o_multiply_result[D-1], (o_multiply_result[D-1:0] == {D{1'b0}}), 1'b0, 1'b0};
			end
			ALU_OP_MUL_HI: begin
				o_result = o_multiply_result[R-1:D];
				t_flags_nzcv = {o_multiply_result[R-1], (o_multiply_result[R-1:D] == {D{1'b0}}), 1'b0, 1'b0};
			end
			ALU_OP_DIV_Q: begin
				o_result = o_divide_quotient;
				t_flags_nzcv = {o_divide_quotient[D-1], (o_divide_quotient == {D{1'b0}}), (i_b == {D{1'b0}}), 1'b0};
			end
			ALU_OP_DIV_R: begin
				o_result = o_divide_remainder;
				t_flags_nzcv = {o_divide_remainder[D-1], (o_divide_remainder == {D{1'b0}}), (i_b == {D{1'b0}}), 1'b0};
			end
			ALU_OP_SHIFT: begin
				o_result = t_shift_result;
				t_flags_nzcv = {t_shift_result[D-1], (t_shift_result == {D{1'b0}}), 1'b0, 1'b0};
			end
			ALU_OP_CLZ: begin
				o_result = t_clz_extended;
				t_flags_nzcv = {1'b0, (t_clz_extended == {D{1'b0}}), 1'b0, 1'b0};
			end
			ALU_OP_CLO: begin
				o_result = t_clo_extended;
				t_flags_nzcv = {1'b0, (t_clo_extended == {D{1'b0}}), 1'b0, 1'b0};
			end
			ALU_OP_COMPARE: begin
				o_result = t_compare_encoded;
				t_flags_nzcv = {o_compare_lt, o_compare_eq, o_compare_gt, 1'b0};
			end
			default: begin
				o_result = {D{1'b0}};
				t_flags_nzcv = 4'b0000;
			end
		endcase
	end : p_result_and_flag_mux

	//-----------------------------------------------------------------------------------
	// Module Instances
	//-----------------------------------------------------------------------------------
	fixed_point_add_subtract
	#(  //-------------------------------------//----------------------------------------
		// Parameter(s)                        // Description(s)
		//-------------------------------------//----------------------------------------
		.D              ( D                 ))
	u_fixed_point_add_subtract                 //----------------------------------------
	(   //-------------------------------------//----------------------------------------
		// Inputs                              // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.subtract       ( i_subtract        ),
		.a              ( i_a               ),
		.b              ( i_b               ),
		.ci             ( i_carry_in        ),
		.signed_unsigned( i_signed_unsigned ),
		//-------------------------------------//----------------------------------------
		// Outputs                             // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.c              ( t_add_sub_result  ),
		.co             ( o_add_sub_carry_out )
	);

	fixed_point_multiply
	#(  //-------------------------------------//----------------------------------------
		// Parameter(s)                        // Description(s)
		//-------------------------------------//----------------------------------------
		.D              ( D                 ),
		.R              ( R                 ))
	u_fixed_point_multiply                     //----------------------------------------
	(   //-------------------------------------//----------------------------------------
		// Inputs                              // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.a              ( i_a               ),
		.b              ( i_b               ),
		.signed_unsigned( i_signed_unsigned ),
		//-------------------------------------//----------------------------------------
		// Outputs                             // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.c              ( o_multiply_result )
	);

	fixed_point_divide
	#(  //-------------------------------------//----------------------------------------
		// Parameter(s)                        // Description(s)
		//-------------------------------------//----------------------------------------
		.D              ( D                 ))
	u_fixed_point_divide                       //----------------------------------------
	(   //-------------------------------------//----------------------------------------
		// Inputs                              // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.dividend       ( i_a               ),
		.divisor        ( i_b               ),
		.signed_unsigned( i_signed_unsigned ),
		//-------------------------------------//----------------------------------------
		// Outputs                             // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.quotient       ( o_divide_quotient ),
		.remainder      ( o_divide_remainder )
	);

	fixed_point_shift_rotate
	#(  //-------------------------------------//----------------------------------------
		// Parameter(s)                        // Description(s)
		//-------------------------------------//----------------------------------------
		.D              ( D                 ),
		.S              ( S                 ))
	u_fixed_point_shift_rotate                 //----------------------------------------
	(   //-------------------------------------//----------------------------------------
		// Inputs                              // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.a              ( i_a               ),
		.shift_direction( i_shift_direction ),
		.shift_amount   ( i_shift_amount    ),
		.shift_type     ( i_shift_type      ),
		//-------------------------------------//----------------------------------------
		// Outputs                             // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.c              ( t_shift_result    )
	);

	fixed_point_compare
	#(  //-------------------------------------//----------------------------------------
		// Parameter(s)                        // Description(s)
		//-------------------------------------//----------------------------------------
		.D              ( D                 ))
	u_fixed_point_compare                      //----------------------------------------
	(   //-------------------------------------//----------------------------------------
		// Inputs                              // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.a              ( i_a               ),
		.b              ( i_b               ),
		.signed_unsigned( i_signed_unsigned ),
		//-------------------------------------//----------------------------------------
		// Outputs                             // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.gt             ( o_compare_gt      ),
		.eq             ( o_compare_eq      ),
		.lt             ( o_compare_lt      )
	);

	fixed_point_count_leading_zeros
	#(  //-------------------------------------//----------------------------------------
		// Parameter(s)                        // Description(s)
		//-------------------------------------//----------------------------------------
		.D              ( D                 ),
		.C              ( C                 ))
	u_fixed_point_count_leading_zeros          //----------------------------------------
	(   //-------------------------------------//----------------------------------------
		// Inputs                              // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.a              ( i_a               ),
		//-------------------------------------//----------------------------------------
		// Outputs                             // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.c              ( o_count_leading_zeros )
	);

	fixed_point_count_leading_ones
	#(  //-------------------------------------//----------------------------------------
		// Parameter(s)                        // Description(s)
		//-------------------------------------//----------------------------------------
		.D              ( D                 ),
		.C              ( C                 ))
	u_fixed_point_count_leading_ones           //----------------------------------------
	(   //-------------------------------------//----------------------------------------
		// Inputs                              // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.a              ( i_a               ),
		//-------------------------------------//----------------------------------------
		// Outputs                             // Direction, Size & Description(s)
		//-------------------------------------//----------------------------------------
		.c              ( o_count_leading_ones )
	);

endmodule : fixed_point_alu
`default_nettype wire
