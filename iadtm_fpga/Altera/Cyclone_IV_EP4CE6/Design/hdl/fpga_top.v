


module fpga_design #(



)  (//------------------------------//-----------------------
    //                              //
    //------------------------------//---------------------
    input   wire    RESET,          // 25
    input   wire    FPGA_CLK,       // 23            
    //------------------------------//-----------------------
    // Keys Pin number
    //------------------------------//----------------------
    input   wire    KEY1,           // 88
    input   wire    KEY2,           // 89
    input   wire    KEY3,           // 90
    input   wire    KEY4,           // 91
    //------------------------------//----------------------
    // Buzzer Pin number            //
    //------------------------------//----------------------
    input   wire    beep,           // 110
    //------------------------------//----------------------
    // Dial switch Pin number       //
    //------------------------------//----------------------
    input   wire    ckey1,          // 88
    input   wire    ckey2,          // 89
    input   wire    ckey3,          // 90
    input   wire    ckey4,          // 91
    //------------------------------//----------------------
    // LED Pin number               //
    //------------------------------//----------------------
    output  wire    led1,           // 87
    output  wire    led2,           // 86
    output  wire    led3,           // 85
    output  wire    led4,           // 84
    //------------------------------//----------------------
    // UART
    //------------------------------//----------------------
    UART_TXD 114
    UART_RXD 115
    //------------------------------//---------------------- 
    // IIC
    //------------------------------//----------------------
    SCL 112
    SDA 113
    I2C_SCL 99
    I2C_SDA 98
    //------------------------------//----------------------
    // PS2 
    //------------------------------//----------------------
    PS_CLOCK 119
    PS_DATA 120
    //------------------------------//----------------------
    // Infra Red
    //------------------------------//----------------------
    IR 100
    //------------------------------//----------------------
    // VGA
    //------------------------------//----------------------
    output  wire        VGA_HSYNC   // 101
    output  wire        VGA_VSYNC   // 103
    output  wire        VGA_B,      // 104
    output  wire        VGA_G,      // 105
    output  wire        VGA_R,      // 106
    //------------------------------//--------------------------------
    // LCD 1602 12864 Pin number
    //------------------------------//--------------------------------
    output  wire        LCD1_RS,     // 141
    output  wire        LCD2_RW,     // 138
    output  wire        LCD3_E,      // 143
    output  wire        LCD4_D0,     // 142
    output  wire        LCD5_D1,     //   1
    output  wire        LCD6_D2,     // 144
    output  wire        LCD7_D3,     //   3
    output  wire        LCD8_D4,     //   2
    output  wire        LCD9_D5,     //  10
    output  wire        LCD10_D6,    //   7
    output  wire        LCD11_D7,    //  11
    //-------------------------------//---------------------------------
    // Digital tube    Pin number       //
    //-------------------------------//-----------------------------
    output  wire        DIG1,        // 133
    output  wire        DIG2,        // 135
    output  wire        DIG3,        // 136
    output  wire        DIG4,        // 137
    output  wire        SEG0,        // 128
    output  wire        SEG1,        // 121
    output  wire        SEG2,        // 125
    output  wire        SEG3,        // 129
    output  wire        SEG4,        // 132
    output  wire        SEG5,        // 126
    output  wire        SEG6,        // 124
    output  wire        SEG7,        // 127
    //-------------------------------//------------------------------------------
    // SDRAM                         //
    //-------------------------------//------------------------------------------    
    // Data Input / Output:
    // Multiplexed data input / output pin
    inout   wire        S_DQ0,       // [ 28]
    inout   wire        S_DQ1,       // [ 30]
    inout   wire        S_DQ2,       // [ 31]
    inout   wire        S_DQ3,       // [ 32]
    inout   wire        S_DQ4,       // [ 33]
    inout   wire        S_DQ5,       // [ 34]
    inout   wire        S_DQ6,       // [ 38]
    inout   wire        S_DQ7,       // [ 39]
    inout   wire        S_DQ8,       // [ 54]
    inout   wire        S_DQ9,       // [ 53]
    inout   wire        S_DQ10,      // [ 52]
    inout   wire        S_DQ11,      // [ 51]
    inout   wire        S_DQ12,      // [ 50]
    inout   wire        S_DQ13,      // [ 49]
    inout   wire        S_DQ14,      // [ 46]
    inout   wire        S_DQ15,      // [ 44]
    // Address inputs: 
    // Row Address: RA0 ~ RA11, Column Address: CA0 ~ CA7
    // Auto-precharge flag: A10
    output  wire        S_A0,        // [ 76]
    output  wire        S_A1,        // [ 77]
    output  wire        S_A2,        // [ 80]
    output  wire        S_A3,        // [ 83]
    output  wire        S_A4,        // [ 68]
    output  wire        S_A5,        // [ 67]
    output  wire        S_A6,        // [ 66]
    output  wire        S_A7,        // [ 65]
    output  wire        S_A8,        // [ 64]
    output  wire        S_A9,        // [ 60]
    output  wire        S_A10,       // [ 75]
    output  wire        S_A11,       // [ 59]
    // Bank address inputs:
    // Selects bank to be activated during RAS activity
    // Selects bank to be read/written during CAS activity
    output  wire        SD_BS0,      // [ 73]
    output  wire        SD_BS1,      // [ 74]
    // Data Input/Output mask: 
    // Controls output buffers in read mode and masks input data in write mode    
    output  wire        SD_LDQM,     // [ 42] 
    output  wire        SD_UDQM,     // [ 55]
    
    output  wire        SD CKE,      // [ 58] Clock enable: 
                            // CKE activates (HIGH) and deactivates (LOW) the CLK signal.
                            // Deactivating the clock provides PRECHARGE power-down and 
                            // SELF REFRESH operation (all banks idle), ACTIVE power-down
                            // (row active in any bank), or CLOCK SUSPEND operation 
                            // (burst/access in progress). CKE is synchronous except after
                            // the device enters powerdown and self refresh modes, where 
                            // CKE becomes asynchronous until after exiting the same mode.
                            // The input buffers, including CLK, are disabled during 
                            // power-down and self refresh modes, providing low standby 
                            // power. CKE may be tied HIGH.
    output   wire SD_CLK,   // [ 43] Clock: 
                            // CLK is driven by the system clock. All SDRAM input signals are sampled on the positive edge of CLK. CLK also increments the internal burst counter and controls the output registers.
    output   wire SD_CS,    // [ 72] Chip select: 
                            /// CS# enables (registered LOW) and disables (registered HIGH) the command decoder. All commands are masked when CS# is registered HIGH, but READ/WRITE bursts already in progress will continue and DQM will retain its DQ mask capability while CS# remains HIGH. CS# provides for external bank selection on systems with multiple banks. CS# is considered part of the command code.
    output   wire SD_RAS,   // [ 71]    output   wire SD_CAS,   // [ 70]
    output   wire SD_WE     // [ 69]
);


endmodule : fpga_top
