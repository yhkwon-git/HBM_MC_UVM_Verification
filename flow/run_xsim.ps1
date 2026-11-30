# Compile and run one UVM test on the Vivado simulator (UVM 1.2).
#   powershell -File flow\run_xsim.ps1 [-Test mc_smoke_test] [-Seed 1] [-Verbosity UVM_LOW]
#                                      [-PlusArgs 'PATTERN=rowhit','N=500'] [-NoCompile]
#                                      [-Tag name]
# Vivado is taken from -Vivado, then XILINX_VIVADO, then the newest
# C:\Xilinx\Vivado\* or D:\Xilinx\Vivado\*. Outputs go to build\xsim.
# The log is build\xsim\<Tag or Test>.<Seed>.log.
# Pass: UVM_ERROR 0, UVM_FATAL 0 and the test's PASS line.
param(
    [string]  $Test      = 'mc_smoke_test',
    [int]     $Seed      = 1,
    [string]  $Verbosity = 'UVM_LOW',
    [string[]]$PlusArgs  = @(),
    [switch]  $NoCompile,
    [string]  $Tag       = '',
    [string]  $Vivado    = $env:XILINX_VIVADO
)

$ErrorActionPreference = 'Stop'
if (-not $Vivado) {
    $Vivado = Get-ChildItem 'C:\Xilinx\Vivado', 'D:\Xilinx\Vivado' -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name | Select-Object -Last 1 -ExpandProperty FullName
}
if (-not $Vivado) { throw 'Vivado not found: set XILINX_VIVADO or pass -Vivado' }

$bin  = Join-Path $Vivado 'bin'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$out  = Join-Path $root 'build\xsim'
New-Item -ItemType Directory -Force $out | Out-Null
if (-not $Tag) { $Tag = $Test }

$src = Get-Content (Join-Path $root 'flow\files.f') |
    Where-Object { $_ -and -not $_.StartsWith('#') } |
    ForEach-Object { Join-Path $root $_.Trim() }

Push-Location $out
try {
    if (-not $NoCompile) {
        & "$bin\xvlog.bat" -sv -L uvm @src | Out-Null
        if ($LASTEXITCODE -ne 0) { Get-Content xvlog.log | Select-String 'ERROR' | Select-Object -First 10; throw 'xvlog failed' }
        & "$bin\xelab.bat" -L uvm tb_top -s tb_top -timescale 1ns/1ps | Out-Null
        if ($LASTEXITCODE -ne 0) { Get-Content xelab.log | Select-String 'ERROR' | Select-Object -First 10; throw 'xelab failed' }
    }
    # xsim.bat splits arguments at '=', so the plusargs go through an options file.
    $opts = @('-R', "-sv_seed $Seed", "-testplusarg UVM_TESTNAME=$Test", "-testplusarg UVM_VERBOSITY=$Verbosity")
    $opts += $PlusArgs | ForEach-Object { "-testplusarg $_" }
    $argFile = "xsim_args.$Tag.$Seed.txt"
    ($opts -join ' ') | Set-Content -Encoding ascii $argFile
    $log = & "$bin\xsim.bat" tb_top -f $argFile -log "xsim.$Tag.$Seed.log"
    $log | Set-Content -Encoding utf8 "$Tag.$Seed.log"
    $log | Select-String -Pattern '\[SEQ\]|\[MON\]|\[SB\]|\[TEST\]|\[DRAIN\]|UVM_ERROR|UVM_FATAL|UVM_WARNING :' |
        ForEach-Object { $_.Line.Trim() }
    $ok = ($log | Select-String -Pattern 'UVM_ERROR :\s+0$').Count -eq 1 -and
          ($log | Select-String -Pattern 'UVM_FATAL :\s+0$').Count -eq 1 -and
          ($log | Select-String -Pattern "$Test PASS").Count -eq 1
    if ($ok) { "[RUN] $Tag seed $Seed PASS"; exit 0 } else { "[RUN] $Tag seed $Seed FAIL"; exit 1 }
}
finally {
    Pop-Location
}
