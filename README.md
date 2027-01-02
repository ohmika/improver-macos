# Improver for macOS

Photo restoration and canvas expansion with the same AI models as
Improver Android 1.1.6, running fully on your Mac (photos + video). Built for
older hardware: the app targets **macOS 11 (Big Sur)** and is a universal
binary (Intel x86_64 + Apple Silicon arm64), so it runs on a late-2013
MacBook Pro as well as on current Macs. Current version: see the
`VERSION` file (the single version source; it is injected into the
app and shown in the app header and About panel).

Honest platform split: the upscaling models are NeuralNetwork Core ML
models that run on macOS 11. The optional GFPGAN (faces) and LaMa
(canvas expansion) models are ML Program models with a **macOS 13**
deployment target, so those two features need macOS 13 or newer; on
macOS 11/12 faces are skipped and expansion uses a blurred fallback.

This is the macOS companion to [Improver for Android](https://github.com/ohmika),
by Mika. Same idea, same model family, native SwiftUI + Core ML.

## What it does

- Photo page in the same order as Android: optional restoration models
  (LaMa, GFPGAN), upscaling models (Real-ESRGAN x4plus default,
  QuickSRNet Turbo, Real-ESRGAN General x4v3 Compact, x4plus Quality —
  Quality's weights are byte-identical to x4plus, so it is an alias
  sharing the one bundled x4plus model, not a second copy),
  execution choice (Automatic / CPU+GPU / CPU via Core ML; there is
  no separate "GPU only" because Core ML maps that to the same
  CPU+GPU compute units),
  single photo or batch up to 100, analysis, AI size, GFPGAN faces,
  detail/sharpness sliders, canvas expansion (+15/+25/+40% and ratios),
  before/after comparison, automatic JPEG save to Downloads/Improver.
- Video page in the same order as Android: auto/manual model, single
  video or batch up to 100, output scale 1x/2x/4x (8.3 MP cap), AI
  input quality, detail/sharpness, preview compare, one acceleration
  choice, hybrid pipeline, optional optical-flow/temporal/
  denoise/motion-adaptive stages, progress + cancel, remaining-time estimate, duplicate/static frames reuse the previous result instead of re-running the AI, and idle sleep is held off during processing. Frames are
  decoded with AVFoundation, enhanced per frame with the bundled
  Core ML models, encoded as H.264 MP4 (max 60 fps) with audio tracks
  copied through unchanged, saved to Downloads/Improver.
- 8 theme colors (lime default) and EN/NL language toggle, English default.
- Models are converted to Core ML in CI and bundled, so no downloads.
- No network use except the manual update check, no accounts, no tracking. Everything runs locally.
- Tiled inference: the model takes fixed 128×128 tiles with 16 px overlap,
  feather-blended. The working copy of a photo is capped at 2048 px on
  the longest side before AI processing (the app shows the original
  size, the cap, and the expected output size), and restore output is
  refused above a 40-megapixel safety limit.

## Why Core ML and not ONNX Runtime?

Modern ONNX Runtime requires macOS 13.3 or newer, which a late-2013
MacBook Pro cannot run (Big Sur 11 is its last macOS). Core ML is built
into macOS 11, so CI converts the model to Core ML instead.

Two format details matter for Big Sur:

- The upscaling models are converted to **NeuralNetwork format**
  (`.mlmodel` → `.mlmodelc`) with a macOS 11 deployment target.
  GFPGAN and LaMa are the exception: they are ML Program
  (`.mlpackage`) models targeting **macOS 13**, because their graphs
  do not convert to the NeuralNetwork backend; those two features
  therefore need macOS 13+ (see the platform split above).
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
Gatekeeper will block the first launch after downloading:

- **macOS Sequoia (15) or newer:** try to open the app once, then go
  to **System Settings → Privacy & Security**, scroll to the message
  about Improver, and choose **Open Anyway** (right-click → Open no
  longer bypasses Gatekeeper there).
- **macOS Sonoma (14) and older:** right-click the app → **Open** →
  **Open**.

Removing the quarantine flag with
`xattr -dr com.apple.quarantine Improver.app` also works, but treat
that as a last resort: it disables the check instead of approving
this one app.

## Build it yourself

Requirements: a Mac with Xcode (any recent version; the deployment
target is macOS 11 regardless), Python 3.11 for the conversion step.

```sh
# 1. Download the pinned x4v3 model (see table above) and convert
#    every model. convert_model.py converts x4v3 itself and then
#    calls convert_models.py, which downloads the other pinned
#    models (x4plus, QuickSRNetSmall, GFPGAN, LaMa) with SHA-256
#    verification and converts them into the same directory.
#    "Quality" needs no file of its own: it aliases x4plus.
pip install "coremltools==7.2" "torch==2.2.0" "numpy==1.26.4" \
            "onnx==1.16.1" "onnxruntime==1.18.0" "pillow>=10,<11"
python scripts/convert_model.py --onnx realesr-general-x4v3.onnx --out-dir build/model
python scripts/smoke_test.py --mlmodel build/model/RealESRGAN.mlmodel \
                             --onnx realesr-general-x4v3.onnx
# Optional: precompile x4v3 (the app also compiles the .mlmodel
# locally when no usable .mlmodelc is bundled).
xcrun coremlcompiler compile build/model/RealESRGAN.mlmodel build/model

# 2. Test and build the app. build-app.sh requires all converted
#    models in build/model (RealESRGAN, RealESRGANx4plus,
#    QuickSRNetSmall, GFPGAN, LaMa) and fails loudly when one is
#    missing; converting only x4v3 is not enough to build the app.
swift test
scripts/build-app.sh build/model dist
open dist/Improver.app
```

`scripts/build-app.sh` reads the version from `VERSION`, injects it
into `Info.plist`, builds universal (`--arch x86_64 --arch arm64`),
assembles the `.app` (including `THIRD-PARTY-NOTICES.md` and the
changelog), ad-hoc signs it, and verifies with `lipo` that both
slices exist and with `otool` that both declare `minos 11.0`.

GitHub Actions does exactly this on a modern macOS runner and uploads
the zipped app as an artifact. The runner is modern because the
conversion tooling needs it; the app it produces targets Big Sur
(the GFPGAN/LaMa models inside it target macOS 13, see above).

## 0.6.1 improvements

See `CHANGELOG-0.6.1.md` (also bundled inside the app). Audit-fix
release: NaN safety, tighter video validation, decode-at-cap,
benchmark/batch honesty, cold-start Open With, CI token split.

## 0.6.0 improvements

See `CHANGELOG-0.6.0.md` (also bundled inside the app, under
Help → What's new). In short: bit-identical pixel optimisations
(sliding-window blur, LUTs, row parallelism above a size
threshold, balanced batch groups — no speed gain claimed without
a measurement on the target Mac), ABBA benchmarks with paired
ratio and method/macOS/model/settings/thermal provenance,
Settings window (⌘,) with live menu language, immediate
validated persistence, accessibility (whole radio rows, headers,
announcements, named remove buttons, help), 1100 pt content cap,
and video integrity (tail-segment merge, final source-vs-output
validation, PTS/drop counting, extra-track/>60fps/resample/
downmix/fallback warnings, cancellable merge, content-hash
resume fingerprint schema 3, interim audio-once boundary rule).

## 0.5.2 improvements

See `CHANGELOG-0.5.2.md`.

## 0.5.1 improvements

Compare preview defaults to a 1:1 centre crop (no smoothing) with a
slider, so the difference is visible; tile progress during video
processing and preview; separate video benchmark (whole frames)
with progress, next to the photo benchmark, both with progress bars
and cancel.

## 0.5.0 improvements

Benchmark (CPU vs CPU+GPU) drives Automatic per model; tile batch
prediction with fallback; resumable 10-second video segments; HEVC
option (slow software encoding on 2013 hardware); scene-cut
detection; Vision optical-flow warp; Display P3 + alpha + EXIF/GPS
choice + PNG; pause/resume persistent queues; disk-space check;
exportable log; notification/sound; recursive folders; Finder
Service "Open in Improver"; manual update check.

## Limitations (honest list)

- **Speed on old hardware.** On a 2013 Intel MacBook Pro expect
  minutes, not seconds, for a large photo. The app shows tile
  progress and can be cancelled. The working copy is capped at
  2048 px on the longest side before AI processing, the AI size
  setting caps it further, and restore output above 40 megapixels
  is refused by a safety limit.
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
- **Not notarized** (see first-launch steps above): on macOS Sequoia
  or newer approve it under System Settings → Privacy & Security →
  Open Anyway; on older macOS right-click → Open → Open once.
  Updates are checked manually with the in-app button (GitHub Releases);
  nothing is downloaded automatically.
- **GFPGAN/LaMa need macOS 13+** (ML Program models); the upscalers
  run on macOS 11. MKV/WebM/AVI videos cannot be read by
  AVFoundation and are refused with that explanation.
- **Segmented video audio** is copied per segment with a
  one-owner boundary rule and nominal merge trimming (0.6.0
  interim); a full audio-once redesign still needs device
  testing. Final output is validated against the source either
  way, so a broken merge fails loudly instead of delivering.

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
