// Host-port UVM agent: config, item, driver, monitor, agent.
// The driver sends one request per item after the item's idle gap, and drives
// rsp_ready with random back-pressure from the config.
// The monitor publishes accepted requests (req_ap) and taken responses (rsp_ap).
`timescale 1ns/1ps

package mc_host_agent_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import dram_pkg::*;

  // ---------------------------------------------------------------------------
  // Agent configuration
  // ---------------------------------------------------------------------------
  class mc_host_cfg extends uvm_object;
    uvm_active_passive_enum is_active = UVM_ACTIVE;
    int unsigned rsp_bp_pct = 0;  // chance (%) that rsp_ready goes low on a clock
    int unsigned rsp_bp_max = 4;  // longest low stretch in clocks (1..rsp_bp_max)

    `uvm_object_utils_begin(mc_host_cfg)
      `uvm_field_enum(uvm_active_passive_enum, is_active, UVM_ALL_ON)
      `uvm_field_int(rsp_bp_pct, UVM_ALL_ON | UVM_DEC)
      `uvm_field_int(rsp_bp_max, UVM_ALL_ON | UVM_DEC)
    `uvm_object_utils_end

    function new(string name = "mc_host_cfg");
      super.new(name);
    endfunction
  endclass

  // ---------------------------------------------------------------------------
  // Transaction
  // ---------------------------------------------------------------------------
  class mc_host_item extends uvm_sequence_item;
    rand bit                 write;
    rand bit [ADDR_BITS-1:0] addr;
    rand bit [DATA_BITS-1:0] wdata;
    rand int unsigned        gap;     // idle clocks before the request is driven
    bit      [DATA_BITS-1:0] rdata;   // response side
    bit                      err;     // response side

    constraint c_gap_default { soft gap == 0; }

    `uvm_object_utils_begin(mc_host_item)
      `uvm_field_int(write, UVM_ALL_ON)
      `uvm_field_int(addr,  UVM_ALL_ON | UVM_HEX)
      `uvm_field_int(wdata, UVM_ALL_ON | UVM_HEX)
      `uvm_field_int(gap,   UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
      `uvm_field_int(rdata, UVM_ALL_ON | UVM_HEX)
      `uvm_field_int(err,   UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "mc_host_item");
      super.new(name);
    endfunction

    function string convert2string();
      return write ? $sformatf("WR addr=0x%04h wdata=0x%08h", addr, wdata)
                   : $sformatf("RD addr=0x%04h", addr);
    endfunction
  endclass

  typedef uvm_sequencer #(mc_host_item) mc_host_sequencer;

  // ---------------------------------------------------------------------------
  // Driver
  // ---------------------------------------------------------------------------
  class mc_host_driver extends uvm_driver #(mc_host_item);
    `uvm_component_utils(mc_host_driver)

    virtual mc_host_bus_if vif;
    mc_host_cfg            cfg;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db #(virtual mc_host_bus_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "mc_host_bus_if not set")
      if (!uvm_config_db #(mc_host_cfg)::get(this, "", "cfg", cfg))
        cfg = mc_host_cfg::type_id::create("cfg");
    endfunction

    task run_phase(uvm_phase phase);
      vif.req_valid <= 1'b0;
      vif.req_write <= 1'b0;
      vif.req_addr  <= '0;
      vif.req_wdata <= '0;
      vif.rsp_ready <= 1'b0;
      wait (vif.rst_n === 1'b1);
      @(vif.drv_cb);
      fork
        drive_rsp_ready();
      join_none
      forever begin
        seq_item_port.get_next_item(req);
        drive(req);
        seq_item_port.item_done();
      end
    endtask

    // rsp_ready is high except for random low stretches of 1..rsp_bp_max clocks.
    task drive_rsp_ready();
      forever begin
        if (cfg.rsp_bp_pct != 0 && $urandom_range(99) < cfg.rsp_bp_pct) begin
          vif.drv_cb.rsp_ready <= 1'b0;
          repeat ($urandom_range(cfg.rsp_bp_max, 1)) @(vif.drv_cb);
        end
        vif.drv_cb.rsp_ready <= 1'b1;
        @(vif.drv_cb);
      end
    endtask

    // Idle for the item's gap, then hold the request until an edge samples
    // req_ready high. Dropping valid right after is overridden in the same
    // time step if the next item comes at once with gap 0, so back-to-back
    // requests need no idle cycle.
    task drive(mc_host_item it);
      repeat (it.gap) @(vif.drv_cb);
      vif.drv_cb.req_valid <= 1'b1;
      vif.drv_cb.req_write <= it.write;
      vif.drv_cb.req_addr  <= it.addr;
      vif.drv_cb.req_wdata <= it.write ? it.wdata : '0;
      do @(vif.drv_cb); while (vif.drv_cb.req_ready !== 1'b1);
      vif.drv_cb.req_valid <= 1'b0;
    endtask
  endclass

  // ---------------------------------------------------------------------------
  // Monitor
  // ---------------------------------------------------------------------------
  class mc_host_monitor extends uvm_monitor;
    `uvm_component_utils(mc_host_monitor)

    virtual mc_host_bus_if vif;
    uvm_analysis_port #(mc_host_item) req_ap;
    uvm_analysis_port #(mc_host_item) rsp_ap;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      req_ap = new("req_ap", this);
      rsp_ap = new("rsp_ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db #(virtual mc_host_bus_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "mc_host_bus_if not set")
    endfunction

    // Handshake statistics, in clocks
    int unsigned n_req_stall;   // req_valid && !req_ready (DUT back-pressure)
    int unsigned n_rsp_stall;   // rsp_valid && !rsp_ready (host back-pressure)
    int unsigned n_req, n_rsp;

    function void report_phase(uvm_phase phase);
      `uvm_info("MON", $sformatf("accepted %0d, responses %0d, req stall clocks %0d, rsp stall clocks %0d",
                                 n_req, n_rsp, n_req_stall, n_rsp_stall), UVM_NONE)
    endfunction

    task run_phase(uvm_phase phase);
      mc_host_item it;
      forever begin
        @(vif.mon_cb);
        if (vif.mon_cb.rst_n !== 1'b1) continue;
        if (vif.mon_cb.req_valid === 1'b1 && vif.mon_cb.req_ready !== 1'b1) n_req_stall++;
        if (vif.mon_cb.rsp_valid === 1'b1 && vif.mon_cb.rsp_ready !== 1'b1) n_rsp_stall++;
        if (vif.mon_cb.req_valid === 1'b1 && vif.mon_cb.req_ready === 1'b1) begin
          it = mc_host_item::type_id::create("req");
          it.write = vif.mon_cb.req_write;
          it.addr  = vif.mon_cb.req_addr;
          it.wdata = vif.mon_cb.req_wdata;
          n_req++;
          req_ap.write(it);
        end
        if (vif.mon_cb.rsp_valid === 1'b1 && vif.mon_cb.rsp_ready === 1'b1) begin
          it = mc_host_item::type_id::create("rsp");
          it.rdata = vif.mon_cb.rsp_rdata;
          it.err   = vif.mon_cb.rsp_err;
          n_rsp++;
          rsp_ap.write(it);
        end
      end
    endtask
  endclass

  // ---------------------------------------------------------------------------
  // Agent (active: sequencer + driver + monitor)
  // ---------------------------------------------------------------------------
  class mc_host_agent extends uvm_agent;
    `uvm_component_utils(mc_host_agent)

    mc_host_cfg       cfg;
    mc_host_sequencer sqr;
    mc_host_driver    drv;
    mc_host_monitor   mon;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db #(mc_host_cfg)::get(this, "", "cfg", cfg))
        cfg = mc_host_cfg::type_id::create("cfg");
      is_active = cfg.is_active;
      uvm_config_db #(mc_host_cfg)::set(this, "drv", "cfg", cfg);
      mon = mc_host_monitor::type_id::create("mon", this);
      if (get_is_active() == UVM_ACTIVE) begin
        sqr = mc_host_sequencer::type_id::create("sqr", this);
        drv = mc_host_driver::type_id::create("drv", this);
      end
    endfunction

    function void connect_phase(uvm_phase phase);
      if (get_is_active() == UVM_ACTIVE)
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
  endclass

endpackage
