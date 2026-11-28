// Host-port UVM agent: item, driver, monitor, agent.
// The driver sends one request per item and keeps rsp_ready high.
// The monitor publishes accepted requests (req_ap) and taken responses (rsp_ap).
`timescale 1ns/1ps

package mc_host_agent_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import dram_pkg::*;

  // ---------------------------------------------------------------------------
  // Transaction
  // ---------------------------------------------------------------------------
  class mc_host_item extends uvm_sequence_item;
    rand bit                 write;
    rand bit [ADDR_BITS-1:0] addr;
    rand bit [DATA_BITS-1:0] wdata;
    bit      [DATA_BITS-1:0] rdata;   // response side
    bit                      err;     // response side

    `uvm_object_utils_begin(mc_host_item)
      `uvm_field_int(write, UVM_ALL_ON)
      `uvm_field_int(addr,  UVM_ALL_ON | UVM_HEX)
      `uvm_field_int(wdata, UVM_ALL_ON | UVM_HEX)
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

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db #(virtual mc_host_bus_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "mc_host_bus_if not set")
    endfunction

    task run_phase(uvm_phase phase);
      vif.req_valid <= 1'b0;
      vif.req_write <= 1'b0;
      vif.req_addr  <= '0;
      vif.req_wdata <= '0;
      vif.rsp_ready <= 1'b0;
      wait (vif.rst_n === 1'b1);
      @(vif.drv_cb);
      vif.drv_cb.rsp_ready <= 1'b1;
      forever begin
        seq_item_port.get_next_item(req);
        drive(req);
        seq_item_port.item_done();
      end
    endtask

    // Hold the request until an edge samples req_ready high. Dropping valid
    // right after is overridden in the same time step if the next item comes
    // at once, so back-to-back requests need no idle cycle.
    task drive(mc_host_item it);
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

    task run_phase(uvm_phase phase);
      mc_host_item it;
      forever begin
        @(vif.mon_cb);
        if (vif.mon_cb.rst_n !== 1'b1) continue;
        if (vif.mon_cb.req_valid === 1'b1 && vif.mon_cb.req_ready === 1'b1) begin
          it = mc_host_item::type_id::create("req");
          it.write = vif.mon_cb.req_write;
          it.addr  = vif.mon_cb.req_addr;
          it.wdata = vif.mon_cb.req_wdata;
          req_ap.write(it);
        end
        if (vif.mon_cb.rsp_valid === 1'b1 && vif.mon_cb.rsp_ready === 1'b1) begin
          it = mc_host_item::type_id::create("rsp");
          it.rdata = vif.mon_cb.rsp_rdata;
          it.err   = vif.mon_cb.rsp_err;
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

    mc_host_sequencer sqr;
    mc_host_driver    drv;
    mc_host_monitor   mon;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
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
