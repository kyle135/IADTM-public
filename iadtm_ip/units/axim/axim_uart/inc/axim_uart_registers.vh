// Author: Kyle D. Gilsdorf
    localparam reg [7:0] RBR = 8'h00;           // Receiver Buffer Register
    localparam reg [7:0] THR = 8'h00;           // Transmitter Holding Register
    localparam reg [7:0] IER = 8'h04;           // Interrupt Enable Register
    localparam reg [7:0] IIR = 8'h08;           // Interrupt Identification Register (read only)
    localparam reg [7:0] FCR = 8'h08;           // FIFO Control Register (write only)
    localparam reg [7:0] LCR = 8'h0C;           // Line Control Register
    localparam reg [7:0] MCR = 8'h10;           // Modem Control Register
    localparam reg [7:0] LSR = 8'h14;           // Line Status Register
    localparam reg [7:0] MSR = 8'h18;           // Modem Status Register
    localparam reg [7:0] SCR = 8'h1C;           // Scratch Pad Register
    localparam reg [7:0] DLL = 8'h20;           // Divisor LSB Latch
    localparam reg [7:0] DLH = 8'h24;           // Divisor MSB Latch
    localparam reg [7:0] REVID1 = 8'h28;        // Revision Identification Register 1
    localparam reg [7:0] REVID2 = 8'h2C;        // Revision Identification Register 2
    localparam reg [7:0] PWREMU_MGMT = 8'h30;   // Power and Emulation Management Register
    localparam reg [7:0] MDR = 8'h34;           // Mode Definition Register
