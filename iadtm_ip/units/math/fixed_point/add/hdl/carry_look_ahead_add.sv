//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   carry_look_ahead_add
// Modeling:    Dataflow (gate-level, AND/OR/NOT only)
// Description: D-bit carry-look-ahead adder. Uses OR-based propagate (p=a|b)
//              and generates the sum using the NAND-OR XOR identity:
//                 sum = ~(A & B) & (A | B)    which computes A ^ B
//              The CLA carry chain computes each carry as:
//                 cx[i] = g[i-1] | (p[i-1] & cx[i-1])
//              where g=a&b (generate) and p=a|b (propagate).
//
//              This is functionally equivalent to ripple_carry_add but with the
//              carry chain expressed in CLA form for synthesis optimization.
//
//-----------------------------------------------------------------------------
`default_nettype wire
module carry_look_ahead_add
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter int       D = 32              // Datapath width in bits.
)  (//--------------------------------------//---------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//---------------------------------
    input  wire [D-1:0] a,                  // Operand A
    input  wire [D-1:0] b,                  // Operand B
    input  wire         ci,                 // Carry in
    //--------------------------------------//---------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//---------------------------------
    output wire [D-1:0] c,                  // Result C
    output wire         co                  // Carry out
);

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------

    
    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    logic [D-1:0] g;    
    logic [D-1:0] p;
    logic [D-1:0] gn;
    logic [D-1:0] gn_and_p;
    logic [D-1:0] cx;
    logic [D-1:0] cx_and_gn_and_p;
    logic [D-1:0] cx_or_gn_and_p;

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    genvar i;
    generate for(i = 0; i < D; i = i + 1) begin : DATAFLOW_GENERATION
        //                       g[i]
        //               .-----.  |  .---.
        // a[i] --.------:  &  :--'--| ! |--.   .-----.
        // b[i] --|--.---:     |     '---'  `---:  &  :---- gn_and_g[i]
        //        |  |   '-----'            .---:     |
        //        |  |   .-----.            |   '-----'
        //        |  `---:  |  :--.---------'
        //        `------:     |  |
        //               '-----'  |
        //                       p[i]
        assign g[i]        = a[i] & b[i];
        assign p[i]        = a[i] | b[i];
        assign gn[i]       = ~g[i];
        assign gn_and_p[i] = gn[i] & p[i];

        //---------------------------------------------------------------------
        // Carry Chain
        // c[i] = g[i-1] | (cx[i-1] · p[i-1])
        //               .-----.
        // cx[i-1] ------:  &  :-----.
        // p[i-1]  ------:     |     |    .-----.
        //               '-----'     `----:  |  :------ x[i]
        // g[i-1]  -----------------------:     |
        //                                '-----'
        if (i == 0) begin
            assign cx[i] = ci;
        end
        else begin
            assign cx[i] = (p[i-1] & cx[i-1]) | g[i-1];
        
        end
    
        //---------------------------------------------------------------------
        //
        //                      .-----.  .---.
        // gn_and_gp[i] ---.---:  &  :--| ! |--.    .-----.
        // x[i] --------.--|---:     |  '---'  `----:  &  :---- c[i]
        //               |  |   '-----'         .---:     |
        //               |  |   .-----.         |   '-----'
        //               |   `--:  |  :---------'
        //                `-----:     |     
        //                      '-----'     
        //                          
        assign cx_and_gn_and_p[i] = cx[i] & gn_and_p[i];
        assign cx_or_gn_and_p[i]  = cx[i] | gn_and_p[i];
        assign c[i]               = ~cx_and_gn_and_p[i] & cx_or_gn_and_p[i];
    end : DATAFLOW_GENERATION
    endgenerate


    assign co    = (p[D-1] & cx[D-1]) | g[D-1];
    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------

endmodule : carry_look_ahead_add
`default_nettype wire