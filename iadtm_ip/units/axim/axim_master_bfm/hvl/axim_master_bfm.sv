// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps   // Same as axim_master_bfm_tb.sv (Questa vsim-3009 when an interface has none)
interface axi4_lite_memory_mapped_if(input axim_clk, input axim_rst);

    //--------------------------------------//-------------------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//-------------------------------------------
    // AXI Memory Mapped Parameters         //-------------------------------------------
    localparam integer AXI =  1;            // Read/Write User ID.
    localparam integer AXA = 32;            // Read/Write Address bus width in bits
    localparam integer AXL =  8;            // Read/Write Write length bus width in bits
    localparam integer AXS =  3;            // Read/Write Burst size bus width in bits
    localparam integer AXT =  2;            // Read/Write Burst type bus width in bits
    localparam integer AXP =  3;            // Read/Write Protection flags bus width in bits
    localparam integer AXC =  3;            // Read/Write Cache flags bus width in bits
    localparam integer AXD = 32;            // Read/Write Data bus width in bits
    localparam integer AXB =  4;            // Write Byte strobe bus width in bits
    localparam integer AXR =  2;            // Read/Write Response
    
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

    parameter bit   INVALID   = 1'b0;
    parameter bit   VALID     = 1'b1;
    parameter bit   NOT_READY = 1'b0;
    parameter bit   READY     = 1'b1;

    parameter bit   FALSE     = 1'b0;

    //---------------------------------------------------------------------------------------------
    // Local Nets
    //---------------------------------------------------------------------------------------------
    // AXI Write Address Phase          //---------------------------------------------------------
    logic [AXI-1:0] axim_awid;          // AXI Write User ID    
    logic           axim_awready;       // Ready for AXI Write Response
    logic           axim_awvalid;       // AXI Source address is valid
    logic [AXA-1:0] axim_awaddr;        // AXI Write Address
    logic [AXL-1:0] axim_awlen;         // AXI Write Burst Length
    logic [AXS-1:0] axim_awsize;        // AXI Write Burst Size
    logic [AXT-1:0] axim_awburst;       // AXI Write Burst Type
    logic           axim_awlock;        // AXI Lock Type
    logic [AXC-1:0] axim_awcache;       // AXI Cache Type
    logic [AXP-1:0] axim_awprot;        // AXI Protected Region
    // AXI Write Data Phase             //---------------------------------------------------------
    logic           axim_wready;        // Ready for AXI Write Data
    logic           axim_wvalid;        // AXI Write Data Valid
    logic [AXD-1:0] axim_wdata;         // AXI Write Data
    logic [AXB-1:0] axim_wstrb;         // AXI Write Data Strobe
    logic           axim_wlast;         // AXI Write Last.
    // AXI Write Response Phase         //---------------------------------------------------------
    logic           axim_bready;        // Ready for AXI Write Response
    logic           axim_bvalid;        // AXI Write Response Valid
    logic [AXR-1:0] axim_bresp;         // AXI Write Response
    // AXI Read Address Phase           //---------------------------------------------------------
    logic [AXI-1:0] axim_arid;          // AXI Read User ID
    logic           axim_arready;       // Ready for AXI Read Address
    logic           axim_arvalid;       // AXI Read Address is Valid
    logic [AXA-1:0] axim_araddr;        // AXI Read Address
    logic [AXP-1:0] axim_arprot;        // AXI Read Address Protection
    logic [AXL-1:0] axim_arlen;         // AXI Read Burst Length
    logic [AXS-1:0] axim_arsize;        // AXI Read Burst Size
    logic [AXT-1:0] axim_arburst;       // AXI Read Burst Type
    logic           axim_arlock;        // AXI Read Lock Type (AXI4: 1-bit; 0=Normal, 1=Exclusive)
    logic [AXC-1:0] axim_arcache;       // AXI Cache Type
    logic           axim_rlast;         // AXI Read Last
    // AXI Read Response/Data Phase     //---------------------------------------------------------
    logic           axim_rready;        // AXI Read Response Ready
    logic           axim_rvalid;        // AXI Read Data Valid
    logic [AXD-1:0] axim_rdata;         // AXI Read Data
    logic [AXR-1:0] axim_rresp;         // AXI Read Response
    //
    semaphore       token;
    //---------------------------------------------------------------------------------------------
    // Clocking block: the BFM tasks drive through it and sample through it. Inputs are sampled
    // just before the rising edge (#1step) and outputs change just after it (#1), so a handshake
    // means the same edge to the BFM and to the slave whatever order the simulator runs
    // same-edge processes in.
    //---------------------------------------------------------------------------------------------
    clocking cb @(posedge axim_clk);
        default input #1step output #1;
        output axim_awvalid, axim_awaddr, axim_awprot, axim_awlen, axim_awsize, axim_awburst,
               axim_awlock, axim_awcache, axim_awid;
        input  axim_awready;
        output axim_wvalid, axim_wdata, axim_wstrb, axim_wlast;
        input  axim_wready;
        output axim_bready;
        input  axim_bvalid, axim_bresp;
        output axim_arvalid, axim_araddr, axim_arprot, axim_arlen, axim_arsize, axim_arburst,
               axim_arlock, axim_arcache, axim_arid;
        input  axim_arready;
        output axim_rready;
        input  axim_rvalid, axim_rdata, axim_rresp, axim_rlast;
    endclocking : cb

    //---------------------------------------------------------------------------------------------
    // Modports
    //---------------------------------------------------------------------------------------------
    // AXI4 Master driver — drives all master-side outputs, samples slave responses
    modport driver_mp (
        clocking cb,
        input  axim_clk, axim_rst,
        // Write address channel
        output axim_awvalid, axim_awaddr, axim_awprot, axim_awlen, axim_awsize, axim_awburst,
               axim_awlock, axim_awcache, axim_awid,
        input  axim_awready,
        // Write data channel
        output axim_wvalid, axim_wdata, axim_wstrb, axim_wlast,
        input  axim_wready,
        // Write response channel
        output axim_bready,
        input  axim_bvalid, axim_bresp,
        // Read address channel
        output axim_arvalid, axim_araddr, axim_arprot, axim_arlen, axim_arsize, axim_arburst,
               axim_arlock, axim_arcache, axim_arid,
        input  axim_arready,
        // Read data/response channel
        output axim_rready,
        input  axim_rvalid, axim_rdata, axim_rresp, axim_rlast
    );
    // Passive monitor — observes all channels read-only
    modport monitor_mp (
        input  axim_clk, axim_rst,
        input  axim_awvalid, axim_awaddr, axim_awprot, axim_awlen, axim_awsize, axim_awburst,
               axim_awlock, axim_awcache, axim_awid, axim_awready,
        input  axim_wvalid,  axim_wdata,  axim_wstrb,  axim_wlast,  axim_wready,
        input  axim_bready,  axim_bvalid, axim_bresp,
        input  axim_arvalid, axim_araddr, axim_arprot, axim_arlen,  axim_arsize, axim_arburst,
               axim_arlock,  axim_arcache, axim_arid,  axim_arready,
        input  axim_rready,  axim_rvalid, axim_rdata,  axim_rresp,  axim_rlast
    );

    //---------------------------------------------------------------------------------------------
    // Assertions
    //---------------------------------------------------------------------------------------------
    // property AXI4_ERRM_AWVALID_STABLE;
    //     @(posedge axim_clk) disable iff (axim_rst) 
    //     $rose(axim_awvalid) |-> 
    //          strong(drv_mp.axim_awvalid[*1:$] intersect drv_mp.axim_awready[->1); // need the goto
    // endproperty 
    
    // property AXI4_ERRM_AWVALID_STABLE2;
    //     @(posedge axim_clk) disable iff (axim_rst) 
    //           $rose(drv_mp.axim_awvalid) |-> drv_mp.axim_awvalid s_until_with drv_mp.axim_awready;
    // endproperty 

    //-----------------------------------------------------------------------------------
    // Reporting
    //-----------------------------------------------------------------------------------
    // Every task counts one transaction as PASS or FAIL. A transaction fails when a
    // handshake waits longer than bfm_timeout_cycles, when the response differs from
    // bfm_expect_resp (worst beat for bursts), or when RLAST is missing or early on a
    // burst read. bfm_verbose = 0 logs only failures; bfm_report prints the totals.
    int unsigned    bfm_timeout_cycles = 10_000;        // clocks a handshake may wait
    bit             bfm_verbose        = 1'b1;          // 1 = log every transaction
    logic [AXR-1:0] bfm_expect_resp    = AXI_RESP_OKAY; // response a transaction must return
    int unsigned    bfm_pass_count     = 0;             // transactions that passed
    int unsigned    bfm_fail_count     = 0;             // transactions that failed
    logic [AXR-1:0] bfm_last_resp      = AXI_RESP_OKAY; // response of the last transaction

    function automatic string bfm_resp_name(input logic [AXR-1:0] r);
        case (r)
            AXI_RESP_OKAY:   return "OKAY";
            AXI_RESP_EXOKAY: return "EXOKAY";
            AXI_RESP_SLVERR: return "SLVERR";
            AXI_RESP_DECERR: return "DECERR";
            default:         return "X";
        endcase
    endfunction

    task automatic bfm_log(
        input bit             ok,
        input string          kind,
        input bit [80*8-1:0]  name,
        input logic [AXA-1:0] addr,
        input logic [AXD-1:0] data,
        input string          detail
    );
        if (ok) bfm_pass_count = bfm_pass_count + 1;
        else    bfm_fail_count = bfm_fail_count + 1;
        if (!ok || bfm_verbose)
            $display("[AXI_BFM][%s] %-11s %-24s addr=0x%08x data=0x%08x %s @%0t",
                     ok ? "PASS" : "FAIL", kind, $sformatf("%0s", name), addr, data, detail, $realtime);
    endtask : bfm_log

    task automatic bfm_report();
        $display("[AXI_BFM] %0d transactions passed, %0d failed", bfm_pass_count, bfm_fail_count);
    endtask : bfm_report

    //-----------------------------------------------------------------------------------
    // Handshake helpers. Each waits on clocking-block edges until the channel's READY (or
    // VALID for B and R) is sampled high, and returns right after that edge: hs = 1 if the
    // handshake happened on it, 0 after bfm_timeout_cycles edges. Response fields are
    // sampled on the same edge.
    //-----------------------------------------------------------------------------------
    task automatic bfm_wait_aw(output bit hs);
        int unsigned n;
        n = 0;
        do begin @(cb); n = n + 1; hs = (cb.axim_awready === 1'b1); end
        while (!hs && n < bfm_timeout_cycles);
    endtask : bfm_wait_aw

    task automatic bfm_wait_w(output bit hs);
        int unsigned n;
        n = 0;
        do begin @(cb); n = n + 1; hs = (cb.axim_wready === 1'b1); end
        while (!hs && n < bfm_timeout_cycles);
    endtask : bfm_wait_w

    task automatic bfm_wait_b(output bit hs, output logic [AXR-1:0] resp);
        int unsigned n;
        n = 0;
        do begin @(cb); n = n + 1; hs = (cb.axim_bvalid === 1'b1); resp = cb.axim_bresp; end
        while (!hs && n < bfm_timeout_cycles);
    endtask : bfm_wait_b

    task automatic bfm_wait_ar(output bit hs);
        int unsigned n;
        n = 0;
        do begin @(cb); n = n + 1; hs = (cb.axim_arready === 1'b1); end
        while (!hs && n < bfm_timeout_cycles);
    endtask : bfm_wait_ar

    task automatic bfm_wait_r(output bit hs, output logic [AXD-1:0] data,
                              output logic [AXR-1:0] resp, output logic last);
        int unsigned n;
        n = 0;
        do begin
            @(cb);  n = n + 1;
            hs = (cb.axim_rvalid === 1'b1);  data = cb.axim_rdata;  resp = cb.axim_rresp;  last = cb.axim_rlast;
        end while (!hs && n < bfm_timeout_cycles);
    endtask : bfm_wait_r

    //-----------------------------------------------------------------------------------
    // Tasks
    //-----------------------------------------------------------------------------------
    // Each transaction task aligns to a clock edge, drives through the clocking block and
    // completes every handshake through the bfm_wait_* helpers above.
    task initialize_interface;
    begin
        token = new(1);
        token.get();
        // Write Address Channel          //-------------------------------------------
        axim_awid    <= {AXI{1'b0}};        // AXI Write User ID
        axim_awaddr  <= {AXA{1'b0}};        // AXI Write Address
        axim_awlen   <= {AXL{1'b0}};        // AXI4-Lite: single beat (len=0)
        axim_awsize  <= AXI_SIZE_4BYTE;     // AXI4-Lite: 4-byte transfer
        axim_awburst <= AXI_BURST_TYPE_INCR;// AXI4-Lite: INCR burst
        axim_awlock  <= 1'b0;               // AXI Normal access
        axim_awcache <= {AXC{1'b0}};        // AXI Non-bufferable
        axim_awprot  <= {AXP{1'b0}};        // AXI Unprivileged, secure, data
        axim_awvalid <= INVALID;            // AXI Write address not yet valid
        // Write Data Channel               //-------------------------------------------
        axim_wdata   <= {AXD{1'b0}};        // AXI Write Data is null
        axim_wstrb   <= {AXB{1'b0}};        // No bytes selected yet
        axim_wlast   <= FALSE;              // Not the last beat
        axim_wvalid  <= INVALID;            // AXI Write Data not valid
        // Write Response Channel           //-------------------------------------------
        axim_bready  <= NOT_READY;          // Not ready for write response
        // Read Address Channel             //-------------------------------------------
        axim_arid    <= {AXI{1'b0}};        // AXI Read User ID
        axim_araddr  <= {AXA{1'b0}};        // AXI Read Address
        axim_arlen   <= {AXL{1'b0}};        // AXI4-Lite: single beat
        axim_arsize  <= AXI_SIZE_4BYTE;     // AXI4-Lite: 4-byte transfer
        axim_arburst <= AXI_BURST_TYPE_INCR;// AXI4-Lite: INCR burst
        axim_arlock  <= 1'b0;               // AXI Normal access
        axim_arcache <= {AXC{1'b0}};        // AXI Non-bufferable
        axim_arprot  <= {AXP{1'b0}};        // AXI Unprivileged, secure, data
        axim_arvalid <= INVALID;            // AXI Read Address not valid
        // Read Data/Response Channel       //-------------------------------------------
        axim_rready  <= NOT_READY;          // Not ready for read data
        @(posedge axim_clk);                // Wait one cycle for values to propagate
        token.put();                        // Return mutex token
    end
    endtask : initialize_interface

    // Single-beat write: address phase, then data phase, then response phase.
    task automatic axi4_lite_single_register_write;
    input logic [AXA-1:0] waddr;            // Write address
    input bit   [80*8-1:0] rname;           // Register name (for the log)
    input logic [AXD-1:0] wdata;            // Write data
    bit             hs;
    bit             ok;
    string          why;
    logic [AXD-1:0] data;
    logic [AXR-1:0] resp;
    logic           last;
    begin
        token.get();
        @(cb);
        ok  = 1'b1;
        why = "";
        bfm_last_resp = 'x;
        // Address phase                    //-----------------------------------------------------
        cb.axim_awaddr  <= waddr;
        cb.axim_awprot  <= {AXP{1'b0}};
        cb.axim_awlen   <= {AXL{1'b0}};
        cb.axim_awvalid <= VALID;
        bfm_wait_aw(hs);
        cb.axim_awvalid <= INVALID;
        if (!hs) begin ok = 1'b0; why = "AWREADY timeout"; end
        // Data phase                       //-----------------------------------------------------
        if (ok) begin
            cb.axim_wdata  <= wdata;
            cb.axim_wstrb  <= {AXB{1'b1}};     // all byte lanes
            cb.axim_wlast  <= VALID;           // single beat
            cb.axim_wvalid <= VALID;
            bfm_wait_w(hs);
            cb.axim_wvalid <= INVALID;
            cb.axim_wlast  <= FALSE;
            if (!hs) begin ok = 1'b0; why = "WREADY timeout"; end
        end
        // Response phase                   //-----------------------------------------------------
        if (ok) begin
            cb.axim_bready <= READY;
            bfm_wait_b(hs, resp);
            cb.axim_bready <= NOT_READY;
            if (!hs) begin ok = 1'b0; why = "BVALID timeout"; end
            else begin
                bfm_last_resp = resp;
                why = $sformatf("BRESP=%s", bfm_resp_name(resp));
                if (resp !== bfm_expect_resp) begin
                    ok  = 1'b0;
                    why = {why, " (expected ", bfm_resp_name(bfm_expect_resp), ")"};
                end
            end
        end
        bfm_log(ok, "REG.WRITE", rname, waddr, wdata, why);
        token.put();
    end
    endtask : axi4_lite_single_register_write

    // Single-beat read: address phase, then data/response phase.
    task automatic axi4_lite_single_register_read;
    input  logic [AXA-1:0] raddr;           // Read address
    input  bit   [80*8-1:0] rname;          // Register name (for the log)
    output logic [AXD-1:0] rdata;           // Read data
    bit             hs;
    bit             ok;
    string          why;
    logic [AXD-1:0] data;
    logic [AXR-1:0] resp;
    logic           last;
    begin
        token.get();
        @(cb);
        ok    = 1'b1;
        why   = "";
        rdata = 'x;
        bfm_last_resp = 'x;
        // Address phase                    //-----------------------------------------------------
        cb.axim_araddr  <= raddr;
        cb.axim_arprot  <= {AXP{1'b0}};
        cb.axim_arlen   <= {AXL{1'b0}};
        cb.axim_arvalid <= VALID;
        bfm_wait_ar(hs);
        cb.axim_arvalid <= INVALID;
        if (!hs) begin ok = 1'b0; why = "ARREADY timeout"; end
        // Data/response phase              //-----------------------------------------------------
        if (ok) begin
            cb.axim_rready <= READY;
            bfm_wait_r(hs, data, resp, last);
            cb.axim_rready <= NOT_READY;
            if (!hs) begin ok = 1'b0; why = "RVALID timeout"; end
            else begin
                rdata         = data;
                bfm_last_resp = resp;
                why = $sformatf("RRESP=%s", bfm_resp_name(resp));
                if (resp !== bfm_expect_resp) begin
                    ok  = 1'b0;
                    why = {why, " (expected ", bfm_resp_name(bfm_expect_resp), ")"};
                end
            end
        end
        bfm_log(ok, "REG.READ", rname, raddr, rdata, why);
        token.put();
    end
    endtask : axi4_lite_single_register_read

    // Incrementing burst read of rlen beats (1 to 255; ARLEN = rlen - 1). rdata is sized
    // to rlen here. RLAST must arrive with the last beat and not before.
    task automatic axi4_burst_read;
        input  reg [AXA-1:0] raddr;          // Read address
        input  reg [AXL-1:0] rlen;           // Number of beats
        input  reg [80*8-1:0] rname;         // Name (for the log)
        output reg [AXD-1:0] rdata[];        // Read data, one entry per beat
        int             i;
        bit             hs;
        bit             ok;
        string          why;
        logic [AXD-1:0] data;
        logic [AXR-1:0] resp;
        logic           last;
        logic [AXR-1:0] worst;
        begin
            token.get();
            @(cb);
            ok    = 1'b1;
            why   = "";
            worst = AXI_RESP_OKAY;
            bfm_last_resp = 'x;
            rdata = new[int'(rlen)];
            if (rlen == 0) begin ok = 1'b0; why = "zero-length burst"; end
            // Address phase
            if (ok) begin
                cb.axim_araddr  <= raddr;
                cb.axim_arlen   <= AXL'(rlen - 1);
                cb.axim_arburst <= AXI_BURST_TYPE_INCR;
                cb.axim_arvalid <= VALID;
                bfm_wait_ar(hs);
                cb.axim_arvalid <= INVALID;
                cb.axim_arlen   <= {AXL{1'b0}};
                if (!hs) begin ok = 1'b0; why = "ARREADY timeout"; end
            end
            // Data phase
            if (ok) begin
                cb.axim_rready <= READY;
                for (i = 0; i < rlen && ok; i = i + 1) begin
                    bfm_wait_r(hs, data, resp, last);
                    if (!hs) begin
                        ok  = 1'b0;
                        why = $sformatf("RVALID timeout at beat %0d", i);
                    end else begin
                        rdata[i] = data;
                        if (resp !== AXI_RESP_OKAY && worst === AXI_RESP_OKAY) worst = resp;
                        if (last !== (i == int'(rlen) - 1)) begin
                            ok  = 1'b0;
                            why = $sformatf("RLAST=%b at beat %0d of %0d", last, i, rlen);
                        end
                    end
                end
                cb.axim_rready <= NOT_READY;
                if (ok) begin
                    bfm_last_resp = worst;
                    why = $sformatf("%0d beats, RRESP=%s", rlen, bfm_resp_name(worst));
                    if (worst !== bfm_expect_resp) begin
                        ok  = 1'b0;
                        why = {why, " (expected ", bfm_resp_name(bfm_expect_resp), ")"};
                    end
                end
            end
            bfm_log(ok, "BURST.READ", rname, raddr, (rlen != 0) ? rdata[0] : {AXD{1'b0}}, why);
            token.put();
        end
    endtask : axi4_burst_read

    // Incrementing burst write of wlen beats (1 to 255; AWLEN = wlen - 1), WLAST on the
    // last beat. wdata must hold at least wlen entries.
    task automatic axi4_burst_write;
        input  reg [AXA-1:0] waddr;          // Write address
        input  reg [AXL-1:0] wlen;           // Number of beats
        input  reg [80*8-1:0] wname;         // Name (for the log)
        input  reg [AXD-1:0] wdata[];        // Write data, one entry per beat
        int             i;
        bit             hs;
        bit             ok;
        string          why;
        logic [AXD-1:0] data;
        logic [AXR-1:0] resp;
        logic           last;
        begin
            token.get();
            @(cb);
            ok  = 1'b1;
            why = "";
            bfm_last_resp = 'x;
            if (wlen == 0)                begin ok = 1'b0; why = "zero-length burst"; end
            else if (wdata.size() < wlen) begin ok = 1'b0; why = $sformatf("wdata holds %0d of %0d beats", wdata.size(), wlen); end
            // Address phase
            if (ok) begin
                cb.axim_awaddr  <= waddr;
                cb.axim_awlen   <= AXL'(wlen - 1);
                cb.axim_awburst <= AXI_BURST_TYPE_INCR;
                cb.axim_awvalid <= VALID;
                bfm_wait_aw(hs);
                cb.axim_awvalid <= INVALID;
                cb.axim_awlen   <= {AXL{1'b0}};
                if (!hs) begin ok = 1'b0; why = "AWREADY timeout"; end
            end
            // Data phase: back-to-back beats, WLAST on the last one
            if (ok) begin
                for (i = 0; i < wlen && ok; i = i + 1) begin
                    cb.axim_wdata  <= wdata[i];
                    cb.axim_wstrb  <= {AXB{1'b1}};
                    cb.axim_wlast  <= (i == int'(wlen) - 1);
                    cb.axim_wvalid <= VALID;
                    bfm_wait_w(hs);
                    if (!hs) begin
                        ok  = 1'b0;
                        why = $sformatf("WREADY timeout at beat %0d", i);
                    end
                end
                cb.axim_wvalid <= INVALID;
                cb.axim_wlast  <= FALSE;
            end
            // Response phase
            if (ok) begin
                cb.axim_bready <= READY;
                bfm_wait_b(hs, resp);
                cb.axim_bready <= NOT_READY;
                if (!hs) begin ok = 1'b0; why = "BVALID timeout"; end
                else begin
                    bfm_last_resp = resp;
                    why = $sformatf("%0d beats, BRESP=%s", wlen, bfm_resp_name(resp));
                    if (resp !== bfm_expect_resp) begin
                        ok  = 1'b0;
                        why = {why, " (expected ", bfm_resp_name(bfm_expect_resp), ")"};
                    end
                end
            end
            bfm_log(ok, "BURST.WRITE", wname, waddr, (ok || wdata.size() > 0) ? wdata[0] : {AXD{1'b0}}, why);
            token.put();
        end
    endtask : axi4_burst_write

endinterface : axi4_lite_memory_mapped_if
