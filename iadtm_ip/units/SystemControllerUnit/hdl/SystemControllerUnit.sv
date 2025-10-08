// Company: It's All Digital To Me
// Engineer: Kyle D. Gilsdorf
// Description:

`default_nettype none    //To avoid bugs involving implicit nets

module scu; 
    input  wire clk;              // Input System Clock    
    input  wire rstn;             // Input Reset
    output wire clk_100MHz;       //
    output wire clk_50MHz;        //
    output wire async_rst_100MHz; // Global Asynchronous Reset
    output wire async_rst_50MHz;  // Global Asynchronous Reset
     
    ///////////////////////////////////////////////////////////////////////
    // MODULE SPECIFIC PARAMETER DECLARATIONS
    ///////////////////////////////////////////////////////////////////////
    parameter integer RST_SYNC_NUM        = 100;
    parameter integer RST_DBNC            = 10;
    parameter integer RST_SYNC_NUM_LENGTH = $clog2(RST_SYNC_NUM);
    parameter         VDD                 = 1'b1;
    parameter         GROUND              = 1'b0;

    ///////////////////////////////////////////////////////////////////////////
    // SIGNALS LOCAL TO MODULE
    ///////////////////////////////////////////////////////////////////////////
    wire                           Start_Up_Rst;
    wire                           SysConCLK;
    wire                           intRst, RstDbnc, Locked;

    reg   [         RST_DBNC-1:0]  RstDbncQ, RstDbncTemp;
    reg                            intfb;
    reg                            intpllout_xs;
    reg                            async_rst_50MHz_d1, async_rst_50MHz_d2;
    reg   [                  7:0]  int_sw;
    reg   [     RST_SYNC_NUM-1:0]  RstQ;
    reg   [RST_SYNC_NUM_LENGTH:0]  RstD;
        

    // DEBOUNCE RESET
    initial begin
        RstQ[       RST_SYNC_NUM-1] = 0;
        RstQ[     RST_SYNC_NUM-2:0] = {RST_SYNC_NUM-1{1'b1}};
        RstD[RST_SYNC_NUM_LENGTH:0] = {1'b1,RST_SYNC_NUM[RST_SYNC_NUM_LENGTH-1:0]};
    end

    always @(rstn)
        RstDbncQ[0]    =    ~rstn;
    
    genvar i;
    generate
        for(i = 1; i < RST_DBNC; i = i + 1)    begin : reset_block
            always@(posedge clk) RstDbncQ[i] <= RstDbncQ[i-1];
        end : reset_block
    endgenerate
            
    always@(RstDbncQ[0]) RstDbncTemp[0]    = RstDbncQ[0];
            
    generate
        for(i = 1; i < RST_DBNC - 1; i = i + 1) begin : reset_dbnc
            always@* RstDbncTemp[i]    <=    RstDbncTemp[i-1] & RstDbncQ[i];
        end : reset_dbnc
    endgenerate
                
    assign async_rst_100MHz = ~(RstDbncTemp[RST_DBNC-2] & ~RstDbncQ[RST_DBNC-1]);

    always@(posedge clk_50MHz) begin
        async_rst_50MHz_d1 <= async_rst_100MHz;
        async_rst_50MHz_d2 <= async_rst_50MHz_d1;
    end
        
    assign async_rst_50MHz = async_rst_50MHz_d2 & ~Locked;
    
endmodule
