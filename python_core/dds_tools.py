from __future__ import annotations

import sys
import tempfile
from pathlib import Path
from typing import Iterable, Optional

from app.config import DATA_DIR, PROJECT_ROOT


DDS_HEADER_FILENAME = "DDSHeader.ugctex"
DDS_HEADER_SIZE = 128


def project_root() -> Path:
    return PROJECT_ROOT


def data_dir() -> Path:
    return DATA_DIR


def ensure_data_dirs() -> None:
    for name in ("library", "outputs", "logs", "temp"):
        (data_dir() / name).mkdir(parents=True, exist_ok=True)


def get_asset_path(filename: str) -> Path:
    bundle_root = getattr(sys, "_MEIPASS", None)
    if bundle_root:
        for candidate in (
            Path(bundle_root) / "python_core" / "assets" / filename,
            Path(bundle_root) / "assets" / filename,
        ):
            if candidate.exists():
                return candidate

    return Path(__file__).resolve().parent / "assets" / filename


def load_dds_header() -> bytes:
    header_path = get_asset_path(DDS_HEADER_FILENAME)
    if not header_path.exists():
        raise FileNotFoundError(
            f"Required DDS header asset is missing: {header_path}. "
            "DDSHeader.ugctex must be kept in python_core/assets."
        )

    header = header_path.read_bytes()
    if len(header) != DDS_HEADER_SIZE:
        raise ValueError(
            f"DDSHeader.ugctex must be {DDS_HEADER_SIZE} bytes; "
            f"found {len(header)} bytes at {header_path}."
        )
    return header


def make_temp_dds_from_raw(raw_path: Path) -> Path:
    return make_temp_dds_from_bytes(Path(raw_path).read_bytes())


def make_temp_dds_from_bytes(raw_data: bytes) -> Path:
    ensure_data_dirs()
    temp_root = data_dir() / "temp"
    temp_root.mkdir(parents=True, exist_ok=True)
    temp_file = tempfile.NamedTemporaryFile(delete=False, suffix=".dds", dir=temp_root)
    try:
        temp_file.write(load_dds_header())
        temp_file.write(raw_data)
        return Path(temp_file.name)
    finally:
        temp_file.close()


def safe_output_path(output_dir: Path, stem: str, suffix: str) -> Path:
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    if not suffix.startswith("."):
        suffix = f".{suffix}"

    candidate = output_dir / f"{stem}{suffix}"
    if not candidate.exists():
        return candidate

    converted = output_dir / f"{stem}_converted{suffix}"
    if not converted.exists():
        return converted

    counter = 1
    while True:
        numbered = output_dir / f"{stem}_converted_{counter}{suffix}"
        if not numbered.exists():
            return numbered
        counter += 1


def validate_file_size(path: Path, expected_sizes: Optional[Iterable[int]] = None) -> int:
    path = Path(path)
    size = path.stat().st_size
    if expected_sizes is None:
        return size

    expected = tuple(expected_sizes)
    if size not in expected:
        expected_text = ", ".join(str(value) for value in expected)
        raise ValueError(
            f"Unexpected file size for {path.name}: {size} bytes. "
            f"Expected one of: {expected_text} bytes."
        )
    return size