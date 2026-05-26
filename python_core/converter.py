from __future__ import annotations

import tempfile
from pathlib import Path
from typing import Dict, Iterable, List, Optional

from .dds_tools import make_temp_dds_from_bytes, safe_output_path, validate_file_size, data_dir, ensure_data_dirs
from .image_processing import (
    GAME_ALPHA_METHOD,
    GAME_ALPHA_THRESHOLD,
    load_image_rgba,
    prepare_game_rgba,
    validate_square_and_min_size,
)
from .swizzle_tools import (
    CANVAS_RAW_SIZE,
    CANVAS_SIZE,
    SWIZZLE_MODE,
    UGCTEX_RAW_SIZE,
    UGCTEX_SIZE,
    nsw_deswizzle,
    nsw_swizzle,
)

from .file_type import detect_file_type
from . import zs_tools


# New high-level modes
MODE_TEXTURE_TO_PNG = "texture_to_png"
MODE_PNG_TO_RAW_PAIR = "png_to_raw_pair"
MODE_PNG_TO_COMPRESSED_PAIR = "png_to_compressed_pair"

MODE_LABELS = {
    "Texture/Canvas to Image": MODE_TEXTURE_TO_PNG,
    "Image to Uncompressed Texture/Canvas": MODE_PNG_TO_RAW_PAIR,
    "Image to Compressed Texture/Canvas": MODE_PNG_TO_COMPRESSED_PAIR,
}

EDGE_BLEED_ITERATIONS = 8
EDGE_ALPHA_THRESHOLD = 8
EDGE_CLEANUP_MESSAGE = f"Applied game binary alpha conversion using {GAME_ALPHA_METHOD} mask cleanup."
DXT_EDGE_CLEANUP_MESSAGE = "DDS/DXT output uses binary alpha from the cleaned game RGBA."


def _load_pillow():
    try:
        from PIL import Image, UnidentifiedImageError
    except Exception as exc:
        raise RuntimeError(
            "Pillow is required for image conversion. Run: bash scripts/setup_env.sh"
        ) from exc
    return Image, UnidentifiedImageError


def _gamma_edit(image, gamma: float = 0.4545):
    edit = lambda value: ((value / 255) ** gamma) * 255
    if image.mode == "RGBA":
        alpha = image.getchannel("A")
        rgb = image.convert("RGB").point(edit)
        rgb.putalpha(alpha)
        return rgb
    return image.point(edit)


def _resize_filter():
    Image, _ = _load_pillow()
    return getattr(getattr(Image, "Resampling", Image), "LANCZOS")


def _pack_rgb565(red: int, green: int, blue: int) -> int:
    return ((red >> 3) << 11) | ((green >> 2) << 5) | (blue >> 3)


def _unpack_rgb565(value: int) -> tuple[int, int, int]:
    red = (value >> 11) & 0x1F
    green = (value >> 5) & 0x3F
    blue = value & 0x1F
    return (
        (red << 3) | (red >> 2),
        (green << 2) | (green >> 4),
        (blue << 3) | (blue >> 2),
    )


def _color_distance(left: tuple[int, int, int], right: tuple[int, int, int]) -> int:
    return sum((a - b) * (a - b) for a, b in zip(left, right))


def _dxt1_palette(color0: int, color1: int) -> list[tuple[int, int, int]]:
    rgb0 = _unpack_rgb565(color0)
    rgb1 = _unpack_rgb565(color1)
    if color0 > color1:
        return [
            rgb0,
            rgb1,
            tuple((2 * a + b) // 3 for a, b in zip(rgb0, rgb1)),
            tuple((a + 2 * b) // 3 for a, b in zip(rgb0, rgb1)),
        ]
    return [
        rgb0,
        rgb1,
        tuple((a + b) // 2 for a, b in zip(rgb0, rgb1)),
        (0, 0, 0),
    ]


def _encode_dxt1(image) -> bytes:
    width, height = image.size
    if width % 4 != 0 or height % 4 != 0:
        raise ValueError("DXT1 encoding requires dimensions divisible by 4.")

    pixels = image.convert("RGBA").load()
    encoded = bytearray()
    for block_y in range(0, height, 4):
        for block_x in range(0, width, 4):
            block: list[tuple[int, int, int, int]] = [
                pixels[block_x + x, block_y + y]
                for y in range(4)
                for x in range(4)
            ]
            has_alpha = any(pixel[3] < EDGE_ALPHA_THRESHOLD for pixel in block)
            opaque = [pixel[:3] for pixel in block if pixel[3] >= EDGE_ALPHA_THRESHOLD] or [(0, 0, 0)]
            low = min(opaque, key=lambda color: color[0] * 30 + color[1] * 59 + color[2] * 11)
            high = max(opaque, key=lambda color: color[0] * 30 + color[1] * 59 + color[2] * 11)
            low565 = _pack_rgb565(*low)
            high565 = _pack_rgb565(*high)

            if has_alpha:
                color0, color1 = sorted((low565, high565))
            else:
                color1, color0 = sorted((low565, high565))

            palette = _dxt1_palette(color0, color1)
            indices = 0
            for index, pixel in enumerate(block):
                if has_alpha and pixel[3] < EDGE_ALPHA_THRESHOLD:
                    palette_index = 3
                else:
                    rgb = pixel[:3]
                    choices = range(3) if has_alpha else range(4)
                    palette_index = min(choices, key=lambda item: _color_distance(rgb, palette[item]))
                indices |= palette_index << (2 * index)

            encoded += color0.to_bytes(2, "little")
            encoded += color1.to_bytes(2, "little")
            encoded += indices.to_bytes(4, "little")
    return bytes(encoded)


def load_input_image_as_rgba(input_path: Path):
    """Load supported image types and return a PIL Image converted to RGBA.

    Raises a descriptive exception if the image cannot be opened.
    """
    Image, UnidentifiedImageError = _load_pillow()
    try:
        with Image.open(input_path) as src:
            return load_image_rgba(input_path)
    except UnidentifiedImageError as exc:
        raise RuntimeError(
            f"Could not open image file. Pillow may not support this format: {input_path}"
        ) from exc
    except OSError as exc:
        raise RuntimeError(
            f"Could not read image file. Pillow may not support this format: {input_path}: {exc}"
        ) from exc


def validate_square_image(input_path: Path) -> tuple[int, int]:
    Image, UnidentifiedImageError = _load_pillow()
    try:
        with Image.open(input_path) as source:
            width, height = source.size
            validate_square_and_min_size(source)
    except UnidentifiedImageError:
        raise ValueError(f"Unsupported image format: {input_path}")
    except OSError as exc:
        raise ValueError(f"Unsupported image format: {input_path}: {exc}") from exc

    return width, height


def _game_alpha_message(original_size: tuple[int, int], target_size: tuple[int, int], target_label: str) -> str:
    if original_size == target_size:
        return EDGE_CLEANUP_MESSAGE
    return (
        f"resized from {original_size[0]}x{original_size[1]} "
        f"to {target_size[0]}x{target_size[1]} for {target_label}. {EDGE_CLEANUP_MESSAGE}"
    )


def _prepare_square_image(input_path: Path, target_size: tuple[int, int], target_label: str):
    original_size = validate_square_image(input_path)
    image = load_input_image_as_rgba(input_path)
    if target_size not in {CANVAS_SIZE, UGCTEX_SIZE}:
        raise ValueError(f"Unsupported target size for image preparation: {target_size}")
    image = prepare_game_rgba(
        image,
        target_size,
        alpha_method=GAME_ALPHA_METHOD,
        threshold=GAME_ALPHA_THRESHOLD,
    )
    message = _game_alpha_message(original_size, target_size, target_label)
    return image, message


def _success_entry(input_path: Path, output_path: Optional[Path], mode: str, message: str, file_type: Optional[str] = None) -> Dict[str, object]:
    return {
        "ok": True,
        "input": str(input_path),
        "output": str(output_path) if output_path is not None else None,
        "mode": mode,
        "file_type": file_type,
        "message": message,
    }


def _failure_entry(input_path: Path, mode: str, error: Exception | str, file_type: Optional[str] = None) -> Dict[str, object]:
    return {
        "ok": False,
        "input": str(input_path),
        "output": None,
        "mode": mode,
        "file_type": file_type,
        "error": str(error),
    }


def canvas_to_png(input_path: Path, output_path: Path) -> str:
    Image, _ = _load_pillow()
    input_path = Path(input_path)
    output_path = Path(output_path)
    validate_file_size(input_path, [CANVAS_RAW_SIZE])

    deswizzled = nsw_deswizzle(input_path.read_bytes(), CANVAS_SIZE, (1, 1), 4, SWIZZLE_MODE)
    image = Image.frombytes("RGBA", CANVAS_SIZE, deswizzled, "raw", "RGBA")
    image = _gamma_edit(image.convert("RGBA"))
    output_path.parent.mkdir(parents=True, exist_ok=True)
    image.save(output_path, "PNG")
    return str(output_path)


def ugctex_to_png(input_path: Path, output_path: Path) -> str:
    Image, UnidentifiedImageError = _load_pillow()
    input_path = Path(input_path)
    output_path = Path(output_path)
    validate_file_size(input_path, [UGCTEX_RAW_SIZE])

    deswizzled = nsw_deswizzle(input_path.read_bytes(), UGCTEX_SIZE, (4, 4), 8, SWIZZLE_MODE)
    temp_dds = make_temp_dds_from_bytes(deswizzled)
    try:
        try:
            with Image.open(temp_dds) as image:
                converted = _gamma_edit(image.convert("RGBA"))
                output_path.parent.mkdir(parents=True, exist_ok=True)
                converted.save(output_path, "PNG")
        except UnidentifiedImageError as exc:
            raise RuntimeError(
                "Pillow could not identify the temporary DDS/DXT1 image. "
                "Use a Pillow build with DDS support or add a custom DXT1 decoder."
            ) from exc
        except OSError as exc:
            raise RuntimeError(
                "Pillow could not read DDS/DXT1 data. "
                "Use a Pillow build with DDS support or add a custom DXT1 decoder."
            ) from exc
    finally:
        temp_dds.unlink(missing_ok=True)
    return str(output_path)


def png_to_canvas(input_path: Path, output_path: Path) -> str:
    input_path = Path(input_path)
    output_path = Path(output_path)

    image, _ = _prepare_square_image(input_path, CANVAS_SIZE, "Canvas")
    image = _gamma_edit(image, 2.2).convert("RGBA")
    swizzled = nsw_swizzle(image.tobytes("raw"), CANVAS_SIZE, (1, 1), 4, SWIZZLE_MODE)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(swizzled)
    return str(output_path)


def png_to_ugctex(input_path: Path, output_path: Path) -> str:
    input_path = Path(input_path)
    output_path = Path(output_path)

    image, _ = _prepare_square_image(input_path, UGCTEX_SIZE, "UgcTex")
    image = _gamma_edit(image, 2.2)

    payload = _encode_dxt1(image)
    if len(payload) != UGCTEX_RAW_SIZE:
        raise RuntimeError(
            f"Unexpected DDS/DXT1 payload size: {len(payload)} bytes; "
            f"expected {UGCTEX_RAW_SIZE} bytes."
        )

    swizzled = nsw_swizzle(payload, UGCTEX_SIZE, (4, 4), 8, SWIZZLE_MODE)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(swizzled)
    return str(output_path)


def _input_basename(input_path: Path) -> str:
    name = input_path.name
    lower = name.lower()
    if lower.endswith(".canvas.zs"):
        return name[: -len(".canvas.zs")]
    if lower.endswith(".ugctex.zs"):
        return name[: -len(".ugctex.zs")]
    if lower.endswith(".canvas") or lower.endswith(".ugctex"):
        return input_path.stem
    return input_path.stem


def _write_temp_raw(data: bytes, suffix: str) -> Path:
    ensure_data_dirs()
    temp_root = data_dir() / "temp"
    temp_root.mkdir(parents=True, exist_ok=True)
    tmp = tempfile.NamedTemporaryFile(delete=False, suffix=suffix, dir=temp_root)
    try:
        tmp.write(data)
        return Path(tmp.name)
    finally:
        tmp.close()


def convert_texture_to_png(input_path: Path, output_dir: Path, output_name: Optional[str] = None) -> List[Dict[str, object]]:
    """Convert a canvas/ugctex (raw or .zs) to PNG. Returns list with single result dict.
    If input is unsupported, return a skipped entry instead of failing entire batch.
    """
    input_path = Path(input_path).expanduser().resolve()
    output_dir = Path(output_dir).expanduser().resolve()
    results: List[Dict[str, object]] = []
    try:
        ftype = detect_file_type(input_path)
        if ftype not in {"canvas_raw", "canvas_zs", "ugctex_raw", "ugctex_zs"}:
            return [
                {
                    "ok": False,
                    "input": str(input_path),
                    "output": None,
                    "mode": MODE_TEXTURE_TO_PNG,
                    "file_type": ftype,
                    "skipped": True,
                    "message": f"Unsupported for texture_to_png: {ftype}",
                }
            ]

        base = output_name or _input_basename(input_path)
        output_path = safe_output_path(output_dir, base, ".png")

        # If compressed, decompress to temp raw first
        try:
            if ftype.endswith("_zs"):
                raw = zs_tools.decompress_zs(input_path)
                suffix = ".canvas" if ftype.startswith("canvas") else ".ugctex"
                temp_raw = _write_temp_raw(raw, suffix)
                try:
                    if ftype.startswith("canvas"):
                        canvas_to_png(temp_raw, output_path)
                    else:
                        ugctex_to_png(temp_raw, output_path)
                finally:
                    temp_raw.unlink(missing_ok=True)
            else:
                if ftype.startswith("canvas"):
                    canvas_to_png(input_path, output_path)
                else:
                    ugctex_to_png(input_path, output_path)
            return [ _success_entry(input_path, output_path, MODE_TEXTURE_TO_PNG, "Conversion complete.", ftype) ]
        except Exception as exc:
            return [ _failure_entry(input_path, MODE_TEXTURE_TO_PNG, exc, ftype) ]
    except Exception as exc:
        return [ _failure_entry(input_path, MODE_TEXTURE_TO_PNG, exc, None) ]


def convert_png_to_raw_pair(input_path: Path, output_dir: Path, output_name: Optional[str] = None) -> List[Dict[str, object]]:
    input_path = Path(input_path).expanduser().resolve()
    output_dir = Path(output_dir).expanduser().resolve()
    results: List[Dict[str, object]] = []
    try:
        ftype = detect_file_type(input_path)
        if not ftype.startswith("image_"):
            return [
                {
                    "ok": False,
                    "input": str(input_path),
                    "output": None,
                    "mode": MODE_PNG_TO_RAW_PAIR,
                    "file_type": ftype,
                    "skipped": True,
                    "message": f"Unsupported for image_to_raw_pair: {ftype}",
                }
            ]
        original_size = validate_square_image(input_path)

        base = output_name or _input_basename(input_path)
        # canvas
        canvas_path = safe_output_path(output_dir, base, ".canvas")
        ugctex_path = safe_output_path(output_dir, base, ".ugctex")

        try:
            png_to_canvas(input_path, canvas_path)
            results.append(_success_entry(input_path, canvas_path, MODE_PNG_TO_RAW_PAIR, f"Canvas generated. {_game_alpha_message(original_size, CANVAS_SIZE, 'Canvas')}", "canvas_raw"))
        except Exception as exc:
            results.append(_failure_entry(input_path, MODE_PNG_TO_RAW_PAIR, exc, "canvas_raw"))

        try:
            png_to_ugctex(input_path, ugctex_path)
            results.append(_success_entry(input_path, ugctex_path, MODE_PNG_TO_RAW_PAIR, f"UgcTex generated. {_game_alpha_message(original_size, UGCTEX_SIZE, 'UgcTex')} {DXT_EDGE_CLEANUP_MESSAGE}", "ugctex_raw"))
        except Exception as exc:
            results.append(_failure_entry(input_path, MODE_PNG_TO_RAW_PAIR, exc, "ugctex_raw"))

        return results
    except Exception as exc:
        return [ _failure_entry(input_path, MODE_PNG_TO_RAW_PAIR, exc, None) ]


def convert_png_to_compressed_pair(input_path: Path, output_dir: Path, output_name: Optional[str] = None, level: int = 19) -> List[Dict[str, object]]:
    input_path = Path(input_path).expanduser().resolve()
    output_dir = Path(output_dir).expanduser().resolve()
    results: List[Dict[str, object]] = []
    try:
        ftype = detect_file_type(input_path)
        if not ftype.startswith("image_"):
            return [
                {
                    "ok": False,
                    "input": str(input_path),
                    "output": None,
                    "mode": MODE_PNG_TO_COMPRESSED_PAIR,
                    "file_type": ftype,
                    "skipped": True,
                    "message": f"Unsupported for image_to_compressed_pair: {ftype}",
                }
            ]
        original_size = validate_square_image(input_path)

        base = output_name or _input_basename(input_path)
        # create raw in temp
        ensure_data_dirs()
        temp_root = data_dir() / "temp"
        temp_root.mkdir(parents=True, exist_ok=True)

        raw_canvas_tmp = temp_root / f"{base}.canvas.tmp"
        raw_ugctex_tmp = temp_root / f"{base}.ugctex.tmp"
        try:
            png_to_canvas(input_path, raw_canvas_tmp)
            png_to_ugctex(input_path, raw_ugctex_tmp)

            # compress
            canvas_out = safe_output_path(output_dir, base, ".canvas.zs")
            ugctex_out = safe_output_path(output_dir, base, ".ugctex.zs")

            zs_tools.compress_zs(raw_canvas_tmp.read_bytes(), canvas_out, level=level)
            zs_tools.compress_zs(raw_ugctex_tmp.read_bytes(), ugctex_out, level=level)

            # verify decompressed sizes
            dec_canvas = zs_tools.decompress_zs(canvas_out)
            dec_ugctex = zs_tools.decompress_zs(ugctex_out)
            if len(dec_canvas) != CANVAS_RAW_SIZE:
                raise RuntimeError(f"Decompressed canvas size {len(dec_canvas)} != {CANVAS_RAW_SIZE}")
            if len(dec_ugctex) != UGCTEX_RAW_SIZE:
                raise RuntimeError(f"Decompressed ugctex size {len(dec_ugctex)} != {UGCTEX_RAW_SIZE}")

            results.append(_success_entry(input_path, canvas_out, MODE_PNG_TO_COMPRESSED_PAIR, f"Canvas.zs generated. {_game_alpha_message(original_size, CANVAS_SIZE, 'Canvas')}", "canvas_zs"))
            results.append(_success_entry(input_path, ugctex_out, MODE_PNG_TO_COMPRESSED_PAIR, f"UgcTex.zs generated. {_game_alpha_message(original_size, UGCTEX_SIZE, 'UgcTex')} {DXT_EDGE_CLEANUP_MESSAGE}", "ugctex_zs"))
            return results
        finally:
            raw_canvas_tmp.unlink(missing_ok=True)
            raw_ugctex_tmp.unlink(missing_ok=True)
    except Exception as exc:
        return [ _failure_entry(input_path, MODE_PNG_TO_COMPRESSED_PAIR, exc, None) ]


def _iter_supported_files(path: Path) -> Iterable[Path]:
    if path.is_file():
        yield path
        return

    for child in sorted(path.rglob("*")):
        if child.is_file() and detect_file_type(child) != "unsupported":
            yield child


def convert_file(input_path: Path, output_dir: Path, mode: str = MODE_TEXTURE_TO_PNG, output_name: Optional[str] = None, **kwargs) -> Dict[str, object]:
    input_path = Path(input_path).expanduser().resolve()
    output_dir = Path(output_dir).expanduser().resolve()
    try:
        mode_key = (MODE_LABELS.get(mode) or mode) if isinstance(mode, str) else mode
        if not input_path.exists():
            raise FileNotFoundError(f"Input path does not exist: {input_path}")
        if not input_path.is_file():
            raise ValueError(f"Input path is not a file: {input_path}")

        if mode_key == MODE_TEXTURE_TO_PNG:
            outputs = convert_texture_to_png(input_path, output_dir, output_name)
        elif mode_key == MODE_PNG_TO_RAW_PAIR:
            outputs = convert_png_to_raw_pair(input_path, output_dir, output_name)
        elif mode_key == MODE_PNG_TO_COMPRESSED_PAIR:
            outputs = convert_png_to_compressed_pair(input_path, output_dir, output_name, **kwargs)
        else:
            raise ValueError(f"Unsupported conversion mode: {mode}")

        # summarize
        succeeded = sum(1 for o in outputs if o.get("ok"))
        failed = sum(1 for o in outputs if not o.get("ok") and not o.get("skipped"))
        skipped = sum(1 for o in outputs if o.get("skipped"))
        return {
            "ok": failed == 0,
            "mode": mode_key,
            "input": str(input_path),
            "outputs": outputs,
            "succeeded": succeeded,
            "failed": failed,
            "skipped": skipped,
        }
    except Exception as exc:
        return {
            "ok": False,
            "mode": mode,
            "input": str(input_path),
            "outputs": [],
            "succeeded": 0,
            "failed": 1,
            "skipped": 0,
            "error": str(exc),
        }


def convert_batch(input_path_or_dir: Path, output_dir: Path, mode: str = MODE_TEXTURE_TO_PNG, output_name: Optional[str] = None, **kwargs) -> Dict[str, object]:
    input_path_or_dir = Path(input_path_or_dir).expanduser().resolve()
    output_dir = Path(output_dir).expanduser().resolve()
    try:
        mode_key = (MODE_LABELS.get(mode) or mode) if isinstance(mode, str) else mode
    except Exception as exc:
        return {"ok": False, "error": str(exc)}

    if not input_path_or_dir.exists():
        return {"ok": False, "error": f"Input not found: {input_path_or_dir}"}

    converted: List[Dict[str, object]] = []
    failures: List[Dict[str, object]] = []
    skipped: List[Dict[str, str]] = []

    # prepare sequential naming if output_name provided
    counter = 1
    for input_file in _iter_supported_files(input_path_or_dir):
        # generate per-file output_name when base provided
        per_name = None
        if output_name:
            per_name = f"{output_name}_{counter:03d}"
            counter += 1

        result = convert_file(input_file, output_dir, mode_key, per_name, **kwargs)
        # collect
        converted.extend([r for r in result.get("outputs", []) if r.get("ok")])
        failures.extend([r for r in result.get("outputs", []) if not r.get("ok") and not r.get("skipped")])
        skipped.extend([{"input": r.get("input"), "reason": r.get("message") or r.get("error")} for r in result.get("outputs", []) if r.get("skipped")])

    return {
        "ok": len(failures) == 0,
        "input": str(input_path_or_dir),
        "output_dir": str(output_dir),
        "mode": mode_key,
        "converted": converted,
        "skipped": skipped,
        "failures": failures,
        "message": (
            f"Converted {len(converted)} file(s), skipped {len(skipped)}, failed {len(failures)}."
        ),
    }