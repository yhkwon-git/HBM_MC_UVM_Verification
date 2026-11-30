# HBM_MC_UVM_Verification

HBM 방식(Row/Column 분리 Command Bus, Bank Group, Per-bank Refresh, RFM) 메모리 컨트롤러를 대상으로 한 SystemVerilog/UVM 검증 환경이다. DUT는 [Mini_DRAM_Controller](https://github.com/yhkwon-git/Mini_DRAM_Controller) RTL을 그대로 사용하며, 최소 UVM 환경에서 출발하여 단계별로 VIP, Functional Coverage, Coverage Closure까지 확장한다.

## 한눈에 보기

| 항목 | 내용 |
|---|---|
| DUT | `mem_ctrl_top` (Host Port + Memory Controller + DRAM Model), [dut/README.md](dut/README.md) |
| 방법론 | UVM 1.2 |
| 시뮬레이터 | Vivado Simulator (xsim) 2019.2 |
| 현재 단계 | Step 2 완료: Sequence Library, Constrained Random Test, Response Back-pressure, Seed Regression |
| Regression | 12개 구성 x 5 Seed = 60 Run, 102,320 Request, 전체 PASS (태그 `step-2` 기준) |

## 개발 로드맵

최소 구성으로 동작을 먼저 확인한 뒤, 한 단계씩 컴포넌트를 추가하는 방식으로 진행한다.

| 단계 | 내용 | 상태 |
|---|---|---|
| Step 1 | 최소 UVM 환경: Host Agent (Sequencer, Driver, Monitor), In-order Scoreboard, Smoke Test | 완료 |
| Step 2 | Sequence Library, Constrained Random Test, Back-pressure Responder, Seed Regression Script | 완료 |
| Step 3 | Functional Coverage (Covergroup Subscriber), Host Protocol SVA | 예정 |
| Step 4 | DRAM Command Bus Passive Agent, Timing/Protocol Checker를 UVM Component로 구현 | 예정 |
| Step 5 | Reactive DRAM Memory Agent (In-house VIP): DUT의 DRAM Model을 UVM Agent로 대체 | 예정 |
| Step 6 | Spec 기반 Verification Plan, Code/Functional Coverage Closure, Mutation Test | 예정 |
| Step 7 | VIP Packaging 및 재사용 (High_Speed_Link_Lite의 Controller 경계 적용) | 예정 |

## 검증 환경 구조

```
tb_top
 ├─ mem_ctrl_top (DUT)
 │    host_if ─ mem_ctrl ─ dram_model
 └─ uvm_test_top : mc_smoke_test | mc_rand_test | mc_raw_test
      └─ env : mc_env
           ├─ host : mc_host_agent (mc_host_cfg)
           │    ├─ sqr : uvm_sequencer
           │    ├─ drv : mc_host_driver   ── req_valid/addr/wdata, rsp_ready (Back-pressure) 구동
           │    └─ mon : mc_host_monitor  ── req_ap (accept), rsp_ap (response), Stall 통계
           └─ sb  : mc_scoreboard          ── Reference Memory, In-order 비교
```

- **Agent Config.** `mc_host_cfg`가 Active/Passive 모드와 Response Back-pressure (`rsp_bp_pct`: Clock당 `rsp_ready` Low 확률, `rsp_bp_max`: 최대 Low 구간)를 정의하며, Test가 `uvm_config_db`로 전달한다.
- **Driver.** Item의 `gap`만큼 Idle 후 Request를 구동하며, `req_ready`가 샘플링된 Clock Edge에서 Handshake를 완료한다. `gap = 0`인 Item이 연속되면 Idle Cycle 없이 Back-to-back으로 구동된다. `rsp_ready`는 별도 Process가 Config에 따라 Random Back-pressure로 구동한다.
- **Monitor.** `req_valid && req_ready`인 Edge에서 Request를, `rsp_valid && rsp_ready`인 Edge에서 Response를 Analysis Port로 발행한다. `req_valid && !req_ready` (DUT 측 Stall)와 `rsp_valid && !rsp_ready` (Host 측 Stall) Clock 수를 집계하여 Back-pressure가 실제로 발생했는지 Report한다.
- **Scoreboard.** Request가 Accept되는 시점에 Reference Memory를 갱신한다. DUT는 모든 Request에 대해 Request 순서대로 Response를 하나씩 반환하며, Write는 Posted로 `rdata = 0`을 반환하고, Read는 그 이전에 Accept된 마지막 Write 값(Reset 후 0)을 반환한다. Write Queue Forwarding 여부와 관계없이 이 규칙은 동일하다.

## 단계별 결과

### Step 1 최소 UVM 환경 (태그 `step-1`)

**구성.** Host Agent (Sequencer, Driver, Monitor), In-order Scoreboard, `mc_wr_rd_seq` (서로 다른 Random Address N개에 Write 후 동일 Address Read), `mc_smoke_test` (N = 32).

**결과.** Seed 1, 2, 3 모두 PASS. 각 Seed에서 Request 64개 (WR 32, RD 32), Response 64개, Mismatch 0, UVM_ERROR 0.

**Scoreboard 검출 확인.** DRAM Model의 Write 경로에 `wdata ^ 1` 버그를 의도적으로 삽입하여 실행한 결과 Read 32개 중 30개에서 UVM_ERROR가 발생하였다. 나머지 2개는 Write Queue에서 Forwarding된 Read로, DRAM을 거치지 않으므로 정상 값이 반환된 것이 맞다. 확인 후 원본 RTL로 복원하였다.

### Step 2 Sequence Library 및 Seed Regression (태그 `step-2`)

**Sequence Library.** [dv/seq/mc_seq_pkg.sv](dv/seq/mc_seq_pkg.sv)

| Sequence | 내용 |
|---|---|
| `mc_wr_rd_seq` | 서로 다른 Random Address N개 Write 후 동일 Address Read (Step 1) |
| `mc_rand_seq` | Read/Write 비율, Idle Gap, 최근 Write Address 재사용 비율, Address Pattern을 Knob으로 갖는 Constrained Random Sequence |
| `mc_raw_seq` | 동일 Address Write 직후 Read (Write Queue Forwarding 경로) |

Address Pattern은 원 저장소의 Random Testbench 정의를 따른다. `seq`, `stride`, `rand`는 Host Address를 순회하므로 Bank 분포가 DUT Address Map에 의해 결정되고, `hotbank` (Bank 0에 75% 집중), `rowhit` (Bank별 고정 Row)은 DRAM 좌표 (Bank, Row, Column)로 생성한 뒤 `host_addr()`로 XOR Map의 역변환을 적용한다. `mixed`는 Request마다 다섯 Pattern 중 하나를 선택한다.

**Test.** `mc_rand_test`와 `mc_raw_test`는 기본 Back-pressure 30%이며, 모든 Knob은 Plusarg (`+PATTERN`, `+N`, `+RD_PCT`, `+GAP_MAX`, `+REUSE_PCT`, `+BP_PCT`, `+BP_MAX` 등)로 변경한다. Base Test에 100 ms Global Timeout과 Drain Timeout (5,000 Clock)을 두어 Hang을 검출한다.

**Regression.** [flow/regress.list](flow/regress.list)의 12개 구성을 Seed 1~5로 실행하였다 (1회 Compile 후 60 Run).

| 구성 | Request/Run | 평균 Req Stall (Clock) | 평균 Rsp Stall (Clock) |
|---|---|---|---|
| smoke | 64 | 149 | 0 |
| raw | 400 | 321 | 319 |
| seq / rand / stride | 2,000 | 2,564 / 5,493 / 4,735 | 1,521 / 1,505 / 1,576 |
| hotbank / rowhit / mixed | 2,000 | 15,963 / 1,670 / 5,462 | 1,596 / 1,505 / 1,524 |
| mixed RD 90% / WR 90% | 2,000 | 5,508 / 5,177 | 1,556 / 1,556 |
| mixed No Back-pressure, Gap 0 | 2,000 | 5,380 | 0 |
| mixed Back-pressure 80%, 최대 16 Clock | 2,000 | 13,556 | 13,680 |

전체 60 Run PASS, 102,320 Request, Mismatch 0. `hotbank`는 단일 Bank에 Row Conflict가 집중되어 DUT 측 Stall이 `rowhit` 대비 약 9.6배로 가장 크고, Back-pressure 80% 구성에서는 Response Buffer가 차면서 DUT 측 Stall도 함께 증가한다.

**Back-pressure 경로 검출 확인.** `mc_resp.sv`의 Response Retire 조건을 `rsp_valid && rsp_ready`에서 `rsp_valid`로 바꾼 버그를 의도적으로 삽입하였다. Back-pressure 0%에서는 500 Request 전체 PASS로 검출되지 않으며, 기본 30%에서는 Response 281/500, Mismatch 60, Drain Timeout에서 219개 누락으로 UVM_ERROR 62건이 발생하였다. Step 1 환경 (`rsp_ready` 상시 1)에서는 검출할 수 없는 버그로, Back-pressure Process 추가의 효과를 확인하였다. 확인 후 원본 RTL로 복원하였다.

## 실행 방법

Windows PowerShell, Vivado 2019.2 설치 환경 기준이다. Vivado 경로는 `-Vivado`, `XILINX_VIVADO`, `C:\Xilinx\Vivado\*` 또는 `D:\Xilinx\Vivado\*` 순서로 탐색한다.

```powershell
powershell -ExecutionPolicy Bypass -File flow\run_xsim.ps1                       # mc_smoke_test, seed 1
powershell -ExecutionPolicy Bypass -File flow\run_xsim.ps1 -Seed 2 -Verbosity UVM_HIGH
powershell -ExecutionPolicy Bypass -File flow\run_xsim.ps1 -Test mc_rand_test -PlusArgs 'PATTERN=hotbank','N=5000','BP_PCT=50'
powershell -ExecutionPolicy Bypass -File flow\regress.ps1                        # regress.list x Seed 1..5
powershell -ExecutionPolicy Bypass -File flow\regress.ps1 -Seeds 11,12
```

PASS 조건은 UVM_ERROR 0, UVM_FATAL 0, Test PASS 메시지이다. 로그는 `build\xsim\<tag>.<seed>.log`, Regression 결과는 `build\regress\summary.csv`에 저장된다. `-NoCompile`은 직전 Compile 결과를 재사용한다.

## 디렉터리 구조

```
dut/rtl/            Mini_DRAM_Controller RTL (수정 없음)
dv/host_agent/      Host Port Interface, Agent Package
dv/env/             Scoreboard, Environment
dv/seq/             Sequence Library
dv/tests/           Test
dv/tb/              tb_top
flow/               컴파일 파일 목록, 실행 스크립트, Regression List
```

## 향후 과제

- Functional Coverage가 없어 Pattern별로 Row Hit/Conflict, Refresh 중첩, Forwarding 등의 시나리오가 실제로 발생했는지 정량화되지 않는다. 현재는 Monitor의 Stall 통계로만 간접 확인한다 (Step 3).
- Host Port Protocol (Valid 유지, Payload 안정성)은 Assertion 없이 Scoreboard 비교에만 의존한다 (Step 3).
- DRAM Command Bus 측 Timing 위반은 현재 Data 비교로만 간접 검출된다 (Step 4).
