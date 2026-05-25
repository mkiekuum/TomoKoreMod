from __future__ import annotations

from pathlib import Path

ZSTD_MAGIC = bytes.fromhex("28b52ffd")


def is_zstd_file(path: Path | str) -> bool:
    path = Path(path)
    try:
        with path.open("rb") as f:
            header = f.read(4)
            return header == ZSTD_MAGIC
    except Exception:
        return False


def decompress_zs(path: Path | str) -> bytes:
    path = Path(path)
    data = path.read_bytes()
    if len(data) < 4 or data[:4] != ZSTD_MAGIC:
        raise ValueError(
            "This .zs file is not zstd-compressed. It looks like raw data saved with a .zs extension."
        )
    try:
        import zstandard as zstd

        dctx = zstd.ZstdDecompressor()
        return dctx.decompress(data)
    except Exception as exc:
        raise RuntimeError(f"zstd decompression failed: {exc}") from exc


def compress_zs(raw_data: bytes, output_path: Path | str, level: int = 19) -> str:
    from pathlib import Path

    path = Path(output_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        import zstandard as zstd

        cctx = zstd.ZstdCompressor(level=level)
        compressed = cctx.compress(raw_data)
        path.write_bytes(compressed)
    except Exception as exc:
        raise RuntimeError(f"zstd compression failed: {exc}") from exc

    # verify header
    written = path.read_bytes()
    if len(written) < 4 or written[:4] != ZSTD_MAGIC:
        raise RuntimeError("zstd output does not contain expected zstd magic header")
    return str(path)


def read_texture_bytes(path: Path | str) -> bytes:
    path = Path(path)
    if path.suffix.lower() == ".zs":
        return decompress_zs(path)
    return path.read_bytes()
