from __future__ import annotations

from typing import Any, Dict, List, Sequence, Tuple


SWIZZLE_MODE = 4
CANVAS_SIZE = (256, 256)
UGCTEX_SIZE = (512, 512)
CANVAS_RAW_SIZE = 262144
UGCTEX_RAW_SIZE = 131072


def _load_numpy():
    try:
        import numpy as np
    except Exception as exc:
        raise RuntimeError(
            "numpy is required for Nintendo Switch swizzle/deswizzle. "
            "Run: bash scripts/setup_env.sh"
        ) from exc
    return np


def _expected_data_size(
    image_size: Tuple[int, int], block_size: Tuple[int, int], bytes_per_block: int
) -> int:
    image_width, image_height = image_size
    block_width, block_height = block_size
    return image_width * image_height // (block_width * block_height) * bytes_per_block


def _concat_arrays(array_list: Sequence[Any], section_number: int, axis: int) -> List[Any]:
    np = _load_numpy()
    new_array_list: List[Any] = []
    index = 0
    for _ in range(len(array_list) // section_number):
        new_array_list.append(
            np.concatenate(array_list[index : index + section_number], axis=axis)
        )
        index += section_number
    return new_array_list


def _split_arrays(array_list: Sequence[Any], section_number: int, axis: int) -> List[Any]:
    np = _load_numpy()
    new_array_list: List[Any] = []
    for array in array_list:
        for new_array in np.split(array, section_number, axis):
            new_array_list.append(new_array)
    return new_array_list


def _validate_swizzle_input(
    data: bytes,
    image_size: Tuple[int, int],
    block_size: Tuple[int, int],
    bytes_per_block: int,
    swizzle_mode: int,
) -> Tuple[int, int, int, int, int, int]:
    image_width, image_height = image_size
    block_width, block_height = block_size
    expected_size = _expected_data_size(image_size, block_size, bytes_per_block)
    actual_size = len(data)
    if actual_size != expected_size:
        raise ValueError(
            "Invalid swizzle input size. "
            f"Expected {expected_size} bytes, got {actual_size} bytes."
        )

    tile_data_size = 512 * (2**swizzle_mode)
    tile_width = 64 // bytes_per_block * block_width
    tile_height = 8 * block_height * (2**swizzle_mode)
    if actual_size % tile_data_size != 0:
        raise ValueError(
            f"Invalid data size: {actual_size} is not a multiple of {tile_data_size}."
        )
    if image_width % tile_width != 0:
        raise ValueError(
            f"Invalid image width: {image_width} must be a multiple of {tile_width}."
        )
    if image_height % tile_height != 0:
        raise ValueError(
            f"Invalid image height: {image_height} must be a multiple of {tile_height}."
        )
    return image_width, image_height, block_width, block_height, tile_data_size, tile_width


def nsw_deswizzle(
    data: bytes,
    image_size: Tuple[int, int],
    block_size: Tuple[int, int],
    bytes_per_block: int,
    swizzle_mode: int = SWIZZLE_MODE,
) -> bytes:
    np = _load_numpy()
    data = bytes(data)
    image_width, _, _, _, tile_data_size, tile_width = _validate_swizzle_input(
        data, image_size, block_size, bytes_per_block, swizzle_mode
    )

    read_size = 16
    read_per_tile_count = 32 * (2**swizzle_mode)
    tile_count = len(data) // tile_data_size
    tile_per_width = image_width // tile_width
    deswizzle_steps = [(2, 0), (2, 1), (4, 0), (2, 1), (2**swizzle_mode, 0)]

    data_read_index = 0
    tile_list: List[Any] = []
    for _ in range(tile_count):
        array_list: List[Any] = []
        for _ in range(read_per_tile_count):
            chunk = data[data_read_index : data_read_index + read_size]
            array_list.append(np.array([[chunk]], dtype=np.void))
            data_read_index += read_size
        for section_number, axis in deswizzle_steps:
            array_list = _concat_arrays(array_list, section_number, axis)
        tile_list.append(array_list[0])

    tile_rows = _concat_arrays(tile_list, tile_per_width, 1)
    deswizzled = _concat_arrays(tile_rows, len(tile_rows), 0)[0].tobytes()
    if len(deswizzled) != len(data):
        raise ValueError(
            "Deswizzle output length differs from input length "
            f"({len(deswizzled)} != {len(data)})."
        )
    return deswizzled


def nsw_swizzle(
    data: bytes,
    image_size: Tuple[int, int],
    block_size: Tuple[int, int],
    bytes_per_block: int,
    swizzle_mode: int = SWIZZLE_MODE,
) -> bytes:
    np = _load_numpy()
    data = bytes(data)
    image_width, image_height, block_width, block_height, _, tile_width = _validate_swizzle_input(
        data, image_size, block_size, bytes_per_block, swizzle_mode
    )

    tile_height = 8 * block_height * (2**swizzle_mode)
    tile_per_width = image_width // tile_width
    tile_per_height = image_height // tile_height
    row_count = image_height // block_height
    column_count = bytes_per_block * image_width // block_width // 16
    read_size = 16
    swizzle_steps = [(2**swizzle_mode, 0), (2, 1), (4, 0), (2, 1), (2, 0)]

    rows: List[List[bytes]] = []
    read_index = 0
    for _ in range(row_count):
        row: List[bytes] = []
        for _ in range(column_count):
            row.append(data[read_index : read_index + read_size])
            read_index += read_size
        rows.append(row)

    initial_array_list = [np.array(rows, dtype=np.void)]
    split_array_list = _split_arrays(initial_array_list, tile_per_height, 0)
    final_array_list = _split_arrays(split_array_list, tile_per_width, 1)

    swizzled_data = bytearray()
    for array in final_array_list:
        swizzled_array_list: List[Any] = [array]
        for section_number, axis in swizzle_steps:
            swizzled_array_list = _split_arrays(swizzled_array_list, section_number, axis)
        for block in swizzled_array_list:
            swizzled_data += block[0][0].item()

    if len(swizzled_data) != len(data):
        raise ValueError(
            "Swizzle output length differs from input length "
            f"({len(swizzled_data)} != {len(data)})."
        )
    return bytes(swizzled_data)


def canvas_roundtrip_test() -> bool:
    source = bytes((index % 256 for index in range(CANVAS_RAW_SIZE)))
    swizzled = nsw_swizzle(source, CANVAS_SIZE, (1, 1), 4, SWIZZLE_MODE)
    return nsw_deswizzle(swizzled, CANVAS_SIZE, (1, 1), 4, SWIZZLE_MODE) == source


def ugctex_roundtrip_test() -> bool:
    source = bytes((index % 256 for index in range(UGCTEX_RAW_SIZE)))
    swizzled = nsw_swizzle(source, UGCTEX_SIZE, (4, 4), 8, SWIZZLE_MODE)
    return nsw_deswizzle(swizzled, UGCTEX_SIZE, (4, 4), 8, SWIZZLE_MODE) == source


def run_swizzle_self_test() -> Dict[str, bool]:
    return {
        "canvas_roundtrip": canvas_roundtrip_test(),
        "ugctex_roundtrip": ugctex_roundtrip_test(),
    }