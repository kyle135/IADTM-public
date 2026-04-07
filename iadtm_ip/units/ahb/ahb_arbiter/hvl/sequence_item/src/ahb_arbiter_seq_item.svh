//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Class Name:   ahb_arbiter_seq_item
// Description:  UVM Sequence Item for ahb_arbiter verification.
//
//               Each item represents ONE arbitration scenario — the set of
//               simultaneous master requests presented to the DUT, together
//               with the slave response that the driver will model.
//
//               Fields:
//               ┌────────────────────────────────────────────────────────┐
//               │ Stimulus (driven by Driver)                            │
//               │   m_active      — bitmask of requesting masters        │
//               │   m_write       — per-master write/read direction      │
//               │   m_addr[]      — per-master address (word-aligned)    │
//               │   m_wdata[]     — per-master write data                │
//               │   m_prot[]      — per-master HPROT value               │
//               │   slave_rdata   — data the slave returns (reads)       │
//               │   slave_wait    — # of wait cycles (HREADY=0) to insert│
//               ├────────────────────────────────────────────────────────┤
//               │ Observed (captured by Monitor)                         │
//               │   s_HSEL, s_HTRANS, s_HWRITE, s_HADDR, s_HWDATA      │
//               │   m_HREADY[N], m_HRDATA[N*D]                          │
//               │   granted_master — resolved index (0..N-1 or -1=idle) │
//               └────────────────────────────────────────────────────────┘
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_SEQ_ITEM__SVH
`define __AHB_ARBITER_SEQ_ITEM__SVH

class ahb_arbiter_seq_item extends uvm_sequence_item;
    typedef ahb_arbiter_seq_item this_type_t;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter int N = 4;
    parameter int A = 32;
    parameter int D = 32;

    //=========================================================================
    // Randomizable stimulus fields
    //=========================================================================

    // Which masters are actively requesting (HSEL=1, HTRANS=NONSEQ)
    rand logic [N-1:0]   m_active;

    // Per-master transfer direction (1=write, 0=read)
    rand logic [N-1:0]   m_write;

    // Per-master addresses — stored as flat arrays for constraint readability
    rand logic [A-1:0]   m_addr  [N];
    rand logic [D-1:0]   m_wdata [N];

    // HPROT per-master (default: data / privileged / non-bufferable / non-cacheable)
    rand logic [3:0]     m_prot  [N];

    // Slave response that the driver models
    rand logic [D-1:0]   slave_rdata;
    rand int unsigned     slave_wait;   // number of extra wait cycles (HREADY=0)

    //=========================================================================
    // Observed (filled by Monitor, checked by Scoreboard)
    //=========================================================================
    logic                s_HSEL;
    logic                s_HWRITE;
    logic [  1:0]        s_HTRANS;
    logic [  2:0]        s_HSIZE;
    logic [A-1:0]        s_HADDR;
    logic [D-1:0]        s_HWDATA;
    logic [N-1:0]        m_HREADY;
    logic [N*D-1:0]      m_HRDATA;
    int                  granted_master; // -1 = idle/no grant

    //=========================================================================
    // UVM field macros
    //=========================================================================
    `uvm_object_utils_begin(ahb_arbiter_seq_item)
        `uvm_field_int    (m_active,      UVM_ALL_ON)
        `uvm_field_int    (m_write,       UVM_ALL_ON)
        `uvm_field_sarray_int(m_addr,     UVM_ALL_ON)
        `uvm_field_sarray_int(m_wdata,    UVM_ALL_ON)
        `uvm_field_sarray_int(m_prot,     UVM_ALL_ON)
        `uvm_field_int    (slave_rdata,   UVM_ALL_ON)
        `uvm_field_int    (slave_wait,    UVM_ALL_ON)
        `uvm_field_int    (s_HSEL,        UVM_ALL_ON)
        `uvm_field_int    (s_HWRITE,      UVM_ALL_ON)
        `uvm_field_int    (s_HTRANS,      UVM_ALL_ON)
        `uvm_field_int    (s_HSIZE,       UVM_ALL_ON)
        `uvm_field_int    (s_HADDR,       UVM_ALL_ON)
        `uvm_field_int    (s_HWDATA,      UVM_ALL_ON)
        `uvm_field_int    (m_HREADY,      UVM_ALL_ON)
        `uvm_field_int    (m_HRDATA,      UVM_ALL_ON)
        `uvm_field_int    (granted_master, UVM_ALL_ON)
    `uvm_object_utils_end

    //=========================================================================
    // Constraints
    //=========================================================================

    // At least one master must be active to make the item interesting
    // (relaxed by specific sequences to test idle-bus behavior)
    constraint c_at_least_one_active {
        m_active != '0;
    }

    // Word-aligned addresses (32-bit)
    constraint c_word_aligned {
        foreach (m_addr[i]) m_addr[i][1:0] == 2'b00;
    }

    // Limit wait states to a reasonable range
    constraint c_slave_wait {
        slave_wait inside {[0:7]};
    }

    // Default HPROT: data/privileged/non-bufferable/non-cacheable = 4'b0011
    constraint c_default_prot {
        foreach (m_prot[i]) m_prot[i] == 4'b0011;
    }

    //=========================================================================
    // Constructor
    //=========================================================================
    function new(string name = "ahb_arbiter_seq_item");
        super.new(name);
        granted_master = -1;
    endfunction : new

    //=========================================================================
    // do_copy
    //=========================================================================
    virtual function void do_copy(uvm_object rhs);
        ahb_arbiter_seq_item item;
        if (!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "do_copy: illegal rhs argument")
        super.do_copy(rhs);
        this.m_active      = item.m_active;
        this.m_write       = item.m_write;
        this.slave_rdata   = item.slave_rdata;
        this.slave_wait    = item.slave_wait;
        foreach (item.m_addr[i]) begin
            this.m_addr[i]  = item.m_addr[i];
            this.m_wdata[i] = item.m_wdata[i];
            this.m_prot[i]  = item.m_prot[i];
        end
        this.s_HSEL         = item.s_HSEL;
        this.s_HWRITE       = item.s_HWRITE;
        this.s_HTRANS       = item.s_HTRANS;
        this.s_HSIZE        = item.s_HSIZE;
        this.s_HADDR        = item.s_HADDR;
        this.s_HWDATA       = item.s_HWDATA;
        this.m_HREADY       = item.m_HREADY;
        this.m_HRDATA       = item.m_HRDATA;
        this.granted_master = item.granted_master;
    endfunction : do_copy

    //=========================================================================
    // do_compare
    //=========================================================================
    virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        ahb_arbiter_seq_item item;
        bit ok;
        if (!$cast(item, rhs)) return 0;
        ok = super.do_compare(rhs, comparer);
        ok &= (this.m_active    === item.m_active);
        ok &= (this.m_write     === item.m_write);
        ok &= (this.slave_rdata === item.slave_rdata);
        ok &= (this.slave_wait  === item.slave_wait);
        foreach (item.m_addr[i]) begin
            ok &= (this.m_addr[i]  === item.m_addr[i]);
            ok &= (this.m_wdata[i] === item.m_wdata[i]);
        end
        return ok;
    endfunction : do_compare

    //=========================================================================
    // convert2string
    //=========================================================================
    virtual function string convert2string();
        string s;
        s = $sformatf("[ahb_arbiter_seq_item] active=%0b grant=%0d wait=%0d\n",
                      m_active, granted_master, slave_wait);
        for (int i = 0; i < N; i++) begin
            if (m_active[i])
                s = {s, $sformatf("  M[%0d] %s addr=0x%08x wdata=0x%08x\n",
                                  i, m_write[i] ? "WR" : "RD",
                                  m_addr[i], m_wdata[i])};
        end
        s = {s, $sformatf("  SLAVE: hsel=%0b haddr=0x%08x hready_mask=%0b\n",
                           s_HSEL, s_HADDR, m_HREADY)};
        return s;
    endfunction : convert2string

endclass : ahb_arbiter_seq_item

`endif // __AHB_ARBITER_SEQ_ITEM__SVH
