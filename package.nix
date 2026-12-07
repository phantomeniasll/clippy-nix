{
  lib,
  stdenv,
  buildNpmPackage,
  runCommand,
  fetchFromGitHub,
  fetchurl,
  electron,
  llama-cpp,
  makeWrapper,
  wrapGAppsHook3,
  autoPatchelfHook,
  zip,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libdrm,
  libgbm,
  libglvnd,
  libpulseaudio,
  libxslt,
  libx11,
  libxcb,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  libxrender,
  libxtst,
  libxkbcommon,
  libxshmfence,
  nspr,
  nss,
  pango,
  systemdLibs,
  wayland,
  clippySrc,
}:

let
  # Pin inference independently of nixpkgs so Clippy can run newer GGUFs.
  llamaCppRocm = (llama-cpp.override {
    rocmSupport = true;
    # ROCm 7.2's rocBLAS closure does not ship native gfx1152 kernels yet.
    # Radeon 860M is RDNA 3.5-compatible with gfx1151, so compile that target
    # and select it through HSA_OVERRIDE_GFX_VERSION at runtime.
    rocmGpuTargets = [ "gfx1151" ];
  }).overrideAttrs (final: old: {
    version = "12651";
    src = fetchFromGitHub {
      owner = "ggml-org";
      repo = "llama.cpp";
      tag = "b${final.version}";
      hash = "sha256-GNdA6CFxrkFNSocjHhZT2ML53WkdvTSQBMieitPR1ts=";
    };
    # Inkling's DSpark drafter needs the model-specific support from PR #32218.
    patches = (old.patches or [ ]) ++ [
      (fetchurl {
        name = "llama-cpp-inkling-dspark.patch";
        url = "https://github.com/ggml-org/llama.cpp/compare/8d60873dfb8619f2b5ed31adfbab07cccb40db5c...e4b1cb5318f1ac55d148be228c6347c6a94cc4c6.diff";
        hash = "sha256-yKOlWsIOGUtoGkdOnqOTyCsiAFRioBgp8pjSjS0xCy4=";
      })
    ];
    # Clippy only uses the HTTP API. This release no longer ships tools/ui.
    nativeBuildInputs = lib.filter (
      input: !(lib.elem (lib.getName input) [ "nodejs" "npm-config-hook" ])
    ) old.nativeBuildInputs;
    npmDeps = null;
    preConfigure = "";
    cmakeFlags = lib.filter (
      flag: !(lib.hasPrefix "-DLLAMA_BUILD_NUMBER:" flag || lib.hasPrefix "-DLLAMA_BUILD_COMMIT:" flag)
    ) old.cmakeFlags ++ [
      (lib.cmakeBool "LLAMA_BUILD_UI" false)
      (lib.cmakeBool "LLAMA_USE_PREBUILT_UI" false)
      (lib.cmakeFeature "LLAMA_BUILD_NUMBER" final.version)
      (lib.cmakeFeature "LLAMA_BUILD_COMMIT" "f5e6915")
    ];
  });
  electronDist = runCommand "electron-${electron.version}-linux-x64-archive" {
    nativeBuildInputs = [ zip ];
  } ''
    mkdir -p "$out" "$TMPDIR/electron-template"
    cp -r ${electron.unwrapped}/libexec/electron/. "$TMPDIR/electron-template/"
    chmod -R u+w "$TMPDIR/electron-template"
    (cd "$TMPDIR/electron-template" && \
      zip -0qr "$out/electron-v${electron.version}-linux-x64.zip" .)
  '';
in
buildNpmPackage {
  pname = "clippy";
  version = "0.4.3-modern-llama";

  # Isolate the source subtree so unrelated edits in a parent flake do not
  # change this package's source identity or trigger another application build.
  src = lib.cleanSourceWith {
    src = clippySrc;
    name = "clippy-src";
    filter = lib.cleanSourceFilter;
  };
  npmDepsHash = "sha256-gTnr2dSohMrOegb5QloOaESul2A2DcwNQwADkGnJxpo=";
  makeCacheWritable = true;

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
    wrapGAppsHook3
  ];

  buildInputs = [
    alsa-lib at-spi2-atk at-spi2-core cairo cups dbus expat glib gtk3
    libdrm libgbm libglvnd libpulseaudio libxslt libxkbcommon libxshmfence nspr nss
    pango stdenv.cc.cc systemdLibs wayland libx11 libxcb libxcomposite
    libxcursor libxdamage libxext libxfixes libxi libxrandr libxrender libxtst
  ];

  env = {
    ELECTRON_SKIP_BINARY_DOWNLOAD = "1";
    ELECTRON_ZIP_DIR = electronDist;
  };

  preBuild = ''
    substituteInPlace package.json \
      --replace-fail '"electron": "41.10.3"' '"electron": "${electron.version}"'
  '';

  npmBuildScript = "package";

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/clippy" "$out/bin"
    cp -r out/Clippy-linux-x64/. "$out/lib/clippy/"
    ln -s "$out/lib/clippy/Clippy" "$out/bin/clippy"
    runHook postInstall
  '';

  autoPatchelfIgnoreMissingDeps = [
    "libcuda.so.1"
    "libcudart.so.12"
    "libcublas.so.12"
    "libcublasLt.so.12"
    "libcudart.so.13"
    "libcublas.so.13"
    "libcublasLt.so.13"
  ];

  preFixup = ''
    gappsWrapperArgs+=(
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [ stdenv.cc.libc libglvnd ]}"
      --set CHROME_DEVEL_SANDBOX "${electron}/libexec/electron/chrome-sandbox"
      --set CLIPPY_LLAMA_SERVER "${llamaCppRocm}/bin/llama-server"
      --set CLIPPY_LLAMA_BACKEND "rocm"
      --set HSA_OVERRIDE_GFX_VERSION "11.5.1"
      --set GGML_CUDA_ENABLE_UNIFIED_MEMORY "1"
      # KWin can enforce Electron's always-on-top hint through XWayland. The
      # native Wayland protocol intentionally gives clients no keep-above API.
      --add-flags "--ozone-platform=x11"
    )
  '';

  postFixup = ''
    for backend in "$out"/lib/clippy/resources/app.asar.unpacked/node_modules/@node-llama-cpp/*/bins/*; do
      if [ -d "$backend" ]; then
        for executable in "$backend"/*.node "$backend"/*.so "$backend"/vulkan-shaders-gen; do
          if [ -f "$executable" ]; then
            patchelf --set-rpath "$backend:$(patchelf --print-rpath "$executable")" "$executable"
          fi
        done
      fi
    done
  '';

  meta = {
    description = "Classic Clippy interface for running local LLMs";
    homepage = "https://github.com/phantomeniasll/clippy";
    license = lib.licenses.mit;
    mainProgram = "clippy";
    platforms = [ "x86_64-linux" ];
  };
}
