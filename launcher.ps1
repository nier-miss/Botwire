#Requires -Version 5.1
<#
  Botwire - Inkling 2 Mini launcher.

  Step 1  which quant        too big for this card is shown and blocked, with the reason
  Step 2  context + vision   two bands (q8_0 for cache precision, q4_0 for window);
                             [v] toggles vision live so you see what 778 MiB costs
                             then it starts, waits for the API, opens the dashboard

  Unattended: every step has a flag, and -Auto takes all the recommendations.
  [t] or -Bench runs one fixed-protocol llama-bench and prints a record for the
  community table (see cards.json); a simulated -Tier will neither launch nor bench.

  VRAM numbers come from constants measured 2026-11-30 on a live RTX 5080 (20 cells,
  vram_sweep logs in the project workspace), and every fit is checked against LIVE FREE
  VRAM - the budget the card actually enforces. See README for why free, not total.
#>
[CmdletBinding()]
param(
    [switch]$Auto,
    [string]$Model = '',
    [int]$Ctx = 0,
    [ValidateSet('q8_0','q4_0')][string]$Kv = '',
    [ValidateSet('on','off')][string]$Vision = '',
    [ValidateRange(1,65535)][int]$Port = 8080,
    [switch]$NoBrowser,
    [int]$Tier = 0,
    [ValidateSet('auto','native','cuda12')][string]$Engine = 'auto',
    [ValidateSet('auto','hotwire','ista')][string]$Build = 'auto',
    [ValidateSet('ui','api')][string]$Web = 'ui',
    [switch]$NoSave,
    [switch]$Bench
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

# --- measured constants (2026-11-30 sweep, 20 cells, launcher's exact flags) ---
# A = runtime VRAM at context 0 in MiB, S = KiB per token of context, per model per KV
# type, both fitted from live launches. The fit reproduces an independent 2026-11-29
# measurement of the same config to within 23 MiB.
# Reserve: 131,072 was proven good with 594 MiB free and 163,840 proven collapsed at 212;
# 512 keeps every offered row on the good side of that line.
$Reserve     = 512
$VisionCost  = 778

$ExtrapMax   = 524288
$FloorCtx    = 32768
# q8_0 tops at 131,072: that is the measured ceiling for this family (the published model
# card: 131,072 exact at 49.1 tok/s on a 16 GB card; 163,840 collapses at 2% depth).
$Q8MaxCtx    = 131072
# above 131,072 the sweep measured a 16 GB-class card paging to host RAM (262,144 spilled
# 1,838 MiB), so longer windows are q4_0 only, and only on cards bigger than this class.
$SixteenGiB  = 16384

$EngineNative = 'b12803'
$EnginePtx    = 'b12849-cuda12'
$NativeCaps   = @('8.6','8.9','10.3','12.0','12.1')

# Identified by SIZE, never by name: a friend's download carries whatever name the
# upstream repo used, and our local ISTA files are named differently again.
# A8/A4 are the runtime VRAM at context 0; the two builds differ by ~7 MB of weights,
# which is inside the measurement noise of that constant, so they share it.
$Models = @(
    [pscustomobject]@{ Name='IQ3_S';   Build='hotwire'; File='Inkling-2-Mini-Hotwire-IQ3_S.gguf';   Bytes=11432725280; A8=10697; S8=23.51; A4=10747; S4=14.73 }
    [pscustomobject]@{ Name='IQ3_XXS'; Build='hotwire'; File='Inkling-2-Mini-Hotwire-IQ3_XXS.gguf'; Bytes=10623578912; A8=9857;  S8=24.04; A4=9893;  S4=14.93 }
    [pscustomobject]@{ Name='Q2_K_XL'; Build='hotwire'; File='Inkling-2-Mini-Hotwire-Q2_K_XL.gguf'; Bytes=9815685920;  A8=9357;  S8=21.23; A4=9272;  S4=14.40 }
    [pscustomobject]@{ Name='IQ2_S';   Build='hotwire'; File='Inkling-2-Mini-Hotwire-IQ2_S.gguf';   Bytes=9005336864;  A8=8420;  S8=23.82; A4=8292;  S4=16.26 }
    [pscustomobject]@{ Name='IQ3_S';   Build='ista';    File='ista-iq3s.gguf';   Bytes=11425259648; A8=10697; S8=23.51; A4=10747; S4=14.73 }
    [pscustomobject]@{ Name='IQ3_XXS'; Build='ista';    File='ista-iq3_xxs.gguf'; Bytes=10608205952; A8=9857;  S8=24.04; A4=9893;  S4=14.93 }
    [pscustomobject]@{ Name='Q2_K_XL'; Build='ista';    File='ista-q2kxl.gguf';   Bytes=9792516224;  A8=9357;  S8=21.23; A4=9272;  S4=14.40 }
    [pscustomobject]@{ Name='IQ2_S';   Build='ista';    File='ista-iq2_s.gguf';   Bytes=8975863424;  A8=8420;  S8=23.82; A4=8292;  S4=16.26 }
)
$MmprojBytes = 641806176
$CtxLadder = @(8192,16384,32768,65536,98304,131072,196608,262144,393216,524288)

function Fail($msg) { Write-Host ''; Write-Host "  $msg" -ForegroundColor Red; Write-Host ''; exit 1 }
function Gib($mib) { '{0:N1} GiB' -f ($mib / 1024) }

function Get-Cards {
    $order = $env:CUDA_DEVICE_ORDER
    $env:CUDA_DEVICE_ORDER = 'PCI_BUS_ID'
    try {
        if (-not (Get-Command nvidia-smi -ErrorAction SilentlyContinue)) { return @() }
        $raw = @(& nvidia-smi --query-gpu=index,memory.total,memory.free,compute_cap --format=csv,noheader,nounits 2>$null)
        if ($LASTEXITCODE -ne 0 -or $raw.Count -eq 0) { return @() }
        $names = @(& nvidia-smi --query-gpu=name --format=csv,noheader 2>$null)
        $cards = @(); $i = 0
        foreach ($line in $raw) {
            $p = ($line -split ',') | ForEach-Object { $_.Trim() }
            if ($p.Count -lt 4) { continue }
            $nm = if ($names.Count -gt $i) { $names[$i] } else { 'GPU' }
            $cards += [pscustomobject]@{
                Index=[int]$p[0]; Total=[int]$p[1]; Free=[int]$p[2]; Cap=$p[3]
                Name=$nm; Idle=([int]$p[1] - [int]$p[2])
            }
            $i++
        }
        return $cards
    } finally { $env:CUDA_DEVICE_ORDER = $order }
}

$cards = @(Get-Cards)
if ($cards.Count -eq 0) { Fail 'No NVIDIA card found (nvidia-smi returned nothing). This seat needs one.' }

$capable = @($cards | Where-Object { $NativeCaps -contains $_.Cap })
if ($capable.Count -eq $cards.Count) { $engineDir = $EngineNative; $engineWhy = 'native kernels for every card present' }
else { $engineDir = $EnginePtx; $engineWhy = 'a card has no native kernels, so PTX is used for all of them' }
if ($Engine -eq 'native') { $engineDir = $EngineNative; $engineWhy = 'forced by -Engine native' }
if ($Engine -eq 'cuda12') { $engineDir = $EnginePtx;    $engineWhy = 'forced by -Engine cuda12' }
if (-not (Test-Path (Join-Path $Root "$engineDir\llama-server.exe"))) { Fail "Engine folder '$engineDir' is missing. The release zip ships both b12803\ and b12849-cuda12\ - re-extract the whole zip without skipping folders." }

$main = @($cards | Sort-Object @{Expression={ $_.Total - $_.Idle - $Reserve }; Descending=$true })[0]
if ($Tier -gt 0) {
    Write-Host ("  SIMULATION: treating the card as {0} GB (was {1} MiB)" -f $Tier, $main.Total) -ForegroundColor Yellow
    $main.Total = $Tier * 1024
    $main.Free  = $main.Total - $main.Idle
    # Idle is total-minus-free, so it already carries this card's WDDM gap; a simulated
    # card would have its own, this is the closest honest guess.
}

# --- measured-card check, for the bench invitation only. cards.json is optional:
# --- a missing or broken file fails open, meaning the invitation shows.
$cardMeasured = $false
$cardsJsonPath = Join-Path $Root 'cards.json'
if (Test-Path $cardsJsonPath) {
    try {
        $cj = Get-Content $cardsJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($c in @($cj.cards)) {
            if ($c.name -eq $main.Name -and [int]$c.vram_mib -eq $main.Total) { $cardMeasured = $true }
        }
    } catch { }
}

# --- discovery: match the .gguf files present against the known sizes ------
$known = @()
$unknown = @()
$mmproj = ''
foreach ($f in @(Get-ChildItem -Path $Root -Filter *.gguf -File -ErrorAction SilentlyContinue)) {
    $len = $f.Length
    if ($len -eq $MmprojBytes) { $mmproj = $f.FullName; continue }
    $hit = @($Models | Where-Object { $_.Bytes -eq $len })
    if ($hit.Count -eq 1) {
        $known += [pscustomobject]@{
            Name=$hit[0].Name; Build=$hit[0].Build; A8=$hit[0].A8; S8=$hit[0].S8; A4=$hit[0].A4; S4=$hit[0].S4
            Bytes=$len; Path=$f.FullName; FileName=$f.Name
        }
    } elseif ($hit.Count -gt 1) {
        $unknown += [pscustomobject]@{ FileName=$f.Name; Bytes=$len; Why='matches more than one known quant, refusing to guess' }
    } else {
        $unknown += [pscustomobject]@{ FileName=$f.Name; Bytes=$len; Why='no known quant has this size' }
    }
}
$haveVision = ($mmproj -ne '')

$present = @($known | Sort-Object @{Expression={ if ($_.Build -eq 'hotwire') {0} else {1} }}, @{Expression={ switch ($_.Name) { 'IQ3_S' {1} 'IQ3_XXS' {2} 'Q2_K_XL' {3} default {4} } }})

if ($present.Count -eq 0) {
    Fail ("No recognisable model in this folder.`n`n" +
          "Drop one of these next to start.bat:`n`n" +
          "  Hotwire (abliterated, ours):   " + (($Models | Where-Object {$_.Build -eq 'hotwire'} | ForEach-Object { $_.File }) -join "`n                                 ") + "`n`n" +
          "  ISTA originals (not abliterated): " + (($Models | Where-Object {$_.Build -eq 'ista'} | ForEach-Object { $_.File }) -join "`n                                    ") +
          "`n`nAny file name works; they are recognised by size.")
}

function Get-Delta($m, $kv, [int]$ctx, [bool]$vision) {
    $slope = if ($kv -eq 'q8_0') { $m.S8 } else { $m.S4 }
    $base  = if ($kv -eq 'q8_0') { $m.A8 } else { $m.A4 }
    $d = $base + ($ctx * $slope / 1024.0)
    if ($vision) { $d += $VisionCost }
    return [int][math]::Round($d)
}
# The card's real budget is FREE VRAM, not total-minus-idle: on Windows the WDDM
# wall sits ~325 MiB below total (measured: used+free sums to 15,978 of 16,303), and
# free already accounts for whatever the desktop is holding.
function Get-Need($m, $kv, [int]$ctx, [bool]$vision) { return (Get-Delta $m $kv $ctx $vision) + $Reserve }
function Test-Fits($m, $kv, [int]$ctx, [bool]$vision) { return (Get-Need $m $kv $ctx $vision) -le $main.Free }
function Get-Rows($m, [bool]$vision, [string]$kv) {
    $rows = @()
    foreach ($ctx in $CtxLadder) {
        if ($ctx -gt $ExtrapMax) { continue }
        if ($kv -eq 'q8_0' -and $ctx -gt $Q8MaxCtx) { continue }
        if ($ctx -gt $Q8MaxCtx -and $main.Total -le $SixteenGiB) { continue }
        if (-not (Test-Fits $m $kv $ctx $vision)) { continue }
        $rows += [pscustomobject]@{
            Model=$m.Name; Ctx=$ctx; Kv=$kv; Vision=$vision
            Need=(Get-Need $m $kv $ctx $vision)
            Spare=($main.Free - (Get-Need $m $kv $ctx $vision))
            Extrapolated=($ctx -gt $Q8MaxCtx)
        }
    }
    return @($rows | Sort-Object @{Expression='Ctx';Descending=$true})
}

Write-Host ''
Write-Host '  Botwire  -  Inkling 2 Mini launcher' -ForegroundColor Cyan
foreach ($c in $cards) {
    Write-Host ("    card {0}: {1}   {2} MiB total, {3} MiB in use, compute {4}" -f $c.Index, $c.Name, $c.Total, $c.Idle, $c.Cap)
}
Write-Host ("    engine: {0}  ({1})" -f $engineDir, $engineWhy)
foreach ($u in $unknown) {
    Write-Host ("    ignoring {0}: {1:N0} bytes, {2}" -f $u.FileName, $u.Bytes, $u.Why) -ForegroundColor DarkYellow
}
Write-Host ''

$chosenModel = $null
$visionOn = $false
$chosen = $null
$webUi = ($Web -eq 'ui')
if ($NoBrowser) { $webUi = $false }
if ($Vision -eq 'on') {
    if ($haveVision) { $visionOn = $true }
    else { Write-Host '  Vision was requested but the mmproj file is not here; continuing text-only.' -ForegroundColor Yellow }
}
# --- bench: one real llama-bench run at the fixed reference protocol -------------
# The protocol is fixed so every submitted record is comparable: pp512, tg128, flash
# attention on, q8_0 KV cache, -ngl 99, -mg pinned to the main card, 2 repetitions.
# There is NO context choice: llama-bench derives its short context from the prompt
# size, so these numbers describe the model on this card, never a long-context window.
# Nothing from the record may identify the machine beyond the card itself.
function Invoke-CardBench($bm) {
    if ($Tier -gt 0) { Fail '-Tier simulates a card for menu testing only. Re-run without -Tier to benchmark for real.' }
    $bexe = Join-Path $Root "$engineDir\llama-bench.exe"
    if (-not (Test-Path $bexe)) { Fail "llama-bench.exe is missing from $engineDir. Re-extract the whole zip without skipping folders." }
    $env:CUDA_DEVICE_ORDER = 'PCI_BUS_ID'
    # contention check: a GPU already busy (a miner, a game, a render) makes every number
    # read low, and the submitter would never know. Warn, and stamp it into the record.
    $util = -1
    try { $util = [int]((@(& nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader -i $main.Index) | Select-Object -First 1).Trim() -replace '%','') } catch { }
    $gpuBusy = ($util -ge 10)
    Write-Host ''
    Write-Host ("  benchmarking {0} ({1}) - llama-bench, about a minute..." -f $bm.Name, $bm.Build) -ForegroundColor Cyan
    if ($gpuBusy) {
        Write-Host ("  the GPU is already {0}% busy with other work - these numbers will read low." -f $util) -ForegroundColor Yellow
        Write-Host '  close GPU-heavy apps (a miner, a game) and run [t] again for clean numbers.' -ForegroundColor Yellow
    }
    $benchArgs = @('-m', ('"' + $bm.Path + '"'), '-p','512','-n','128','-fa','on',
                   '-ctk','q8_0','-ctv','q8_0','-ngl','99','-r','2','-mg',"$($main.Index)")
    # Start-Process + file redirect: under $ErrorActionPreference=Stop, a native command's
    # stderr would throw through 2>&1, and llama-bench announces its devices on stderr.
    $tmp = Join-Path $env:TEMP ("botwire-bench-" + [guid]::NewGuid().ToString('N'))
    $out = ''
    try {
        $p = Start-Process -FilePath $bexe -ArgumentList $benchArgs -WorkingDirectory $Root -NoNewWindow -Wait -PassThru -RedirectStandardOutput "$tmp.out" -RedirectStandardError "$tmp.err"
        $out = [IO.File]::ReadAllText("$tmp.out")
        if ($p.ExitCode -ne 0) {
            Write-Host ("  llama-bench exited with code {0}." -f $p.ExitCode) -ForegroundColor Red
            Write-Host (([IO.File]::ReadAllText("$tmp.err")) -split "`n" | Select-Object -Last 8) -ForegroundColor DarkGray
            return
        }
    } finally {
        Remove-Item "$tmp.out","$tmp.err" -ErrorAction SilentlyContinue
    }
    $pp = $tg = $ppSd = $tgSd = $null
    if ($out -match 'pp512\s*\|\s*([\d.]+)\s*(?:\+/-|\+-|\u00b1)\s*([\d.]+)') { $pp = $Matches[1]; $ppSd = $Matches[2] }
    if ($out -match 'tg128\s*\|\s*([\d.]+)\s*(?:\+/-|\+-|\u00b1)\s*([\d.]+)') { $tg = $Matches[1]; $tgSd = $Matches[2] }
    if (-not $pp -or -not $tg) {
        Write-Host '  llama-bench finished but its numbers could not be read from the output.' -ForegroundColor Yellow
        Write-Host (($out -split "`n") | Select-Object -Last 6) -ForegroundColor DarkGray
        return
    }
    $drv = ''
    try { $drv = (@(& nvidia-smi --query-gpu=driver_version --format=csv,noheader -i $main.Index) | Select-Object -First 1).Trim() } catch { }
    $date = Get-Date -Format 'yyyy-MM-dd'
    Write-Host ''
    if (-not $cardMeasured) {
        Write-Host '  this card has not been measured - run [t] and paste the block it prints into a GitHub issue (public) to add it to the reference table' -ForegroundColor DarkYellow
        Write-Host ''
    }
    Write-Host '  BOTWIRE-BENCH pp512-tg128-v1' -ForegroundColor Green
    Write-Host ("  card: {0} | vram: {1} MiB | driver: {2}" -f $main.Name, $main.Total, $drv) -ForegroundColor Green
    Write-Host ("  model: {0} | build: {1} | engine: {2}" -f $bm.Name, $bm.Build, $engineDir) -ForegroundColor Green
    $busyTag = if ($gpuBusy) { " | gpu_busy: {0}%" -f $util } else { '' }
    Write-Host ("  pp512: {0} +- {1} tok/s | tg128: {2} +- {3} tok/s | reps: 2{4}" -f $pp, $ppSd, $tg, $tgSd, $busyTag) -ForegroundColor Green
    Write-Host ("  date: {0}" -f $date) -ForegroundColor Green
    Write-Host '  submit: https://github.com/nier-miss/Botwire/issues' -ForegroundColor Green
    Write-Host ''
}

# --- port check, before any VRAM reasoning: a seat already running on this card
# --- fills VRAM, and that must read as "already serving", not "does not fit"
function Get-PortState([int]$p) {
    # TCP connect first: if anything accepts, the port is held. Parsing HTTP replies
    # is only used to tell a llama.cpp server apart from whatever else is there.
    $client = New-Object System.Net.Sockets.TcpClient
    $held = $false
    try { $client.Connect('127.0.0.1', $p); $held = $true } catch { $held = $false } finally { $client.Close() }
    if (-not $held) { return 'free' }
    try {
        $props = Invoke-RestMethod -Uri "http://127.0.0.1:$p/props" -TimeoutSec 2
        if ($props.model_path) { return 'llama' }
    } catch { }
    return 'other'
}
if (-not $Bench) { switch (Get-PortState $Port) {
    'llama' {
        try {
            $props = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/props" -TimeoutSec 2
            $served = if ($props.model_path) { Split-Path -Leaf $props.model_path } else { 'unknown' }
            $servedCtx = if ($props.default_generation_settings) { $props.default_generation_settings.n_ctx } else { '?' }
            Write-Host ''
            Write-Host ("  Port {0} already serves {1} at ctx {2}. Nothing new was started." -f $Port, $served, $servedCtx) -ForegroundColor Yellow
            if ($webUi -and -not $NoBrowser) { Start-Process "http://127.0.0.1:$Port/" }
            exit 0
        } catch { Fail "Port $Port answered, but not the way llama.cpp does. Re-run with -Port <number>." }
    }
    'other' {
        # a llama-server that is still loading answers /health with 503; anything else
        # on this port is not ours to manage
        $loading = $false
        try { $null = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 2 -UseBasicParsing } catch {
            if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 503) { $loading = $true }
        }
        if ($loading) { Write-Host "  Port $Port has a llama-server still loading on it. Nothing new was started." -ForegroundColor Yellow; exit 0 }
        Fail "Port $Port is held by something that is not llama.cpp. Re-run with -Port <number>."
    }
} }

# --- bench path: a real measurement, never a launch --------------------------------
if ($Bench) {
    if ($Ctx -gt 0 -or $Kv) { Fail 'The bench protocol is fixed (pp512, tg128, flash attention, q8_0 KV). -Ctx and -Kv do not apply to -Bench.' }
    if ($Vision -ne '') { Fail '-Vision does not apply to -Bench: the protocol is vision-off.' }
    if ($Tier -gt 0) { Fail '-Tier simulates a card for menu testing only. Re-run without -Tier to benchmark for real.' }
    $bm = $null
    if ($Model) {
        $bc = @($present | Where-Object { $_.Name -eq $Model })
        if ($Build -ne 'auto') { $bc = @($bc | Where-Object { $_.Build -eq $Build }) }
        if ($bc.Count -eq 0) {
            $want = if ($Build -ne 'auto') { " from the $Build build" } else { '' }
            Fail "No $Model$want in this folder. Files are recognised by size, not by name."
        }
        $bm = $bc[0]
    } else {
        $bm = @($present | Where-Object { Test-Fits $_ 'q4_0' $FloorCtx $false })[0]
        if (-not $bm) { $bm = $present[0] }
    }
    Invoke-CardBench $bm
    exit 0
}

if ($Model) {
    $cands = @($present | Where-Object { $_.Name -eq $Model })
    if ($Build -ne 'auto') { $cands = @($cands | Where-Object { $_.Build -eq $Build }) }
    if ($cands.Count -eq 0) {
        $want = if ($Build -ne 'auto') { " from the $Build build" } else { '' }
        Fail "No $Model$want in this folder. Files are recognised by size, not by name."
    }
    $chosenModel = $cands[0]
}
# -Auto with no -Model: take the best model that can reach the floor, before any rendering
if (-not $chosenModel -and $Auto) {
    $cand = @($present | Where-Object { Test-Fits $_ 'q4_0' $FloorCtx $false })
    if ($cand.Count -eq 0) { Fail ("None of these can reach {0} tokens on this card with what is currently free." -f $FloorCtx) }
    $chosenModel = $cand[0]
}
if ($Ctx -gt 0 -and -not $Model -and -not $Auto) { Fail '-Ctx needs a -Model to apply to (or use -Auto).' }
if ($Ctx -gt 0 -and $chosenModel) {
    if ($CtxLadder -notcontains $Ctx) { Fail ("-Ctx must be one of: {0}" -f ($CtxLadder -join ', ')) }
    $kvPick = if ($Kv) { $Kv } else { 'q8_0' }
    if ($kvPick -eq 'q8_0' -and $Ctx -gt $Q8MaxCtx) { Fail "q8_0 tops at 131,072 in this menu (the measured ceiling); use -Kv q4_0 to go longer." }
    if ($Ctx -gt $Q8MaxCtx -and $main.Total -le $SixteenGiB) { Fail "Windows above 131,072 were measured paging a 16 GB card to host RAM; they are only offered on bigger cards, at q4_0." }
    $chosen = (Get-Rows $chosenModel $visionOn $kvPick) | Where-Object { $_.Ctx -eq $Ctx } | Select-Object -First 1
    if (-not $chosen) { Fail "That combination does not fit: $Model ctx=$Ctx kv=$kvPick vision=$(if($visionOn){'on'}else{'off'})" }
}

$backToStep1 = $false
while (-not $chosen) {

    # ---------------- step 1: which quant ----------------
    if (-not $chosenModel -and -not $Auto) {
        Write-Host '  Step 1 of 2 - which quant' -ForegroundColor Cyan
        Write-Host ''
        $blocked = @{}
        $rec = $null
        for ($i = 0; $i -lt $present.Count; $i++) {
            $m = $present[$i]
            if (Test-Fits $m 'q4_0' $FloorCtx $false) { if (-not $rec) { $rec = $m } }
            else { $blocked[$m.Path] = $true }
        }
        for ($i = 0; $i -lt $present.Count; $i++) {
            $m = $present[$i]
            $tag = if ($m.Build -eq 'hotwire') { 'Hotwire' } else { 'ISTA original, NOT abliterated' }
            if (-not $blocked.ContainsKey($m.Path)) {
                $star = if ($m.Path -eq $rec.Path) { '*' } else { ' ' }
                Write-Host ("  {0}[{1}] {2,-8} {3,7}  {4}" -f $star, ($i+1), $m.Name, (Gib $m.A8), $tag)
            } else {
                $why = 'cannot reach 32k tokens on this card'
                if (Test-Fits $m 'q4_0' 16384 $false) { $why = 'only a 16k window would fit here' }
                if ($main.Idle -gt 0) { $why += ("; the desktop and Windows hold {0} MiB" -f $main.Idle) }
                Write-Host ("   [{0}] {1,-8} {2,7}  {3}   unavailable: {4}" -f ($i+1), $m.Name, (Gib $m.A8), $tag, $why) -ForegroundColor DarkGray
            }
        }
        Write-Host ''
        if (-not $cardMeasured) {
            Write-Host '   this card has not been measured - run [t] and paste the block it prints into a GitHub issue (public) to add it to the reference table' -ForegroundColor DarkYellow
            Write-Host ''
        }
        Write-Host '   * = recommended.  number to pick, [t] test this card, [q] to quit' -ForegroundColor DarkGray
        Write-Host ''
        while (-not $chosenModel) {
            $a = Read-Host '  choice'
            if ($a -eq 'q') { exit 0 }
            if ($a -eq 't') {
                $bm = if ($rec) { $rec } else { $present[0] }
                Invoke-CardBench $bm
                Write-Host '  press Enter to go back to the list...' -ForegroundColor DarkGray
                [void](Read-Host)
                continue
            }
            $n = 0
            if ([string]::IsNullOrWhiteSpace($a)) { if ($rec) { $chosenModel = $rec }; break }
            if ([int]::TryParse($a, [ref]$n) -and $n -ge 1 -and $n -le $present.Count) {
                $pick = $present[$n-1]
                if ($blocked.ContainsKey($pick.Path)) { Write-Host '  That one does not fit this card. Pick another.' -ForegroundColor Yellow; continue }
                $chosenModel = $pick
                break
            }
            Write-Host '  Pick a number from the list, or q to quit.' -ForegroundColor Yellow
        }
        if (-not $chosenModel) { Fail ("None of these can reach {0} tokens on this card." -f $FloorCtx) }
    }

    # -Vision on from the flag goes through the same gate as the [v] toggle
    if ($visionOn -and -not (Test-Fits $chosenModel 'q4_0' $FloorCtx $true)) {
        $short = (Get-Need $chosenModel 'q4_0' $FloorCtx $true) - $main.Free
        Write-Host ''
        Write-Host ("  Vision will not fit with {0}: it needs {1} MiB more to keep a {2}-token window. Continuing text-only." -f $chosenModel.Name, $short, $FloorCtx) -ForegroundColor Yellow
        Write-Host ''
        $visionOn = $false
    }

    # ---------------- step 2: context + vision ----------------
    if ($Auto) {
        $autoRows = @(Get-Rows $chosenModel $visionOn 'q8_0') + @(Get-Rows $chosenModel $visionOn 'q4_0')
        if ($autoRows.Count -eq 0) { Fail 'Nothing fits this card with what is currently free.' }
        $chosen = $autoRows[0]
        break
    }
    Write-Host ''
    $buildTag = if ($chosenModel.Build -eq 'hotwire') { 'Hotwire' } else { 'ISTA original, NOT abliterated' }
    Write-Host ("  Step 2 of 2 - {0} ({1}): context, vision, interface" -f $chosenModel.Name, $buildTag) -ForegroundColor Cyan
    if ($haveVision) {
        $vlabel = if ($visionOn) { ('on    (+{0} MiB, fewer options)' -f $VisionCost) } else { 'off' }
        Write-Host ("    [v] vision: {0}" -f $vlabel) -ForegroundColor DarkCyan
    } else {
        Write-Host '    vision: unavailable, mmproj is not in this folder' -ForegroundColor DarkGray
    }
    $wlabel = if ($webUi) { 'web UI   (browser opens at the URL below)' } else { 'API only (no browser, prints the endpoint)' }
    Write-Host ("    [w] interface: {0}" -f $wlabel) -ForegroundColor DarkCyan
    Write-Host ''

    $q8 = Get-Rows $chosenModel $visionOn 'q8_0'
    $q4 = Get-Rows $chosenModel $visionOn 'q4_0'
    $index = @()
    if ($q8.Count -gt 0) {
        Write-Host '    q8_0 KV - best cache precision' -ForegroundColor DarkCyan
        foreach ($r in $q8) {
            $index += $r
            $tag = if ($r.Extrapolated) { '   extrapolated: beyond the tested range' } else { '' }
            Write-Host ("      [{0}] ctx {1,-8} needs {2,6} MiB   spare {3,5} MiB{4}" -f $index.Count, $r.Ctx, $r.Need, $r.Spare, $tag)
        }
    }
    if ($q4.Count -gt 0) {
        Write-Host '    q4_0 KV - longer window, slightly lossier cache' -ForegroundColor DarkCyan
        foreach ($r in $q4) {
            $index += $r
            $tag = if ($r.Extrapolated) { '   extrapolated: beyond the tested range' } else { '' }
            Write-Host ("      [{0}] ctx {1,-8} needs {2,6} MiB   spare {3,5} MiB{4}" -f $index.Count, $r.Ctx, $r.Need, $r.Spare, $tag)
        }
    }
    if ($index.Count -eq 0) {
        Write-Host '    Nothing fits with what is free right now. Close something holding VRAM, or [b] for a smaller quant.' -ForegroundColor Yellow
    }
    Write-Host ''
    Write-Host ("    card has {0} MiB free.  [1] is the sharpest cache at the longest window that fits." -f $main.Free) -ForegroundColor DarkGray
    Write-Host '    number to start, [v] vision, [w] interface, [b] back to quant, [q] quit' -ForegroundColor DarkGray
    Write-Host ''

    while ($true) {
        $a = Read-Host '  choice'
        if ($a -eq 'q') { exit 0 }
        if ($a -eq 'v') {
            if (-not $haveVision) { Write-Host '  No mmproj in this folder.' -ForegroundColor Yellow; break }
            if ($visionOn) { $visionOn = $false; break }
            if (Test-Fits $chosenModel 'q4_0' $FloorCtx $true) {
                $visionOn = $true
            } else {
                $short = (Get-Need $chosenModel 'q4_0' $FloorCtx $true) - $main.Free
                Write-Host ''
                Write-Host ("  Vision will not fit: it needs {0} MiB more to keep a {1}-token window." -f $short, $FloorCtx) -ForegroundColor Yellow
                Write-Host ('  [b] for a smaller quant frees about {0} MiB, or close apps holding VRAM.' -f $VisionCost) -ForegroundColor Yellow
                Write-Host ''
            }
            break
        }
        if ($a -eq 'w') { $webUi = -not $webUi; break }
        if ($a -eq 'b') { $chosenModel = $null; $backToStep1 = $true; break }
        $n = 0
        if ([string]::IsNullOrWhiteSpace($a) -and $index.Count -gt 0) { $chosen = $index[0]; break }
        if ([int]::TryParse($a, [ref]$n) -and $n -ge 1 -and $n -le $index.Count) { $chosen = $index[$n-1]; break }
        Write-Host '  Pick a number from the list, v, b or q.' -ForegroundColor Yellow
    }
    if ($backToStep1) { $backToStep1 = $false; continue }
}

$exe = Join-Path $Root "$engineDir\llama-server.exe"
$srvArgs = @(
    '-m', ('"' + $chosenModel.Path + '"'),
    '-c', "$($chosen.Ctx)",
    '-ngl', '99', '-fa', 'on',
    '-ctk', $chosen.Kv, '-ctv', $chosen.Kv,
    '-ub', '512', '--jinja', '--reasoning-effort', 'low', '--parallel', '1',
    '--host', '127.0.0.1', '--port', "$Port"
)
if ($chosen.Vision) { $srvArgs += @('--mmproj', ('"' + $mmproj + '"')) }
# single-card fit math: pin the model to the main (most free) card, do NOT split layers.
# splitting returns only with real two-card fit math; a wrong-but-working split can
# assign weight to a full display GPU.
if ($cards.Count -gt 1) {
    $srvArgs += @('--split-mode', 'none', '--main-gpu', "$($main.Index)")
}

if ($Tier -gt 0) { Fail '-Tier simulates a card for menu testing only. Re-run without -Tier to launch for real.' }

$env:CUDA_DEVICE_ORDER = 'PCI_BUS_ID'
Write-Host ''
Write-Host ("  Starting {0}  ctx {1}  {2}  vision {3}" -f $chosenModel.Name, $chosen.Ctx, $chosen.Kv, $(if ($chosen.Vision) {'on'} else {'off'})) -ForegroundColor Cyan
Write-Host ("  predicted {0} MiB of the {1} MiB free (the {2} MiB reserve is inside that), {3} MiB to spare" -f $chosen.Need, $main.Free, $Reserve, $chosen.Spare)
Write-Host ''

$proc = Start-Process -FilePath $exe -ArgumentList $srvArgs -WorkingDirectory $Root -PassThru

$start = Get-Date; $told = $false
while ($true) {
    Start-Sleep -Milliseconds 800
    if ($proc.HasExited) {
        Write-Host ''
        Write-Host ("  llama-server exited with code {0}. Read the other window for its output." -f $proc.ExitCode) -ForegroundColor Red
        Write-Host '  If it mentions CUDA or a missing DLL, retry with:  start.bat -Engine cuda12' -ForegroundColor Red
        exit 1
    }
    try { $null = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 2; break } catch { }
    $elapsed = [int]((Get-Date) - $start).TotalSeconds
    if (-not $told -and $elapsed -ge 120) {
        Write-Host ''
        Write-Host '  Still loading. On a Turing card the first start compiles kernels; this can take minutes.' -ForegroundColor Yellow
        Write-Host '  This window can be closed; the server keeps running.' -ForegroundColor Yellow
        $told = $true
    }
    if ($elapsed -gt 1800) { Write-Host '  Gave up waiting after 30 minutes. Try the URL anyway.' -ForegroundColor Yellow; exit 1 }
}

$servedCtx = 0
try {
    $props = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/props" -TimeoutSec 3
    if ($props.default_generation_settings) { $servedCtx = $props.default_generation_settings.n_ctx }
    Write-Host ''
    Write-Host ("  serving {0}  ctx {1}" -f (Split-Path -Leaf $props.model_path), $servedCtx) -ForegroundColor Green
} catch { Write-Host '  health OK but /props did not answer yet.' -ForegroundColor Yellow }

# --- save a replayable .bat, named after every choice that changes behaviour ---
# Every flag that alters what runs must appear in the name, or a silent overwrite
# turns into a silent clobber: -Model alone would collide Hotwire with ISTA.
$batName = ''
if (-not $Auto -and -not $NoSave) {
    $visTag = if ($chosen.Vision) { 'vision' } else { 'text' }
    $uiTag  = if ($webUi) { 'ui' } else { 'api' }
    # port and engine join the name too: the same choices on a different port or
    # engine are a different setup and must not silently overwrite each other
    $batName = "run-$($chosenModel.Name)-$($chosenModel.Build)-$($chosen.Ctx)-$($chosen.Kv)-$visTag-$uiTag"
    if ($Port -ne 8080) { $batName += "-p$Port" }
    if ($Engine -ne 'auto') { $batName += "-$Engine" }
    $batName += '.bat'
    $visArg    = if ($chosen.Vision) { 'on' } else { 'off' }
    $portArg   = if ($Port -ne 8080) { " -Port $Port" } else { '' }
    $engineArg = if ($Engine -ne 'auto') { " -Engine $Engine" } else { '' }
    $batLines = @(
        '@echo off'
        'cd /d "%~dp0"'
        ('powershell -NoProfile -ExecutionPolicy Bypass -File "launcher.ps1" -Model ' + $chosenModel.Name +
         ' -Build ' + $chosenModel.Build + ' -Ctx ' + $chosen.Ctx + ' -Kv ' + $chosen.Kv +
         ' -Vision ' + $visArg + ' -Web ' + $uiTag + $portArg + $engineArg + ' -NoSave')
        'if errorlevel 1 pause'
    )
    Set-Content -Path (Join-Path $Root $batName) -Value $batLines -Encoding ASCII
}

Write-Host ''
if ($webUi) {
    Write-Host ("  web UI and API: http://127.0.0.1:{0}/" -f $Port) -ForegroundColor Green
    if (-not $NoBrowser) { Start-Process "http://127.0.0.1:$Port/" }
} else {
    Write-Host ("  API only:       http://127.0.0.1:{0}/v1" -f $Port) -ForegroundColor Green
    Write-Host ('  example:        curl http://127.0.0.1:' + $Port + '/v1/chat/completions -H "Content-Type: application/json" -d ''{"model":"x","messages":[{"role":"user","content":"hi"}]}''') -ForegroundColor DarkGray
    Write-Host '  the web UI is still served at the same port if you open it in a browser' -ForegroundColor DarkGray
}
if ($batName -ne '') { Write-Host ("  saved: {0}  (double-click to start this exact setup again)" -f $batName) -ForegroundColor DarkCyan }
Write-Host ''
