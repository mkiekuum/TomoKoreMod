from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np


PROJECT_ROOT = Path(__file__).resolve().parents[1]
if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

from python_core.image_processing import (  # noqa: E402
    CANVAS_TARGET_SIZE,
    GAME_ALPHA_METHOD,
    GAME_ALPHA_THRESHOLD,
    binary_alpha_for_game,
    load_image_rgba,
    prepare_game_rgba,
    prepare_opaque_rgb_layer_and_alpha_mask,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Generate alpha edge cleanup preview images.")
    parser.add_argument("input", type=Path, help="Input PNG/JPG/WEBP/BMP/TIFF image path")
    parser.add_argument("--out", type=Path, default=PROJECT_ROOT / "data" / "temp" / "edge_debug")
    return parser.parse_args()


def unique_l_values(image) -> list[int]:
    alpha = np.asarray(image.convert("L"), dtype=np.uint8)
    return [int(value) for value in np.unique(alpha)]


def final_alpha_report(final_image) -> tuple[list[int], tuple[float, float, float] | None, int, int]:
    rgba = np.asarray(final_image.convert("RGBA"), dtype=np.uint8)
    alpha = rgba[..., 3]
    final_values = [int(value) for value in np.unique(alpha)]
    transparent = alpha == 0
    opaque = alpha == 255
    transparent_mean = None
    if transparent.any():
        mean = rgba[..., :3][transparent].mean(axis=0)
        transparent_mean = tuple(float(value) for value in mean)
    return final_values, transparent_mean, int(opaque.sum()), int(transparent.sum())


def format_rgb_mean(value: tuple[float, float, float] | None) -> str:
    if value is None:
        return "n/a"
    return ", ".join(f"{channel:.2f}" for channel in value)


def count_opaque_pixels(mask) -> int:
    return int((np.asarray(mask.convert("L"), dtype=np.uint8) == 255).sum())


def changed_count(before, after) -> int:
    before_array = np.asarray(before.convert("L"), dtype=np.uint8)
    after_array = np.asarray(after.convert("L"), dtype=np.uint8)
    return int((before_array != after_array).sum())


def main() -> int:
    args = parse_args()
    output_dir = args.out.expanduser().resolve()
    output_dir.mkdir(parents=True, exist_ok=True)

    original = load_image_rgba(args.input.expanduser().resolve())
    target_size = CANVAS_TARGET_SIZE
    opaque_rgb_layer, alpha_mask = prepare_opaque_rgb_layer_and_alpha_mask(original, target_size)
    threshold_alpha = binary_alpha_for_game(alpha_mask, method="threshold", threshold=GAME_ALPHA_THRESHOLD)
    dither_alpha = binary_alpha_for_game(alpha_mask, method="dither", threshold=GAME_ALPHA_THRESHOLD)
    threshold_clean_before = binary_alpha_for_game(
        alpha_mask,
        method=GAME_ALPHA_METHOD,
        threshold=GAME_ALPHA_THRESHOLD,
        cleanup=False,
    )
    threshold_clean_alpha = binary_alpha_for_game(
        alpha_mask,
        method=GAME_ALPHA_METHOD,
        threshold=GAME_ALPHA_THRESHOLD,
    )
    final = prepare_game_rgba(
        original,
        target_size,
        alpha_method=GAME_ALPHA_METHOD,
        threshold=GAME_ALPHA_THRESHOLD,
    )

    original.save(output_dir / "original_preview.png")
    opaque_rgb_layer.save(output_dir / "opaque_rgb_layer_preview.png")
    alpha_mask.save(output_dir / "alpha_mask_preview.png")
    threshold_alpha.save(output_dir / "binary_alpha_threshold_preview.png")
    dither_alpha.save(output_dir / "binary_alpha_dither_preview.png")
    threshold_clean_alpha.save(output_dir / "binary_alpha_threshold_clean_preview.png")
    final.save(output_dir / "final_game_rgba_preview.png")

    original_alpha = unique_l_values(original.getchannel("A"))
    alpha_mask_values = unique_l_values(alpha_mask)
    threshold_values = unique_l_values(threshold_alpha)
    dither_values = unique_l_values(dither_alpha)
    threshold_clean_values = unique_l_values(threshold_clean_alpha)
    final_alpha, transparent_mean, final_opaque_count, final_transparent_count = final_alpha_report(final)
    allowed = {0, 255}
    final_ok = set(final_alpha).issubset(allowed)

    report = "\n".join([
        f"original size: {original.size[0]}x{original.size[1]}",
        f"resized target size: {target_size[0]}x{target_size[1]}",
        f"original alpha unique count: {len(original_alpha)}",
        f"alpha_mask unique count: {len(alpha_mask_values)}",
        f"threshold unique alpha values: {', '.join(str(value) for value in threshold_values)}",
        f"dither unique alpha values: {', '.join(str(value) for value in dither_values)}",
        f"threshold_clean unique alpha values: {', '.join(str(value) for value in threshold_clean_values)}",
        f"before cleanup opaque pixel count: {count_opaque_pixels(threshold_clean_before)}",
        f"after cleanup opaque pixel count: {count_opaque_pixels(threshold_clean_alpha)}",
        f"changed pixel count: {changed_count(threshold_clean_before, threshold_clean_alpha)}",
        f"final alpha unique values: {', '.join(str(value) for value in final_alpha)}",
        f"final transparent RGB mean: {format_rgb_mean(transparent_mean)}",
        f"final opaque pixel count: {final_opaque_count}",
        f"final transparent pixel count: {final_transparent_count}",
    ])
    (output_dir / "alpha_report.txt").write_text(report + "\n", encoding="utf-8")

    print(f"Wrote edge cleanup previews to: {output_dir}")
    if not final_ok:
        print("Final game RGBA still contains non-binary alpha values.", file=sys.stderr)
        return 1
    if transparent_mean is not None and max(transparent_mean) < 8:
        print("Final transparent RGB mean is too close to black.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())