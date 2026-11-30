// Testbench top: clock, reset, DUT (mem_ctrl_top with its DRAM model), UVM start.
`timescale 1ns/1ps

module tb_top;
  import uvm_pkg::*;
  import mc_test_pkg::*;

  logic clk = 1'b0;
  always #5 clk = ~clk;  // 100 MHz

  mc_host_bus_if hif (clk);

  initial begin
    hif.rst_n = 1'b0;
    repeat (5) @(posedge clk);
    hif.rst_n <= 1'b1;
  end

  mem_ctrl_top dut (
    .clk             (clk),
    .rst_n           (hif.rst_n),
    .req_valid       (hif.req_valid),
    .req_ready       (hif.req_ready),
    .req_write       (hif.req_write),
    .req_addr        (hif.req_addr),
    .req_wdata       (hif.req_wdata),
    .rsp_valid       (hif.rsp_valid),
    .rsp_ready       (hif.rsp_ready),
    .rsp_rdata       (hif.rsp_rdata),
    .rsp_err         (hif.rsp_err),
    .dram_page_hit   (),
    .dram_access_err (),
    .dram_bank_open  ()
  );

  initial begin
    uvm_config_db #(virtual mc_host_bus_if)::set(null, "uvm_test_top.env.host.*", "vif", hif);
    run_test("mc_smoke_test");  // +UVM_TESTNAME overrides
  end

endmodule
