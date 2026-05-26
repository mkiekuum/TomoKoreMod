<img src="assets/app_icon/TomoKoreModLogo.png" width="96" alt="TomoKoreMod logo">

# TomoKoreMod

TomoKoreMod is a macOS image, Canvas, and UgcTex conversion tool for Tomokore / Tomodachi Collection workflows. It provides a SwiftUI desktop interface and a Python conversion backend for converting between common image files and Tomokore texture formats.

## Features

- Convert images to compressed texture/canvas files.
- Convert images to uncompressed texture/canvas files.
- Convert texture/canvas files back to images.
- Supports PNG, JPG, JPEG, WEBP, BMP, and TIFF image inputs.
- Supports `.canvas`, `.canvas.zs`, `.ugctex`, and `.ugctex.zs` texture inputs.
- Includes library management for imported assets and conversion results.
- Supports Chinese and English UI.
- Supports light and dark themes.

The app has three conversion modes:

- `texture_to_png`: texture/canvas to image.
- `png_to_raw_pair`: image to uncompressed texture/canvas.
- `png_to_compressed_pair`: image to compressed texture/canvas.

Image inputs support PNG, JPG, JPEG, WEBP, BMP, and TIFF. Texture inputs support `.canvas`, `.canvas.zs`, `.ugctex`, and `.ugctex.zs`. Image inputs must be square; non-square images are not automatically cropped. Valid square images are resized to the target texture size internally.

## Use The DMG

For normal use, download the DMG from GitHub Releases:

1. Download the DMG from GitHub Releases.
2. Open `TomoKoreMod_1.0.dmg`.
3. Drag `TomoKoreMod.app` to `Applications`.
4. Launch `TomoKoreMod.app`.
5. Drag in a square image, folder, `.canvas`, `.canvas.zs`, `.ugctex`, or `.ugctex.zs` file.
6. Choose a conversion mode.
7. Click Start Conversion.

Defaults:

- Language: Chinese.
- Theme: light mode.
- Output directory: Desktop.
- Release user data: `~/Library/Application Support/TomoKoreMod/`.

Notes:

- Images must be square for image-to-texture conversions.
- The shortest side must be at least 256 pixels.
- Non-square images are rejected instead of cropped.
- The default output folder is the current user's Desktop.

The app bundle contains the backend source it needs at runtime. User settings, logs, library data, outputs, and the managed Python environment are kept outside the app bundle.

## Build From Source

```bash
python3 run.py
```

If dependencies are missing, run `bash scripts/setup_env.sh` first.

With no arguments, `run.py` opens the GUI. It tries the SwiftUI app first through Swift Package Manager and falls back to the Python tkinter GUI if needed.

## Backend Commands

```bash
python3 run.py bridge self-test
python3 run.py bridge convert --input input.file --output DESKTOP --mode texture_to_png
python3 run.py bridge convert --input input.jpg --output DESKTOP --mode png_to_raw_pair
python3 run.py bridge convert --input input.tiff --output DESKTOP --mode png_to_compressed_pair
python3 run.py bridge batch --input folder --output DESKTOP --mode texture_to_png
```

`DESKTOP` is a portable output token. It is resolved at runtime to the current user's Desktop folder and avoids storing a machine-specific path in settings.

## Build Release DMG

```bash
bash scripts/build_release_dmg.sh
```

The script builds the SwiftUI release binary, assembles `TomoKoreMod.app`, bundles the Python backend under app resources, signs the app ad hoc when possible, and creates:

```text
release/TomoKoreMod_1.0.dmg
```

The app bundle declares macOS 13.0 as the minimum system version and avoids macOS 26-only APIs.

## Tests

```bash
bash scripts/test_all.sh
```

The test script checks Python syntax, backend self-test, conversion behavior, settings defaults and persistence, source path hygiene, Swift build, and release artifacts when `EXPECT_RELEASE_ARTIFACTS=1` is set.

## Repository Hygiene

Generated files are ignored by `.gitignore`, including local virtual environments, runtime data folders, build folders, app bundles, release folders, and DMG files.

Before publishing source code, run:

```bash
bash scripts/clean_generated.sh
bash scripts/test_all.sh
```

Chinese usage notes are available in [docs/USAGE_zh.md](docs/USAGE_zh.md).

## License

MIT. See [LICENSE](LICENSE).
