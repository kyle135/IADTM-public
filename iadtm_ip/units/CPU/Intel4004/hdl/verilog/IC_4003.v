`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 08:46:35 08/24/2014 
// Design Name: 
// Module Name: IC_4003 
// Project Name: MCS4                                                                            //
// Target Devices: Xilinx xc6slx16-3csg324                                                       //
// Tool versions: Xilinx ISE 14.1 (P.40xd)                                                       //
//                                                                                               //
// Description:                                                                                  //
// The 4003 is a 10-bit static shift register with serial-in, parallel out, and serial out       //
// register with serial-in, parallel-out and serial-out data. Its function is to increase the    //
// number of output lines to interface with I/0 devices such as keyboards, displays, printers,   //
// tele-type-writers, switches, readers, A-D converters, etc.                                    //
//                                                                                               //
// Data is loaded serially and is available in parallel on 10 output lines which are accessed    //
// through enable logic. When enabled (E = low), the shift register contents is read out; when   //
// not enabled (E =high), the parallel-out lines are at Vss . The serial-out line is not         //
// affected by the enable logic.                                                                 //
//                                                                                               //
// Data is also available serially permitting an indefinite number of  similar devices to be     //
// cascaded together to provide shift register length multiples of 10.                           //
//                                                                                               //
// The data shifting is controlled by the CP signal. An internal power-on-clear circuit will     //
// cl (ear the shift register (Qi = Vss) between the application of the supply voltage and the     //
// first.                                                                                        //
//
//       .------------------.
// CP--->| Binary Generator |
//       |    and Delay     |
//       `------------------'
//            |
//           \|/
//            '
//       .-------------------------------------.
//       |                                     |
//       |           10 BIT SHIFT REG          |
//       |                                     |
//       '-------------------------------------'
//
//                                                                                               //
// Dependencies:                                                                                 //
//
// Revision: 
// Revision 0.01 - File Created
// Additional Comments: 
//
//////////////////////////////////////////////////////////////////////////////////
module IC_4003
(
    input   wire            CP,         // The clock pulse input (Rising Edge captures data) 
    input   wire            DATA_IN,    // Serial data input line.
    output  reg     [9:0]   O,          // Parallel data output lines, when enabled.
    output  wire            SERIAL_OUT, // Serial data output
    input   wire            E,          // Enable, when E = "1" (Vdd) the output lines contain valid data. When E="0" (Vss) the output lines are at Vss.
);

    reg [9:0] parallel_register;

    always_ff@(posedge CP)
        parallel_register <= {parallel_register[9:1], DATA_IN};
    
    always_ff@(negedge CP)
        SERIAL_OUT <= parallel_register[0];

    aasign O = E ? parallel_register : 10'd0;
    
endmodule : IC_4003
