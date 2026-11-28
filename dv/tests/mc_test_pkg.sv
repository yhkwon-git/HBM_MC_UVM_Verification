// Sequences and tests.
//   mc_smoke_test : write N random addresses, then read each one back.
`timescale 1ns/1ps

package mc_test_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import dram_pkg::*;
  import mc_host_agent_pkg::*;
  import mc_env_pkg::*;

  // ---------------------------------------------------------------------------
  // Sequences
  // ---------------------------------------------------------------------------
  // N writes to distinct random addresses, then a read of each.
  class mc_wr_rd_seq extends uvm_sequence #(mc_host_item);
    `uvm_object_utils(mc_wr_rd_seq)

    rand int unsigned n;
    constraint c_n { n inside {[1:64]}; }

    function new(string name = "mc_wr_rd_seq");
      super.new(name);
    endfunction

    task body();
      bit [ADDR_BITS-1:0] addrs[$];
      mc_host_item it;
      for (int i = 0; i < n; i++) begin
        it = mc_host_item::type_id::create("it");
        start_item(it);
        if (!it.randomize() with { write == 1; !(addr inside {addrs}); })
          `uvm_fatal("RAND", "write item")
        addrs.push_back(it.addr);
        finish_item(it);
      end
      foreach (addrs[i]) begin
        it = mc_host_item::type_id::create("it");
        start_item(it);
        if (!it.randomize() with { write == 0; addr == addrs[i]; })
          `uvm_fatal("RAND", "read item")
        finish_item(it);
      end
    endtask
  endclass

  // ---------------------------------------------------------------------------
  // Tests
  // ---------------------------------------------------------------------------
  class mc_base_test extends uvm_test;
    `uvm_component_utils(mc_base_test)

    mc_env env;
    int unsigned drain_timeout = 2000;  // clocks to wait for the last responses

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      env = mc_env::type_id::create("env", this);
    endfunction

    function void end_of_elaboration_phase(uvm_phase phase);
      uvm_top.print_topology();
    endfunction

    // Wait until every accepted request has its response.
    task wait_drain();
      virtual mc_host_bus_if vif = env.host.drv.vif;
      int unsigned t = 0;
      while (env.sb.outstanding() != 0 && t < drain_timeout) begin
        @(posedge vif.clk);
        t++;
      end
      if (env.sb.outstanding() != 0)
        `uvm_error("DRAIN", $sformatf("%0d responses missing after %0d clocks",
                                      env.sb.outstanding(), drain_timeout))
      repeat (5) @(posedge vif.clk);
    endtask

    function void report_phase(uvm_phase phase);
      uvm_report_server rs = uvm_report_server::get_server();
      if (rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL) == 0)
        `uvm_info("TEST", $sformatf("%s PASS", get_type_name()), UVM_NONE)
      else
        `uvm_info("TEST", $sformatf("%s FAIL", get_type_name()), UVM_NONE)
    endfunction
  endclass

  class mc_smoke_test extends mc_base_test;
    `uvm_component_utils(mc_smoke_test)

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
      mc_wr_rd_seq seq;
      phase.raise_objection(this);
      seq = mc_wr_rd_seq::type_id::create("seq");
      if (!seq.randomize() with { n == 32; })
        `uvm_fatal("RAND", "seq")
      seq.start(env.host.sqr);
      wait_drain();
      phase.drop_objection(this);
    endtask
  endclass

endpackage
