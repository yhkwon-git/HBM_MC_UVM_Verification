# Seed regression: compiles once, then runs every line of flow\regress.list
# for each seed. Writes build\regress\summary.csv and prints a total.
#   powershell -File flow\regress.ps1 [-Seeds 1,2,3] [-List flow\regress.list]
param(
    [int[]] $Seeds = @(1, 2, 3, 4, 5),
    [string]$List  = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$run  = Join-Path $root 'flow\run_xsim.ps1'
if (-not $List) { $List = Join-Path $root 'flow\regress.list' }
$out  = Join-Path $root 'build\regress'
New-Item -ItemType Directory -Force $out | Out-Null

$entries = Get-Content $List | Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('#') } | ForEach-Object {
    $f = $_.Trim() -split '\s+'
    [pscustomobject]@{ Tag = $f[0]; Test = $f[1]; Args = @($f | Select-Object -Skip 2) }
}

# Compile once with the first entry.
& $run -Test $entries[0].Test -Seed 0 -Tag compile -PlusArgs 'N=1' | Out-Null

$rows = @()
foreach ($e in $entries) {
    foreach ($s in $Seeds) {
        $sw  = [Diagnostics.Stopwatch]::StartNew()
        $txt = & $run -Test $e.Test -Seed $s -Tag $e.Tag -PlusArgs $e.Args -NoCompile
        $sw.Stop()
        $pass = ($LASTEXITCODE -eq 0)
        $sb   = $txt | Select-String -Pattern 'requests (\d+) .* mismatch (\d+)' | Select-Object -First 1
        $req  = if ($sb) { $sb.Matches[0].Groups[1].Value } else { '' }
        $mis  = if ($sb) { $sb.Matches[0].Groups[2].Value } else { '' }
        $t    = $txt | Select-String -Pattern '@ (\d+): uvm_test_top \[TEST\]' | Select-Object -First 1
        $ns   = if ($t) { [int64]$t.Matches[0].Groups[1].Value / 1000 } else { '' }
        $m    = $txt | Select-String -Pattern 'req stall clocks (\d+), rsp stall clocks (\d+)' | Select-Object -First 1
        $rqs  = if ($m) { $m.Matches[0].Groups[1].Value } else { '' }
        $rss  = if ($m) { $m.Matches[0].Groups[2].Value } else { '' }
        $rows += [pscustomobject]@{
            tag = $e.Tag; test = $e.Test; args = ($e.Args -join ' '); seed = $s
            result = $(if ($pass) { 'PASS' } else { 'FAIL' }); requests = $req; mismatches = $mis
            req_stall = $rqs; rsp_stall = $rss
            sim_ns = $ns; wall_s = [math]::Round($sw.Elapsed.TotalSeconds, 1)
        }
        '{0,-12} seed {1,-3} {2}  requests {3,-5} req stall {4,-6} rsp stall {5}' -f $e.Tag, $s, $rows[-1].result, $req, $rqs, $rss
    }
}

$rows | Export-Csv -NoTypeInformation -Encoding utf8 (Join-Path $out 'summary.csv')
$fail = @($rows | Where-Object { $_.result -ne 'PASS' }).Count
$reqs = ($rows | Where-Object { $_.requests } | Measure-Object -Property requests -Sum).Sum
"[REGRESS] runs $($rows.Count), pass $($rows.Count - $fail), fail $fail, requests $reqs"
if ($fail -ne 0) { exit 1 }
