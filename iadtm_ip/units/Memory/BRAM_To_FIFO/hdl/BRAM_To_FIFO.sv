//---------------------------------------------------------------------------------------
// Copyright:
// Company:     It's All Digital To Me Corp
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: BRAM data fetcher, FIFO writer
//
//                                   Direction of data                     \
//                  ------------------------------------------------------- \
//                  ------------------------------------------------------- /
//                 XILINX BRAM                       BRAMToFIFO            /       FIFO
//         .------------------------.        .------------------------.        .---------
//         | bram_addr    bram_addr |<-------| bram_addr   fifo_wena  |------->| wena
//         | bram_rdata  bram_rdata |------->| bram_rdata  fifo_wdata |------->| wdat
//         | bram_wdata  bram_wdata |        |              fifo_full |<-------| full
//         | bram_ena      bram_ena |<-------| bram_ena               |        |
//         | bram_wena    bram_wena |<-------| bram_wena              |        |
//         |                        |        |                        |        |
//    .----|> bram_clk              |    .---|> clk                   |    .---|> wclk
//    |    |        bram_rstn       |    |   |          rstn          |    |   |
//    |    '------------o-----------'    |   '------------o-----------'    |   '---------
//    |                 |                |                |                |
//  --+-----------------|----------------'----------------|----------------'
//                      |                                 |
//  --------------------'---------------------------------'-------------------------------
//----------------------------------------------------------------------------------------
`default_nettype none
module BRAM_To_FIFO
#(  //---------------------------------------//-------------------------------------------
    // Parameters                            // Descriptions
    //---------------------------------------//-------------------------------------------
    parameter int       D = 32,              // Data bus width in bits
    parameter int       A = 32,              // Address bus width in bits
    parameter int       B = 4,               // Byte enable bus width in bits
    parameter int       N = 4096             // Number of elements in BRAM
)  (//---------------------------------------//-------------------------------------------
    // Global Signals                        // Descriptions
    //---------------------------------------//-------------------------------------------
    input  wire         clk,                 // Core clock
    input  wire         rstn,                // Core reset (active-low)
    input  wire         arm,                 //
    //---------------------------------------//-------------------------------------------
    // DAC BRAM Interface                    // Descriptions
    //---------------------------------------//-------------------------------------------

    output reg  [A-1:0] bram_addr,           // DAC BRAM address
    input  wire [D-1:0] bram_rdata,          // DAC BRAM read data
    output wire [D-1:0] bram_wdata,          // DAC BRAM write data
    output reg          bram_ena,            // DAC BRAM enable
    output reg  [B-1:0] bram_wena,           // DAC BRAM write-enable
    //---------------------------------------//-------------------------------------------
    // FIFO Write Interface                  // Descriptions
    //---------------------------------------//-------------------------------------------
    output reg          fifo_wena,           // FIFO Write enable
    output reg  [D-1:0] fifo_wdat,           // FIFO Write data
    input  wire         fifo_full            // FIFO is full
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        IDLE,
        ARMED,
        DONE
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t state_c;
    state_t state_r;

    reg [D-1:0] bram_addr_r;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always @*
        case(state_r)
            IDLE: begin
                // BRAM interface
                bram_ena  = 1'b0;
                bram_wena = {B{1'b0}};
                // FIFO interface
                fifo_wena = 1'b0;
                fifo_wdat = {D{1'b0}};
                // State-Machine
                if (arm)
                    state_c = ARMED;
                else
                    state_c = IDLE;
            end
            ARMED: begin
                // BRAM interface
                bram_ena  = 1'b1;
                bram_wena = {B{1'b0}};
                bram_addr = bram_addr_r;
                // FIFO Interface
                if (fifo_full) fifo_wena = 1'b0;
                else           fifo_wena = 1'b1;
                fifo_wdat = bram_wdata;
                // State-Machine
                if      (arm & (bram_addr == N-1))
                    state_c = DONE;
                else if (arm)
                    state_c = ARMED;
                else
                    state_c = IDLE;                
            end
            DONE: begin
               // BRAM interface
                bram_ena  = 1'b0;
                bram_wena = {B{1'b0}};
                // FIFO interface
                fifo_wena = 1'b0;
                fifo_wdat = {D{1'b0}};
                // State-Machine
                state_c = IDLE;
            end
            default: begin
               // BRAM interface
                bram_ena  = 1'b0;
                bram_wena = {B{1'b0}};
                // FIFO interface
                fifo_wena = 1'b0;
                fifo_wdat = {D{1'b0}};
                // State-Machine
                state_c = IDLE;
            end
        endcase

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk, negedge rstn) begin
        if (~rstn) begin
            bram_addr_r <= {A{1'b0}};
            state_r     <= IDLE;
        end
        else begin
            state_r <= state_c;

            if      (state_r == IDLE)               bram_addr_r <= {A{1'b0}};
            else if (state_r == ARMED & ~fifo_full) bram_addr_r <= bram_addr_r + 1;
            else if (state_r == DONE)               bram_addr_r <= {A{1'b0}};
        end
    end

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------


endmodule : BRAM_To_FIFO
`default_nettype wire
