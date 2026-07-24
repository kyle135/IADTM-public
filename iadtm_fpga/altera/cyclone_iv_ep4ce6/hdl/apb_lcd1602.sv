module apb_lcd_1602
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int    P_IN_10NS = 'd2        // Counter increment in 10ns
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       i_clk,                //
    //--------------------------------------//-------------------------------------------
    // LCD Interface                        // Descriptions
    //--------------------------------------//-------------------------------------------
    output reg        o_rs,                 // Register Select
    output reg        o_e,                  // Enable
    output reg  [7:0] o_d,                  // Data
    output reg        o_a,                  // The anode connects to positive voltage (usually 5V)
    output reg        o_k,                  // The cathode to ground.
);

  Sometimes a resistor is added to limit the current and protect the backlight LED, unless your LCD already has a built-in resistor.
    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    parameter STATE00 = 2'b00;
    parameter STATE01 = 2'b01;
    parameter STATE02 = 2'b10;
    parameter DONE    = 2'b11;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    reg [1:0] state = 2'b00;
    reg [23:0] count = 24'h000000;



    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Syncrhonous Logic
    //-----------------------------------------------------------------------------------

    always @(posedge i_clk) begin
        case (state)
            STATE00: begin                        
      if (count == 24'h000000) begin      // if this is the first cycle of STATE00
        rs <= 1'b1;                       // pull RS high to indicate data
        d  <= 8'h48;                      // load the databus with ASCII "H"
        count <= count + 24'h000001;      // increment the counter
      end  
      else if (count == P_IN_10NS) begin // if x0 ns have passed
        count <= 24'h000000;              // clear the counter
        state <= STATE01;                 // advance to the next state
      end
      else begin                          // if it's not the first or last
        count <= count + 24'h000001;      // increment the counter
      end
    end
    STATE01: begin                        
      if (count == 24'h000000) begin      // if this is the first cycle of STATE01
        e <= 1'b1;                        // bring E high to initiate data read
        count <= count + 24'h000001;      // increment the counter
      end
      else if (count == 24'h000019) begin // if 250ns have passed
        count <= 24'h000000;              // clear the counter  
        state <= STATE02;                 // advance to the next state
      end
      else begin                          // if it's not the first or last
        count <= count + 24'h000001;      // increment the counter
      end
      end
    STATE02: begin
      if (count == 24'h000000) begin      // if this is the first cycle of STATE02
        e <= 1'b0;                        // bring E low
        count <= count + 24'h000001;      // increment the counter
      end
      else if (count == 24'h000FA0) begin // if 40us have passed
        count <= 24'h000000;              // clear the counter    
        state <= DONE;                    // advance to the next state
      end
      else begin                          // if it's not the first or last
        count <= count + 24'h000001;      // increment the counter
      end
    end
    DONE: ;
    default: ;
  endcase 
end