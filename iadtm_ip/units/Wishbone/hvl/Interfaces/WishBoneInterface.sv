interface WishBone_if
#(
    parameter D = 32,
    parameter A = 32,
    parameter B = D/8
)
(   
    input logic clk_i,
    input logic rst_i
)



    logic         clk_i;   // System Clock
    logic         rst_i;   // Active-High, Synchronous Reset   
    logic [D-1:0] dat_i;   // 64-bit wide input data
    logic [D-1:0] dat_o;   // 64-bit wide ouput data
    logic         tgd_i;   // Data Tag Type
    logic         tgd_o;   // Data Tag Type
    logic         ack_i    // Ackknowledge
    logic [A-1:0] addr_o;  // Output Address
    logic         cyc_o;   // Cyle Output
    logic         err_i;   // Error
    logic         lock_o;  // Lock
    logic         rty_i;   // Retry
    logic [B-1:0] sel_o;   // Byte Select
    logic         stb_o;   // Strobe
    logic         tga_o;   // Address Type Tag
    logic         tgc_o;   // Cycle Type Tag
    logic         we_o;    // Write Enable
    logic         ack_o;   // Acknowledge
    logic [A-1:0] addr_i;  // Input Address
    logic         cyc_i;   // Cycle
    logic         err_o;   // Error
    logic         lock_i;  // Lock
    logic [B-1:0] sel_i;   // Byte Seelct
    logic         rty_o;   // Retry
    logic         stb_i;   // Input Address/Data Strobe
    logic         tga_i;   // Input Address Type Tag
    logic         tci_i;   // Input Cycle Type Tag
    logic         we_i;    // Write Enable
    

endinterface : WishBone