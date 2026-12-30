# Improver for macOS

Photo restoration and canvas expansion with the same AI models as
Improver Android 1.1.6, running fully on your Mac (photos + video). Built for
older hardware: the app targets **macOS 11 (Big Sur)** and is a universal
binary (Intel x86_64 + Apple Silicon arm64), so it runs on a late-2013
MacBook Pro as well as on current Macs.

This is the macOS companion to [Improver for Android](https://github.com/ohmika),
by Mika. Same idea, same model family, native SwiftUI + Core ML.

## What it does

- Photo page in the same order as Android: optional restoration models
  (LaMa, GFPGAN), upscaling models (Real-ESRGAN x4plus default,
  QuickSRNet Turbo, Real-ESRGAN General x4v3 Compact, x4plus Quality),
  execution choice (Automatic / GPU / CPU+GPU / CPU via Core ML),
  single photo or batch up to 100, analysis, AI size, GFPGAN faces,
  detail/sharpness sliders, canvas expansion (+15/+25/+40% and ratios),
  before/after comparison, automatic JPEG save to Downloads/Improver.
- Video page in the same order as Android: auto/manual model, single
  video or batch up to 100, output scale 1x/2x/4x (8.3 MP cap), AI
  input quality, detail/sharpness, preview compare, execution +
  acceleration, hybrid pipeline, optional optical-flow/temporal/
  denoise/motion-adaptive stages, progress + cancel, remaining-time estimate, duplicate/static frames reuse the previous result instead of re-running the AI, and idle sleep is held off during processing. Frames are
  decoded with AVFoundation, enhanced per frame with the bundled
  Core ML models, encoded as H.264 MP4 (max 60 fps) with audio tracks
  copied through unchanged, saved to Downloads/Improver.
- 8 theme colors (lime default) and EN/NL language toggle, English default.
- Models are converted to Core ML in CI and bundled, so no downloads.
- No network use, no accounts, no tracking. Everything runs locally.
- Tiled inference: the model takes fixed 128×128 tiles with 16 px overlap,
  feather-blended, so photos of any size (up to 24 MP) work.

## Why Core ML and not ONNX Runtime?

Modern ONNX Runtime requires macOS 13.3 or newer, which a late-2013
MacBook Pro cannot run (Big Sur 11 is its last macOS). Core ML is built
into macOS 11, so CI converts the model to Core ML instead.

Two format details matter for Big Sur:

- The model is converted to **NeuralNetwork format** (`.mlmodel` →
  `.mlmodelc`), not ML Program (`.mlpackage`), because ML Program
  requires macOS 12+.
- The app prefers the precompiled `.mlmodelc` in the bundle, but falls
  back to compiling the bundled `.mlmodel` locally if the precompiled
  copy refuses to load on your macOS version.

## Model

Real-ESRGAN **general x4v3** (SRVGGNetCompact), fixed 128×128 RGB input
(scaled by 1/255 inside the model), 512×512 Float32 output.

The model binary is **not in this repository**. CI downloads the pinned
ONNX file, verifies its SHA-256, converts it, and bundles the result:

| | |
|---|---|
| Repository | `Samo629/real-esrgan-onnx` (Hugging Face) |
| Revision | `d24b07505a6d54933114de81bac8bcb53ef09345` |
| File | `realesr-general-x4v3.onnx` |
| SHA-256 | `ee28b94a5d06ff32c4920370417e094d1dc7aae4e568e2502afb3371377e41fd` |

Conversion (`scripts/convert_model.py`) does not use coremltools' removed
ONNX frontend. It reads the Conv/PReLU weights out of the ONNX file,
rebuilds the SRVGGNetCompact architecture in PyTorch, loads the weights,
and converts the traced model to Core ML NeuralNetwork format for
macOS 11. `scripts/smoke_test.py` then proves the converted model matches
the original ONNX model numerically (max abs difference < 0.02 on a test
image, output shape exactly 512×512) before anything is bundled.

## Download / first launch

Grab `Improver-macOS11-universal.zip` from the GitHub Actions artifacts
(or a release, if one is published), unzip, and move `Improver.app`
wherever you like.

The app is ad-hoc signed, not notarized (no Apple Developer ID), so
Gatekeeper will complain on first launch after downloading. Either
right-click the app → **Open** → **Open**, or remove the quarantine flag:

```sh
xattr -dr com.apple.quarantine Improver.app
```

## Build it yourself

Requirements: a Mac with Xcode (any recent version; the deployment
target is macOS 11 regardless), Python 3.11 for the conversion step.

```sh
# 1. Download the pinned model (see table above) and convert it
pip install "coremltools==7.2" "torch==2.2.0" "numpy==1.26.4" \
            "onnx==1.16.1" "onnxruntime==1.18.0" "pillow>=10,<11"
python scripts/convert_model.py --onnx realesr-general-x4v3.onnx --out-dir build/model
python scripts/smoke_test.py --mlmodel build/model/RealESRGAN.mlmodel \
                             --onnx realesr-general-x4v3.onnx
xcrun coremlcompiler compile build/model/RealESRGAN.mlmodel build/model

# 2. Test and build the app
swift test
scripts/build-app.sh build/model dist
open dist/Improver.app
```

`scripts/build-app.sh` builds universal (`--arch x86_64 --arch arm64`),
assembles the `.app`, ad-hoc signs it, and verifies with `lipo` that both
slices exist and with `otool` that both declare `minos 11.0`.

GitHub Actions (`.github/workflows/build.yml`) does exactly this on a
`macos-14` runner and uploads the zipped app as an artifact. The runner
is modern because the conversion tooling needs it; the app and model it
produces target Big Sur.

## 0.5.0 improvements

Benchmark (CPU vs CPU+GPU) drives Automatic per model; tile batch
prediction with fallback; resumable 10-second video segments; HEVC
option (slow software encoding on 2013 hardware); scene-cut
detection; Vision optical-flow warp; Display P3 + alpha + EXIF/GPS
choice + PNG; pause/resume persistent queues; disk-space check;
exportable log; notification/sound; recursive folders; Finder
Service "Open in Improver"; manual update check.

## Limitations (honest list)

- **Speed on old hardware.** A 12 MP photo is ~950 tiles. On a 2013
  Intel MacBook Pro expect minutes, not seconds. The app shows tile
  progress and can be cancelled. Photos over 6 MP get a warning; over
  24 MP are refused (the ×4 output would not fit comfortably in RAM).
- **Video speed.** Every frame runs the AI model; on a 2013 Intel
  MacBook a minute of video can take very long. Start with a short
  clip, Compact (auto) model and a lower AI input quality.
- **Alpha** is carried over with a bilinear resize, not upscaled by the
  model. Semi-transparent pixels are un-premultiplied on load.
- **Color**: Display P3 photos stay Display P3; everything else sRGB.
  EXIF date/camera are kept, GPS only when you enable it. PNG lossless
  saving is available next to JPEG 95.
- **Tiles** stay 128x128: the bundled models have a fixed input size,
  so larger tiles would need reconverting every model and much more
  memory on 2013 hardware.
- **Not notarized** (see first-launch steps above): right-click the app
  -> Open -> Open once, or `xattr -dr com.apple.quarantine Improver.app`.
  Updates are checked manually with the in-app button (GitHub Releases);
  nothing is downloaded automatically.

## Credits

- **Real-ESRGAN** by Xintao Wang and contributors
  ([xinntao/Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN)),
  BSD 3-Clause. The general x4v3 model is theirs; this app just runs it.
- **Samo629** for the ONNX export
  ([Samo629/real-esrgan-onnx](https://huggingface.co/Samo629/real-esrgan-onnx))
  that the conversion starts from. Note: that repository has no model
  card stating redistribution terms for the converted artifact — see
  `THIRD-PARTY-NOTICES.md`.
- **Improver for Android** by Mika: the original app this is based on,
  including the pinned model catalog this conversion reuses.
- Core ML conversion approach and macOS app: this repository.

## License

The app code in this repository: license to be decided by the owner
before public release. Third-party model terms are in
`THIRD-PARTY-NOTICES.md` and are not covered by any license chosen here.
