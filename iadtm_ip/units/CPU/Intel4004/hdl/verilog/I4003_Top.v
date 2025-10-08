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
// clear the shift register (Qi = Vss) between the application of the supply voltage and the     //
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
module IC_4003(
    input CP,
    input DATA_IN,
    output [9:0] O,
    output SERIAL_OUT,
    input E
    );


endmodule
