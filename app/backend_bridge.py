from __future__ import annotations

import argparse
import importlib
import json
import sys
import traceback
import shutil
import platform
import time
from pathlib import Path
from typing import Any, Dict

from app.config import PROJECT_ROOT

if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

from python_core import converter, library_manager
from python_core.dds_tools import DDS_HEADER_SIZE, data_dir, ensure_data_dirs, get_asset_path
from python_core.swizzle_tools import run_swizzle_self_test
from app.settings_store import resolve_output_directory


COMMANDS = [
    "convert",
    "batch",
    "import-library",
    "list-library",
    "remove-library",
    "update-library",
    "self-test",
    "get-settings",
    "save-settings",
    "reset-settings",
    "import-outputs",
    "clear-logs",
    "export-diagnostics",
    "rebuild-library-index",
]


def _print_json(payload: Dict[str, Any] | list[Dict[str, Any]]) -> None:
    print(json.dumps(payload, ensure_ascii=False, sort_keys=True))


def _dependency_status() -> Dict[str, Any]:
    status: Dict[str, Any] = {}
    try:
        pillow = importlib.import_module("PIL")

        status["pillow"] = {"ok": True, "version": getattr(pillow, "__version__", "unknown")}
    except Exception as exc:
        status["pillow"] = {"ok": False, "error": str(exc)}

    try:
        numpy = importlib.import_module("numpy")

        status["numpy"] = {"ok": True, "version": getattr(numpy, "__version__", "unknown")}
    except Exception as exc:
        status["numpy"] = {"ok": False, "error": str(exc)}
    return status


def self_test() -> Dict[str, Any]:
    checks: Dict[str, Any] = {}
    try:
        ensure_data_dirs()
        header_path = get_asset_path("DDSHeader.ugctex")
        checks["dds_header_exists"] = header_path.exists()
        checks["dds_header_size"] = header_path.stat().st_size if header_path.exists() else None
        checks["dds_header_valid"] = checks["dds_header_size"] == DDS_HEADER_SIZE
        checks["dependencies"] = _dependency_status()
        checks["swizzle"] = run_swizzle_self_test()
        checks["data_dirs"] = {
            name: (data_dir() / name).exists()
            for name in ("library", "outputs", "logs", "temp")
        }
        checks["library"] = library_manager.library_self_test()
        ok = (
            checks["dds_header_exists"]
            and checks["dds_header_valid"]
            and checks["dependencies"]["pillow"].get("ok")
            and checks["dependencies"]["numpy"].get("ok")
            and all(checks["swizzle"].values())
            and all(checks["data_dirs"].values())
            and checks["library"].get("ok")
        )
        return {"ok": bool(ok), "checks": checks}
    except Exception as exc:
        return {"ok": False, "checks": checks, "error": str(exc)}


class JSONArgumentParser(argparse.ArgumentParser):
    def error(self, message: str) -> None:
        _print_json({"ok": False, "error": message, "commands": COMMANDS})
        raise SystemExit(2)


def build_parser() -> argparse.ArgumentParser:
    parser = JSONArgumentParser(description="TomoKoreMod internal Python bridge")
    subparsers = parser.add_subparsers(dest="command", required=True, parser_class=JSONArgumentParser)

    convert_parser = subparsers.add_parser("convert")
    convert_parser.add_argument("--input", required=True)
    convert_parser.add_argument("--output", required=True)
    convert_parser.add_argument("--mode", default="texture_to_png")
    convert_parser.add_argument("--output-name", default=None)
    convert_parser.add_argument("--level", type=int, default=19)

    batch_parser = subparsers.add_parser("batch")
    batch_parser.add_argument("--input", required=True)
    batch_parser.add_argument("--output", required=True)
    batch_parser.add_argument("--mode", default="texture_to_png")
    batch_parser.add_argument("--output-name", default=None)
    batch_parser.add_argument("--level", type=int, default=19)

    import_parser = subparsers.add_parser("import-library")
    import_parser.add_argument("--input", required=True)

    subparsers.add_parser("list-library")

    remove_parser = subparsers.add_parser("remove-library")
    remove_parser.add_argument("--id", required=True)

    update_parser = subparsers.add_parser("update-library")
    update_parser.add_argument("--id", required=True)
    update_parser.add_argument("--data", required=True, help="JSON object with allowed fields")

    subparsers.add_parser("self-test")
    subparsers.add_parser("get-settings")
    save_settings_parser = subparsers.add_parser("save-settings")
    save_settings_parser.add_argument("--json", required=True)
    subparsers.add_parser("reset-settings")
    subparsers.add_parser("import-outputs")
    subparsers.add_parser("clear-logs")
    subparsers.add_parser("export-diagnostics")
    subparsers.add_parser("rebuild-library-index")
    return parser


def main_bridge(argv: list[str] | None = None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    if not argv:
        _print_json(
            {
                "ok": True,
                "message": "This is the internal JSON backend bridge for TomoKoreMod. Ordinary users should run python3 run.py.",
                "commands": COMMANDS,
            }
        )
        return 0

    parser = build_parser()
    args = parser.parse_args(argv)

    try:
        if args.command == "convert":
            _print_json(converter.convert_file(Path(args.input), resolve_output_directory(args.output), args.mode, output_name=args.output_name, level=args.level))
        elif args.command == "batch":
            _print_json(converter.convert_batch(Path(args.input), resolve_output_directory(args.output), args.mode, output_name=args.output_name, level=args.level))
        elif args.command == "import-library":
            ip = Path(args.input)
            if ip.is_dir():
                # import all supported files in directory
                results = []
                for child in sorted(ip.rglob("*")):
                    if child.is_file():
                        results.append(library_manager.import_to_library(child))
                _print_json({"ok": True, "results": results})
            else:
                _print_json(library_manager.import_to_library(Path(args.input)))
        elif args.command == "list-library":
            _print_json({"ok": True, "items": library_manager.list_library_items()})
        elif args.command == "import-outputs":
            _print_json(library_manager.import_outputs())
        elif args.command == "clear-logs":
            # clear the main app log
            try:
                from python_core.dds_tools import data_dir

                log_path = data_dir() / "logs" / "app.log"
                log_path.write_text("")
                _print_json({"ok": True})
            except Exception as exc:
                _print_json({"ok": False, "error": str(exc)})
        elif args.command == "export-diagnostics":
            try:
                from python_core.dds_tools import data_dir
                import shutil, platform, time

                ts = time.strftime("%Y%m%dT%H%M%SZ")
                out = data_dir() / "temp" / f"diagnostics_{ts}"
                out.mkdir(parents=True, exist_ok=True)
                # settings
                try:
                    from app.settings_store import load_settings

                    with (out / "settings.json").open("w", encoding="utf-8") as f:
                        json.dump(load_settings(), f, indent=2, ensure_ascii=False)
                except Exception:
                    pass
                # log
                try:
                    shutil.copy2(data_dir() / "logs" / "app.log", out / "app.log")
                except Exception:
                    pass
                # self-test
                try:
                    st = self_test()
                    with (out / "self_test.json").open("w", encoding="utf-8") as f:
                        json.dump(st, f, indent=2, ensure_ascii=False)
                except Exception:
                    pass
                # requirements
                try:
                    shutil.copy2(PROJECT_ROOT / "requirements.txt", out / "requirements.txt")
                except Exception:
                    pass
                # tree
                try:
                    with (out / "tree.txt").open("w", encoding="utf-8") as f:
                        for p in sorted(PROJECT_ROOT.iterdir()):
                            f.write(str(p) + "\n")
                except Exception:
                    pass
                # python version
                try:
                    with (out / "python_version.txt").open("w", encoding="utf-8") as f:
                        f.write(sys.version)
                except Exception:
                    pass

                _print_json({"ok": True, "path": str(out)})
            except Exception as exc:
                _print_json({"ok": False, "error": str(exc)})
        elif args.command == "rebuild-library-index":
            try:
                items = library_manager.list_library_items()
                _print_json({"ok": True, "count": len(items)})
            except Exception as exc:
                _print_json({"ok": False, "error": str(exc)})
        elif args.command == "get-settings":
            from app.settings_store import load_settings

            _print_json({"ok": True, "settings": load_settings()})
        elif args.command == "save-settings":
            from app.settings_store import save_settings

            payload = json.loads(args.json)
            _print_json(save_settings(payload))
        elif args.command == "reset-settings":
            from app.settings_store import reset_settings

            _print_json(reset_settings())
        elif args.command == "remove-library":
            _print_json(library_manager.remove_library_item(args.id))
        elif args.command == "update-library":
            _print_json(library_manager.update_library_item(args.id, json.loads(args.data)))
        elif args.command == "self-test":
            _print_json(self_test())
        else:
            _print_json({"ok": False, "error": f"Unknown command: {args.command}"})
            return 2
        return 0
    except Exception as exc:
        print(traceback.format_exc(), file=sys.stderr)
        _print_json({"ok": False, "error": str(exc)})
        return 1


if __name__ == "__main__":
    raise SystemExit(main_bridge())