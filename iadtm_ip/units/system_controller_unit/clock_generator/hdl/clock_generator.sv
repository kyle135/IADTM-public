module clock_generator	(
	input	wire	enable,
	output	reg		clock
);


	parameter	FREQUENCY		= 1000000;										// in kHz
	parameter	PHASE_OFFSET	= 0;											// How far out or in is the starting point of the clock from true 0 (in degrees)
	parameter	DUTY_CYCLE		= 50;											// Time the clock is high/low (in percentage)

	real	clock_period		= 1.0/( FREQUENCY * 1e3 ) * 1e9;				// Convert to ns.
	real	positive_duty_cycle	= DUTY_CYCLE/100.0 * clock_period;				//
	real	negative_duty_cycle	= (100.0 - DUTY_CYCLE)/100.0 * clock_period;	//
	real	quarter_cycle		= clock_period / 4;								//
	real	clock_phase			= quarter_cycle * PHASE_OFFSET/90;

	reg		start_clk;

initial begin
	`uvm_info ( "CLOCKS", $psprintf ( "Frequency             = %0d kHz", FREQUENCY           ), UVM_MEDIUM );
	`uvm_info ( "CLOCKS", $psprintf ( "Phase                 = %0d kHz", PHASE_OFFSET        ), UVM_MEDIUM );
	`uvm_info ( "CLOCKS", $psprintf ( "Duty Cycle            = %0d %%",  DUTY_CYCLE          ), UVM_MEDIUM );
	`uvm_info ( "CLOCKS", $psprintf ( "Period                = %0.3f ns", clock_period        ), UVM_MEDIUM );
	`uvm_info ( "CLOCKS", $psprintf ( "Duty Cycle (positive) = %0.3f ns", positive_duty_cycle ), UVM_MEDIUM );
	`uvm_info ( "CLOCKS", $psprintf ( "Duty Cycle (negative) = %0.3f ns", negative_duty_cycle ), UVM_MEDIUM );
	`uvm_info ( "CLOCKS", $psprintf ( "Phase                 = %0.3f ns", clock_phase         ), UVM_MEDIUM );
end

initial begin
	clock		<= 1'b0;
	start_clk	<= 1'b0;
end




endmodule : clock_generator
