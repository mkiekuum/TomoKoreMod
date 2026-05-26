#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
if [[ -z "${PYTHON_BIN:-}" && -x "$PROJECT_ROOT/.venv/bin/python" ]]; then
  PYTHON_BIN="$PROJECT_ROOT/.venv/bin/python"
else
  PYTHON_BIN="${PYTHON_BIN:-python3}"
fi
STATUS=0

cd "$PROJECT_ROOT"

run_step() {
  local name="$1"
  shift
  echo "== $name =="
  if "$@"; then
    echo "$name: pass"
  else
    echo "$name: fail"
    STATUS=1
  fi
}

py_compile_check() {
  "$PYTHON_BIN" -m py_compile run.py app/*.py python_core/*.py scripts/debug_edge_cleanup.py
}

self_test_check() {
  "$PYTHON_BIN" run.py bridge self-test
}

file_type_path_object_tests() {
  "$PYTHON_BIN" - <<'PY'
from pathlib import Path
from python_core.file_type import detect_file_type

assert detect_file_type(Path("a.canvas.zs")) == "canvas_zs"
assert detect_file_type(Path("a.ugctex.zs")) == "ugctex_zs"
assert detect_file_type(Path("a.canvas")) == "canvas_raw"
assert detect_file_type(Path("a.ugctex")) == "ugctex_raw"
assert detect_file_type(Path("a.png")) == "image_png"
assert detect_file_type(Path("a.jpg")) == "image_jpeg"
assert detect_file_type(Path("a.jpeg")) == "image_jpeg"
assert detect_file_type(Path("a.webp")) == "image_webp"
assert detect_file_type(Path("a.bmp")) == "image_bmp"
assert detect_file_type(Path("a.tif")) == "image_tiff"
assert detect_file_type(Path("a.tiff")) == "image_tiff"
assert detect_file_type(Path("a.txt")) == "unsupported"

print("file_type Path object test: pass")
PY
}

png_conversion_tests() {
  "$PYTHON_BIN" - <<'PY'
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

root = Path.cwd()
python = sys.executable
temp_dir = Path(tempfile.mkdtemp(prefix="tomokore_test_", dir=root / "data" / "temp"))

def run_bridge(*args):
  completed = subprocess.run(
    [python, "run.py", "bridge", *args],
    cwd=root,
    text=True,
    capture_output=True,
    timeout=120,
  )
  try:
    payload = json.loads(completed.stdout)
  except json.JSONDecodeError as exc:
    raise AssertionError(f"bridge stdout was not JSON: {completed.stdout}\nstderr: {completed.stderr}") from exc
  return completed.returncode, payload

try:
  # file type detection
  from python_core.file_type import detect_file_type

  assert detect_file_type(Path("a.canvas.zs")) == "canvas_zs"
  assert detect_file_type(Path("b.ugctex.zs")) == "ugctex_zs"
  assert detect_file_type(Path("c.canvas")) == "canvas_raw"
  assert detect_file_type(Path("d.ugctex")) == "ugctex_raw"
  assert detect_file_type(Path("e.png")) == "image_png"
  assert detect_file_type(Path("f.jpg")) == "image_jpeg"
  assert detect_file_type(Path("g.jpeg")) == "image_jpeg"
  assert detect_file_type(Path("h.webp")) == "image_webp"
  assert detect_file_type(Path("i.bmp")) == "image_bmp"
  assert detect_file_type(Path("j.tif")) == "image_tiff"
  assert detect_file_type(Path("k.tiff")) == "image_tiff"
  assert detect_file_type(Path("a.txt")) == "unsupported"
  print("file type detection: pass")

  # prepare images
  square = temp_dir / "square_512.png"
  square_256 = temp_dir / "square_256.png"
  small_square = temp_dir / "small_128.png"
  nonsquare = temp_dir / "nonsquare_555x904.jpg"
  output_dir = temp_dir / "outputs"
  output_dir.mkdir(parents=True)

  Image.new("RGBA", (512, 512), (255, 0, 0, 255)).save(square)
  Image.new("RGBA", (256, 256), (255, 128, 0, 255)).save(square_256)
  Image.new("RGBA", (128, 128), (255, 0, 255, 255)).save(small_square)
  Image.new("RGB", (555, 904), (0, 255, 0)).save(nonsquare, format="JPEG")

  # create additional image formats
  jpg = temp_dir / "square_512.jpg"
  Image.new("RGB", (512, 512), (0, 0, 255)).save(jpg, format="JPEG")
  jpeg = temp_dir / "square_512.jpeg"
  Image.new("RGB", (512, 512), (0, 0, 200)).save(jpeg, format="JPEG")
  bmp = temp_dir / "square_512.bmp"
  Image.new("RGB", (512, 512), (0, 0, 255)).save(bmp, format="BMP")
  tif = temp_dir / "square_512.tif"
  Image.new("RGB", (512, 512), (0, 0, 255)).save(tif, format="TIFF")
  tiff = temp_dir / "square_512.tiff"
  Image.new("RGB", (512, 512), (0, 0, 255)).save(tiff, format="TIFF")
  # webp may not be supported in all Pillow builds
  webp = temp_dir / "square_512.webp"
  try:
    Image.new("RGBA", (512, 512), (123, 123, 123, 255)).save(webp, format="WEBP")
    has_webp = True
  except Exception:
    has_webp = False

  # png_to_raw_pair
  _, raw_pair = run_bridge("convert", "--input", str(square), "--output", str(output_dir), "--mode", "png_to_raw_pair")
  assert raw_pair.get("ok")
  outputs = raw_pair.get("outputs", [])
  assert any(o.get("file_type") == "canvas_raw" and o.get("ok") for o in outputs)
  assert any(o.get("file_type") == "ugctex_raw" and o.get("ok") for o in outputs)
  canvas_path = next(o.get("output") for o in outputs if o.get("file_type") == "canvas_raw")
  ugctex_path = next(o.get("output") for o in outputs if o.get("file_type") == "ugctex_raw")
  assert Path(canvas_path).exists()
  assert Path(ugctex_path).exists()
  assert Path(canvas_path).stat().st_size == 262144
  assert Path(ugctex_path).stat().st_size == 131072
  print("png_to_raw_pair test: pass")

  # 256x256 source is allowed for UgcTex and must log the 512x512 upscale.
  _, raw_pair_256 = run_bridge("convert", "--input", str(square_256), "--output", str(output_dir), "--mode", "png_to_raw_pair", "--output-name", "square256")
  assert raw_pair_256.get("ok"), raw_pair_256
  assert any("resized from 256x256 to 512x512" in (o.get("message") or "") for o in raw_pair_256.get("outputs", [])), raw_pair_256
  print("256 to UgcTex resize log test: pass")

  # test other image formats for raw pair
  for img in [jpg, jpeg, bmp, tif, tiff] + ([webp] if has_webp else []):
    _, res = run_bridge("convert", "--input", str(img), "--output", str(output_dir), "--mode", "png_to_raw_pair")
    assert res.get("ok")
  print("image formats to raw pair: pass")

  # png_to_compressed_pair
  _, comp_pair = run_bridge("convert", "--input", str(square), "--output", str(output_dir), "--mode", "png_to_compressed_pair")
  assert comp_pair.get("ok")
  outputs = comp_pair.get("outputs", [])
  canvas_zs = next(o.get("output") for o in outputs if o.get("file_type") == "canvas_zs")
  ugctex_zs = next(o.get("output") for o in outputs if o.get("file_type") == "ugctex_zs")
  assert Path(canvas_zs).exists()
  assert Path(ugctex_zs).exists()
  with open(canvas_zs, "rb") as f:
    assert f.read(4) == bytes.fromhex("28b52ffd")
  with open(ugctex_zs, "rb") as f:
    assert f.read(4) == bytes.fromhex("28b52ffd")
  import zstandard as zstd
  dec_canvas = zstd.ZstdDecompressor().decompress(Path(canvas_zs).read_bytes())
  dec_ugctex = zstd.ZstdDecompressor().decompress(Path(ugctex_zs).read_bytes())
  assert len(dec_canvas) == 262144
  assert len(dec_ugctex) == 131072
  print("png_to_compressed_pair test: pass")

  _, jpg_comp_pair = run_bridge("convert", "--input", str(jpg), "--output", str(output_dir), "--mode", "png_to_compressed_pair", "--output-name", "jpg_compressed")
  assert jpg_comp_pair.get("ok")
  jpg_outputs = jpg_comp_pair.get("outputs", [])
  jpg_canvas_zs = next(o.get("output") for o in jpg_outputs if o.get("file_type") == "canvas_zs")
  jpg_ugctex_zs = next(o.get("output") for o in jpg_outputs if o.get("file_type") == "ugctex_zs")
  assert Path(jpg_canvas_zs).exists()
  assert Path(jpg_ugctex_zs).exists()
  with open(jpg_canvas_zs, "rb") as f:
    assert f.read(4) == bytes.fromhex("28b52ffd")
  with open(jpg_ugctex_zs, "rb") as f:
    assert f.read(4) == bytes.fromhex("28b52ffd")
  assert len(zstd.ZstdDecompressor().decompress(Path(jpg_canvas_zs).read_bytes())) == 262144
  assert len(zstd.ZstdDecompressor().decompress(Path(jpg_ugctex_zs).read_bytes())) == 131072
  print("image to compressed pair test: pass")

  # texture_to_png from .zs
  _, tex_canvas_png = run_bridge("convert", "--input", canvas_zs, "--output", str(output_dir), "--mode", "texture_to_png")
  _, tex_ugctex_png = run_bridge("convert", "--input", ugctex_zs, "--output", str(output_dir), "--mode", "texture_to_png")
  assert any(o.get("ok") for o in tex_canvas_png.get("outputs", []) ) or tex_canvas_png.get("ok")
  assert any(o.get("ok") for o in tex_ugctex_png.get("outputs", []) ) or tex_ugctex_png.get("ok")
  print("texture_to_png test: pass")

  # non-square rejection
  _, bad_raw = run_bridge("convert", "--input", str(nonsquare), "--output", str(output_dir), "--mode", "png_to_raw_pair")
  assert not bad_raw.get("ok")
  assert any("image must be square" in (o.get("error") or "") for o in bad_raw.get("outputs", [])) or "image must be square" in (bad_raw.get("error") or "")
  _, bad_comp = run_bridge("convert", "--input", str(nonsquare), "--output", str(output_dir), "--mode", "png_to_compressed_pair")
  assert not bad_comp.get("ok")
  assert any("image must be square" in (o.get("error") or "") for o in bad_comp.get("outputs", [])) or "image must be square" in (bad_comp.get("error") or "")
  print("non-square image rejection test: pass")

  # small square rejection
  _, small_raw = run_bridge("convert", "--input", str(small_square), "--output", str(output_dir), "--mode", "png_to_raw_pair")
  assert not small_raw.get("ok")
  assert any("image minimum side must be at least 256" in (o.get("error") or "") for o in small_raw.get("outputs", [])) or "image minimum side must be at least 256" in (small_raw.get("error") or "")
  print("small square image rejection test: pass")

  # fake .zs rejection
  fake_canvas_zs = temp_dir / "fake.canvas.zs"
  fake_canvas_zs.write_bytes(b"\x00" * 100)
  _, fake_res = run_bridge("convert", "--input", str(fake_canvas_zs), "--output", str(output_dir), "--mode", "texture_to_png")
  # should report not zstd-compressed
  ok = any("not zstd-compressed" in (o.get("error") or "") for o in fake_res.get("outputs", [])) or "not zstd-compressed" in (fake_res.get("error") or "")
  assert ok
  print("fake .zs rejection test: pass")

  # output name test
  _, out_named = run_bridge("convert", "--input", str(square), "--output", str(output_dir), "--mode", "png_to_raw_pair", "--output-name", "CustomName")
  outputs = out_named.get("outputs", [])
  assert any(str(Path(o.get("output")).name).startswith("CustomName") for o in outputs if o.get("ok"))
  print("output name test: pass")

finally:
  shutil.rmtree(temp_dir, ignore_errors=True)
PY
}

transparent_edge_cleanup_tests() {
  "$PYTHON_BIN" - <<'PY'
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from python_core.image_processing import (
  GAME_ALPHA_METHOD,
  GAME_ALPHA_THRESHOLD,
  binary_alpha_for_game,
  clean_binary_alpha_mask,
  prepare_game_rgba,
  prepare_opaque_rgb_layer_and_alpha_mask,
)
from python_core.swizzle_tools import CANVAS_SIZE, SWIZZLE_MODE, nsw_deswizzle

root = Path.cwd()
python = sys.executable
temp_dir = Path(tempfile.mkdtemp(prefix="tomokore_edge_test_", dir=root / "data" / "temp"))

def run_bridge(*args):
  completed = subprocess.run(
    [python, "run.py", "bridge", *args],
    cwd=root,
    text=True,
    capture_output=True,
    timeout=120,
  )
  try:
    payload = json.loads(completed.stdout)
  except json.JSONDecodeError as exc:
    raise AssertionError(f"bridge stdout was not JSON: {completed.stdout}\nstderr: {completed.stderr}") from exc
  assert completed.returncode == 0, completed.stderr
  return payload

def output_for(payload, file_type):
  outputs = payload.get("outputs", [])
  for output in outputs:
    if output.get("file_type") == file_type and output.get("ok"):
      return Path(output["output"])
  raise AssertionError(f"Missing output for {file_type}: {payload}")

def alpha_array(image):
  return np.asarray(image.convert("RGBA"), dtype=np.uint8)[..., 3]

def unique_alpha_values(image):
  return {int(value) for value in np.unique(alpha_array(image))}

def assert_binary_alpha_image(image, label):
  values = unique_alpha_values(image)
  assert values.issubset({0, 255}) and 255 in values, f"{label} alpha values must be binary, got {sorted(values)}"
  return values

def neighbor_count(mask):
  padded = np.pad(mask.astype(np.uint8), 1, mode="constant", constant_values=0)
  return (
    padded[:-2, :-2] + padded[:-2, 1:-1] + padded[:-2, 2:] +
    padded[1:-1, :-2] + padded[1:-1, 2:] +
    padded[2:, :-2] + padded[2:, 1:-1] + padded[2:, 2:]
  )

def count_enclosed_transparent_holes(alpha):
  opaque = alpha == 255
  return int(((alpha == 0) & (neighbor_count(opaque) == 8)).sum())

def count_isolated_opaque_specks(alpha):
  opaque = alpha == 255
  return int((opaque & (neighbor_count(opaque) <= 1)).sum())

try:
  source = temp_dir / "transparent_edge_1024.png"
  output_dir = temp_dir / "outputs"
  output_dir.mkdir(parents=True)

  high_res = Image.new("RGBA", (4096, 4096), (0, 0, 0, 0))
  draw = ImageDraw.Draw(high_res)
  draw.ellipse((768, 768, 3328, 3328), fill=(126, 76, 38, 255))
  antialiased = high_res.resize((1024, 1024), Image.Resampling.LANCZOS)
  contaminated = np.array(antialiased, dtype=np.uint8)
  contaminated[contaminated[..., 3] == 0, :3] = 0
  contaminated[(contaminated[..., 3] > 0) & (contaminated[..., 3] <= 4), :3] = 0
  contaminated[512:514, 512:514, 3] = 0
  contaminated[512:514, 512:514, :3] = 0
  contaminated[24, 24] = (126, 76, 38, 255)
  Image.fromarray(contaminated).save(source)

  with Image.open(source) as image:
    opaque_rgb_image, alpha_mask = prepare_opaque_rgb_layer_and_alpha_mask(image, (512, 512))
    binary_alpha = binary_alpha_for_game(alpha_mask)
    dither_alpha = binary_alpha_for_game(alpha_mask, method="dither", threshold=GAME_ALPHA_THRESHOLD)
    final = prepare_game_rgba(image, (512, 512))

  synthetic_mask = Image.new("L", (16, 16), 0)
  synthetic_array = np.asarray(synthetic_mask, dtype=np.uint8).copy()
  synthetic_array[4:12, 4:12] = 255
  synthetic_array[8, 8] = 0
  synthetic_array[1, 1] = 255
  cleaned_mask = clean_binary_alpha_mask(Image.fromarray(synthetic_array))
  cleaned_array = np.asarray(cleaned_mask, dtype=np.uint8)
  threshold_clean_mask = binary_alpha_for_game(Image.fromarray(synthetic_array), method="threshold_clean", threshold=GAME_ALPHA_THRESHOLD)
  threshold_clean_array = np.asarray(threshold_clean_mask, dtype=np.uint8)
  assert cleaned_array[8, 8] == 255, "small transparent hole must be repaired"
  assert cleaned_array[1, 1] == 0, "isolated opaque speck must be removed"
  assert threshold_clean_array[8, 8] == 255, "threshold_clean must repair small transparent holes"
  assert threshold_clean_array[1, 1] == 0, "threshold_clean must remove isolated opaque specks"

  opaque_alpha = alpha_array(opaque_rgb_image)
  assert set(np.unique(opaque_alpha)) == {255}, "opaque_rgb_image alpha must be all 255"

  alpha_mask_array = np.asarray(alpha_mask.convert("L"), dtype=np.uint8)
  alpha_mask_values = {int(value) for value in np.unique(alpha_mask_array)}
  assert len(alpha_mask_values) > 2, f"alpha_mask must keep multiple alpha levels, got {sorted(alpha_mask_values)}"
  assert any(0 < value < 255 for value in alpha_mask_values), "alpha_mask must keep resized semi-transparent edge levels"

  binary_values = {int(value) for value in np.unique(np.asarray(binary_alpha, dtype=np.uint8))}
  assert binary_values.issubset({0, 255}), f"binary alpha values must be 0/255, got {sorted(binary_values)}"
  dither_values = {int(value) for value in np.unique(np.asarray(dither_alpha, dtype=np.uint8))}
  assert dither_values.issubset({0, 255}), f"dither alpha values must still be 0/255, got {sorted(dither_values)}"
  assert GAME_ALPHA_METHOD == "threshold_clean", f"default alpha method must be threshold_clean, got {GAME_ALPHA_METHOD}"

  final_alpha = alpha_array(final)
  final_values = assert_binary_alpha_image(final, "prepare_game_rgba")
  assert final_alpha[0, 0] == 0, "Fully transparent corner must remain transparent"
  assert final_alpha[256, 256] == 255, "Opaque subject center must remain opaque"
  assert count_enclosed_transparent_holes(final_alpha) == 0, "Final alpha should not contain enclosed transparent holes"
  assert count_isolated_opaque_specks(final_alpha) == 0, "Final alpha should not contain isolated opaque specks"
  transparent_rgb = np.asarray(final.convert("RGBA"), dtype=np.uint8)[final_alpha == 0, :3]
  transparent_mean = transparent_rgb.mean(axis=0)
  assert float(transparent_mean.mean()) > 24, f"transparent RGB mean is too close to black: {transparent_mean}"
  print(
    "game alpha pipeline: "
    f"opaque alpha={sorted(set(np.unique(opaque_alpha)))}, "
    f"alpha_mask unique count={len(alpha_mask_values)}, "
    f"final alpha={sorted(final_values)}, "
    f"holes={count_enclosed_transparent_holes(final_alpha)}, "
    f"specks={count_isolated_opaque_specks(final_alpha)}, "
    f"transparent RGB mean={[round(float(v), 2) for v in transparent_mean]}"
  )

  raw_pair = run_bridge("convert", "--input", str(source), "--output", str(output_dir), "--mode", "png_to_raw_pair")
  assert raw_pair.get("ok"), raw_pair
  assert any("Applied game binary alpha conversion using threshold_clean mask cleanup" in (output.get("message") or "") for output in raw_pair.get("outputs", [])), raw_pair
  canvas = output_for(raw_pair, "canvas_raw")
  ugctex = output_for(raw_pair, "ugctex_raw")
  assert canvas.exists(), canvas
  assert ugctex.exists(), ugctex

  canvas_rgba = nsw_deswizzle(canvas.read_bytes(), CANVAS_SIZE, (1, 1), 4, SWIZZLE_MODE)
  canvas_image = Image.frombytes("RGBA", CANVAS_SIZE, canvas_rgba, "raw", "RGBA")
  canvas_values = assert_binary_alpha_image(canvas_image, "raw canvas")
  assert canvas_values.issubset({0, 255}), f"raw canvas alpha values must be 0/255, got {sorted(canvas_values)}"
  canvas_alpha = alpha_array(canvas_image)
  assert count_enclosed_transparent_holes(canvas_alpha) == 0, "Raw canvas should not contain enclosed transparent holes"
  assert count_isolated_opaque_specks(canvas_alpha) == 0, "Raw canvas should not contain isolated opaque specks"
  print(f"raw canvas binary alpha values: {sorted(canvas_values)}")

  compressed_pair = run_bridge("convert", "--input", str(source), "--output", str(output_dir), "--mode", "png_to_compressed_pair")
  assert compressed_pair.get("ok"), compressed_pair
  assert any("Applied game binary alpha conversion using threshold_clean mask cleanup" in (output.get("message") or "") for output in compressed_pair.get("outputs", [])), compressed_pair
  canvas_zs = output_for(compressed_pair, "canvas_zs")
  ugctex_zs = output_for(compressed_pair, "ugctex_zs")
  assert canvas_zs.exists(), canvas_zs
  assert ugctex_zs.exists(), ugctex_zs
  print("compressed pair generation test: pass")
  print("transparent edge cleanup test: pass")
finally:
  shutil.rmtree(temp_dir, ignore_errors=True)
PY
}

settings_persistence_tests() {
  "$PYTHON_BIN" - <<'PY'
import json
import subprocess
import sys
from pathlib import Path

root = Path.cwd()
python = sys.executable
settings_path = root / "data" / "settings.json"

def run_bridge(*args):
  completed = subprocess.run(
    [python, "run.py", "bridge", *args],
    cwd=root,
    text=True,
    capture_output=True,
    timeout=120,
  )
  try:
    payload = json.loads(completed.stdout)
  except json.JSONDecodeError as exc:
    raise AssertionError(f"bridge stdout was not JSON: {completed.stdout}\nstderr: {completed.stderr}") from exc
  assert completed.returncode == 0, completed.stderr
  return payload

before = run_bridge("get-settings")
assert before.get("ok")
original = before.get("settings", {})

try:
  payload = dict(original)
  payload.update({
    "language": "zh",
    "theme": "light",
    "libraryViewMode": "list",
  })
  save_res = run_bridge("save-settings", "--json", json.dumps(payload, ensure_ascii=False))
  assert save_res.get("ok")

  after = run_bridge("get-settings")
  assert after.get("ok")
  saved = after.get("settings", {})
  assert saved.get("language") == "zh", saved
  assert saved.get("theme") == "light", saved
  assert saved.get("libraryViewMode") == "list", saved

  text = settings_path.read_text(encoding="utf-8")
  assert '\n  "language"' in text and '\n  "theme"' in text, text
  print("settings persistence test: pass")
finally:
  if original:
    run_bridge("save-settings", "--json", json.dumps(original, ensure_ascii=False))
PY
}

default_settings_tests() {
  "$PYTHON_BIN" - <<'PY'
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path.cwd()
python = sys.executable
user_data = Path(tempfile.mkdtemp(prefix="tomokore_defaults_"))
env = os.environ.copy()
env["TOMOKOREMOD_BACKEND_ROOT"] = str(root)
env["TOMOKOREMOD_MODE"] = "release"
env["TOMOKOREMOD_USER_DATA_DIR"] = str(user_data)

try:
  completed = subprocess.run(
    [python, "run.py", "bridge", "get-settings"],
    cwd=root,
    env=env,
    text=True,
    capture_output=True,
    timeout=120,
  )
  payload = json.loads(completed.stdout)
  assert completed.returncode == 0, completed.stderr
  settings = payload.get("settings", {})
  assert settings.get("language") == "zh", settings
  assert settings.get("theme") == "light", settings
  assert settings.get("outputDirectory") == "DESKTOP", settings
  assert settings.get("defaultConversionMode") == "png_to_compressed_pair", settings
  print("default settings test: pass")
finally:
  shutil.rmtree(user_data, ignore_errors=True)
PY
}

hardcoded_path_tests() {
  "$PYTHON_BIN" - <<'PY'
from pathlib import Path

root = Path.cwd()
bad_user_marker = "peng" + "kai" + "wen"
markers = [
  bad_user_marker,
  "/" + "Users" + "/" + bad_user_marker,
  "Ryujinx" + "/" + "bis" + "/" + "user" + "/" + "save",
  "Desktop" + "/" + "TomoKoreMod",
]
source_paths = [
  root / ".gitignore",
  root / "CHANGELOG.md",
  root / "LICENSE",
  root / "README.md",
  root / "requirements.txt",
  root / "run.py",
  root / "app",
  root / "docs",
  root / "python_core",
  root / "scripts",
  root / "swift_app" / "Package.swift",
  root / "swift_app" / "Sources",
  root / "data" / "settings.json",
]
skip_names = {"__pycache__", ".build", ".venv"}
offenders = []
for base in source_paths:
  if not base.exists():
    continue
  files = [base] if base.is_file() else [p for p in base.rglob("*") if p.is_file() and not any(part in skip_names for part in p.parts)]
  for path in files:
    try:
      text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
      continue
    for marker in markers:
      if marker in text:
        offenders.append(str(path.relative_to(root)))
        break
assert not offenders, "hardcoded path markers found in source files: " + ", ".join(sorted(set(offenders)))
print("hardcoded path test: pass")
PY
}

release_artifact_tests() {
  if [[ "${EXPECT_RELEASE_ARTIFACTS:-0}" != "1" ]]; then
    echo "release artifact tests: skipped"
    return 0
  fi
  test -f "$PROJECT_ROOT/release/TomoKoreMod_1.0.dmg"
  test ! -d "$PROJECT_ROOT/release/TomoKoreMod.app"
  test ! -d "$PROJECT_ROOT/release/dmg_stage"
  if find "$PROJECT_ROOT/release" -maxdepth 1 -type f ! -name 'TomoKoreMod_1.0.dmg' | grep -q .; then
    echo "Unexpected files in release directory" >&2
    return 1
  fi
  if find "$PROJECT_ROOT/release" -mindepth 1 -maxdepth 1 -type d | grep -q .; then
    echo "Unexpected directories in release directory" >&2
    return 1
  fi
  hdiutil verify "$PROJECT_ROOT/release/TomoKoreMod_1.0.dmg" >/dev/null
  echo "release artifact tests: pass"
}

swift_build_check() {
  cd "$PROJECT_ROOT/swift_app"
  swift build
}

cleanup_generated() {
  cd "$PROJECT_ROOT"
  rm -rf temp
  find . -maxdepth 1 -type d \( -name '*_smoke' -o -name 'edge_debug*' \) -exec rm -rf {} +
  find . -path './.venv' -prune -o -type d -name __pycache__ -prune -exec rm -rf {} +
  find . -path './.venv' -prune -o -type f \( -name '*.pyc' -o -name '.DS_Store' -o -iname '*.dll' -o -iname '*.pyd' \) -delete
  for runtime_dir in data/temp data/logs data/outputs; do
    if [[ -d "$runtime_dir" ]]; then
      find "$runtime_dir" -mindepth 1 -delete
    fi
  done
}

run_step "py_compile" py_compile_check
run_step "self-test" self_test_check
run_step "file_type Path object" file_type_path_object_tests
run_step "conversion & zs tests" png_conversion_tests
run_step "transparent edge cleanup" transparent_edge_cleanup_tests
run_step "default settings" default_settings_tests
run_step "settings persistence" settings_persistence_tests
run_step "hardcoded path scan" hardcoded_path_tests
run_step "Swift build" swift_build_check
run_step "release artifacts" release_artifact_tests
cleanup_generated

exit "$STATUS"