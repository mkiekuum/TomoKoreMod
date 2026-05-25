from __future__ import annotations

import importlib.util
import os
import subprocess
import sys
from pathlib import Path

from app.config import PROJECT_ROOT, SWIFT_APP_DIR, ensure_data_dirs


DEPENDENCIES = ("PIL", "numpy")
LAUNCH_LOG = Path.home() / "Library" / "Logs" / "TomoKoreMod" / "launch.log"
SWIFT_WINDOW_LOADED_MARKER = "SwiftUI window loaded"


def _maybe_reexec_project_venv() -> None:
    venv_python = PROJECT_ROOT / ".venv" / "bin" / "python"
    if os.environ.get("TOMOKOREMOD_NO_VENV_REEXEC") == "1":
        return
    if not venv_python.is_file():
        return
    if Path(sys.executable).resolve() == venv_python.resolve():
        return

    env = os.environ.copy()
    env["TOMOKOREMOD_NO_VENV_REEXEC"] = "1"
    env["TOMOKOREMOD_ROOT"] = str(PROJECT_ROOT)
    os.execve(str(venv_python), [str(venv_python), str(PROJECT_ROOT / "run.py"), *sys.argv[1:]], env)


def _missing_dependencies() -> list[str]:
    missing: list[str] = []
    for module_name in DEPENDENCIES:
        if importlib.util.find_spec(module_name) is None:
            missing.append("Pillow" if module_name == "PIL" else module_name)
    return missing


def _print_dependency_help(missing: list[str]) -> None:
    print(
        "Missing Python dependencies: " + ", ".join(missing),
        file=sys.stderr,
    )
    print("Please run: python3 -m pip install -r requirements.txt", file=sys.stderr)


def _launch_fallback_gui() -> int:
    from app.fallback_gui import main as fallback_main

    return fallback_main()


def _launch_log_position() -> int:
    try:
        return LAUNCH_LOG.stat().st_size
    except OSError:
        return 0


def _launch_log_contains_window_loaded_since(position: int) -> bool:
    try:
        with LAUNCH_LOG.open("rb") as handle:
            size = LAUNCH_LOG.stat().st_size
            if position <= size:
                handle.seek(position)
            data = handle.read()
    except OSError:
        return False
    text = data.decode("utf-8", errors="replace")
    return SWIFT_WINDOW_LOADED_MARKER in text


def _launch_swiftui() -> int:
    if not SWIFT_APP_DIR.is_dir():
        return 1

    launch_log_position = _launch_log_position()
    env = os.environ.copy()
    env["TOMOKOREMOD_BACKEND_ROOT"] = str(PROJECT_ROOT)
    env["TOMOKOREMOD_ROOT"] = str(PROJECT_ROOT)
    env["TOMOKOREMOD_MODE"] = "development"
    try:
        completed = subprocess.run(["swift", "run"], cwd=SWIFT_APP_DIR, env=env, check=False)
    except Exception as exc:
        print(f"SwiftUI launch failed: {exc}", file=sys.stderr)
        return 1
    if completed.returncode != 0 and _launch_log_contains_window_loaded_since(launch_log_position):
        return 0
    return int(completed.returncode)


def launch_gui() -> int:
    ensure_data_dirs()
    missing = _missing_dependencies()
    if missing:
        _print_dependency_help(missing)

    swift_status = _launch_swiftui()
    if swift_status == 0:
        return 0

    print("SwiftUI launch failed. Opening fallback Python GUI.", file=sys.stderr)
    return _launch_fallback_gui()


def main(argv: list[str] | None = None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    _maybe_reexec_project_venv()
    os.chdir(PROJECT_ROOT)
    if argv and argv[0] == "bridge":
        from app.backend_bridge import main_bridge

        return main_bridge(argv[1:])
    if argv:
        print("Usage: python3 run.py [bridge <command> ...]", file=sys.stderr)
        return 2
    return launch_gui()


if __name__ == "__main__":
    raise SystemExit(main())