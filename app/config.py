from __future__ import annotations

import os
from pathlib import Path


APP_NAME = "TomoKoreMod"


def is_project_root(path: Path) -> bool:
    return (
        (path / "run.py").is_file()
        and (path / "app" / "backend_bridge.py").is_file()
        and (path / "python_core").is_dir()
        and (path / "requirements.txt").is_file()
    )


def find_project_root(start: Path | None = None) -> Path:
    release_mode = os.environ.get("TOMOKOREMOD_MODE") == "release"
    env_root = os.environ.get("TOMOKOREMOD_BACKEND_ROOT") or os.environ.get("TOMOKOREMOD_ROOT")
    if env_root:
        candidate = Path(env_root).expanduser().resolve()
        if is_project_root(candidate):
            return candidate
        if release_mode:
            return candidate

    if release_mode:
        bundled_candidate = Path(__file__).resolve().parents[1]
        if is_project_root(bundled_candidate):
            return bundled_candidate
        return bundled_candidate

    current = (start or Path.cwd()).expanduser().resolve()
    search_points = [current]
    try:
        search_points.append(Path(__file__).resolve())
    except NameError:
        pass

    for point in search_points:
        directory = point if point.is_dir() else point.parent
        for candidate in (directory, *directory.parents):
            if is_project_root(candidate):
                return candidate

    return current


def application_support_dir() -> Path:
    env_dir = os.environ.get("TOMOKOREMOD_USER_DATA_DIR")
    if env_dir:
        return Path(env_dir).expanduser().resolve()
    return Path.home() / "Library" / "Application Support" / APP_NAME


def desktop_dir() -> Path:
    return Path.home() / "Desktop"


def runtime_mode() -> str:
    value = os.environ.get("TOMOKOREMOD_MODE", "development")
    return "release" if value == "release" else "development"


PROJECT_ROOT = find_project_root()
DATA_DIR = application_support_dir() if runtime_mode() == "release" else PROJECT_ROOT / "data"
OUTPUTS_DIR = DATA_DIR / "outputs"
LOGS_DIR = DATA_DIR / "logs"
TEMP_DIR = DATA_DIR / "temp"
LIBRARY_DIR = DATA_DIR / "library"
RUN_PY = PROJECT_ROOT / "run.py"
REQUIREMENTS = PROJECT_ROOT / "requirements.txt"
SWIFT_APP_DIR = PROJECT_ROOT / "swift_app"


def ensure_data_dirs() -> None:
    for directory in (LIBRARY_DIR, LOGS_DIR, OUTPUTS_DIR, TEMP_DIR):
        directory.mkdir(parents=True, exist_ok=True)