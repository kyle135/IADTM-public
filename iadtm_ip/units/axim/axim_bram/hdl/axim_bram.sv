//---------------------------------------------------------------------------------------
//  File:        axim_bram.sv
//  Module:      axim_bram
//  Description: AXI Memory-Mapped to BRAM interface with AXI4-Lite protocol support.
//               Handles AXI write/read address, data, and response channels for BRAM.
//
//  Parameters:  AXI, AXA, AXL, AXS, AXT, AXP, AXC, AXD, AXB, AXR - AXI bus widths and protocol fields
//               BRAM_DEPTH                                      - Number of elements in BRAM
//  Inputs:      AXI4-Lite interface signals
//  Outputs:     AXI4-Lite interface signals
//
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdor@asu.edu)
//  Date:        2025-07-15
//---------------------------------------------------------------------------------------
// Parameters:
//   AXI, AXA, AXL, AXS, AXT, AXP, AXC, AXD, AXB, AXR: AXI bus widths and protocol fields
//   BRAM_DEPTH: Number of elements in BRAM
//---------------------------------------------------------------------------------------
// AXI Interface:
//   - Write/Read address, data, and response channels
//   - AXI4-Lite protocol
//   - Parameterized widths for easy reuse
//---------------------------------------------------------------------------------------
// BRAM Interface:
//   - Simple dual-port memory
//   - Parameterized depth and data width
//---------------------------------------------------------------------------------------
// State machines for AXI read/write channel handling
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_bram
#(  //--------------------------------------//-------------------------------------------
    // Parmeters                            // Descriptions
    //--------------------------------------//-------------------------------------------
    // AXI Memory Mapped Parameters         //-------------------------------------------
    parameter integer     AXI =  1,         // Read/Write User ID.
    parameter integer     AXA = 12,         // Read/Write Address bus width in bits
    parameter integer     AXL =  8,         // Read/Write Write length bus width in bits
    parameter integer     AXS =  3,         // Read/Write Burst size bus width in bits
    parameter integer     AXT =  2,         // Read/Write Burst type bus width in bits
    parameter integer     AXP =  3,         // Read/Write Protection flags bus width in bits
    parameter integer     AXC =  3,         // Read/Write Cache flags bus width in bits
    parameter integer     AXD = 64,         // Read/Write Data bus width in bits
    parameter integer     AXB =  8,         // Write Byte strobe bus width in bits
    parameter integer     AXR =  2,         // Read/Write Response
    // BRAM Parameters                      //-------------------------------------------
    parameter integer     BRAM_DEPTH  = 4096// Number of elements in BRAM
)  (//--------------------------------------//-------------------------------------------
    // AXI Memory Mapped Interface          // Descriptions
    //--------------------------------------//-------------------------------------------
    // AXI Global Signals                   //-------------------------------------------
    input  wire           s_axim_clk,       //
    input  wire           s_axim_rstn,      //
    // AXI Write Address Channel            //-------------------------------------------
    input  wire [AXA-1:0] s_axim_awaddr,    // Write Address bus
    input  wire [AXL-1:0] s_axim_awlen,     // Write Burst length bus
    input  wire [AXS-1:0] s_axim_awsize,    // Write Burst size bus
    input  wire [AXT-1:0] s_axim_awburst,   // Write Burst type bus
    input  wire           s_axim_awvalid,   // Write address valid signal
    output reg            s_axim_awready,   // Ready for write address
    // AXI Write Data Channel               //-------------------------------------------
    input  wire [AXD-1:0] s_axim_wdata,     // Write data bus
    input  wire [AXB-1:0] s_axim_wstrb,     //
    input  wire           s_axim_wlast,     //
    input  wire           s_axim_wvalid,    //
    output reg            s_axim_wready,    //
    // AXI Write Response Channel           //-------------------------------------------
    output reg  [AXR-1:0] s_axim_bresp,     //
    output reg            s_axim_bvalid,    //
    input  wire           s_axim_bready,    // 
    // AXI Read Address Channel             //-------------------------------------------
    input  wire [AXA-1:0] s_axim_araddr,    // Read Address bus
    input  wire [AXL-1:0] s_axim_arlen,     // Read Burst length bus
    input  wire [AXS-1:0] s_axim_arsize,    // Read Burst size bus
    input  wire [AXT-1:0] s_axim_arburst,   // Read burst type
    input  wire           s_axim_arvalid,   // Read address is valid
    output reg            s_axim_arready,   // Ready for read address
    // AXI Read Data Channel                //-------------------------------------------
    output reg  [AXD-1:0] s_axim_rdata,     //
    output reg  [AXR-1:0] s_axim_rresp,     //
    output reg            s_axim_rvalid,    //
    output reg            s_axim_rlast,     //
    input  wire           s_axim_rready     //
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        AXI_WRITE_RESET,    // Reset state for write operations
        AXI_WRITE_IDLE,     // Idle state for write operations
        AXI_WRITE_DATA,     // Write data channel state
        AXI_WRITE_RESP      // Write response channel state
    } axi_wstate_t;

    typedef enum int {
        AXI_READ_RESET,     // Reset state for read operations
        AXI_READ_IDLE,      // Idle state for read operations
        AXI_READ_WAIT,      // One-cycle wait for synchronous BRAM read latency
        AXI_READ_DATA       // Read data channel state
    } axi_rstate_t;
    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    // State
    axi_wstate_t wstate_r, wstate_c;
    axi_rstate_t rstate_r, rstate_c;
    // Internal write state
    reg  [AXA-1:2] wr_addr;
    reg  [AXL-1:0] wr_burst_cnt;
    reg            wr_active;
    // Internal read state
    reg  [AXA-1:2] rd_addr;
    reg  [AXL-1:0] rd_burst_cnt;
    reg            rd_active;
    // Write port signals to BRAM
    reg  [AXA-1:2] bram_wr_addr;
    reg  [AXD-1:0] bram_wr_data;
    reg  [AXB-1:0] bram_wr_en;
    // Read port address
    wire [AXA-1:2] bram_rd_addr;
    wire [AXD-1:0] bram_rd_data;
    reg  [    7:0] rd_rst_cnt;
    reg  [    7:0] wr_rst_cnt;

    //-----------------------------------------------------------------------------------
    // Continuous assignments nad combintational logic
    //-----------------------------------------------------------------------------------
    assign bram_rd_addr = rd_addr;

    always @*
        case(rstate_r)
            AXI_READ_RESET: begin
                // AXI Read Address Channel             //-------------------------------
                s_axim_arready  = 1'b0;                 // Read address ready signal
                // AXI Read Data/Response Channel       //-------------------------------
                s_axim_rdata    = {AXD{1'b0}};          // Read data bus
                s_axim_rresp    = 2'b00;                // Read response OKAY
                s_axim_rvalid   = 1'b0;                 // Read response valid signal    
                // State Machine                        //-------------------------------
                rstate_c = AXI_READ_IDLE;               // Stay in AXI_READ_IDLE if no read start signal
            end                                         //
            AXI_READ_IDLE: begin                        // Idle state for read operations
                // AXI Read Address Channel             //-------------------------------
                s_axim_arready  = 1'b1;                 // Ready for the read address
                // AXI Read Data/Response Channel       //-------------------------------
                s_axim_rdata = {AXD{1'b0}};             // Clear the read data bus
                s_axim_rresp = 2'b00;                   // Read response OKAY
                s_axim_rvalid = 1'b0;                   // Read response valid signal
                // State Machine                        //-------------------------------
                if (s_axim_arvalid)                     //
                    rstate_c = AXI_READ_WAIT;           // Insert BRAM latency cycle
                else                                    //
                    rstate_c = AXI_READ_IDLE;           //
            end                                         //
            AXI_READ_WAIT: begin                        // One-cycle BRAM read latency wait
                // AXI Read Address Channel             //-------------------------------
                s_axim_arready  = 1'b0;                 //
                // AXI Read Data/Response Channel       //-------------------------------
                s_axim_rdata    = {AXD{1'b0}};          // Data not valid yet
                s_axim_rresp    = 2'b00;                //
                s_axim_rvalid   = 1'b0;                 // Not valid while waiting
                // State Machine                        //-------------------------------
                rstate_c = AXI_READ_DATA;               // BRAM data ready next cycle
            end                                         //
            AXI_READ_DATA: begin                        //
                // AXI Read Address Channel             //-------------------------------
                s_axim_arready  = 1'b0;                 //
                // AXI Read Data/Response Channel       //-------------------------------
                s_axim_rdata = bram_rd_data;            // Read data bus
                s_axim_rresp = 2'b00;                   // Read response OKAY
                s_axim_rvalid = 1'b1;                   // Read response valid signal
                if (s_axim_rready & rd_burst_cnt == {AXL{1'b0}}) begin
                    // Last beat accepted                //------------------------------
                    rstate_c = AXI_READ_RESET;          //
                end                                     //
                else if (s_axim_rready) begin           //
                    // Mid-burst beat accepted: wait for BRAM latency before next beat
                    rstate_c = AXI_READ_WAIT;           //
                end                                     //
                else begin                              //
                    // Master not ready, hold           //-------------------------------
                    rstate_c = AXI_READ_DATA;           //
                end                                     //
            end                                         //
            default: begin                              // The Oh-Crap state.
                // AXI Read Data/Response Channel       //-------------------------------
                s_axim_rdata = {AXD{1'b0}};             // Read data bus
                s_axim_rresp = 2'b00;                   // Read response OKAY
                s_axim_rvalid = 1'b0;                   // Read response valid signal
                s_axim_rlast = 1'b0;                    //
                // State Machine                        //-------------------------------
                rstate_c = AXI_READ_RESET;              // Stay in AXI_READ_IDLE if no read start signal                
            end                                         //
        endcase                                         //

    always @*                                           //
        case(wstate_r)                                  //
            AXI_WRITE_RESET: begin                      //
                // AXI Write/Address/Data signals       //-------------------------------
                s_axim_awready = 1'b0;                  // Write address ready
                s_axim_wready = 1'b0;                   // Write data not ready
                s_axim_bvalid = 1'b0;                   // Write response not valid
                s_axim_bresp = 2'b00;                   // Write response OKAY
                // BRAM Write Signals                   //-------------------------------
                bram_wr_addr = {AXA{1'b0}};             // Write address to BRAM
                bram_wr_en = {AXB{1'b0}};               // Write enable signal for BRAM
                bram_wr_data = {AXD{1'b0}};             // Write data to BRAM
                // State Machine                        //-------------------------------
                wstate_c = AXI_WRITE_IDLE;              // Transition to AXI_WRITE_IDLE if write reset is active
            end                                         //
            AXI_WRITE_IDLE: begin                       // Idle state for write operations
                // AXI Write signals                    //-------------------------------
                s_axim_awready = 1'b1;                  // Write address ready
                // AXI Write data signals               //-------------------------------
                s_axim_wready = 1'b0;                   // Write data not ready
                // AXI Write Response signals           //-------------------------------
                s_axim_bvalid = 1'b0;                   // Write response not valid
                s_axim_bresp = 2'b00;                   // Write response OKAY
                // BRAM Write Signals                   //-------------------------------
                bram_wr_addr = {AXA{1'b0}};             // Write address to BRAM
                bram_wr_en = {AXB{1'b0}};               // Write enable signal for BRAM
                bram_wr_data = {AXD{1'b0}};             // Write data to BRAM
                // State Machine                        //-------------------------------
                if (s_axim_awvalid && !wr_active) begin //
                    // State Machine                    //-------------------------------
                    wstate_c = AXI_WRITE_DATA;          // Transition to AXI_WRITE_ADDR if write start signal is received
                end else begin                          //
                    // State Machine                    //-------------------------------
                    wstate_c = AXI_WRITE_IDLE;          // Stay in AXI_WRITE_IDLE if no write start signal
                end                                     //
            end                                         //
            AXI_WRITE_DATA: begin                       // Write data channel state
                // AXI Write signals                    //-------------------------------
                s_axim_awready = 1'b0;                  // Write address ready
                // AXI Write data signals               //-------------------------------
                s_axim_wready = 1'b1;                   // Write data ready
                // AXI Write Response signals           //-------------------------------
                s_axim_bvalid = 1'b0;                   // Write response is not valid
                s_axim_bresp = 2'b00;                   // Write response OKAY
                if (s_axim_wvalid & s_axim_wlast) begin //
                    // BRAM Write Signals               //-------------------------------
                    bram_wr_addr = wr_addr;             // Write address to BRAM
                    bram_wr_en = {AXB{1'b1}};           // Write enable signal for BRAM
                    bram_wr_data = s_axim_wdata;        // Write data to BRAM
                    // State Machine                    //-------------------------------
                    wstate_c = AXI_WRITE_RESP;          // Transition to AXI_WRITE_RESP if write data is valid
                end                                     //       
                else if (s_axim_wvalid & ~s_axim_wlast) begin
                    // BRAM Write Signals               //-------------------------------
                    bram_wr_addr = wr_addr;             // Write address to BRAM
                    bram_wr_en = {AXB{1'b1}};           // Write enable signal for BRAM
                    bram_wr_data = s_axim_wdata;        // Write data to BRAM
                    // State Machine                    //-------------------------------
                    wstate_c = AXI_WRITE_DATA;          // Stay in AXI_WRITE_DATA if write data is valid but not last
                end                                     //
            end                                         //
            AXI_WRITE_RESP: begin                       // Write response channel state
                // AXI Write signals                    //-------------------------------
                s_axim_awready = 1'b0;                  // Write address ready
                // AXI Write data signals               //-------------------------------
                s_axim_wready = 1'b0;                   // Write data ready
                // AXI Write Response signals           //-------------------------------
                s_axim_bvalid = 1'b1;                   // Write response valid
                s_axim_bresp = 2'b00;                   // Write response OKAY
                // BRAM Write Signals                   //-------------------------------
                bram_wr_addr = {AXA{1'b0}};             // Write address to BRAM
                bram_wr_en = {AXB{1'b0}};               // Write enable signal for BRAM
                bram_wr_data = {AXD{1'b0}};             // Write data to BRAM                
                if (s_axim_bready) begin                //
                    wstate_c = AXI_WRITE_RESET;         // Transition to AXI_WRITE_IDLE if write response is ready
                end else begin                          //
                    wstate_c = AXI_WRITE_RESP;          // Stay in AXI_WRITE_RESP until write response is ready
                end                                     //
            end                                         //
            default: begin                              // The Oh-Crap state.
                // AXI Write signals                    //-------------------------------
                s_axim_awready = 1'b0;                  // Write address ready
                // AXI Write data signals               //-------------------------------
                s_axim_wready = 1'b0;                   // Write data ready
                // AXI Write Response signals           //-------------------------------
                s_axim_bvalid = 1'b0;                   // Write response valid
                s_axim_bresp = 2'b00;                   // Write response OKAY
                // BRAM Write Signals                   //-------------------------------
                bram_wr_addr = {AXA{1'b0}};             // Write address to BRAM
                bram_wr_en = {AXB{1'b0}};               // Write enable signal for BRAM
                bram_wr_data = {AXD{1'b0}};             // Write data to BRAM                
                // State-Machine                        //-------------------------------
                wstate_c = AXI_WRITE_RESET;             //
            end                                         //
        endcase                                         //

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge s_axim_clk, negedge s_axim_rstn) begin
        if (~s_axim_rstn) begin                         // In reset
            // BRAM Write Signals                       //-------------------------------
            wr_addr <= 'd0;                             // Reset write address
            // Status control signals                   //-------------------------------
            wr_burst_cnt <= 8'd0;                       // Reset write burst count
            wr_active <= 1'b0;                          // Reset write active flag
            // State Machine                            //-------------------------------
            wr_rst_cnt <= 'd0;                          // Reset write reset count
            wstate_r <= AXI_WRITE_RESET;                // Reset state to AXI_WRITE_RESET
        end                                             //
        else begin                                      // Out of reset
            if      (s_axim_awvalid & s_axim_awready &                 ~wr_active) begin
                // BRAM Write Signals                   //-------------------------------                
                wr_addr <= s_axim_awaddr[AXA-1:3];      // Capture the AXI Memory Mapped write address into our block RAM address
                // Status control signals               //-------------------------------
                wr_burst_cnt <= s_axim_awlen;           // Capture the number of transactions we need to perform
                wr_active <= 1'b1;                      // Indicate we are currently within an AXI Write.
            end                                         //
            else if (s_axim_wvalid  & s_axim_wready  & ~s_axim_wlast &  wr_active) begin
                // BRAM Write Signals                   //-------------------------------
                wr_addr <= wr_addr + 1;                 //
                wr_burst_cnt <= wr_burst_cnt -1;        //
                wr_active <= 1;                         //
            end                                         //
            else if (s_axim_wvalid  & s_axim_wready  &  s_axim_wlast &  wr_active ) begin
                // BRAM Write Signals                   //-------------------------------                
                wr_addr <= 0;                           //
                wr_active <= 0;                         //
                wr_burst_cnt <= 0;                      //
            end                                         //
            // State-Machine                
            // AWREADY must go low after 8 cycles following the first clock edge that 
            // ARESETn goes low--UG1037 Xilinx IP generally deasserts all VALID and READY
            // outputs within eight cycles of reset.                        
            if ( wr_rst_cnt !== 8) begin                // We need to wait 8 clock cycles
                wstate_r <= AXI_WRITE_RESET;            // Hold state in RESET for AXI Protocol
                wr_rst_cnt <= wr_rst_cnt + 1;           // Increment write reset count
            end                                         //
            else if (wr_rst_cnt == 8) begin             // We have waited 8 clock cycles
                wstate_r <= wstate_c;                   // Update state to the next state
            end                                         //            
        end
    end

    always @(posedge s_axim_clk, negedge s_axim_rstn) begin
        if (~s_axim_rstn) begin                         // In reset
            s_axim_rlast <= 1'b0;                //
            // BRAM Read Signals                        //-------------------------------
            rd_addr <= 'd0;                             // Reset write address
            // Status and Control signals               //-------------------------------
            rd_burst_cnt <= 8'd0;                       // Reset write burst count
            rd_active <= 1'b0;                          // Reset write active flag
            // State Machine                            //-------------------------------
            rd_rst_cnt <= 'd0;                          // Reset write reset count
            rstate_r <= AXI_READ_RESET;                 // Reset state to AXI_READ_IDLE
        end                                             //
        else begin                                      // Out of reset
            if      (s_axim_arvalid & s_axim_arready & ~rd_active) begin
                s_axim_rlast <= 1'b0;                //
                // BRAM Read Signals                    //-------------------------------
                rd_addr <= s_axim_araddr[AXA-1:3];      // Capture the AXI Memory Mapped read address into our block RAM address
                // Status and Control signals           //-------------------------------   
                rd_burst_cnt <= s_axim_arlen;           // Capture the number of transactions we need to perform
                rd_active <= 1'b1;                      //
             end                                        //
            else if (s_axim_rvalid & s_axim_rready   &  rd_active & (rd_burst_cnt != {AXL{1'b0}})) begin
                if ((rd_burst_cnt -1) == {AXL{1'b0}})   //
                    s_axim_rlast <= 1'b1;               //
                else                                    //
                    s_axim_rlast <= 1'b0;               //
                rd_addr <= rd_addr + 1;                 //
                // Status and Control signals           //-------------------------------   
                rd_active <= 1'b1;                      //
                rd_burst_cnt <= rd_burst_cnt -1;        //
            end                                         //
            else if (s_axim_rvalid & s_axim_rready   &  rd_active & (rd_burst_cnt == {AXL{1'b0}})) begin
                s_axim_rlast <= 1'b0;                //
                // BRAM Read Signals                    //-------------------------------
                rd_addr <= {AXA-3{1'b0}};               //
                // Status and Control signals           //-------------------------------   
                rd_active <= 1'b0;                      //
                rd_burst_cnt <= {AXL{1'b0}};            //
            end                                         //
            // State Machine                            //-------------------------------
            // ARREADY must go low after 8 cycles following the first clock edge that 
            // ARESETn goes low--UG1037 Xilinx IP generally deasserts all VALID and 
            // READY outputs within eight cycles of reset.            
            if ( rd_rst_cnt !== 8) begin                //
                rstate_r <= AXI_READ_RESET;             // Hold in reset state for AXI Protocol
                rd_rst_cnt <= rd_rst_cnt + 1;           // Increment read reset count
            end                                         //
            else begin                                  //
                rstate_r <= rstate_c;                   // Update state to the next state            
            end                                         //            
        end                                             //
    end                                                 //

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D              ( AXD                   ), // Data bus width in bits
        .N              ( BRAM_DEPTH            )) // Number of memory locations
    u_SimpleDualPortMemory                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .i_clk          ( s_axim_clk            ), // Write clock
        //-----------------------------------------//------------------------------------
        // Write Port Signals                      // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .i_wadr         ( bram_wr_addr          ), // Write address
        .i_wena         ( |bram_wr_en           ), // Write enable signal
        .i_wdat         ( bram_wr_data          ), // Write data
        //-----------------------------------------//------------------------------------
        // Read Port Signals                       // Direction, size and descriptions
        //-----------------------------------------//------------------------------------        
        .i_radr         ( bram_rd_addr          ), // Read address
        .i_rena         ( 1'b1                  ), // Read enable signal
        .o_rdat         ( bram_rd_data          ));// Read data

endmodule
`default_nettype wire