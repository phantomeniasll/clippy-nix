{
  lib,
  fetchFromGitHub,
  llama-cpp,
  makeWrapper,
}:

# ROCm llama.cpp for the OmniBook's Radeon 860M. Clippy uses this build and it
# is also installed system-wide, so `llama-server`, `llama-cli` etc. on the
# laptop share one binary, one GPU setup and one Hugging Face cache.
(llama-cpp.override {
  rocmSupport = true;
  # ROCm 7.2's rocBLAS closure does not ship native gfx1152 kernels yet.
  # Radeon 860M is RDNA 3.5-compatible with gfx1151, so compile that target
  # and select it through HSA_OVERRIDE_GFX_VERSION at runtime.
  rocmGpuTargets = [ "gfx1151" ];
}).overrideAttrs (final: old: {
  # b13045 includes Qwen4 (#33626), external PLE shards (#31185) and
  # Inkling 2 DSpark (#32218).
  version = "13045";
  src = fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    tag = "b${final.version}";
    hash = "sha256-Fj6T5YKJJeyg0fmXnmOSZSqSbtHjuP4rfuPprV+15W8=";
  };
  # With GGML_CUDA_ENABLE_UNIFIED_MEMORY (set below for the 860M), HIP graphs
  # replay stale per-token data from the managed compute buffer: Qwen4 repeats
  # the previous token and MTP aborts on garbage token ids. Disable graphs in
  # that mode (GGML_HIP_UMA_GRAPHS=1 re-enables them); they gave no speedup.
  patches = (old.patches or [ ]) ++ [ ./patches/hip-uma-disable-graphs.patch ];
  # Only the HTTP API and CLI tools are used. This release no longer ships
  # tools/ui sources for the embedded web app.
  nativeBuildInputs = lib.filter (
    input: !(lib.elem (lib.getName input) [ "nodejs" "npm-config-hook" ])
  ) old.nativeBuildInputs ++ [ makeWrapper ];
  npmDeps = null;
  # Skip the test suite on rebuilds: it is slow and adds nothing for a
  # locally used build.
  doCheck = false;
  doInstallCheck = false;
  preConfigure = "";
  cmakeFlags = lib.filter (
    flag: !(lib.hasPrefix "-DLLAMA_BUILD_NUMBER:" flag || lib.hasPrefix "-DLLAMA_BUILD_COMMIT:" flag)
  ) old.cmakeFlags ++ [
    (lib.cmakeBool "LLAMA_BUILD_UI" false)
    (lib.cmakeBool "LLAMA_USE_PREBUILT_UI" false)
    (lib.cmakeFeature "LLAMA_BUILD_NUMBER" final.version)
    (lib.cmakeFeature "LLAMA_BUILD_COMMIT" "330e9e8")
  ];
  # Make every tool work on the 860M without per-caller environment setup.
  # --set-default keeps explicit overrides from the caller intact.
  postFixup = (old.postFixup or "") + ''
    for program in "$out"/bin/llama-*; do
      [ -f "$program" ] && [ -x "$program" ] || continue
      wrapProgram "$program" \
        --set-default HSA_OVERRIDE_GFX_VERSION 11.5.1 \
        --set-default GGML_CUDA_ENABLE_UNIFIED_MEMORY 1
    done
  '';
})
