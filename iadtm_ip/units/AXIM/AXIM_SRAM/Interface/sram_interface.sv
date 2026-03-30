interface sram_interface
#(
    parameter ADDR_WIDTH = 19,
    paeameter DATA_WIDTH = 16,


)

    logic [ADDR_WIDTH-1:0] address; // SRAM Address Lines
    logic [DATA_WIDTH-1:0] data;    // SRAM Data Lines
    logic                  ce_n;    // Chip Enables
    logic                  oe_n;    // Output Enable
    logic                  we_n;    // Write Enable




endinterface : sram_interface