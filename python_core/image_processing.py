from __future__ import annotations

from pathlib import Path
from typing import TYPE_CHECKING, Tuple

if TYPE_CHECKING:
    from PIL import Image


EDGE_BLEED_ITERATIONS = 8
EDGE_ALPHA_THRESHOLD = 8
DEFAULT_GAME_TEXTURE_MATTE_COLOR = (255, 255, 255)
CANVAS_TARGET_SIZE = (256, 256)
UGCTEX_TARGET_SIZE = (512, 512)
MINIMUM_INPUT_SIDE = 256
GAME_ALPHA_METHOD = "threshold_clean"
GAME_ALPHA_THRESHOLD = 96


def _load_pillow():
    try:
        from PIL import Image, ImageOps, UnidentifiedImageError
    except Exception as exc:
        raise RuntimeError(
            "Pillow is required for image conversion. Run: bash scripts/setup_env.sh"
        ) from exc
    return Image, ImageOps, UnidentifiedImageError


def _load_numpy():
    try:
        import numpy as np
    except Exception as exc:
        raise RuntimeError(
            "numpy is required for alpha-safe image preprocessing. Run: bash scripts/setup_env.sh"
        ) from exc
    return np


def _resize_filter():
    Image, _, _ = _load_pillow()
    return getattr(getattr(Image, "Resampling", Image), "LANCZOS")


def load_image_rgba(path: Path):
    Image, ImageOps, UnidentifiedImageError = _load_pillow()
    path = Path(path)
    try:
        with Image.open(path) as source:
            image = ImageOps.exif_transpose(source)
            return image.convert("RGBA")
    except UnidentifiedImageError as exc:
        raise RuntimeError(
            f"Could not open image file. Pillow may not support this format: {path}"
        ) from exc
    except OSError as exc:
        raise RuntimeError(
            f"Could not read image file. Pillow may not support this format: {path}: {exc}"
        ) from exc


def _resize_float_channel(channel, size: Tuple[int, int]):
    np = _load_numpy()
    Image, _, _ = _load_pillow()
    resized = Image.fromarray(channel.astype("float32")).resize(size, _resize_filter())
    return np.asarray(resized, dtype=np.float32)


def resize_rgba_safely(image, size: Tuple[int, int]):
    np = _load_numpy()
    Image, _, _ = _load_pillow()

    source = image.convert("RGBA")
    if source.size == size:
        return source.copy()

    rgba = np.asarray(source, dtype=np.float32)
    rgb = rgba[..., :3]
    alpha = rgba[..., 3]
    alpha_normalized = alpha[..., None] / 255.0
    premultiplied_rgb = rgb * alpha_normalized

    resized_rgb = np.dstack([
        _resize_float_channel(premultiplied_rgb[..., channel], size)
        for channel in range(3)
    ])
    resized_alpha = _resize_float_channel(alpha, size)
    resized_alpha_normalized = resized_alpha[..., None] / 255.0

    unpremultiplied_rgb = np.zeros_like(resized_rgb)
    np.divide(
        resized_rgb,
        resized_alpha_normalized,
        out=unpremultiplied_rgb,
        where=resized_alpha_normalized > 1.0 / 255.0,
    )

    result = np.dstack([
        np.clip(unpremultiplied_rgb, 0, 255),
        np.clip(resized_alpha, 0, 255),
    ]).astype(np.uint8)
    return Image.fromarray(result)


def alpha_bleed(image, iterations: int = EDGE_BLEED_ITERATIONS):
    np = _load_numpy()
    Image, _, _ = _load_pillow()

    rgba = np.array(image.convert("RGBA"), dtype=np.uint8)
    rgb = rgba[..., :3].astype(np.float32)
    alpha = rgba[..., 3]
    filled = alpha > EDGE_ALPHA_THRESHOLD
    if not filled.any():
        return Image.fromarray(rgba)

    height, width = alpha.shape
    neighbors = (
        (-1, -1), (-1, 0), (-1, 1),
        (0, -1),           (0, 1),
        (1, -1),  (1, 0),  (1, 1),
    )

    for _ in range(max(0, iterations)):
        if filled.all():
            break

        total = np.zeros((height, width, 3), dtype=np.float32)
        count = np.zeros((height, width), dtype=np.float32)

        for dy, dx in neighbors:
            src_y = slice(max(0, -dy), height - max(0, dy))
            dst_y = slice(max(0, dy), height - max(0, -dy))
            src_x = slice(max(0, -dx), width - max(0, dx))
            dst_x = slice(max(0, dx), width - max(0, -dx))

            source_mask = filled[src_y, src_x]
            total[dst_y, dst_x] += rgb[src_y, src_x] * source_mask[..., None]
            count[dst_y, dst_x] += source_mask

        update = (~filled) & (count > 0)
        if not update.any():
            break

        rgb[update] = total[update] / count[update][:, None]
        filled[update] = True

    rgba[..., :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    return Image.fromarray(rgba)


def fill_fully_transparent_rgb(
    image: "Image.Image",
    transparent_rgb_fill: tuple[int, int, int] = DEFAULT_GAME_TEXTURE_MATTE_COLOR,
) -> "Image.Image":
    np = _load_numpy()
    Image, _, _ = _load_pillow()

    rgba = np.array(image.convert("RGBA"), dtype=np.uint8)
    fill = np.asarray(transparent_rgb_fill, dtype=np.int16)
    if fill.shape != (3,):
        raise ValueError("transparent_rgb_fill must contain exactly three RGB values.")

    transparent = rgba[..., 3] == 0
    empty_rgb = np.all(rgba[..., :3] <= 1, axis=2)
    rgba[transparent & empty_rgb, :3] = np.clip(fill, 0, 255).astype(np.uint8)
    return Image.fromarray(rgba)


def validate_square_and_min_size(image) -> None:
    width, height = image.size
    if width != height:
        raise ValueError(f"image must be square (current size: {width}x{height})")
    if min(width, height) < MINIMUM_INPUT_SIDE:
        raise ValueError(
            f"image minimum side must be at least {MINIMUM_INPUT_SIDE} (current size: {width}x{height})"
        )


def prepare_opaque_rgb_layer_and_alpha_mask(
    image: "Image.Image",
    size: tuple[int, int],
    transparent_rgb_fill: tuple[int, int, int] = DEFAULT_GAME_TEXTURE_MATTE_COLOR,
    bleed_iterations: int = EDGE_BLEED_ITERATIONS,
) -> tuple["Image.Image", "Image.Image"]:
    Image, _, _ = _load_pillow()

    source = image.convert("RGBA")
    validate_square_and_min_size(source)
    resized = resize_rgba_safely(source, size)
    alpha_mask = resized.getchannel("A")
    cleaned_rgb = fill_fully_transparent_rgb(
        alpha_bleed(resized, iterations=bleed_iterations),
        transparent_rgb_fill=transparent_rgb_fill,
    )
    opaque_rgb_image = Image.merge(
        "RGBA",
        (*cleaned_rgb.convert("RGB").split(), Image.new("L", size, 255)),
    )
    return opaque_rgb_image, alpha_mask


def clean_binary_alpha_mask(
    mask: "Image.Image",
    fill_hole_neighbors: int = 6,
    remove_speck_neighbors: int = 1,
    iterations: int = 1,
) -> "Image.Image":
    np = _load_numpy()
    Image, _, _ = _load_pillow()

    alpha = np.asarray(mask.convert("L"), dtype=np.uint8)
    opaque = alpha > 0
    fill_hole_neighbors = int(max(0, min(8, fill_hole_neighbors)))
    remove_speck_neighbors = int(max(0, min(8, remove_speck_neighbors)))

    for _ in range(max(0, iterations)):
        padded = np.pad(opaque.astype(np.uint8), 1, mode="constant", constant_values=0)
        neighbor_count = (
            padded[:-2, :-2] + padded[:-2, 1:-1] + padded[:-2, 2:]
            + padded[1:-1, :-2] + padded[1:-1, 2:]
            + padded[2:, :-2] + padded[2:, 1:-1] + padded[2:, 2:]
        )
        fill_holes = (~opaque) & (neighbor_count >= fill_hole_neighbors)
        remove_specks = opaque & (neighbor_count <= remove_speck_neighbors)
        if not (fill_holes.any() or remove_specks.any()):
            break
        updated = opaque.copy()
        updated[fill_holes] = True
        updated[remove_specks] = False
        opaque = updated

    return Image.fromarray(opaque.astype(np.uint8) * 255)


def binary_alpha_for_game(
    alpha_mask: "Image.Image",
    method: str = GAME_ALPHA_METHOD,
    threshold: int = GAME_ALPHA_THRESHOLD,
    cleanup: bool = True,
) -> "Image.Image":
    np = _load_numpy()
    Image, _, _ = _load_pillow()

    threshold = int(max(0, min(255, threshold)))
    method = method.lower()

    if method == "threshold_clean":
        from PIL import ImageFilter

        # Default for this game: binary alpha without dither holes. Threshold 96
        # keeps antialiased edges tighter than alpha>0, while light cleanup removes
        # 1-pixel holes and isolated specks without materially growing the shape.
        smoothed = alpha_mask.convert("L").filter(ImageFilter.GaussianBlur(radius=0.5))
        alpha = np.asarray(smoothed, dtype=np.float32)
        threshold_mask = Image.fromarray(np.where(alpha >= threshold, 255, 0).astype(np.uint8))
        if cleanup:
            return clean_binary_alpha_mask(threshold_mask)
        return threshold_mask

    alpha = np.asarray(alpha_mask.convert("L"), dtype=np.float32)

    if method == "threshold":
        return Image.fromarray(np.where(alpha >= threshold, 255, 0).astype(np.uint8))

    if method != "dither":
        raise ValueError("alpha method must be 'threshold_clean', 'threshold', or 'dither'")

    bayer8 = np.array([
        [0, 48, 12, 60, 3, 51, 15, 63],
        [32, 16, 44, 28, 35, 19, 47, 31],
        [8, 56, 4, 52, 11, 59, 7, 55],
        [40, 24, 36, 20, 43, 27, 39, 23],
        [2, 50, 14, 62, 1, 49, 13, 61],
        [34, 18, 46, 30, 33, 17, 45, 29],
        [10, 58, 6, 54, 9, 57, 5, 53],
        [42, 26, 38, 22, 41, 25, 37, 21],
    ], dtype=np.float32)
    bayer_threshold = (bayer8 + 0.5) / 64.0
    height, width = alpha.shape
    tiled = np.tile(bayer_threshold, ((height + 7) // 8, (width + 7) // 8))[:height, :width]
    binary = np.where((alpha >= threshold) & ((alpha / 255.0) >= tiled), 255, 0)
    return Image.fromarray(binary.astype(np.uint8))


def prepare_game_rgba(
    image: "Image.Image",
    size: tuple[int, int],
    alpha_method: str = GAME_ALPHA_METHOD,
    threshold: int = GAME_ALPHA_THRESHOLD,
) -> "Image.Image":
    np = _load_numpy()

    opaque_rgb_image, alpha_mask = prepare_opaque_rgb_layer_and_alpha_mask(image, size)
    binary_alpha = binary_alpha_for_game(alpha_mask, method=alpha_method, threshold=threshold)
    final = opaque_rgb_image.copy()
    final.putalpha(binary_alpha)
    final = fill_fully_transparent_rgb(alpha_bleed(final, iterations=EDGE_BLEED_ITERATIONS))

    rgba = np.asarray(final.convert("RGBA"), dtype=np.uint8)
    alpha_values = set(int(value) for value in np.unique(rgba[..., 3]))
    if not alpha_values.issubset({0, 255}):
        raise RuntimeError(f"game alpha must be binary, got {sorted(alpha_values)}")
    transparent_black = (rgba[..., 3] == 0) & np.all(rgba[..., :3] == 0, axis=2)
    if transparent_black.any():
        raise RuntimeError("transparent RGB cleanup left black transparent pixels")
    return final
