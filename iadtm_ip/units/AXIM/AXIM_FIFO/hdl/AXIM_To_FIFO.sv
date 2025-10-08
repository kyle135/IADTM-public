


`default_nettype none
module AXIM_To_FIFO
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Descriptions
    //---------------------------------------//------------------------------------------
    // AXI Memory Mapped Parameters          //------------------------------------------
    parameter integer     AXI =  1,          // Read/Write User ID.
    parameter integer     AXA = 32,          // Read/Write Address bus width in bits
    parameter integer     AXL =  8,          // Read/Write Write length bus width in bits
    parameter integer     AXS =  3,          // Read/Write Burst size bus width in bits
    parameter integer     AXT =  2,          // Read/Write Burst type bus width in bits
    parameter integer     AXP =  3,          // Read/Write Protection flags bus width in bits
    parameter integer     AXC =  3,          // Read/Write Cache flags bus width in bits
    parameter integer     AXD = 64,          // Read/Write Data bus width in bits
    parameter integer     AXB = AXD/8,       // Write Byte strobe bus width in bits
    parameter integer     AXR =  2           // Read/Write Response
)  (//---------------------------------------//------------------------------------------
    // AXI Memory Mapped Interface           // Descriptions
    //---------------------------------------//------------------------------------------
    input  wire           m_axim_clk,        // AXI Memory Mapped Clock
    input  wire           m_axim_rstn,       // AXI Memory Mapped reset, active low
    // Control (AXI-MM domain)               //------------------------------------------
    input  wire [AXA-1:0] m_axim_read_addr,  // AXI Read address
    input  wire [AXL-1:0] m_axim_read_length,// AXI Read length
    input  wire           m_axim_read_start, // AXI Read start signal
    output reg            m_axim_read_busy,  // AXI Read busy signal
    output reg            m_axim_read_done,  // AXI Read done signal
    // AXI Read Address Channel              //------------------------------------------
    output reg  [AXA-1:0] m_axim_araddr,     // AXI Read address
    output reg  [AXL-1:0] m_axim_arlen,      // AXI Read length
    output reg  [AXS-1:0] m_axim_arsize,     // AXI Read burst size
    output reg  [AXT-1:0] m_axim_arburst,    // AXI Read burst type
    output reg            m_axim_arvalid,    // AXI Read address valid
    input  wire           m_axim_arready,    // AXI Read address ready
    // AXI Read Data Channel                 //------------------------------------------
    input  wire [AXD-1:0] m_axim_rdata,      // AXI Read data
    input  wire [AXR-1:0] m_axim_rresp,      // AXI Read response
    input  wire           m_axim_rlast,      // AXI Read last beat of data
    input  wire           m_axim_rvalid,     // AXI Read data valid
    output reg            m_axim_rready,     // AXI Read data ready    
    //---------------------------------------//------------------------------------------
    // FIFO Interface                        // Descriptions
    //---------------------------------------//------------------------------------------
    output reg            fifo_wena,         // FIFO Write enable
    output reg  [AXD-1:0] fifo_wdata,        // FIFO Write data
    input  wire           fifo_full          // FIFO Full signal
);  

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // AXI Memory Mapped Response Parameters            //-------------------------------
    localparam [AXR-1:0] AXI_RESP_OKAY   = 2'b00;       // Normal response
    localparam [AXR-1:0] AXI_RESP_EXOKAY  = 2'b01;      // Exclusive OKAY response
    localparam [AXR-1:0] AXI_RESP_SLVERR  = 2'b10;      // Slave error response
    localparam [AXR-1:0] AXI_RESP_DECERR  = 2'b11;      // Decode error response
    // AXI Memory Mapped Burst Size Parameters          //-------------------------------
    localparam [AXS-1:0] AXI_SIZE_1BYTE = 3'b000;       // 1 byte
    localparam [AXS-1:0] AXI_SIZE_2BYTE = 3'b001;       // 2 bytes
    localparam [AXS-1:0] AXI_SIZE_4BYTE = 3'b010;       // 4 bytes
    localparam [AXS-1:0] AXI_SIZE_8BYTE = 3'b011;       // 8 bytes
    localparam [AXS-1:0] AXI_SIZE_16BYTE = 3'b100;      // 16 bytes
    localparam [AXS-1:0] AXI_SIZE_32BYTE = 3'b101;      // 32 bytes
    localparam [AXS-1:0] AXI_SIZE_64BYTE = 3'b110;      // 64 bytes
    localparam [AXS-1:0] AXI_SIZE_128BYTE = 3'b111;     // 128 bytes
    // AXI Memory Mapped Burst Type Parameters          //-------------------------------
    localparam [AXT-1:0] AXI_BURST_TYPE_FIXED = 2'b00;  // Fixed burst type
    localparam [AXT-1:0] AXI_BURST_TYPE_INCR = 2'b01;   // Incrementing burst type
    localparam [AXT-1:0] AXI_BURST_TYPE_WRAP = 2'b10;   // Wrapping burst type
    localparam [AXT-1:0] AXI_BURST_TYPE_RSVD = 2'b11;   // Reserved burst type

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {                      // AXI Read States
        AXI_READ_RESET,                     // Reset state for read operations
        AXI_READ_IDLE,                      // Idle state for read operations
        AXI_READ_DATA                       // Read data channel state    
    } axi_state_t;                          // State type for AXI Read operations

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------    
    // State                                //-------------------------------------------
    axi_state_t state;                      // Read State Register
    // Read Reset Control                   //-------------------------------------------
    reg  [    7:0] rd_rst_cnt;              // Read reset counter


    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign m_axim_read_busy = state != AXI_READ_IDLE;
    assign m_axim_read_done = state == AXI_READ_IDLE;

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge m_axim_clk, negedge m_axim_rstn)   // AXI Read State Machine
        if (~m_axim_rstn) begin                         // In reset    
            // AXI Read Address Channel                 //-------------------------------
            m_axim_araddr <= {AXA{1'b0}};               // Reset read address
            m_axim_arlen <= {AXL{1'b0}};                // Reset read length
            m_axim_arsize <= {AXS{1'b0}};               // Reset read burst size
            m_axim_arburst <= {AXT{1'b0}};              // Reset read burst type
            m_axim_arvalid <= 1'b0;                     // Reset read address valid
            // AXI Response/Data Channel                //-------------------------------
            m_axim_rready <= 1'b0;                      // Reset read response ready
            // FIFO Write Interface                     //-------------------------------
            fifo_wdata <= {AXD{1'b0}};                  // Capture read data into FIFO write data
            fifo_wena <= 1'b0;                          // Disable FIFO write
            // Status and Control signals               //-------------------------------
            rd_rst_cnt <= 'd0;                          // Reset read reset count
            // State Machine                            //-------------------------------
            state <= AXI_READ_RESET;                    // Reset state to AXI_READ_IDLE
        end                                             //
        else begin case(state)                          // State machine for AXI Read operations
            AXI_READ_RESET: begin                       //
                // AXI Read Address Channel             //-------------------------------
                m_axim_araddr <= {AXA{1'b0}};           // Reset read address
                m_axim_arlen <= {AXL{1'b0}};            // Reset read length
                m_axim_arsize <= {AXS{1'b0}};           // Reset read burst size
                m_axim_arburst <= {AXT{1'b0}};          // Reset read burst type
                m_axim_arvalid <= 1'b0;                 // Reset read address valid
                // AXI Response/Data Channel            //-------------------------------
                m_axim_rready = 1'b0;                   // Reset read response ready
                // FIFO Write Interface                 //-------------------------------
                fifo_wdata = {AXD{1'b0}};               // Capture read data into FIFO write data
                fifo_wena = 1'b0;                       // Enable FIFO write      
                // Reset check                          //-------------------------------    
                rd_rst_cnt <= rd_rst_cnt + 1;           // Increment read reset count
                // State Machine                        //-------------------------------                    
                // ARREADY must go low after 8 cycles following the first clock edge that 
                // ARESETn goes low--UG1037 Xilinx IP generally deasserts all VALID and 
                // READY outputs within eight cycles of reset.    
                if (rd_rst_cnt !== 8) begin             //
                    state <= AXI_READ_RESET;            // Hold in reset state for AXI Protocol
                end                                     //
                else begin                              //                      
                    state <= AXI_READ_IDLE;             // Stay in AXI_READ_IDLE if no read start signal
                end                                     //
            end                                         //
            AXI_READ_IDLE: begin                        // Idle state for read operations
                // AXI Read Address Channel             //-------------------------------
                m_axim_araddr <= m_axim_read_addr;      // Reset read address
                m_axim_arlen <= m_axim_read_length;     // Reset read length
                m_axim_arsize <= AXI_SIZE_8BYTE;        // Reset read burst size
                m_axim_arburst <= AXI_BURST_TYPE_INCR;  // Reset read burst type
                // AXI Response/Data Channel            //-------------------------------
                m_axim_rready <= 1'b0;                  // Reset read response ready
                // FIFO Write Interface                 //-------------------------------
                fifo_wdata <= m_axim_rdata;             // Capture read data into FIFO write data
                fifo_wena <= 1'b0;                      // Enable FIFO write
                // State Machine                        //-------------------------------
                if (m_axim_arready & m_axim_read_start) begin
                    m_axim_arvalid <= 1'b1;             // Reset read address valid
                    state <= AXI_READ_DATA;             // If read address is ready and read start signal is high, go to AXI_READ_DATA state
                end                                     //
                else begin                              //
                    m_axim_arvalid <= 1'b0;             // Reset read address valid                                  
                    state <= AXI_READ_IDLE;             // Otherwise, stay in AXI_READ_IDLE state
                end                                     //
            end                                         //
            AXI_READ_DATA: begin                        //
                // AXI Read Address Channel             //-------------------------------
                m_axim_arvalid <= 1'b0;                 // Reset read address valid
                if (fifo_full) begin                    // If FIFO is full, we cannot read more data
                    // FIFO Write Interface             //-------------------------------
                    fifo_wdata <= m_axim_rdata;         // Capture read data into FIFO write data
                    fifo_wena <= 1'b0;                  // Enable FIFO write
                    // State Machine                    //-------------------------------
                    state <= AXI_READ_DATA;             // Stay in AXI_READ_DATA if we have not seen the rlast signal
                end                                     //
                else if (m_axim_rvalid & m_axim_rlast) begin// If read data is valid and we have seen the rlast signal
                    // FIFO Write Interface             //-------------------------------
                    fifo_wdata <= m_axim_rdata;         // Capture read data into FIFO write data
                    fifo_wena <= 1'b1;                  // Enable FIFO write
                    // State Machine                    //-------------------------------
                    state <= AXI_READ_RESET;            // Stay in AXI_READ_RESET if no read start signal
                end                                     //
                else if (m_axim_rvalid) begin           // If read data is valid
                    // AXI Response/Data Channel        //-------------------------------                    
                    m_axim_rready <= 1'b1;              // Set read response ready
                    // FIFO Write Interface             //-------------------------------
                    fifo_wdata <= m_axim_rdata;         // Capture read data into FIFO write data
                    fifo_wena <= 1'b1;                  // Enable FIFO write
                    // State Machine                    //-------------------------------
                    state <= AXI_READ_DATA;             // Stay in AXI_READ_DATA if we have not seen the rlast signal
                end                                     //
                else begin                              //
                    // FIFO Write Interface             //-------------------------------
                    fifo_wdata <= m_axim_rdata;         // Capture read data into FIFO write data
                    fifo_wena <= 1'b0;                  // Disable FIFO write
                    // State Machine                    //-------------------------------
                    state <= AXI_READ_DATA;             // Stay in AXI_READ_IDLE if no read start signal
                end                                     //
            end                                         //
            default: begin                              // The Oh-Crap state.
                // AXI Read Address Channel             //-------------------------------
                m_axim_araddr <= {AXA{1'b0}};           // Reset read address
                m_axim_arlen <= {AXL{1'b0}};            // Reset read length
                m_axim_arsize <= {AXS{1'b0}};           // Reset read burst size
                m_axim_arburst <= {AXT{1'b0}};          // Reset read burst type
                m_axim_arvalid <= 1'b0;                 // Reset read address valid
                // FIFO Write Interface                 //-------------------------------
                fifo_wdata <= {AXD{1'b0}};              // Capture read data into FIFO write data
                fifo_wena <= 1'b0;                      // Enable FIFO write
                // State Machine                        //-------------------------------
                state <= AXI_READ_RESET;                // Stay in AXI_READ_IDLE if no read start signal
            end                                         //
        endcase                                         // End of state machine for AXI Read operations
    end
    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
     

endmodule : AXIM_To_FIFO
`default_nettype wire


