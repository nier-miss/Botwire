BOTWIRE
=======

Inkling 2 Mini launcher. Hotwire or the ISTA originals, on any recent NVIDIA card, with a
menu of context sizes that actually fit the card in the machine.

This launcher is specific to Inkling 2 Mini: it recognises those quants by size and carries
their measured memory constants. Other models will be reported as unrecognised, by design.

FIRST, IF THIS CAME FROM A ZIP
  Tidiest: before extracting, right-click the ZIP, choose Properties, and on
  the General tab tick "Unblock" at the bottom, then OK. No checkbox there
  means the ZIP isn't marked - nothing to do. Nothing inside will warn later,
  no security settings change.

  Already extracted? Run this once in the folder:

    powershell -Command "Get-ChildItem -Recurse -File | Unblock-File"

  (Without it: an "Open File - Security Warning" dialog appears for start.bat
  and again for the engine, on every run, until you untick "Always ask before
  opening this file" in the dialog. The builds are unsigned - same as
  llama.cpp's own releases. Nothing asks for admin.)

WHAT'S IN HERE
  start.bat        double-click this
  launcher.ps1     all of the logic: card detection, options, launch, dashboard
  b12803\          llama.cpp b12803, 844 MB (includes the CUDA 13 cuBLAS DLLs).
                  Native kernels for sm_86 / sm_89 / sm_103 /
                   sm_120 / sm_121. Fastest, RTX 30-series and newer.
  b12849-cuda12\   stock llama.cpp b12849 on CUDA 12, 1.4 GB. Carries PTX for sm_50 to
                   sm_90 so it also runs Turing, Pascal and Volta. Slower, and the first
                   start on those cards compiles kernels and takes a while.
  README.txt       this file

THE WEIGHTS ARE NOT INCLUDED
Download from huggingface.co/nier-miss/Inkling-2-Mini-Hotwire and put the .gguf here,
next to start.bat. Any or all of:

    Inkling-2-Mini-Hotwire-IQ3_S.gguf     11.43 GB   best quality
    Inkling-2-Mini-Hotwire-IQ3_XXS.gguf   10.62 GB
    Inkling-2-Mini-Hotwire-Q2_K_XL.gguf    9.82 GB
    Inkling-2-Mini-Hotwire-IQ2_S.gguf      9.01 GB   smallest, longest window

For vision, also put mmproj-Inkling-2-Mini-BF16.gguf in this folder. Vision costs a flat
778 MiB, and the menu shows every context option with that cost already included.

WHAT HAPPENS WHEN YOU DOUBLE-CLICK
  Step 1  which quant. One line per model in the folder, best first, with the recommended
          one marked. A model that cannot reach a 32,768-token window on this card is
          shown but blocked, with the reason. Picking a blocked one just asks again.
Press [t] instead to benchmark this card for real (about a minute) and print a
record you can paste into a GitHub issue. The bench protocol is fixed - pp512,
tg128, flash attention on, q8_0 KV cache - so every submitted card is comparable.
If the GPU is already busy (a miner, a game), the record says so and reads low.
  Step 2  context, vision and interface. Two bands for the model you picked:
              q8_0 KV - best cache precision, tops at 131,072 (the measured ceiling)
              q4_0 KV - slightly lossier cache; the only way past 131,072
          [v] turns vision on or off IN PLACE, so you watch the window options change by
          the 778 MiB it costs. [w] switches between opening the web UI and serving the
          API with no browser. [b] goes back to step 1. Number starts the server.
  Then it starts llama-server, waits until the API answers, prints what is actually
  served, and opens the dashboard at the same address as the API.

  Dashboard and API are both http://127.0.0.1:8080/ . Chat in the browser, or point any
  client at /v1, after the same launch.

WHICH MODEL FILES IT ACCEPTS
  Files are recognised by SIZE, not by name, so any file name works. Two builds are known:

    Hotwire  (abliterated, made here)   IQ3_S, IQ3_XXS, Q2_K_XL, IQ2_S
    ISTA     (the original, NOT abliterated)  the same four quantisation levels

  Hotwire files come from the nier-miss Hugging Face repo. ISTA originals come from
  ISTA-DASLab's repo and keep their own file names there; Botwire recognises either
  by size, so the names you download do not have to match ours.

  Both builds are listed together, Hotwire first. The ISTA rows say "NOT abliterated" on
  every screen, because it is a different model and not a different quant of ours: it will
  not reproduce this project's refusal results. It runs on the same engine - verified, 94
  tokens answering normally - so it is offered in case you want the unmodified model.

  A .gguf whose size matches nothing known is listed as ignored, with its actual byte count,
  rather than guessed at. A truncated download shows up that way too. The mmproj is matched
  by size as well (641,806,176 bytes), so a truncated vision file also shows up as ignored
  instead of silently disabling vision.

SAVED SHORTCUTS
  After a launch from the wizard, a .bat named after your choices is written next to
  start.bat, for example:

      run-IQ3_S-hotwire-131072-q8_0-text-api.bat

  Double-click it to start that exact setup again. The name encodes the model, the build,
  the context, the cache precision, vision, and ui-or-api - everything that changes what
  runs - so two different setups never share a name and overwrite each other. A
  non-default port and a forced engine appear in the name too (run-...-api-p8081.bat,
  run-...-api-cuda12.bat). Replaying does not write another one.

COMMAND LINE
    start.bat                              the wizard
    start.bat -Auto                        recommends everything, prints the choice, serves;
                                           writes no shortcut .bat
    start.bat -Model IQ3_S -Ctx 131072 -Kv q8_0
    start.bat -Vision on
    start.bat -Build ista                   the original model instead of ours (default: auto)
    start.bat -Web api                      serve without opening a browser
    start.bat -NoSave                       do not write a shortcut .bat
    start.bat -Bench                       run the real llama-bench measurement and print a
                                       record you can paste into a GitHub issue to add the
                                       card to the community reference table, then exit
    start.bat -Port 8081 -NoBrowser         (1-65535)
    start.bat -Engine cuda12               force the PTX engine; -Engine native forces the
                                           fast one (default: auto-detect)
    start.bat -Tier 24                     simulate a 24 GB card (menu testing only)

  -Kv accepts q8_0 or q4_0, anything else is refused at startup rather than mis-priced and
  passed on. The tradeoff is deliberate: q8_0 is the sharper cache and tops at 131,072;
  q4_0 is how you buy a longer window. -Vision on goes through the same 32k-window check
  as the [v] toggle: if vision cannot fit, it continues text-only and says so.

  Every launch passes --jinja and --reasoning-effort low, so replies start faster with a
  short thinking pass. Change it in the web UI if you want deeper thinking.

  -Auto prints only the machine summary and the launch lines, then serves.

HOW THE NUMBERS ARE MADE
  Measured 2026-11-30 on a live RTX 5080, 20 launch cells, the launcher's own flags
  (llama.cpp b12803, -ngl 99, -fa on, -ub 512, --jinja, --parallel 1). Each cell is a
  real launch whose VRAM was read from nvidia-smi once healthy. The fit reproduces an
  independent measurement from a different day to within 23 MiB. Per model, per KV type:

    runtime VRAM at context 0 (MiB), then KiB per token of context:
        IQ2_S     8,420 / 23.82   (q8_0)    8,292 / 16.26   (q4_0)
        Q2_K_XL   9,357 / 21.23   (q8_0)    9,272 / 14.40   (q4_0)
        IQ3_XXS   9,857 / 24.04   (q8_0)    9,893 / 14.93   (q4_0)
        IQ3_S    10,697 / 23.51   (q8_0)   10,747 / 14.73   (q4_0)
    vision: +778 MiB

  THE BUDGET IS FREE VRAM, NOT TOTAL. On this card used+free always sums to 15,978 of
  16,303 MiB: Windows holds the missing ~325 MiB back at the driver level, and an
  earlier version of this menu compared against total, which made every estimate about
  that much optimistic. Every row is checked against live FREE VRAM: a config fits
  when (model + context + 512 MiB reserve) stays under what is actually free. The
  reserve is measured too: 131,072 tokens were proven good with 594 MiB still free,
  and 163,840 proven collapsed at 212.

  One measurement lesson for anyone re-running this: near the wall, nvidia-smi's
  "used" under-reports. A 131,072 launch that paged ~520 MiB to host RAM read 523 MiB
  lighter than the same config measured clean on another day. The menu trusts the line
  fitted from clean cells, not a reading taken at the edge.

  Measured throughput, 512-token prompt, 128 generated, 3 runs (an early development
  run; decode speed wobbles a few percent between days and machines - run [t] for this
  card's own numbers, and the community table in the repo holds dated rows):
        IQ3_S  q8_0  16 GB profile   3,227 tok/s prefill    96.4 tok/s decode
        IQ2_S  q4_0  12 GB profile   2,856 tok/s prefill   104.1 tok/s decode
  and a long prompt on IQ3_S at 131k: 989 tok/s prefill, 49.1 tok/s decode.

  Windows up to 131,072 are measured: 65,536 / 98,304 / 131,072 all answer exactly on a
  16 GB card (69.4 / 64.3 / 49.1 tok/s decode), and that is where q8_0 tops out. Above
  131,072 a 16 GB card pages to host RAM (the published model card shows 163,840 collapsing
  at 2% depth), so longer windows are q4_0 only and only appear on cards with more than
  16 GB, labelled `extrapolated` - they fit the arithmetic, not a measurement. Nothing
  above 524,288 is offered. The model itself supports 1,048,576.

WHY THE SLOPE IS NOT WHAT YOU MIGHT EXPECT
  This model repeats 12 of its 24 layers and mixes sliding-window attention in. Half the
  layers do not grow with context, so the real cost is 24 KiB/token at q8_0, not the
  51 KiB a naive per-layer calculation gives. That was measured, not assumed.

CARDS
    sm_50  Maxwell GTX 900       b12849-cuda12 (PTX)
    sm_61  Pascal GTX 10-series  b12849-cuda12 (PTX)
    sm_70  Volta V100            b12849-cuda12 (PTX)
    sm_75  Turing RTX 20-series, b12849-cuda12 (PTX)
           Quadro RTX 5000, T4
    sm_86  Ampere RTX 30-series, b12803 (native)
           RTX A4000 / A5000
    sm_89  Ada RTX 40-series     b12803 (native)
    sm_103 (no shipping card to name) b12803 (native)
    sm_120 Blackwell RTX 50      b12803 (native)
    sm_121 Blackwell professional b12803 (native)

  Two cards: the launcher pins the model to the card with the most free VRAM
  (--main-gpu, CUDA_DEVICE_ORDER set to PCI order). It does NOT split layers across
  cards; splitting returns when the fit math models two cards properly.

  To check a card:  nvidia-smi --query-gpu=name,memory.total,compute_cap --format=csv

IF SOMETHING GOES WRONG
  - a CUDA or missing-DLL mention on a new card -> the driver predates CUDA 13; update
    the NVIDIA driver, or run start.bat -Engine cuda12
  - "no kernel image is available" -> the card is older than the native engine: run
    start.bat -Engine cuda12
  - the port is busy -> the launcher inspects it before anything else: a llama.cpp server
    already there is reported by model and context and opened instead of starting a second
    one, one still loading is left alone, and anything else on the port is refused with a
    clear message
  - a model file with the wrong byte count is refused before launch, because a truncated
    download is the most common failure here
  - after a crash the launcher points at the server window, which holds llama.cpp's own
    error text

STRATA USERS
  The same files load natively in Strata 0.1.71 with no conversion. On a 16 GB card at a
  128k window set --kv fp8: the default fp16 KV spills past about 72k to host RAM.

CHECK WHAT YOU DOWNLOADED
  huggingface.co/nier-miss/Inkling-2-Mini-Hotwire publishes SHA256SUMS. In this folder:

    certutil -hashfile Inkling-2-Mini-Hotwire-IQ3_S.gguf SHA256

  All four were rebuilt from their ISTA-DASLab sources and reproduce their published
  hashes byte for byte; the scripts are in the GitHub repo. They also scan clean with
  gguf-radar: no bytes after the last tensor, no template findings.
