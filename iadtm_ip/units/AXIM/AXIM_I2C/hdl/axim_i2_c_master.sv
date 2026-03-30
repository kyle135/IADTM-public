//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
// Description: 
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_i2_c_master
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int        A    = 32,     // AXI Address width in bits
    parameter int        D    = 32,     // AXI Data width in bits
    parameter int        R    = 3,      // AXI Response width in bits
    parameter reg [7:0]  I2C_ADDR = 0x00    // I2C Device Address
)  (//--------------------------------------//-------------------------------------------
    // I2C Interface                        // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire          scl,               // Serial Clock
    inout  wire          sda,               // Serial Data
    //--------------------------------------//-------------------------------------------
    // Write Address Phase                  // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          s_axi_aclk,        // Clock signal.
    input  wire          s_axi_aresetn,     // Active-Low synchronous reset signal
    input  wire          s_axi_awalid,      // Write address valid.
    output logic         s_axi_awready,     // Write address ready.
    input  wire  [A-1:0] s_axi_awaddr,      // Write address.
    //--------------------------------------//-------------------------------------------
    // Write Data Phase                     // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          s_axi_wvalid,      // Write valid.
    output logic         s_axi_wready,      // Write ready.
    input  wire  [D-1:0] s_axi_wdata,       // Write data.
    //--------------------------------------//-------------------------------------------
    // Write Response Phase                 // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          s_axi_bvalid,      // Write response valid.
    input  wire          s_axi_bready,      // Write response ready.
    output logic [R-1:0] s_axi_bresp,       // Write response.
    //--------------------------------------//-------------------------------------------
    // Read Address Phase                   // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         s_axi_arvalid,      // Read address valid.
    output wire         s_axi_arready,      // Read address ready.
    input  wire [A-1:0] s_axi_araddr,       // Read address.
    //--------------------------------------//-------------------------------------------
    // Read Data/Response Phase             // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire         s_axi_rvalid,       // Read valid.
    input  wire         s_axi_rready,       // Read ready.
    output wire [D-1:0] s_axi_rdata,        // Read data.
    output wire [R-1:0] s_axi_rresp         // Read response.
);


    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------


    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum reg [2:0] {
        AXI_IDLE,
        AXI_WA_PHASE,
        AXI_WD_PHASE,
        AXI_WR_PHASE,
        AXI_RA_PHASE,
        AXI_RD_PHASE
    }  axi_state_t;


    //-----------------------------------------------------------------------------------
    //                  MSB
    //     ____       ______ _____ _____ _____        ______ _____              _________
    // SDA     \_____/_____/_____/_____/_____/ - - - /_____/_____/\____________/
    //     ________    ___   ___   ___   ___           ___   ___   ___   ________________
    // SCL     S   \__/ 1 \_/ 2 \_/ 3 \_/ 4 \  - - -  / 7 \_/ 8 \_/ 9 \_/ P 
    //       START                                                 ACK   STOP    
    //-----------------------------------------------------------------------------------
    typedef enum reg [3:0] {
        I2C_IDLE,
        I2C_START,
        I2C_D0,
        I2C_D1,
        I2C_D2,
        I2C_D3,
        I2C_D4,
        I2C_D5,
        I2C_D6,
        I2C_D7,
        I2C_ACK,
        I2C_STOP
    } i2c_state_t;

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    axi_state_t axi_state_r;
    axi_state_t axi_state_c;
    i2c_state_t i2c_state_r;
    i2c_state_t i2c_state_c;
    
    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always @* begin : AXI_STATE_MACHINE_COMBINATIONAL
        case (axi_state_r)
            AXI_IDLE: begin
                // AXI Write Address Phase          //-----------------------------------
                s_axi_awready = 1'b1;               //
                // AXI Write Data Phase             //-----------------------------------
                s_axi_wready  = 1'b0;               //
                // AXI Write Response Phase         //-----------------------------------
                s_axi_bready  = 1'b0;               //
                s_axi_bresp   = 2'b00;              // Write response.
                // AXI Read Address Phase           //-----------------------------------
                s_axi_arready = 1'b1;               //
                s_axi_rready  = 1'b1;               //
                //  AXI Read Data/Response Phase    //-----------------------------------
                s_axi_rvalid  = 1'b1;               // Read valid.
                s_axi_rdata   = {N{1'b0}};          // Read data.
                s_axi_rresp   = 2'b00;              // Read response.

                if (s_axi_awalid) begin
                    axi_state_c <= AXI_WA_PHASE;
                end
                else if (s_axi_arvalid)
                    axi_state_c <= AXI_RA_PHASE;
                else begin
                    axi_state_c <= AXI_IDLE;
                end
            end
            AXI_WA_PHASE: begin

            end
            AXI_WD_PHASE: begin

            end
            AXI_WR_PHASE: begin

            end
            AXI_RA_PHASE: begin

            end
            AXI_RD_PHASE: begin

            end
            default: begin

            end
        endcase
    end : AXI_STATE_MACHINE_COMBINATIONAL

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------
    always @(posedge s_axi_aclk, negedge s_axi_aresetn) begin : STATE_MACHINE_SYNCHRONOUS
        if (s_axi_aresetn) begin
            axi_state_r <= IDLE;
        end
        else begin
            axi_state_r <= state_c;
        end

    always @(posedge s_axi_aclk, negedge s_axi_aresetn) begin : STATE_MACHINE_SYNCHRONOUS
        if (s_axi_aresetn) begin
            axi_state_r <= IDLE;
        end
        else begin
            axi_state_r <= state_c;
        end


    end : STATE_MACHINE_SYNCHRONOUS


    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------

endmodule : axim_spi_master
`default_nettype wire