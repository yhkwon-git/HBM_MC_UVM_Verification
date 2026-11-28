# HBM_MC_UVM_Verification

HBM 방식(Row/Column 분리 Command Bus, Bank Group, Per-bank Refresh, RFM) 메모리 컨트롤러를 대상으로 한 SystemVerilog/UVM 검증 환경이다. DUT는 [Mini_DRAM_Controller](https://github.com/yhkwon-git/Mini_DRAM_Controller) RTL을 그대로 사용하며, 최소 UVM 환경에서 출발하여 단계별로 VIP, Functional Coverage, Coverage Closure까지 확장한다.

## 한눈에 보기

| 항목 | 내용 |
|---|---|
| DUT | `mem_ctrl_top` (Host Port + Memory Controller + DRAM Model), [dut/README.md](dut/README.md) |
| 방법론 | UVM 1.2 |
| 시뮬레이터 | Vivado Simulator (xsim) 2019.2 |
| 현재 단계 | Step 1 완료: 최소 UVM 환경 (Host Agent, Scoreboard, Smoke Test) |

## 개발 로드맵

최소 구성으로 동작을 먼저 확인한 뒤, 한 단계씩 컴포넌트를 추가하는 방식으로 진행한다.

| 단계 | 내용 | 상태 |
|---|---|---|
| Step 1 | 최소 UVM 환경: Host Agent (Sequencer, Driver, Monitor), In-order Scoreboard, Smoke Test | 완료 |
| Step 2 | Sequence Library, Constrained Random Test, Back-pressure Responder, Seed Regression Script | 예정 |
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
 └─ uvm_test_top : mc_smoke_test
      └─ env : mc_env
           ├─ host : mc_host_agent
           │    ├─ sqr : uvm_sequencer
           │    ├─ drv : mc_host_driver   ── req_valid/addr/wdata, rsp_ready 구동
           │    └─ mon : mc_host_monitor  ── req_ap (accept), rsp_ap (response)
           └─ sb  : mc_scoreboard          ── Reference Memory, In-order 비교
```

- **Driver.** Item 하나당 Request 하나를 구동하며, `req_ready`가 샘플링된 Clock Edge에서 Handshake를 완료한다. 다음 Item이 즉시 들어오면 Idle Cycle 없이 연속 구동된다. `rsp_ready`는 Step 1에서 항상 1이다.
- **Monitor.** `req_valid && req_ready`인 Edge에서 Request를, `rsp_valid && rsp_ready`인 Edge에서 Response를 Analysis Port로 발행한다.
- **Scoreboard.** Request가 Accept되는 시점에 Reference Memory를 갱신한다. DUT는 모든 Request에 대해 Request 순서대로 Response를 하나씩 반환하며, Write는 Posted로 `rdata = 0`을 반환하고, Read는 그 이전에 Accept된 마지막 Write 값(Reset 후 0)을 반환한다. Write Queue Forwarding 여부와 관계없이 이 규칙은 동일하다.

## 단계별 결과

### Step 1 최소 UVM 환경

**구성.** Host Agent (Sequencer, Driver, Monitor), In-order Scoreboard, `mc_wr_rd_seq` (서로 다른 Random Address N개에 Write 후 동일 Address Read), `mc_smoke_test` (N = 32).

**결과.** Seed 1, 2, 3 모두 PASS. 각 Seed에서 Request 64개 (WR 32, RD 32), Response 64개, Mismatch 0, UVM_ERROR 0.

**Scoreboard 검출 확인.** DRAM Model의 Write 경로에 `wdata ^ 1` 버그를 의도적으로 삽입하여 실행한 결과 Read 32개 중 30개에서 UVM_ERROR가 발생하였다. 나머지 2개는 Write Queue에서 Forwarding된 Read로, DRAM을 거치지 않으므로 정상 값이 반환된 것이 맞다. 확인 후 원본 RTL로 복원하였다.

## 실행 방법

Windows PowerShell, Vivado 2019.2 설치 환경 기준이다. Vivado 경로는 `-Vivado`, `XILINX_VIVADO`, `C:\Xilinx\Vivado\*` 또는 `D:\Xilinx\Vivado\*` 순서로 탐색한다.

```powershell
powershell -ExecutionPolicy Bypass -File flow\run_xsim.ps1                       # mc_smoke_test, seed 1
powershell -ExecutionPolicy Bypass -File flow\run_xsim.ps1 -Seed 2 -Verbosity UVM_HIGH
```

PASS 조건은 UVM_ERROR 0, UVM_FATAL 0, Test PASS 메시지이다. 로그는 `build\xsim\<test>.<seed>.log`에 저장된다.

## 디렉터리 구조

```
dut/rtl/            Mini_DRAM_Controller RTL (수정 없음)
dv/host_agent/      Host Port Interface, Agent Package
dv/env/             Scoreboard, Environment
dv/tests/           Sequence, Test
dv/tb/              tb_top
flow/               컴파일 파일 목록, 실행 스크립트
```

## 향후 과제

- Step 1의 `rsp_ready`는 항상 1이므로 Response Back-pressure 경로는 아직 검증 대상이 아니다 (Step 2).
- Functional Coverage가 없어 어떤 시나리오가 실행되었는지 정량화되지 않는다 (Step 3).
- DRAM Command Bus 측 Timing 위반은 현재 Data 비교로만 간접 검출된다 (Step 4).
