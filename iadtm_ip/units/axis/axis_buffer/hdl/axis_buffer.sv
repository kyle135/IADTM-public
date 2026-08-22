`default_nettype none
module axis_buffer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int       D = 32                  // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // AXI stream globals                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         axis_clk,               // AXI-Stream core clock
    input  wire         axis_rst_n,              // AXI-Stream core reset (active-low)
    //------------------------------------------//---------------------------------------
    // AXI stream to be buffered                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         axis_in_ready,          // Ready for AXI stream data
    input  wire         axis_in_valid,          // AXI stream data is valid
    input  wire [D-1:0] axis_in_data,           // AXI stream data
    //------------------------------------------//---------------------------------------
    // Buffered AXI stream                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         axis_out_ready,         // Ready for buffered data
    output reg          axis_out_valid,         // Buffered data is valid
    output reg  [D-1:0] axis_out_data           // Buffered data
);
    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------


    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        IDLE,
        STORE
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t state_r;
    state_t state_c;

    reg         axis_store_valid;
    reg [D-1:0] axis_store_data;

    //-----------------------------------------------------------------------------------
    // Buffer storage
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // We can always accept data if we are not full or if we are ready to send out data.
    assign axis_in_ready = ~axis_store_valid | (axis_out_ready & axis_store_valid);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge axis_clk or negedge axis_rst_n)
        if (~axis_rst_n) begin
            // AXI Stream Store logic               //-----------------------
            axis_store_valid <= 1'b0;
            axis_store_data <= {D{1'b0}};
            // AXI Stream Output                        //-----------------------
            axis_out_valid <= 1'b0;                     // Clear output valid   
            axis_out_data <= {D{1'b0}};                 // Clear output data
            // State-Machine
            state_r <= IDLE;
        end
        else begin
            // Single-word buffer (original logic)
            case(state_r)
                IDLE: begin
                    if (axis_in_valid & ~axis_store_valid & axis_in_ready) begin : AXIS_IN_to_STOR
                        // AXI Stream Store logic           //---------------------------
                        axis_store_valid <= 1'b1;           // Set store valid
                        axis_store_data <= axis_in_data;    // Store incoming data
                        // AXI Stream Output                //---------------------------
                        axis_out_valid <= 1'b0;             // Clear output valid                        
                        axis_out_data <= {D{1'b0}};         // Clear output data
                        // State-Machine                    //---------------------------
                        state_r <= STORE;                   // Set next state to STORE
                    end : AXIS_IN_to_STOR                   //
                    else begin                              // AXI Stream In is IDLE 
                        // AXI Stream Store logic           //---------------------------
                        axis_store_valid <= 1'b0;           // Set store valid
                        axis_store_data <= axis_in_data;    // Store incoming data
                        // AXI Stream Output                //---------------------------
                        axis_out_valid <= 1'b0;             // Clear output valid                        
                        axis_out_data <= {D{1'b0}};         // Clear output data
                        // State-Machine                    //---------------------------
                        state_r <= IDLE;                    // Stay in IDLE state
                    end                                     //
                end                                         // IDLE state
                STORE: begin                                //
                    // We have data coming in, we have data stored internally that we can send out.
                    if      ( axis_in_valid &  axis_store_valid & axis_out_ready) begin : AXIS_IN_to_STORE_to_AXIS_OUT
                        // AXI Stream Store logic           //---------------------------
                        axis_store_data <= axis_in_data;    // Store incoming data
                        axis_store_valid <= 1'b1;           // Set store valid
                        // AXI Stream output                //---------------------------                        
                        axis_out_data  <= axis_store_data;  // Set output data to the stored data
                        axis_out_valid <= 1'b1;             // Set output valid
                        state_r <= STORE;                   // Set next state to STORE
                    end : AXIS_IN_to_STORE_to_AXIS_OUT      //                    
                    // We do not have data coming in, but we have stored internally that we can send out.
                    else if (~axis_in_valid &  axis_store_valid & axis_out_ready) begin : STORE_to_AXIS_OUT
                        // AXI Stream Store logic           //---------------------------
                        axis_store_data <= {D{1'b0}};       // Clear stored data
                        axis_store_valid <= 1'b0;           // Clear store valid
                        // AXI Stream Output                //---------------------------
                        axis_out_data  <= axis_store_data;  // Set output data to the stored data
                        axis_out_valid <= 1'b1;             // Set output valid
                        // State-Machine                    //---------------------------
                        state_r <= IDLE;                    // Set next state to IDLE
                    end : STORE_to_AXIS_OUT                 //
                end
                default: begin                              // Default case to handle unexpected states
                    // AXI Stream Store logic               //-------------------------
                    axis_store_data <= {D{1'b0}};           // Clear stored data
                    axis_store_valid <= 1'b0;               // Clear store valid
                    // AXI Stream Output                    //-------------------------
                    axis_out_data <= {D{1'b0}};             // Clear output data
                    axis_out_valid <= 1'b0;                 // Clear output valid
                    // State-Machine                        //------------------------
                    state_r <= IDLE;                        // Reset state
                end
            endcase
        end

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------


endmodule : axis_buffer
`default_nettype wire