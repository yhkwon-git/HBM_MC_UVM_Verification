// Tests.
//   mc_smoke_test : write 32 random addresses, then read each one back
//   mc_rand_test  : constrained random traffic (mc_rand_seq), knobs by plusargs
//   mc_raw_test   : write/read pairs to one address (write-queue forwarding)
//
// Plusargs read by every test (mc_base_test):
//   +BP_PCT=<0..100>  rsp_ready low chance per clock   (default: test's own)
//   +BP_MAX=<n>       longest rsp_ready low stretch     (default 4)
// Plusargs read by mc_rand_test:
//   +PATTERN=seq|rand|stride|hotbank|rowhit|mixed  +N=  +RD_PCT=  +GAP_MAX=
//   +REUSE_PCT=  +HOT_PCT=  +STRIDE=
`timescale 1ns/1ps

package mc_test_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import dram_pkg::*;
  import mc_host_agent_pkg::*;
  import mc_env_pkg::*;
  import mc_seq_pkg::*;

  // ---------------------------------------------------------------------------
  class mc_base_test extends uvm_test;
    `uvm_component_utils(mc_base_test)

    mc_env       env;
    mc_host_cfg  host_cfg;
    int unsigned bp_pct_default = 0;
    int unsigned drain_timeout  = 5000;   // clocks to wait for the last responses

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      host_cfg = mc_host_cfg::type_id::create("host_cfg");
      host_cfg.rsp_bp_pct = bp_pct_default;
      void'($value$plusargs("BP_PCT=%d", host_cfg.rsp_bp_pct));
      void'($value$plusargs("BP_MAX=%d", host_cfg.rsp_bp_max));
      if (host_cfg.rsp_bp_pct > 100 || host_cfg.rsp_bp_max == 0)
        `uvm_fatal("CFG", $sformatf("bad back-pressure knobs: BP_PCT=%0d BP_MAX=%0d",
                                    host_cfg.rsp_bp_pct, host_cfg.rsp_bp_max))
      uvm_config_db #(mc_host_cfg)::set(this, "env.host", "cfg", host_cfg);
      env = mc_env::type_id::create("env", this);
      uvm_top.set_timeout(100ms, 0);  // hang guard, far above any planned run
    endfunction

    function void end_of_elaboration_phase(uvm_phase phase);
      if (uvm_report_enabled(UVM_HIGH)) uvm_top.print_topology();
      `uvm_info("CFG", $sformatf("rsp back-pressure %0d%%, low stretch 1..%0d clocks",
                                 host_cfg.rsp_bp_pct, host_cfg.rsp_bp_max), UVM_LOW)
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

  // ---------------------------------------------------------------------------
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

  // ---------------------------------------------------------------------------
  class mc_rand_test extends mc_base_test;
    `uvm_component_utils(mc_rand_test)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      bp_pct_default = 30;
    endfunction

    task run_phase(uvm_phase phase);
      mc_rand_seq  seq;
      string       pat_s = "mixed";
      mc_pattern_e pat;
      int unsigned n = 2000, rd_pct = 50, gap_max = 2, reuse_pct = 20, hot_pct = 75, stride = 16;

      void'($value$plusargs("PATTERN=%s",   pat_s));
      void'($value$plusargs("N=%d",         n));
      void'($value$plusargs("RD_PCT=%d",    rd_pct));
      void'($value$plusargs("GAP_MAX=%d",   gap_max));
      void'($value$plusargs("REUSE_PCT=%d", reuse_pct));
      void'($value$plusargs("HOT_PCT=%d",   hot_pct));
      void'($value$plusargs("STRIDE=%d",    stride));
      if (!str2pattern(pat_s, pat))
        `uvm_fatal("CFG", $sformatf("unknown PATTERN=%s", pat_s))

      phase.raise_objection(this);
      seq = mc_rand_seq::type_id::create("seq");
      if (!seq.randomize() with {
            pattern   == pat;
            n         == local::n;
            rd_pct    == local::rd_pct;
            gap_max   == local::gap_max;
            reuse_pct == local::reuse_pct;
            hot_pct   == local::hot_pct;
            stride    == local::stride; })
        `uvm_fatal("RAND", "knobs out of range")
      seq.start(env.host.sqr);
      wait_drain();
      phase.drop_objection(this);
    endtask
  endclass

  // ---------------------------------------------------------------------------
  class mc_raw_test extends mc_base_test;
    `uvm_component_utils(mc_raw_test)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      bp_pct_default = 30;
    endfunction

    task run_phase(uvm_phase phase);
      mc_raw_seq seq;
      phase.raise_objection(this);
      seq = mc_raw_seq::type_id::create("seq");
      if (!seq.randomize() with { n == 200; })
        `uvm_fatal("RAND", "seq")
      seq.start(env.host.sqr);
      wait_drain();
      phase.drop_objection(this);
    endtask
  endclass

endpackage
