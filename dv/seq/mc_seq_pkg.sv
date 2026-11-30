// Sequence library for the host port.
//
//   mc_wr_rd_seq   N writes to distinct random addresses, then a read of each
//   mc_rand_seq    constrained random traffic: read/write mix, idle gaps,
//                  address reuse and one of six address patterns
//   mc_raw_seq     write then read of the same address back to back
//                  (read-after-write forwarding from the write queue)
//
// Address patterns follow the Mini_DRAM_Controller random testbench:
//   seq, stride and rand walk host addresses, so the DUT's address map decides
//   the banks; hotbank and rowhit are built in DRAM coordinates (bank, row,
//   col) through host_addr() and mean the same thing under any map.
`timescale 1ns/1ps

package mc_seq_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import dram_pkg::*;
  import mc_host_agent_pkg::*;

  typedef enum int { PAT_SEQ, PAT_RAND, PAT_STRIDE, PAT_HOTBANK, PAT_ROWHIT, PAT_MIXED } mc_pattern_e;

  function automatic bit str2pattern(string s, output mc_pattern_e p);
    case (s)
      "seq":     p = PAT_SEQ;
      "rand":    p = PAT_RAND;
      "stride":  p = PAT_STRIDE;
      "hotbank": p = PAT_HOTBANK;
      "rowhit":  p = PAT_ROWHIT;
      "mixed":   p = PAT_MIXED;
      default:   return 0;
    endcase
    return 1;
  endfunction

  // Host word address of (bank, row, col) under the DUT's default map MAP_XOR:
  // [row | bank ^ row[BANK_BITS-1:0] | col].
  function automatic bit [ADDR_BITS-1:0] host_addr(bit [BANK_BITS-1:0] bank,
                                                   bit [ROW_BITS-1:0]  row,
                                                   bit [COL_BITS-1:0]  col);
    return {row, bank ^ row[BANK_BITS-1:0], col};
  endfunction

  // ---------------------------------------------------------------------------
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
  class mc_rand_seq extends uvm_sequence #(mc_host_item);
    `uvm_object_utils(mc_rand_seq)

    rand int unsigned n;           // requests
    rand int unsigned rd_pct;      // reads, %
    rand int unsigned gap_max;     // idle clocks before a request: 0..gap_max
    rand int unsigned reuse_pct;   // % of requests that reuse a recently written address
    rand int unsigned hot_pct;     // hotbank: % of requests to bank 0
    rand int unsigned stride;      // stride step in words (16 = next row of the same bank)
    rand mc_pattern_e pattern;

    constraint c_knobs {
      n         inside {[1:100000]};
      rd_pct    <= 100;
      reuse_pct <= 100;
      hot_pct   <= 100;
      gap_max   <= 16;
      stride    inside {[1:1024]};
      soft n         == 1000;
      soft rd_pct    == 50;
      soft gap_max   == 2;
      soft reuse_pct == 20;
      soft hot_pct   == 75;
      soft stride    == 16;
      soft pattern   == PAT_MIXED;
    }

    local bit [ADDR_BITS-1:0] cursor;
    local bit [ROW_BITS-1:0]  hot_row[NUM_BANKS];
    local bit [ADDR_BITS-1:0] recent[$];

    function new(string name = "mc_rand_seq");
      super.new(name);
    endfunction

    function string convert2string();
      return $sformatf("pattern=%s n=%0d rd=%0d%% gap<=%0d reuse=%0d%% hot=%0d%% stride=%0d",
                       pattern.name(), n, rd_pct, gap_max, reuse_pct, hot_pct, stride);
    endfunction

    function bit [ADDR_BITS-1:0] next_addr(mc_pattern_e p);
      bit [ADDR_BITS-1:0] a;
      bit [BANK_BITS-1:0] b;
      case (p)
        PAT_SEQ: begin
          a = cursor;
          cursor++;
        end
        PAT_STRIDE: begin
          a = cursor;
          cursor += stride;
        end
        PAT_HOTBANK: begin
          b = ($urandom_range(99) < hot_pct) ? '0 : BANK_BITS'($urandom);
          a = host_addr(b, ROW_BITS'($urandom), COL_BITS'($urandom));
        end
        PAT_ROWHIT: begin  // one fixed row per bank: hits once the rows are open
          b = BANK_BITS'($urandom);
          a = host_addr(b, hot_row[b], COL_BITS'($urandom));
        end
        default: a = ADDR_BITS'($urandom);  // PAT_RAND
      endcase
      return a;
    endfunction

    task body();
      mc_host_item        it;
      mc_pattern_e        p;
      bit                 wr;
      bit [ADDR_BITS-1:0] a;

      cursor = ADDR_BITS'($urandom);
      foreach (hot_row[b]) hot_row[b] = ROW_BITS'($urandom);
      `uvm_info("SEQ", convert2string(), UVM_LOW)

      for (int unsigned i = 0; i < n; i++) begin
        wr = ($urandom_range(99) >= rd_pct);
        p  = (pattern == PAT_MIXED) ? mc_pattern_e'($urandom_range(PAT_ROWHIT, PAT_SEQ)) : pattern;
        if (recent.size() != 0 && $urandom_range(99) < reuse_pct)
          a = recent[$urandom_range(recent.size() - 1)];
        else
          a = next_addr(p);

        it = mc_host_item::type_id::create("it");
        start_item(it);
        if (!it.randomize() with { write == wr; addr == a; gap <= local::gap_max; })
          `uvm_fatal("RAND", "rand item")
        finish_item(it);

        if (wr) begin
          recent.push_back(a);
          if (recent.size() > 16) void'(recent.pop_front());
        end
      end
    endtask
  endclass

  // ---------------------------------------------------------------------------
  class mc_raw_seq extends uvm_sequence #(mc_host_item);
    `uvm_object_utils(mc_raw_seq)

    rand int unsigned n;  // write/read pairs
    constraint c_n { soft n == 64; n inside {[1:10000]}; }

    function new(string name = "mc_raw_seq");
      super.new(name);
    endfunction

    task body();
      mc_host_item it;
      bit [ADDR_BITS-1:0] a;
      for (int unsigned i = 0; i < n; i++) begin
        it = mc_host_item::type_id::create("wr");
        start_item(it);
        if (!it.randomize() with { write == 1; }) `uvm_fatal("RAND", "raw write")
        a = it.addr;
        finish_item(it);
        it = mc_host_item::type_id::create("rd");
        start_item(it);
        if (!it.randomize() with { write == 0; addr == a; }) `uvm_fatal("RAND", "raw read")
        finish_item(it);
      end
    endtask
  endclass

endpackage
