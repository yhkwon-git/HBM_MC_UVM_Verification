// Environment: host agent + in-order scoreboard with a reference memory.
//
// Reference model (docs/spec of the DUT): every request gets one response, in
// request order. A write answers with rdata 0 (posted). A read returns the
// last write to that address accepted before it; memory is 0 after reset.
`timescale 1ns/1ps

package mc_env_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import dram_pkg::*;
  import mc_host_agent_pkg::*;

  `uvm_analysis_imp_decl(_req)
  `uvm_analysis_imp_decl(_rsp)

  class mc_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(mc_scoreboard)

    uvm_analysis_imp_req #(mc_host_item, mc_scoreboard) req_imp;
    uvm_analysis_imp_rsp #(mc_host_item, mc_scoreboard) rsp_imp;

    bit [DATA_BITS-1:0] ref_mem [bit [ADDR_BITS-1:0]];
    mc_host_item        pending[$];   // accepted, waiting for its response

    int unsigned n_req, n_rsp, n_rd, n_wr, n_match, n_mismatch;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      req_imp = new("req_imp", this);
      rsp_imp = new("rsp_imp", this);
    endfunction

    // Model the request when it is accepted: a read sees every earlier write.
    function void write_req(mc_host_item t);
      mc_host_item e;
      e = mc_host_item::type_id::create("exp");
      e.copy(t);
      if (t.write) begin
        ref_mem[t.addr] = t.wdata;
        e.rdata = '0;
        n_wr++;
      end else begin
        e.rdata = ref_mem.exists(t.addr) ? ref_mem[t.addr] : '0;
        n_rd++;
      end
      pending.push_back(e);
      n_req++;
    endfunction

    function void write_rsp(mc_host_item t);
      mc_host_item e;
      n_rsp++;
      if (pending.size() == 0) begin
        `uvm_error("SB", $sformatf("response with no request pending: rdata=0x%08h", t.rdata))
        n_mismatch++;
        return;
      end
      e = pending.pop_front();
      if (t.err || t.rdata !== e.rdata) begin
        `uvm_error("SB", $sformatf("%s: got rdata=0x%08h err=%0b, expected rdata=0x%08h err=0",
                                   e.convert2string(), t.rdata, t.err, e.rdata))
        n_mismatch++;
      end else begin
        n_match++;
        `uvm_info("SB", $sformatf("%s -> rdata=0x%08h OK", e.convert2string(), t.rdata), UVM_HIGH)
      end
    endfunction

    function int unsigned outstanding();
      return pending.size();
    endfunction

    function void check_phase(uvm_phase phase);
      if (pending.size() != 0)
        `uvm_error("SB", $sformatf("%0d requests never answered", pending.size()))
      if (n_req == 0)
        `uvm_error("SB", "no requests seen")
    endfunction

    function void report_phase(uvm_phase phase);
      `uvm_info("SB", $sformatf("requests %0d (WR %0d, RD %0d), responses %0d, match %0d, mismatch %0d",
                                n_req, n_wr, n_rd, n_rsp, n_match, n_mismatch), UVM_NONE)
    endfunction
  endclass

  class mc_env extends uvm_env;
    `uvm_component_utils(mc_env)

    mc_host_agent host;
    mc_scoreboard sb;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      host = mc_host_agent::type_id::create("host", this);
      sb   = mc_scoreboard::type_id::create("sb", this);
    endfunction

    function void connect_phase(uvm_phase phase);
      host.mon.req_ap.connect(sb.req_imp);
      host.mon.rsp_ap.connect(sb.rsp_imp);
    endfunction
  endclass

endpackage
