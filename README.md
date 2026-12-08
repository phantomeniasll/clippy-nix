# clippy-nix

A reproducible Nix package for the
[phantomeniasll/clippy](https://github.com/phantomeniasll/clippy) downstream
fork of Felix Rieseberg's local Clippy assistant.

This wrapper builds the Electron app from source and provides the HIP/ROCm
llama.cpp that runs every Clippy model, including multi-token prediction (MTP)
and DSpark speculative decoding.

llama.cpp is pinned to build `b13045`, which includes Qwen4, Inkling 2 DSpark
and external n-gram (`--ple`) shards without local patches. The same build is
exported as `packages.<system>.llama-cpp`, so a system can put `llama-server`,
`llama-cli` and the other tools on `PATH` and share models with Clippy. Every
`llama-*` binary defaults `HSA_OVERRIDE_GFX_VERSION=11.5.1` and
`GGML_CUDA_ENABLE_UNIFIED_MEMORY=1`; set either variable to override it.

`patches/hip-uma-disable-graphs.patch` turns off llama.cpp's HIP graphs while
unified memory is on: in that mode they replay stale data from the managed
compute buffer (Qwen4 repeats the previous token, MTP aborts on garbage token
ids), and they gave no speedup. `GGML_HIP_UMA_GRAPHS=1` re-enables them. The
same change is on `phantomeniasll/llama.cpp`, branch `hip-uma-disable-graphs`.

## What the Package Provides

- Electron from the pinned nixpkgs input rather than a downloaded binary.
- A ROCm-enabled llama.cpp exposed to Clippy through `CLIPPY_LLAMA_SERVER`
  (and available on its own as `llama-cpp`).
- The runtime libraries needed by Electron on NixOS.
- XWayland launch flags so KWin can honor Clippy's helper-window,
  skip-taskbar, and always-on-top hints. Native Wayland intentionally does not
  expose an application-controlled keep-above protocol.

The package currently supports `x86_64-linux` and targets the Radeon 860M
(`gfx1152`) through ROCm 7.2's compatible `gfx1151` kernels. It expects a
working AMDGPU/KFD driver plus XWayland when always-on-top behavior is desired.

## Run It

With Nix flakes enabled:

```sh
nix run github:phantomeniasll/clippy-nix
```

Models are downloaded by Clippy into the standard Hugging Face cache
(`~/.cache/huggingface/hub`), not the Nix store, so `llama-server -hf` reuses
them.

## Add It to a Flake

```nix
{
  inputs.clippy-nix.url = "github:phantomeniasll/clippy-nix";
  inputs.clippy-nix.inputs.nixpkgs.follows = "nixpkgs";

  outputs = { nixpkgs, clippy-nix, ... }: {
    # In a Home Manager module with `pkgs` in scope:
    home.packages = [
      clippy-nix.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };
}
```

To pin or develop a different checkout of the application fork, override the
non-flake `clippy-src` input:

```sh
nix build .#clippy --override-input clippy-src path:../clippy-src
```

## Build Locally

```sh
nix build
nix run
```

The build is intentionally offline after Nix has fetched the locked inputs and
npm dependency closure. Electron Forge receives an archive synthesized from
the nixpkgs Electron package, avoiding its normal binary download.

## Relationship to Upstream

This repository packages the downstream application fork; it is not itself a
fork of `felixrieseberg/clippy`. Clippy's source code remains under its
upstream MIT license, and the Clippy character and imagery retain the notices
in the application's `LICENSE.md`. This repository's Nix packaging code is
MIT-licensed separately.
