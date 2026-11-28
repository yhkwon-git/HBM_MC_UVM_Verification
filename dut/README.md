# DUT

`dut/rtl/`의 13개 파일은 [Mini_DRAM_Controller](https://github.com/yhkwon-git/Mini_DRAM_Controller) commit `ecf3333`의 `rtl/` 파일과 동일하다 (수정 없음, RTL 로직 기준 v4 controller).

- Top: `mem_ctrl_top` = `host_if` + `mem_ctrl` + `dram_model`
- Geometry: 4 Bank (2 Bank Group x 2), 256 Row, 16 Column, 32-bit Data, 14-bit Word Address
- Host Port: `req_valid/ready` + `req_write/addr/wdata`, `rsp_valid/ready` + `rsp_rdata/err`
- Command Bus: Row Bus (ACT/PRE/PREA/REF/REFpb) + Column Bus (RD/WR, Auto-precharge)

DUT 사양 및 Timing Parameter는 원 저장소의 `docs/spec.md`와 `rtl/dram_pkg.sv`를 따른다. 원 저장소의 RTL이 변경되면 이 디렉터리를 갱신하고 기준 commit을 함께 수정한다.
