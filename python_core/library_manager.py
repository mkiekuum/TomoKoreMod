from __future__ import annotations

import json
import shutil
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List

from .dds_tools import data_dir, ensure_data_dirs, safe_output_path
from .swizzle_tools import CANVAS_SIZE, UGCTEX_SIZE


from .file_type import detect_file_type
import hashlib

SUPPORTED_LIBRARY_SUFFIXES = {
    ".png",
    ".jpg",
    ".jpeg",
    ".webp",
    ".bmp",
    ".tif",
    ".tiff",
    ".ugctex",
    ".canvas",
    ".canvas.zs",
    ".ugctex.zs",
}


def _library_dir() -> Path:
    ensure_data_dirs()
    path = data_dir() / "library"
    path.mkdir(parents=True, exist_ok=True)
    return path


def _metadata_path(item_id: str) -> Path:
    return _library_dir() / f"{item_id}.metadata.json"


def _resolve_library_path(value: object) -> Path:
    path = Path(str(value))
    return path if path.is_absolute() else _library_dir() / path


def _public_item(item: Dict[str, Any]) -> Dict[str, Any]:
    public = dict(item)
    if public.get("library_path"):
        public["library_path"] = str(_resolve_library_path(public["library_path"]))
    return public


def _now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def _image_dimensions(path: Path) -> tuple[int | None, int | None]:
    detected = detect_file_type(path)
    if detected == "canvas_raw":
        return CANVAS_SIZE
    if detected == "ugctex_raw":
        return UGCTEX_SIZE
    if detected.startswith("image_"):
        try:
            from PIL import Image

            with Image.open(path) as image:
                return image.size
        except Exception:
            return None, None
    return None, None


def _read_metadata(path: Path) -> Dict[str, Any]:
    with path.open("r", encoding="utf-8") as file:
        return json.load(file)


def _write_metadata(item: Dict[str, Any]) -> None:
    with _metadata_path(str(item["id"])).open("w", encoding="utf-8") as file:
        json.dump(item, file, indent=2, ensure_ascii=False, sort_keys=True)


def import_to_library(path: Path) -> Dict[str, Any]:
    source = Path(path).expanduser().resolve()
    if not source.exists() or not source.is_file():
        return {"ok": False, "error": f"Input file does not exist: {source}"}
    # accept multi-suffix names like .canvas.zs
    detected = detect_file_type(source)
    if detected == "unsupported":
        return {"ok": False, "error": f"Unsupported library file type: {source.suffix}"}

    # compute sha256 to avoid duplicates
    sha256 = hashlib.sha256(source.read_bytes()).hexdigest()
    # check existing
    for meta in _library_dir().glob("*.metadata.json"):
        try:
            data = _read_metadata(meta)
            if data.get("sha256") == sha256:
                return {"ok": True, "item": _public_item(data), "message": "Already imported."}
        except Exception:
            continue

    item_id = str(uuid.uuid4())
    # preserve original suffix in library filename
    suffix = "" if source.suffix == "" else source.name[len(source.stem):]
    library_path = safe_output_path(_library_dir(), source.stem, suffix)
    shutil.copy2(source, library_path)
    width, height = _image_dimensions(library_path)
    size_bytes = library_path.stat().st_size
    item: Dict[str, Any] = {
        "id": item_id,
        "original_path": source.name,
        "library_path": library_path.name,
        "created_at": _now_iso(),
        "updated_at": _now_iso(),
        "file_type": detected,
        "width": width,
        "height": height,
        "size_bytes": size_bytes,
        "sha256": sha256,
        "last_output_path": "",
        "notes": "",
        "tags": [],
        "source": "manual_import",
    }
    _write_metadata(item)
    return {"ok": True, "item": _public_item(item), "message": "Imported to library."}


def list_library_items() -> List[Dict[str, Any]]:
    items = []
    for metadata_path in sorted(_library_dir().glob("*.metadata.json")):
        try:
            items.append(_public_item(_read_metadata(metadata_path)))
        except Exception:
            continue
    return items


def remove_library_item(item_id: str) -> Dict[str, Any]:
    metadata_path = _metadata_path(item_id)
    if not metadata_path.exists():
        return {"ok": False, "id": item_id, "error": "Library item not found."}

    item = _read_metadata(metadata_path)
    library_path = _resolve_library_path(item.get("library_path", ""))
    if library_path.exists():
        library_path.unlink()
    metadata_path.unlink()
    return {"ok": True, "id": item_id, "message": "Removed from library."}


def update_library_item(item_id: str, data: Dict[str, Any]) -> Dict[str, Any]:
    metadata_path = _metadata_path(item_id)
    if not metadata_path.exists():
        return {"ok": False, "id": item_id, "error": "Library item not found."}

    item = _read_metadata(metadata_path)
    allowed_fields = {"last_output_path", "notes"}
    for key, value in data.items():
        if key in allowed_fields:
            item[key] = value
    _write_metadata(item)
    return {"ok": True, "item": _public_item(item), "message": "Library item updated."}


def library_self_test() -> Dict[str, Any]:
    ensure_data_dirs()
    temp_path = data_dir() / "temp" / "library_self_test.canvas"
    temp_path.write_bytes(b"test")
    imported = import_to_library(temp_path)
    if not imported.get("ok"):
        temp_path.unlink(missing_ok=True)
        return {"ok": False, "error": imported.get("error", "Import failed.")}

    item = imported["item"]
    updated = update_library_item(item["id"], {"notes": "self-test"})
    listed = list_library_items()
    removed = remove_library_item(item["id"])
    temp_path.unlink(missing_ok=True)

    ok = bool(updated.get("ok")) and any(entry.get("id") == item["id"] for entry in listed) and bool(
        removed.get("ok")
    )
    return {"ok": ok, "imported": imported, "updated": updated, "removed": removed}


def import_outputs() -> Dict[str, Any]:
    """Scan the configured output directory and import supported files into library."""
    ensure_data_dirs()
    try:
        from app.settings_store import load_settings, resolve_output_directory

        outputs = resolve_output_directory(load_settings().get("outputDirectory"))
    except Exception:
        outputs = data_dir() / "outputs"
    if not outputs.exists():
        return {"ok": True, "imported": 0, "skipped": 0, "items": []}

    imported_count = 0
    skipped = 0
    items = []
    for child in sorted(outputs.rglob("*")):
        if not child.is_file():
            continue
        dtype = detect_file_type(child)
        if dtype == "unsupported":
            skipped += 1
            continue
        res = import_to_library(child)
        if res.get("ok"):
            imported_count += 1
            items.append(res.get("item"))
        else:
            skipped += 1

    return {"ok": True, "imported": imported_count, "skipped": skipped, "items": items}