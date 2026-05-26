from __future__ import annotations

import json
import shutil
from datetime import datetime
from pathlib import Path
from typing import Dict

from app.config import OUTPUTS_DIR, desktop_dir
from python_core.dds_tools import data_dir, ensure_data_dirs


SETTINGS_FILE = data_dir() / "settings.json"


def _path_parts(value: str) -> tuple[str, ...]:
    return tuple(part for part in value.replace("\\", "/").split("/") if part)


def _contains_ordered_parts(parts: tuple[str, ...], expected: tuple[str, ...]) -> bool:
    position = 0
    for part in parts:
        if part == expected[position]:
            position += 1
            if position == len(expected):
                return True
    return False


def _looks_like_legacy_private_output_path(value: str) -> bool:
    parts = _path_parts(value)
    return (
        _contains_ordered_parts(parts, ("Ryujinx", "bis", "user", "save"))
        or _contains_ordered_parts(parts, ("Library", "Application Support", "Ryujinx"))
        or _contains_ordered_parts(parts, ("Desktop", "TomoKoreMod"))
    )


def get_default_settings() -> Dict[str, object]:
    return {
        "language": "zh",
        "theme": "light",
        "outputDirectory": "DESKTOP",
        "autoImportOutputsToLibrary": False,
        "defaultConversionMode": "png_to_compressed_pair",
        "rememberLastInputFolder": True,
        "lastInputFolder": "",
        "libraryViewMode": "grid",
        "confirmBeforeRemove": True,
        "zstdCompressionLevel": 19,
    }


def resolve_output_directory(value: object) -> Path:
    if value == "DESKTOP" or not isinstance(value, str) or not value.strip():
        return desktop_dir()
    return Path(value).expanduser()


def _normalize_settings(settings: Dict[str, object]) -> tuple[Dict[str, object], bool]:
    normalized = get_default_settings()
    changed = False

    for key in normalized:
        if key in settings:
            normalized[key] = settings[key]
        else:
            changed = True

    theme = normalized.get("theme")
    if theme not in {"light", "dark"}:
        normalized["theme"] = "light"
        changed = True

    language = normalized.get("language")
    if language not in {"zh", "en"}:
        normalized["language"] = "zh"
        changed = True

    output_directory = normalized.get("outputDirectory")
    if not isinstance(output_directory, str) or not output_directory.strip():
        normalized["outputDirectory"] = "DESKTOP"
        changed = True
    else:
        output_text = output_directory.replace("\\", "/")
        old_default = str(OUTPUTS_DIR).replace("\\", "/")
        resolved_output = resolve_output_directory(output_directory)
        if resolved_output.expanduser().resolve() == desktop_dir().expanduser().resolve():
            normalized["outputDirectory"] = "DESKTOP"
            changed = True
        output_text = str(normalized.get("outputDirectory", output_directory)).replace("\\", "/")
        if (
            normalized.get("outputDirectory") != "DESKTOP"
            and (
                _looks_like_legacy_private_output_path(output_text)
                or output_text == old_default
            )
        ):
            normalized["outputDirectory"] = "DESKTOP"
            changed = True

    if normalized.get("zstdCompressionLevel") not in range(1, 23):
        normalized["zstdCompressionLevel"] = 19
        changed = True

    if normalized != settings:
        changed = True

    return normalized, changed


def _ensure_data_dir():
    ensure_data_dirs()
    data_dir().mkdir(parents=True, exist_ok=True)


def load_settings() -> Dict[str, object]:
    _ensure_data_dir()
    if not SETTINGS_FILE.exists():
        defaults = get_default_settings()
        save_settings(defaults)
        return defaults
    try:
        with SETTINGS_FILE.open("r", encoding="utf-8") as f:
            loaded = json.load(f)
        if not isinstance(loaded, dict):
            raise ValueError("settings.json must contain an object")
        normalized, changed = _normalize_settings(loaded)
        if changed:
            _write_settings(normalized)
        return normalized
    except Exception:
        # backup corrupted file
        ts = datetime.utcnow().strftime("%Y%m%dT%H%M%SZ")
        broken = SETTINGS_FILE.with_name(f"settings.broken.{ts}.json")
        try:
            shutil.copy2(SETTINGS_FILE, broken)
        except Exception:
            pass
        defaults = get_default_settings()
        save_settings(defaults)
        return defaults


def _write_settings(settings: Dict[str, object]) -> Dict[str, object]:
    _ensure_data_dir()
    with SETTINGS_FILE.open("w", encoding="utf-8") as f:
        json.dump(settings, f, indent=2, ensure_ascii=False)
    return {"ok": True, "settings": settings}


def save_settings(settings: Dict[str, object]) -> Dict[str, object]:
    _ensure_data_dir()
    merged = get_default_settings()
    if SETTINGS_FILE.exists():
        try:
            with SETTINGS_FILE.open("r", encoding="utf-8") as f:
                existing = json.load(f)
            if isinstance(existing, dict):
                merged.update(existing)
        except Exception:
            pass
    merged.update(settings)
    merged, _ = _normalize_settings(merged)
    return _write_settings(merged)


def update_settings(patch: Dict[str, object]) -> Dict[str, object]:
    settings = load_settings()
    settings.update(patch)
    return save_settings(settings)


def reset_settings() -> Dict[str, object]:
    defaults = get_default_settings()
    return _write_settings(defaults)
