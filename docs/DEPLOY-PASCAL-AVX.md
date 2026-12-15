# Deploy: the Pascal / no-AVX2 seed image (Docker)

This page is the turnkey, disaster-recovery deployment for cards and CPUs the
ready-made images do not fit: **NVIDIA Pascal** (GTX 10 series, Tesla P40/P4,
compute capability 6.1 / `sm_61`) and **older x86-64 CPUs without AVX2**. One
pull from Docker Hub, one folder of model files, `docker compose up -d` — and
it runs. The guide also covers rebuilding everything from source if you would
rather not trust a stranger's image.

> **On this page:** [Why this fork exists](#why-this-fork-exists) · [Why a custom image](#why-a-custom-image) · [The image](#the-image) · [What you need](#what-you-need) ·
> [The model files](#the-model-files-gguf) · [Deploy](#deploy) · [Check it works](#check-it-works) ·
> [How seeding works](#how-seeding-works) · [Rebuild it yourself](#rebuild-it-yourself) · [More reading](#more-reading)

## Why this fork exists

Three layers, each doing one job:

1. **[Niko1221/Strata](https://github.com/Niko1221/Strata)** (upstream, MIT) —
   the Strata app and its ready-made engine packages. The stock CUDA 12
   engine assumes an AVX2 CPU and declares `min_driver` 575.51: correct for
   supported hardware, fatal on older machines.
2. **[almirjakubaitis/Strata-avx-sse4.2](https://github.com/almirjakubaitis/Strata-avx-sse4.2)** —
   the fork this one descends from. It adds the `STRATA_ISA_FLOOR` build
   recipe (commits `754c2e1f1`, `5b06382e5`, `f86e299c7`, 2026-12-10): engine
   and shape packages that run on CPUs without AVX2 (AVX or SSE4.2 floor), a
   CI workflow that builds them (`engine-pascal-old-cpu.yml`, `sm_61`), and
   `tools/packaging/PASCAL-OLDER-CPU.md`. Everything this kit builds uses
   that recipe **as published** — the floor knobs are native to those build
   scripts, zero recipe edits. Credit where it is due.
3. **This fork** (`id0ntplaygam3s/Strata-avx-sse4.2`) — the delivery layer
   the recipe does not cover: a seed Docker image packaging the floor-built
   engine + `q4_lite` shape with `min_driver` patched for older drivers, a
   bind-mount compose, and this guide. The image
   (`id0ntplaygam3s/strata-pascal-avx` on Docker Hub) is built from layer 2's
   recipe; the driver patch, the seeding wrapper, and the one-command story
   are layer 3's contribution.

Short version: upstream cannot run on Pascal / AVX-only machines;
almirjakubaitis made them **buildable**; this fork makes them
**deployable in one command**.

## Why a custom image

Two things about the stock `cuda12` image do not fit this hardware:

1. **The CPU.** The ready-made engine binaries assume AVX2. On an AVX-only CPU
   they die with `SIGILL` before saying anything useful. The custom packages
   here are rebuilt with `STRATA_ISA_FLOOR=avx` — they run on anything
   x86-64.
2. **The driver floor.** The stock engine package declares `min_driver`
   575.51. Machines stuck on older drivers — the common case on Pascal, where
   newer TrueNAS/Ubuntu releases drop the card entirely — can never get there.
   The packages in this image are patched to `min_driver` **550.142**, the
   oldest driver measured to work. If your host driver is 550.142 or newer,
   you are fine; older than that, no engine of this generation will run.

The GPU side (`sm_61`: BF16 projections through fp32, wide dequantize kernel)
is already handled by the upstream CUDA 12 engine — see
[OLDER_GPUS.md](OLDER_GPUS.md). What is custom here is only the CPU floor, the
driver patch, and the packaging that makes both survivable on a fresh machine.

## The image

| | |
| --- | --- |
| Image | `id0ntplaygam3s/strata-pascal-avx:0.2.31-eng0.1.79` (Docker Hub, public) |
| Base | `ghcr.io/niko1221/strata:0.2.31-cuda12` (app 0.2.31) |
| Seeded packages | engine `0.1.79-linux-x86_64-cuda-cuda12` (AVX floor, `sm_61`, ~742 MB) + shape `q4_lite` (~1.4 GB), `min_driver` patched to 550.142 |
| Size | ~9.1 GB on disk (base layers + ~2.1 GB of seed) |

The tag pins the **app + engine pair** on purpose: the seed packages are built
against one engine release. When upstream bumps the app or the engine, this
image must be rebuilt and re-pushed — a mismatched pair is the one way to make
it fail in a confusing way.

## What you need

- An NVIDIA card with compute capability 6.1 (GTX 10 series, Tesla P40/P4,
  Quadro P6000 ...) and **driver 550.142 or newer** (`nvidia-smi`).
- Docker with the compose plugin, and the
  [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html).
- An x86-64 CPU — **AVX2 is not required** (the reference machine ran an
  AVX-only 8-core at full speed).
- About **70 GB** of free disk: image ~9 GB, GGUFs ~35 GB, the pack the
  container builds from them ~24 GB, plus room to breathe.

## The model files (GGUF)

The image does not ship any model. On first start the entrypoint builds the
~24 GB Strata data pack **from the GGUF files you mount** — driven by the
`FAMILY` / `MODEL` / `CONTEXT` / `KV` / `VISION` settings in the compose env.
So you supply the GGUFs once (from your backup, your sync tool, or
Hugging Face) and never think about the pack again.

For the reference setup (Qwen4-35B-A3B, UD-Q4_K_XL) you need exactly these
files from [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/tree/main/UD-Q4_K_XL),
in one folder:

| File | Size | For |
| --- | --- | --- |
| `Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf` | 23.0 GiB | the model (shard 1 of 2) |
| `Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf` | 10.7 GiB | the model (shard 2 of 2) |
| `mmproj-BF16.gguf` | 861 MiB | picture reading — only when `VISION=on` |

```sh
# one way to fetch them (hf CLI: pip install -U huggingface_hub)
hf download unsloth/Qwen4-35B-A3B-GGUF --include "UD-Q4_K_XL/*" \
  --local-dir /srv/strata/models
# the files land in /srv/strata/models/UD-Q4_K_XL/ - so point
# STRATA_MODELS_DIR at that subfolder (or move the .gguf files flat into
# whichever folder you mount at /models)
```

Any other quant that Strata supports for this family works the same way —
change `MODEL` in `.env` to match what you downloaded.

## Deploy

```sh
# 1. the image
docker pull id0ntplaygam3s/strata-pascal-avx:0.2.31-eng0.1.79

# 2. this repo's compose + env, next to each other
cp tools/docker/compose/docker-compose.pascal-avx.yml .
cp tools/docker/compose/.env.example .env

# 3. edit .env: set API_KEY (openssl rand -hex 24), STRATA_PORT if 3070 is
#    taken, and the three folders (components / data / models) if you want
#    them somewhere other than ./components ./data ./models/qwen4

# 4. put the GGUF files from the table above into the models folder

# 5. up
docker compose -f docker-compose.pascal-avx.yml up -d
docker compose -f docker-compose.pascal-avx.yml logs -f
```

What the log should show, in order:

1. `[seed] /opt/strata/components empty - seeding custom engine + q4_lite
   shape packages (sm_61 / AVX floor)` — the image installing its own engine
   into the (empty) components mount. Seconds.
2. The pack build: converting the GGUFs into the ~24 GB Strata pack. Minutes,
   once; it resumes if you interrupt it.
3. The server coming up on port 8080 inside the container (your `STRATA_PORT`
   outside).

The components mount being a **bind mount that starts empty** is what makes
step 1 happen — see [How seeding works](#how-seeding-works) before changing it.

## Check it works

```sh
# chat (qwen4 is a reasoning model: ask for >= 2000 tokens, or it "thinks"
# the whole budget and answers nothing)
curl -s http://127.0.0.1:3070/v1/chat/completions \
  -H "Authorization: Bearer $API_KEY" -H "Content-Type: application/json" \
  -d '{"model":"qwen4-35b-a3b","max_tokens":2000,
       "messages":[{"role":"user","content":"Say OK."}]}' | head -c 400
```

Reference numbers from the machine this image was built and verified on
(GTX 1080 8 GB, AVX-only 8-core CPU, driver 550.142, 62 GB system RAM):
decode around **39 tok/s**, chat and vision (`VISION=on` + mmproj) both
working, whole model resident without paging. Your numbers will differ with
your card and RAM; the shape of it (it answers, it reads pictures) should not.

## How seeding works

The stock image's entrypoint expects engine packages at
`/opt/strata/components` and exits 3 when that directory is empty. This image:

- keeps the custom packages at **`/opt/strata-seed`** — a path no mount
  shadows, so they survive in the image layers;
- replaces the entrypoint with `seed-and-exec.sh`: if the components mount is
  empty, copy the seed in; otherwise leave whatever is there alone; then
  `exec tini -- /opt/strata/entrypoint.sh "$@"` — stock behaviour from there
  on (pack build, tuning, server).

Two consequences worth knowing:

- **Named volumes do not work for components.** Docker pre-fills a fresh named
  volume from the image's own `/opt/strata/components` (the stock packages),
  so the "is it empty?" check never fires and the custom engine is never
  seeded. Bind mounts start empty, which is exactly what we want.
- **Re-seeding is a one-shot.** If you later wipe the components mount and
  want the seed again, that is fine — empty means seed. But if the mount
  holds the *stock* packages (wrong image, old state), the seed script leaves
  them; clear the directory yourself.

## Rebuild it yourself

Do not want to pull someone else's image? Everything in it is reproducible
from this repo. Two steps: build the packages, then build the image.

**1. The packages** (`sm_61`, AVX floor):

- *CI (engine only):* the workflow `.github/workflows/engine-pascal-old-cpu.yml`
  in this fork builds four engine packages on manual dispatch — `avx` and
  `sse4.2` floors × linux and windows, all `sm_61` (`ARCHS=61` keeps only
  sm_61 machine code; the file is named after the P6000, but 6.1 covers the
  whole GTX 10 series). Download the artifacts. The CI does **not** build the
  shape package — that is a local build (next bullet).
- *Locally (engine + shape):* `tools/packaging/build_cuda_linux.sh` and
  `shape_build.sh` with
  `STRATA_ISA_FLOOR=avx VARIANT=cuda12 ARCHS=61 SHAPE=q4_lite`. Two notes
  from the verified build: the installed binaries need their RPATH fixed
  (`STRATA_CMAKE_EXTRA="-DCMAKE_BUILD_WITH_INSTALL_RPATH=ON
  -DCMAKE_SKIP_BUILD_RPATH=OFF -DCMAKE_INSTALL_RPATH=\$ORIGIN"`), and a
  `SHAPE=q4_lite` build's standalone host package is **not** a floor build —
  the shape must be built with the floor too. Details:
  [PASCAL-OLDER-CPU.md](../../tools/packaging/PASCAL-OLDER-CPU.md).

**2. The driver patch (only if your driver is older than 575.51):** the
packages declare `min_driver` 575.51. On a 550.142 host, patch both
`engine-component.json` files (engine + shape) down to your driver version
before placing them — the image in Docker Hub already has this done for
550.142.

**3. The image:** lay the packages out under `components/` exactly as they
sit on the host (`components/engine/<pkg>/`,
`components/shapes/q4_lite/<pkg>/`), keep `seed-and-exec.sh` next to the
Dockerfile, and:

```sh
cd tools/packaging/seed-image
docker build -t <you>/strata-pascal-avx:<app>-eng<engine> .
```

Then point `STRATA_IMAGE` in `.env` at your tag.

## More reading

- [OLDER_GPUS.md](OLDER_GPUS.md) — what Pascal/Volta changes inside the engine
  (fp32 BF16 projections, the P40 kernel switches, measured numbers).
- [DOCKER.md](DOCKER.md) — the stock Docker guide: images, volumes, the API
  key, connecting your apps.
- [TROUBLESHOOTING.md](TROUBLESHOOTING.md) — when something does not start.
- `tools/packaging/PASCAL-OLDER-CPU.md` — the floor/switch documentation that
  travels inside every package tarball.
