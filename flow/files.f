# Compile order, paths relative to the repository root.
# DUT: Mini_DRAM_Controller RTL (dut/README.md)
dut/rtl/dram_pkg.sv
dut/rtl/host_if.sv
dut/rtl/dram_model.sv
dut/rtl/mc_queue.sv
dut/rtl/mc_xage.sv
dut/rtl/mc_wdrain.sv
dut/rtl/mc_bank.sv
dut/rtl/mc_chan.sv
dut/rtl/mc_refresh.sv
dut/rtl/mc_sched.sv
dut/rtl/mc_resp.sv
dut/rtl/mem_ctrl.sv
dut/rtl/mem_ctrl_top.sv
# Verification environment
dv/host_agent/mc_host_bus_if.sv
dv/host_agent/mc_host_agent_pkg.sv
dv/env/mc_env_pkg.sv
dv/seq/mc_seq_pkg.sv
dv/tests/mc_test_pkg.sv
dv/tb/tb_top.sv
