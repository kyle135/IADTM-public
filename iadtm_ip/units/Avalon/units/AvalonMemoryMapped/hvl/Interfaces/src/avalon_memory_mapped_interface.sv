

interface avalon_memory_mapped_interface ( clk, rst );
	import uvm_pkg::*;
	`include "uvm_macros.svh"
	import transactions_pkg::*;
    `include "rtl_common.vh"
    `include "sim_common.vh"

    //----------------------------------------//-----------------------------------------
    // Parameter(s)                           // Description(s)
    //----------------------------------------//-----------------------------------------
    parameter cycleDelay      = 1,            // How long do we wait after issuing a read or write request
    parameter byteEnableWidth = 4,            // Byte Enable Width (in bits)
    parameter addressWidth    = 12,           // Address Width (in bits)
    parameter dataWidth       = 32            // Data Width (in bits)
    //----------------------------------------//-----------------------------------------
    // Global Signal(s)                       // Description(s)
    //----------------------------------------//-----------------------------------------
    input wire                  clk;          // Core Logic Clock
    input wire                  rst;          // Core Logic Reset (Active-High)
    //----------------------------------------//-----------------------------------------
    // Interface Signals                      // Description(s)
    //----------------------------------------//-----------------------------------------
    logic                       waitRequest;  // A slave asserts waitrequest when unable to respond to a read or write request.
    logic                       readDataValid;// When asserted, indicates that the readdata signal contains valid data.
    logic [      dataWidth-1:0] readData;     // The readdata driven from the slave to the master in response to a read transfer.
    logic                       ready;        // Asserts high to indicate that the sink can accept data.
    logic                       read;         // Asserted to indicate a read transfer.
    logic                       write;        // Asserted to indicate a write transfer.
    logic [   addressWidth-1:0] address;      // The address signal represents a byte address.
    logic [      dataWidth-1:0] writeData;    // Data for write transfers.
    logic [byteEnableWidth-1:0] byteEnable;   // byteEnablebles one or more specific byte lanes during transfers on interfaces of width greater than 8 bits.
    logic                       burstCount;   // Used by bursting masters to indicate the number of transfers in each burst.
    logic                       debugAccess;  // When asserted, allows the Nios II processor to write on-chip memories configured as ROMs

    task automatic initInterface ( );
    begin
        read        = FALSE;
        write       = FALSE;
        writeData   ={dataWidth{1'b0}};
        address     ={addressWidth{1'b0}};
        burstCount  = 1'b0;
        byteEnable  ={byteEnableWidth{1'd0}};
        debugAccess = 1'b0;
    end
    endtask : initInterface

    task automatic read_mem;
    input bit [addressWidth-1:0] _readAddress,          // Task Parameter: Read Address
    ref   bit [   dataWidth-1:0] _readData              // Task Parameter: Read Data
    begin                                               //-------------------------------
        while ( waitRequest === 1'b1 ) begin : WAIT_PENDING_REQ
            address     ={addressWidth{1'b0}};    // Clear the address
            byteEnable  ={byteEnableWidth{1'b1}}; // Enable all bytes
            read        = FALSE;                        // Disable read access indicator
            write       = FALSE;                        // Disable write access indicator
            burstCount  = 1'b0;                         // Disable Burst Count
            writeData   ={dataWidth{1'b0}};       // Clear the write data line
            debugAccess = FALSE;                        // Disable DEBUG for NIOS
            @(posedge clk);                             // Wait a clock before starting
        end                                             //-------------------------------
        begin : ISSUE_A_SINGLE_READ_COMMAND             //-------------------------------
            address     = _readAddress;                 // Assign input address
            byteEnable  ={byteEnableWidth{1'b1}}; // byteEnableble all bytes
            read        = TRUE;                         // Enable read transaction
            write       = FALSE;                        // Disable Write access
            burstCount  = 1'b1;                         // Disable Burst Count
            writeData   ={dataWidth{1'b0}};       // Clear the write data line
            debugAccess = FALSE;                        // Disable DEBUG for NIOS
            @(posedge clk);                             // Wait a clock before starting
        end                                             //
        while ( readDataValid === 1'b0 ) begin : WAIT_DATA_VALID
            address     = _readAddress;                 // Clear the address
            byteEnable  ={byteEnableWidth{1'b1}}; // Clear the all of the byte enables
            read        = FALSE;                        // Disable read Access
            write       = FALSE;                        // Disable write Access
            burstCount  = 1'b0;                         // Disable Burst Count
            _readData   = readData;                     // Capture read data
            writeData   ={dataWidth{1'b0}};       // Clear the data on the write line
            @(posedge clk);                             // Wait a clock before starting
            debugAccess = FALSE;                        // Disable DEBUG for NIOS
        end                                             //-------------------------------
        _readData = readData;                           // Capture read data
        `DISPLAY_VARIABLE("readData", "%08x", readData);//
        repeat (cycleDelay) @(posedge clk);             //
    end                                                 //-------------------------------
    endtask : read_mem                                  //---------------------------------

    task automatic write_mem_burst;
    input bit [addressWidth-1:0] _writeAddress,         // Write Address
    input byte                   _writeData [ ],        // Write Data Array
    input bit [             4:0] _writeChannel          // Channel Index
    // Local Variables                                  //
    bit                          optVerbose;            // Debug verbosity
    int                          i;                     // Byte iterator
    int                          dataSize;              //
    begin                                               //-------------------------------
        optVerbose          = TRUE;                     //
        dataSize            = _writeData.size( );       //
        while (waitRequest === TRUE) begin : WAIT_PENDING_REQ
            address         = {addressWidth{1'b0}};     // Clear the address
            byteEnable      = {byteEnableWidth{1'b0}};  // Clear all of the byte enables
            read            = FALSE;                    // Disable Read Access
            write           = FALSE;                    // Disable Write Access
            burstCount      = 1'b0;                     // Disable Burst Count
            debugAccess     = FALSE;                    // Disable DEBUG for NIOS
            @(posedge clk);                             //
        end : WAIT_PENDING_REQ                          //-------------------------------
        begin : WRITE_HEADER                            //-------------------------------
            writeData[23: 0]= dataSize;                 //
            writeData[31:24]= {3'b000, _writeChannel};  //
            address         = _writeAddress;            // Clear the address
            byteEnable      = {byteEnableWidth{1'b1}};  // Set all of the byte enables
            read            = FALSE;                    // Disable Read Access
            write           = TRUE;                     // Enable Write Access
            burstCount      = 1'b1;                     // Enable a burst count of one.
            debugAccess     = FALSE;                    // Disable DEBUG for NIOS
            @(posedge clk);                             //-------------------------------
            `DISPLAY_VARIABLE("writeData", "%08x", writeData);
        end : WRITE_HEADER                              //-------------------------------
        for (i = 0; i < dataSize; i = i + 4) begin      // Iterate through all of the bytes
            while (waitRequest === TRUE) @(posedge clk);// Do nothing until wait is dropped.
            address         = _writeAddress + i + 4;    // ( +4 ) Because we wrote a DWORD of header data
            byteEnable      = {byteEnableWidth{1'b1}};  // Set the Byte-byteEnablebles
            read            = FALSE;                    // Disable Read Access
            write           = TRUE;                     // Enable write access
            burstCount      = 1'b1;                     //
            writeData       = {_writeData[i + 3],       //
                               _writeData[i + 2],       //
                               _writeData[i + 1],       //
                               _writeData[i + 0]};      //
            debugAccess     = FALSE;                    // Disable DEBUG for NIOS
            @ ( posedge clk );                          //
            `DISPLAY_VARIABLE ( "writeData", "%08x", writeData );
        end                                             //-------------------------------
        begin                                           //
            address         = {addressWidth{1'b0}};     // Clear the address
            byteEnable      = {byteEnableWidth{1'b0}};  // Clear the Byte-byteEnablebles
            read            = FALSE;                    // Disable Read Access
            write           = FALSE;                    // Disable Write Access
            burstCount      = 1'b0;                     // Disable Burst Count
            writeData       = {dataWidth{1'b0}};        // Clear the data on the write line
            debugAccess     = FALSE;                    // Disable DEBUG for NIOS
            @(posedge clk);                             //
        end                                             //-------------------------------
    end                                                 //-------------------------------
    endtask : write_mem_burst                           //-------------------------------

endinterface : avalon_memory_mapped_interface