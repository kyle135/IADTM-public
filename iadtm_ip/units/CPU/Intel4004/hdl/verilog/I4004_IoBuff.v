`timescale 1ns / 1ns
//////////////////////////////////////////////////////////////////////////////////
// Engineer: Kyle D. Gilsdorf
// Design Name: Intel 4004 CPU
// Module Name:    In_out_buffers
// Project Name:
// Target Devices:
// Tool versions:
// Description:
//
// Dependencies:
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//
//////////////////////////////////////////////////////////////////////////////////
module I4004_IoBuff (
    input  wire [03:00] dataToPins_i,         // data to be written
    input  wire         outputToPins_i,       // obtained from the input-output buffer control
    output wire [03:00] dataFromPins_o,       // Data sent to OPR and OPA
    inout  wire [03:00] dataToAndFromPins_t);


    /******************************************************************************

                        T
                        ---------.
                              .  |
                        I     |`.|           IO
                        ------|  `.------.-----
                              | .'       |
                              |'  .      |
                        O       .`|      |
                        ------.`  |______|
                               `. |
                                 `|

    .----------------------------------+-------------------+--------------------+
    | Inputs                           | Bidirectional     | Outputs            |
    +----------------+-----------------+-------------------+--------------------+
    | T              | I               | IO                | O                  |
    +----------------+-----------------+-------------------+--------------------+
    | 1              | X               | X                 | IO                 |
    +----------------+-----------------+-------------------+--------------------+
    | 0              | 1               | 1                 | 1                  |
    +----------------+-----------------+-------------------+--------------------+
    | 0              | 0               | 0                 | 0                  |
    +----------------+-----------------+-------------------+--------------------+

    ********************************************************************************/	 
	assign dataFromPins_o = outputToPins_i ? 4'b0 : dataToAndFromPins_t;
	assign dataToAndFromPins_t = outputToPins_i ? dataToPins_i : 4'bz;
	// IOBUF D_0 (.T(OutputToPins), .O(DataToPins[0]), .I(DataFromPins[0]), .IO(DataToAndFromPins[0]));
    // IOBUF D_1 (.T(OutputToPins), .O(DataToPins[1]), .I(DataFromPins[1]), .IO(DataToAndFromPins[1]));
    // IOBUF D_2 (.T(OutputToPins), .O(DataToPins[2]), .I(DataFromPins[2]), .IO(DataToAndFromPins[2]));
    // IOBUF D_3 (.T(OutputToPins), .O(DataToPins[3]), .I(DataFromPins[3]), .IO(DataToAndFromPins[3]));


endmodule
