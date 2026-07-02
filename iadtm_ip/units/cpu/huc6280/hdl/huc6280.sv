//---------------------------------------------------------------------------------------
//
//
//---------------------------------------------------------------------------------------
`default_nettype none
module huc6280
(   //------------------------------//---------------------------------------------------
    // Global Signals               // Descriptions
    //------------------------------//---------------------------------------------------
    input  wire        i_clk,       // [OSC] 21.4772 MHz clock input.
    input  wire        i_clk_n,     // [SX] An inverted output of the system clock, normally not connected.
    input  wire        i_rst_n,     // [/RST] Reset (Active-Low)
    //------------------------------//---------------------------------------------------
    // Chip Selects                 // Descriptions
    //------------------------------//---------------------------------------------------
    output wire        o_cer_n,     // [/CER] RAM chip enable. Asserted when accessing banks $F8-$FB.
    output wire        o_ce7_n,     // [/CE7] HuC6270 chip enable. Asserted when accessing $FF:$0000-$03FF
    output wire        o_cek_n,     // [/CEK] HuC6260 chip enable. Asserted when accessing $FF:$0400-$07FF
    //------------------------------//---------------------------------------------------
    // CPU Bus                      // Descriptions
    //------------------------------//---------------------------------------------------
    output wire [20:0] o_adr,       //
    //------------------------------//---------------------------------------------------
    // GPIO                         // Descriptions
    //------------------------------//---------------------------------------------------
    input  wire [ 7:0] i_gpi,       // General-purpose input (GPI) mapped to $FF:$1000-$13FF read.
    output wire [ 7:0] o_gpo,       // General-purpose output (GPO) mapped to $FF:$1000-$13FF write.
    //------------------------------//---------------------------------------------------
    // Interrupts                   // Descriptions
    //------------------------------//---------------------------------------------------
    input  wire        i_irq1_n,    // [/IRQ1] Interrupt input from the VDC.
    input  wire        i_irq2_n,    // [/IRQ2] Interrupt input from HuCards and the expansion port.
    input  wire        i_nmi_n,     // [/NMI] Non-maskable input from the expansion port.
    //------------------------------//---------------------------------------------------
    // Flow Control                 // Descriptions  
    //------------------------------//---------------------------------------------------
    input  wire [ 3:0] i_eat,       // [/EAT, /EAT3..1] CPU test inputs. EAT is a timer for the U-bus (HuC6280 internal peripheral bus).
    output wire        o_hsm,       // [HSM] High speed mode. Asserted if the CPU is running in its 7.16 MHz mode.
    output wire        o_sync,      // [SYNC] Asserted during opcode fetch and deasserted otherwise (including during reset). Can be used for single-stepping execution, but is normally not connected.
    input  wire        i_rdy,       // [RDY] Ready. Deasserting halts the CPU until asserted again.

);


    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------


    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------


    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------

endmodule : huc6280
`default_nettype wire
