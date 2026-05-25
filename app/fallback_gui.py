from __future__ import annotations

import json
import subprocess
import sys
import threading
import tkinter as tk
from pathlib import Path
from tkinter import filedialog, messagebox, ttk

from app.config import OUTPUTS_DIR, PROJECT_ROOT, RUN_PY, ensure_data_dirs


MODES = {
    "Auto Detect to PNG": "auto_to_png",
    "UGC Texture to PNG": "ugctex_to_png",
    "Canvas to PNG": "canvas_to_png",
    "PNG to UGC Texture": "png_to_ugctex",
    "PNG to Canvas": "png_to_canvas",
}


class FallbackGUI(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.title("TomoKoreMod")
        self.geometry("820x560")
        self.inputs: list[Path] = []
        self.output_dir = tk.StringVar(value=str(OUTPUTS_DIR))
        self.mode_label = tk.StringVar(value="Auto Detect to PNG")
        self._build_ui()

    def _build_ui(self) -> None:
        root = ttk.Frame(self, padding=16)
        root.pack(fill="both", expand=True)

        ttk.Label(
            root,
            text="PNG files must be square. Non-square PNG files will not be automatically cropped.",
            foreground="#9a5b00",
        ).pack(anchor="w", pady=(0, 10))

        controls = ttk.Frame(root)
        controls.pack(fill="x", pady=(0, 10))
        ttk.Button(controls, text="Choose Files", command=self.choose_files).pack(side="left")
        ttk.Button(controls, text="Choose Folder", command=self.choose_folder).pack(side="left", padx=6)
        ttk.Button(controls, text="Clear", command=self.clear_inputs).pack(side="left")

        mode_row = ttk.Frame(root)
        mode_row.pack(fill="x", pady=(0, 10))
        ttk.Label(mode_row, text="Mode").pack(side="left")
        ttk.Combobox(
            mode_row,
            textvariable=self.mode_label,
            values=list(MODES.keys()),
            state="readonly",
            width=28,
        ).pack(side="left", padx=8)
        ttk.Button(mode_row, text="Output Folder", command=self.choose_output).pack(side="left")
        ttk.Label(mode_row, textvariable=self.output_dir).pack(side="left", padx=8)

        ttk.Button(root, text="Start Conversion", command=self.start_conversion).pack(anchor="w", pady=(0, 10))

        self.queue_text = tk.Text(root, height=8)
        self.queue_text.pack(fill="x", pady=(0, 10))
        self.log_text = tk.Text(root, height=16)
        self.log_text.pack(fill="both", expand=True)

    def choose_files(self) -> None:
        paths = filedialog.askopenfilenames(
            title="Choose files",
            filetypes=[("Supported", "*.png *.ugctex *.canvas"), ("All", "*.*")],
        )
        self.inputs.extend(Path(path) for path in paths)
        self.refresh_queue()

    def choose_folder(self) -> None:
        path = filedialog.askdirectory(title="Choose folder")
        if path:
            self.inputs.append(Path(path))
        self.refresh_queue()

    def choose_output(self) -> None:
        path = filedialog.askdirectory(title="Choose output folder")
        if path:
            self.output_dir.set(path)

    def clear_inputs(self) -> None:
        self.inputs.clear()
        self.refresh_queue()

    def refresh_queue(self) -> None:
        self.queue_text.delete("1.0", "end")
        for path in self.inputs:
            self.queue_text.insert("end", f"{path}\n")

    def append_log(self, message: str) -> None:
        self.log_text.insert("end", message.rstrip() + "\n")
        self.log_text.see("end")

    def start_conversion(self) -> None:
        if not self.inputs:
            messagebox.showinfo("TomoKoreMod", "Choose at least one file or folder first.")
            return
        threading.Thread(target=self._convert_worker, daemon=True).start()

    def _run_bridge(self, args: list[str]) -> dict:
        completed = subprocess.run(
            [sys.executable, str(RUN_PY), "bridge", *args],
            cwd=PROJECT_ROOT,
            text=True,
            capture_output=True,
            timeout=120,
        )
        try:
            payload = json.loads(completed.stdout)
        except json.JSONDecodeError:
            return {"ok": False, "error": f"stdout was not JSON:\n{completed.stdout}\n{completed.stderr}"}
        if completed.returncode != 0 and payload.get("ok", True):
            payload["ok"] = False
            payload["error"] = completed.stderr or "Bridge command failed."
        return payload

    def _convert_worker(self) -> None:
        output_dir = self.output_dir.get()
        mode = MODES[self.mode_label.get()]
        for path in list(self.inputs):
            command = "batch" if path.is_dir() else "convert"
            payload = self._run_bridge([
                command,
                "--input",
                str(path),
                "--output",
                output_dir,
                "--mode",
                mode,
            ])
            if payload.get("ok"):
                self.after(0, self.append_log, payload.get("message", f"Converted {path}"))
            else:
                self.after(0, self.append_log, payload.get("error", f"Failed: {path}"))


def main() -> int:
    ensure_data_dirs()
    app = FallbackGUI()
    app.mainloop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())