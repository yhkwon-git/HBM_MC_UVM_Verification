// Host-port interface of the memory controller (req/rsp valid-ready).
// drv_cb drives 1 ns after the clock edge; mon_cb samples just before it.
`timescale 1ns/1ps

interface mc_host_bus_if (input logic clk);
  import dram_pkg::*;

  logic                 rst_n;

  logic                 req_valid;
  logic                 req_ready;
  logic                 req_write;
  logic [ADDR_BITS-1:0] req_addr;
  logic [DATA_BITS-1:0] req_wdata;

  logic                 rsp_valid;
  logic                 rsp_ready;
  logic [DATA_BITS-1:0] rsp_rdata;
  logic                 rsp_err;

  clocking drv_cb @(posedge clk);
    default input #1step output #1;
    output req_valid, req_write, req_addr, req_wdata, rsp_ready;
    input  req_ready, rsp_valid;
  endclocking

  clocking mon_cb @(posedge clk);
    default input #1step;
    input rst_n;
    input req_valid, req_ready, req_write, req_addr, req_wdata;
    input rsp_valid, rsp_ready, rsp_rdata, rsp_err;
  endclocking

endinterface
