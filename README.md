![Botwire](assets/banner.svg)

**Unzip it, drop the weights in, double-click `start.bat`.** Botwire reads your card's live free VRAM and offers only context windows that fit it.

For anyone who just wants to run Inkling-2-Mini with no hassle - no flags to learn, a menu that fits itself to the card in the machine - on the Hotwire builds, or on the untouched ISTA weights those were built from.

The menu's numbers are measured on a real card - one RTX 5080, so far - and everything beyond measurement is labelled extrapolated.

![step 1](assets/menu-step1.svg)

Pick a model, and step 2 shows only the context windows that fit your card right now - nothing to size by hand. The estimate follows what is actually free: close browsers and other VRAM-hungry apps to see the longest windows.

![step 2](assets/menu-step2.svg)

## The short version

- One zip: two llama.cpp builds - CUDA 13 for RTX 30-series and newer, CUDA 12 PTX for older cards - behind a two-screen wizard. No install, no admin rights, nothing phones home.
- When it starts you get an OpenAI-compatible API (`/v1`) and llama.cpp's own web UI on the same port - with vision if the projector file is in the folder (see step 2 below).
- Recognises **Inkling-2-Mini-Hotwire** and the **ISTA originals** by exact byte size - a truncated download is refused, not launched.
- Blocked options say why. Offered options fit. Anything extrapolated is labelled extrapolated.
- Every wizard launch (not `-Auto`) saves a double-clickable `.bat` that replays your exact setup.
- q8_0 cache tops at 131,072 tokens - the measured ceiling on a 16 GB card, published in the [model repo](https://github.com/nier-miss/Inkling-2-Mini-Hotwire). Longer windows switch to q4_0, and only on cards with room for them.

## Quick start

1. Download the zip from the [releases page](https://github.com/nier-miss/Botwire/releases) and extract it anywhere.
2. Get the weights from [huggingface.co/nier-miss/Inkling-2-Mini-Hotwire](https://huggingface.co/nier-miss/Inkling-2-Mini-Hotwire) into the folder (9-12 GB each; add `mmproj-Inkling-2-Mini-BF16.gguf` if you want vision).
3. Double-click `start.bat`.

**Windows 10/11, NVIDIA card required.** The launcher picks the engine for your card automatically - older cards get the CUDA 12 PTX build with nothing to set. A driver from 2025 or newer is needed for the CUDA 13 engine; if your driver is older, the first launch exits and prints the exact retry command (`start.bat -Engine cuda12`). About 2.2 GB of disk once extracted, plus 9-12 GB per model file.

Close browsers and other VRAM-hungry apps before launching. The menu follows what is actually free, so a busy desktop simply offers shorter windows.

## If Windows shows a security warning

Opening and extracting the zip never warns. The warning appears when you *run* things, because the binaries are unsigned: an "Open File - Security Warning" dialog (Unknown Publisher, Run / Cancel) on double-clicking `start.bat`, and again for the engine - and it repeats on every run until you do one of these, both one-time:

- before extracting: right-click the **zip**, choose **Properties**, and on the **General** tab tick **Unblock** at the bottom, then **OK** - nothing ever warns;
- or in the warning itself: untick "Always ask before opening this file" - once for the bat, once for the engine.

No admin, no security settings. This is Windows' standard treatment of downloaded, unsigned open-source binaries - llama.cpp's own releases get the same. Verify the zip against [SHA256SUMS](SHA256SUMS) if you want it proven rather than trusted.


Problems or feedback: [open an issue](https://github.com/nier-miss/Botwire/issues) - that is what the alpha is for.

## How fast will this be on my card?

If your card is in the table below, those are real measured numbers. If it isn't,
nobody knows yet — press **[t]** in the launcher (about a minute) and paste what it
prints into a [new issue](https://github.com/nier-miss/Botwire/issues). Next release,
your card is in the table for everyone after you.

The two numbers: **decode** is how fast it types (~88 tokens/sec on a 5080 — the one
you feel). **prefill** is how fast it reads what you paste (~2,900/sec, you almost
never wait on it). A busy GPU reads low; the record says so and those rows are refused.

| card | model | build | decode (tg128) | prefill (pp512) |
|---|---|---|---|---|
| RTX 5080 (16303 MiB) | IQ2_S | hotwire | 95.0 tok/s | 2587 tok/s |
| RTX 5080 (16303 MiB) | Q2_K_XL | hotwire | 91.9 tok/s | 2576 tok/s |
| RTX 5080 (16303 MiB) | IQ3_XXS | hotwire | 91.3 tok/s | 2864 tok/s |
| RTX 5080 (16303 MiB) | IQ3_S | hotwire | 87.8 tok/s | 2874 tok/s |
| RTX 5080 (16303 MiB) | IQ2_S | ista | 95.7 tok/s | 2593 tok/s |
| RTX 5080 (16303 MiB) | Q2_K_XL | ista | 92.7 tok/s | 2570 tok/s |
| RTX 5080 (16303 MiB) | IQ3_XXS | ista | 91.8 tok/s | 2883 tok/s |
| RTX 5080 (16303 MiB) | IQ3_S | ista | 88.2 tok/s | 2895 tok/s |

<details>
<summary>The fine print (protocol, and what these numbers are not)</summary>

One fixed protocol: **pp512, tg128, flash attention on, q8_0 KV cache, `-ngl 99`,
`-r 2`** (`pp512-tg128-v1`). Every number is one real llama-bench run — short-context
model speed on that card, **not** long-context performance (decode slows as the
window fills; that is normal and affects every model). There is no interpolation
and no averaging. The rules for merging submissions live in
[BENCH-CURATION.md](BENCH-CURATION.md).

</details>

## Flags

| flag | what it does |
|---|---|
| `-Auto` | take every recommendation, serve quietly |
| `-Model` `-Ctx` `-Kv` `-Vision` `-Web` `-Port` | launch unattended, all validated |
| `-Build ista` | run the ISTA originals instead of our build (default: auto) |
| `-Bench` | run the real llama-bench measurement and print a paste-able record, then exit |
| `-Tier N` | shows what the menu would look like on an N GB card - **it will not launch or bench** |
| `-Engine cuda12` | force the CUDA 12 PTX engine (older cards, older drivers) |
| `-NoSave` | don't write the replay `.bat` |

**Two GPUs:** the model runs entirely on the card with the most free VRAM. Layer splitting is deliberately absent in alpha - the fit math is single-card-shaped, and a split from wrong math could quietly load a full card. It returns once measured on real two-card hardware.

## Status: alpha

Everything is tested on one RTX 5080 (Windows 11), including a clean-machine simulation of the packaging. Not yet run on a real 12 GB card, a real Turing card, or any two-GPU box. If you own one of those, running it and reporting back is the point of alpha.

Weights: [huggingface.co/nier-miss/Inkling-2-Mini-Hotwire](https://huggingface.co/nier-miss/Inkling-2-Mini-Hotwire)

Build and verification: [github.com/nier-miss/Inkling-2-Mini-Hotwire](https://github.com/nier-miss/Inkling-2-Mini-Hotwire)

ISTA originals and the vision projector: [huggingface.co/ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF](https://huggingface.co/ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF)

Scan what you download, always: [gguf-radar](https://github.com/Root0ne/gguf-radar)

License: MIT for the launcher. The bundled llama.cpp builds and CUDA libraries are covered in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
