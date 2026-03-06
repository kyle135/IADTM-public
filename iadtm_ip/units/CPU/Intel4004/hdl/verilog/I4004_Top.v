`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////////////////////
// Company: Arizona State University                                                             //
// Engineer: Kyle D. Gilsdorf                                                                    //
//                                                                                               //
// Create Date: 11:00:37 08/22/2014                                                              //
// Design Name: Intel 4004 CPU                                                                   //
// Module Name: cpu_top                                                                          //
// Project Name: MCS4                                                                            //
// Target Devices: Xilinx xc6slx16-3csg324                                                       //
// Tool versions: Xilinx ISE 14.1 (P.40xd)                                                       //
// Description:                                                                                  //
// The 4004 is a central processor unit (CPU) designed to work in conjunction with  the other    //
// members of the MCS-4 (4001, 4002, 4003) for microprogrammable computer applications. The CPU  //
// chip consists of a 4 bit adder, a 64 bit (16 x 4) index register, a 48 bit (4 x 12) program   //
// counter and stack (nesting up to three levels if possible), an address incrementer, an 8 bit  //
// instruction register and decoder, and control logic. Information flows between the 4004 and   //
// the other chips through a 4-line data bus. One 4004 may be combined with up to 48 ROM (4001)  //
// and RAM (4002) chips in any combination.                                                      //
//                                                                                               //
// A typical machine cycle starts  with the CPU sending a synchronization signal (SYNC) to the   //
// ROM's and RAM's. Next, 12 bits of ROM address are sent to the data bus using three clock      //
// cycles (@ .75 MHz). The address is then incremented by one and stored in the program counter. //
// The selected ROM sends back 8 bits of instruction or data during the following 2 clock cycles.//
// This information is stored in two registers: OPR and OPA. The next three clock cycles are used//
// to execute the instruction. (See Basic Instruction Cycle on page 5.)                          //
//                                                                                               //
// The ROM bank is controlled by a command ROM control signal (CM-ROM) and up to four RAM banks  //
// are controlled by four command RAM control signals (CM-RAM0, CMRAM1, CM-RAM2, CM-RAM3). Bank  //
// switching is accomplished by the execution of the DCL instruction (see Note 1 this page).     //
//                                                                                               //
// An input test signal (TEST) is used in conjunction with the jump on condition  (JCN)          //
// instruction. An external RESET signal is used to clear all registers and flip-flops. To fully //
// clear all registers, the RESET signal must be applied for at least 8 memory cycles (8 x 8     //
// clock periods). After RESET the program will start from "O" step and CM-RAM0 will be selected.//
//                          +---------------+                                
//                          |               <--+-----------------+ PH1       
//SYNC +-------------------->    TIMING     |  |                             
//                          |               <-------+------------+ PH2       
//                          +---------------+  |    |                        
//                .---------.                    |    |                        
//    D0 <>------->DATA     |                +---v----v---+         +---------+
//    D1 <>------->BUS      |                |  ADDRESS   |         |   ROM   |
//    D2 +-------->I/O      :---------------->  REGISTER  +--------->  ARRAY  |
//    D3  +------->BUFFER   |                |    AND     |         |16 x 16 9|
              +--^--+---+                |  DECODER   |         +---------+
                 |  |                    +-----^--+---+                    
                 |  |                          |  |             +---------+
                 |  |                          |  +------------->   MUX   |
 CM   +----------------------------------------+                +----+----+
                 |  |                          |                     |     
                 +-------------+-------------------------------------+     
                    |          |               |                           
                    +--------------------------+---+                       
                               |                   |                       
                    +------+   |               |   |                       
I/O 0   +----------->      |   |               |   |                       
I/O 1 -------------->INPUT <---+               |   |                       
I/O 2 --------------> PORT |   |             +-v---v------+                
I/O 3   +----------->      <-----------------+            |                
           | | | |  +------+   |             |  CONTROL   |                
           | | | |  +------+   |        +----+            |                
           | | | +-->OUTPUT<---+        |    +---^--------+                
           | | +----> PORT |            |        |                         
           | +------>      <------------+        |                         
           +-+------>      |                     |                         
                    +-^--+-+                     |                         
CL    +-------------+-+  |                       |                         
                         |                       |                         
RESET +------------------+-----------------------+                         



//                                                                                               //
// Dependencies:                                                                                 //
//                                                                                               //
//                 |<-------------------------- INSTRUCTION CYCLE ------------------------>|     //
//                 |<--- Address Sent to ---->|<- Instruction ->|<----- Execution of ----->|     //
//                 |       ROM From CPU       |   Sent to CPU   |        Instruction       |     //
//                 |                          |     From ROM    |                          |     //
//                 |                          |                 |                          |     //
//            X3   |   A1   |   A2   |   A3   |   M1   |   M2   |   X1   |   X2   |   X3   |     //
//                 |   CPU  |   CPU  |   CPU  |   ROM  |   ROM  |        |   CPU  |        |     //
// DATA_BUS        | ENABLED| ENABLED| ENABLED| ENABLED| ENABLED|        | ENABLED|        |     //
//             ____|_   ____|_   ____|_   ____|_   ____|_   ____|_   ____|_   ____|_   ____|_    //
// PH1      \_/    | \_/    | \_/    | \_/    | \_/    | \_/    | \_/    | \_/    | \_/    | \_  //
//          ____   |_____   |_____   |_____   |_____   |_____   |_____   |_____   |_____   |___  //
// PH2          \_/|     \_/|     \_/|     \_/|     \_/|     \_/|     \_/|     \_/|     \_/|     //
//                 |  ______|________|________|________|________|________|________|_       |  _  //
// SYNCH    \______|_/      |        |        |        |        |        |        | \______|_/   //
//                 |<-- The CPU is Enabled -->|<- Instruction ->|        |        |        |     //
//                 |        |        |        |      to CPU     |        |        |        |     //
//          _______|________|________|____    |  ______|________|________|________|________|____ //
// CM-ROM          |        |        |    \___|_/      |        |        |        |        |
//          ______ | ______ | ______ | ______ | ______ | ______ | ______ | ______ | ______ | ___
//                \|/      \|/      \|/      \|/      \|/      \|/      \|/      \|/      \|/
// CM-RAM          |        |        |        |        |        |        |        |        |
//          ______/|\______/|\______/|\______/|\______/|\______/|\______/|\______/|\______/|\__
//                 |Lower   |Middle  |Higher  |OPR to  |OPA to  |OPA Out |Data or |Address |
//                 |4-bit   |4-bit   |4-bit   |CPU     |CPU &   |        |Address |to RAM's|
//                 |Address |Addresss|Address |        |ROM's & |        |to RAM's|if SRC  |
//                 |to ROM's|to ROM's|to ROM's|        |& RAM's |        |& ROM's |        |
//                 |        |        |(Chip   |        |if IO   |        |Or SRC  |        |
//                 |        |        |Select  |        |        |        |        |        |
//                 |        |        |Code)   |        |        |        |Data to |        |
//                 |        |        |        |        |        |        |CPU if  |        |
//                 |        |        |        |        |        |        |IOR     |        |
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//
//////////////////////////////////////////////////////////////////////////////////
module I4004_Top(
input  wire       clk_i,    // Clock Phase 2
input  wire       reset_b_i,  // RESET input. A logic "1" level at this input
// clears all flags and status registers and forces
// the program counter to zero. To completely clear
// all address and index registers, RESET must be
// applied for 64 clock cycles (8 machine cycles).
output wire       CM_ROM, // CM-ROM output. This is the ROM selection signal
// sent out by the processor when data is required
// from program memory.
output wire [3:0] CM_RAM, // Memory Control Output
output wire       SYNC,   // SYNC output. Synchronization signal generated by
// the processor and sent to the ROM and RAM chips.
// It indicates the beginning of an instruction cycle.
inout  wire [3:0] D);     // BIDIRECTIONAL DATA BUS: All address and data
// communication between the processor and the RAM
// and ROM chips occurs on these 4 lines.

/**************************** Internal wires declaration *********************/
//timing wires
wire A1,A2,A3;
wire M1,M2;
wire X1,X2,X3;
wire SYNC_B;
assign SYNC = ~SYNC_B;
//instruction decoded wires
wire add,sub,ld,xch,clb,clc,cma,ral,rar,cmc,iac,dac,fin,stc,ldm,carry,nop,jcn;
wire fim,src,jin,jun,jms,inc,isz,bbl,wrm,wmp,wrr,wr0,wr1,wr2,wr3,sbm,rdm,rdr;
wire adm,rd0,rd1,rd2,rd3,tcc,tcs,daa,kbp,dcl;
wire [3:0] acc;
// control wires
wire [11:00] ProgramCounter;
wire [03:00] index_reg;
wire [03:00] acc_imm;
wire         double_cycle;
// stack wires
wire         stack_push;
wire         stack_pop;
wire [11:00] stack_data_to_stack;
wire [11:00] stack_data_from_stack;
// IR wires
wire [03:00] opa;
wire [03:00] opr;
wire [03:00] opa_d;
wire [03:00] opr_d;
//write read wires
wire wr_rd;
//buffer wires
wire [03:00] DataFromCPU;
wire [03:00] DataFromPins;
wire [03:00] DataToPins;



/****************Instruction Register Instantiation ***************************/
I4004_InstrReg IR (
.clk_i        (clk_i),
.reset_b_i    (reset_b_i),
.M1           (M1),
.M2           (M2),
.X1           (X1),
.X2           (X2),
.X3           (X3),
.DataFromPins (DataFromPins),
.opa          (opa),
.opr          (opr),
.opa_d        (opa_d),
.opr_d        (opr_d));

/**************** Timing and control instantiation *****************************/
I4004_TmgCtrl TC (
.clk_i        (clk_i),
.reset_b_i    (reset_b_i),
.SYNC_B       (SYNC_B), // O
.A1           (A1),
.A2           (A2),
.A3           (A3),
.M1           (M1),
.M2           (M2),
.X1           (X1),
.X2           (X2),
.X3           (X3));

/**************** Input output buffer control *********************************/
I4004_IoBuffCtrl IB (
.a1_i                (A1),             // [11:0] of Program Counter
.a2_i                (A2),             // [7:0] of Program Counter
.a3_i                (A3),             // [3:0] of Program Counter
.m1_i                (M1),             // Operand A Fetch
.m2_i                (M2),             // Operand R Fetch
.x1_i                (X1),             // Register Fetch
.x2_i                (X2),             // Execute
.x3_i                (X3),             // Register Store
.dataFromCPU_i       (DataFromCPU),    // [3:0] Data to be written
.programCounter_i    (ProgramCounter), // [11:0] Program Counter
.dataToPins_o        (DataToPins),     // [3:0] Data to be pushed onto the pins
.outputToPins_o      (OutputToPins));  // Bi-Directional Buffer Control

/******************** Input output buffer *************************************/
I4004_IoBuff D0 (
.dataToPins_i        (DataToPins),     // [03:00]
.outputToPins_i      (OutputToPins),   //
.dataFromPins_o      (DataFromPins),   // [03:00]
.dataToAndFromPins_t (D));             // [03:00]

// I4004_programCounter PC (
// NOTE: Program counter management is handled by I4004_CtrlAddrReg.
// The I4004_programCounter module is an alternative/standalone implementation
// not currently used in this integration.
// );

/******************** Stack (4-level x 12-bit LIFO) ***************************/
I4004_StackMultiplexer STK (
.clk_i        (clk_i),
.reset_b_i    (reset_b_i),
.push_i       (stack_push),
.pop_i        (stack_pop),
.d_in_i       (stack_data_to_stack),
.d_out_o      (stack_data_from_stack));

/************** Control for address and index register ***********************/
I4004_CtrlAddrReg CAR (
.clk_i        (clk_i),
.reset_b_i    (reset_b_i),
.A1           (A1),
.A2           (A2),
.A3           (A3),
.M1           (M1),
.M2           (M2),
.X1           (X1),
.X2           (X2),
.X3           (X3),
.test         (TEST),
.carry        (carry),
.acc          (acc),
.opa          (opa),
.opr          (opr),
.opa_d        (opa_d),
.opr_d        (opr_d),
.nop          (nop),
.jcn          (jcn),
.fim          (fim),
.ldm          (ldm),
.jun          (jun),
.jms          (jms),
.isz          (isz),
.jin          (jin),
.inc          (inc),
.bbl          (bbl),
.xch          (xch),
.src          (src),
.fin          (fin),
.ld           (ld),
.add_instr    (add),
.sub_instr    (sub),
.stack_addr_i (stack_data_from_stack),
.stack_push_o (stack_push),
.stack_pop_o  (stack_pop),
.stack_data_o (stack_data_to_stack),
.ProgramCounter (ProgramCounter),
.index_reg    (index_reg),
.acc_imm      (acc_imm),
.double_cycle (double_cycle));

/********************* Adder and accumulator control **************************/
I4004_Accum AAC (
.clk_i        (clk_i),
.reset_b_i    (reset_b_i),
.x2_i         (X2),
.index_reg_i  (index_reg),
.acc_imm_i    (acc_imm),
.add_i        (add),
.sub_i        (sub),
.ld_i         (ld),
.xch_i        (xch),
.clb_i        (clb),
.clc_i        (clc),
.cma_i        (cma),
.ral_i        (ral),
.rar_i        (rar),
.cmc_i        (cmc),
.iac_i        (iac),
.dac_i        (dac),
.stc_i        (stc),
.ldm_i        (ldm),
.nop_i        (nop),
.tcc_i        (tcc),
.tcs_i        (tcs),
.daa_i        (daa),
.kbp_i        (kbp),
.dcl_i        (dcl),
.acc_o        (acc),
.carry_o      (carry));

/******************* Instruction decoder instantiation ************************/
I4004_InstrDec ID (
.opa          (opa),
.opr          (opr),
.nop          (nop),
.jcn          (jcn),
.fim          (fim),
.src          (src),
.fin          (fin),
.jin          (jin),
.jun          (jun),
.jms          (jms),
.inc          (inc),
.isz          (isz),
.add          (add),
.sub          (sub),
.ld           (ld),
.xch          (xch),
.bbl          (bbl),
.ldm          (ldm),
.wrm          (wrm),
.wmp          (wmp),
.wrr          (wrr),
.wr0          (wr0),
.wr1          (wr1),
.wr2          (wr2),
.wr3          (wr3),
.sbm          (sbm),
.rdm          (rdm),
.rdr          (rdr),
.adm          (adm),
.rd0          (rd0),
.rd1          (rd1),
.rd2          (rd2),
.rd3          (rd3),
.clb          (clb),
.clc          (clc),
.iac          (iac),
.cmc          (cmc),
.cma          (cma),
.ral          (ral),
.rar          (rar),
.tcc          (tcc),
.dac          (dac),
.tcs          (tcs),
.stc          (stc),
.daa          (daa),
.kbp          (kbp),
.dcl          (dcl));
/******************************************************************************/
endmodule
