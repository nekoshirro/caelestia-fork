"""GPU detection and 1-second telemetry polling (NVIDIA via nvidia-smi, AMD via sysfs)."""

from __future__ import annotations

import glob
import re
import shutil
import subprocess
import threading
import uuid
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

from PIL import Image

from aurora import BINARY_PATH, JOBS_DIR, MODELS_DIR
from aurora.config import load_config, save_config

_GPU_LINE_RE = re.compile(r"^\[(\d+)\s+(.+?)\]\s+queueC=")


@dataclass(frozen=True)
class GpuInfo:
    index: int
    name: str
    short_name: str
    is_nvidia: bool
    is_igpu: bool


@dataclass(frozen=True)
class GpuStats:
    index: int
    name: str
    short_name: str
    utilization: int | None
    vram_used_mb: int | None
    vram_total_mb: int | None
    temp_c: int | None
    is_nvidia: bool
    error: str | None = None


def _short_gpu_name(name: str, is_nvidia: bool) -> str:
    lower = name.lower()
    if is_nvidia:
        match = re.search(r"RTX\s*\d+\w*|GTX\s*\d+\w*", name, re.IGNORECASE)
        if match:
            return match.group(0).upper()
        return "NVIDIA"
    if "radeon" in lower or "amd" in lower:
        return "Radeon iGPU"
    return name[:18]


def _make_gpu_info(index: int, name: str) -> GpuInfo:
    lower = name.lower()
    is_nvidia = "nvidia" in lower or "geforce" in lower or "rtx" in lower
    is_igpu = not is_nvidia
    return GpuInfo(
        index=index,
        name=name,
        short_name=_short_gpu_name(name, is_nvidia),
        is_nvidia=is_nvidia,
        is_igpu=is_igpu,
    )


def _fallback_gpus() -> list[GpuInfo]:
    return [
        _make_gpu_info(0, "AMD Radeon Graphics"),
        _make_gpu_info(1, "NVIDIA GeForce RTX 3050 Laptop GPU"),
    ]


def detect_gpus(force: bool = False) -> list[GpuInfo]:
    """Detect Vulkan GPUs from realesrgan stderr (cached in config.json)."""
    cfg = load_config()
    if not force:
        cached = cfg.get("gpu_map") or {}
        if len(cached) >= 2:
            gpus = [_make_gpu_info(int(k), str(v)) for k, v in sorted(cached.items(), key=lambda item: int(item[0]))]
            return gpus

    if not BINARY_PATH.is_file():
        return _fallback_gpus()

    probe_dir = JOBS_DIR / f"probe_{uuid.uuid4().hex}"
    detected: dict[int, str] = {}
    try:
        probe_dir.mkdir(parents=True, exist_ok=True)
        in_path = probe_dir / "in.png"
        out_path = probe_dir / "out.png"
        Image.new("RGB", (32, 32), (66, 133, 244)).save(in_path, format="PNG")
        args = [
            str(BINARY_PATH),
            "-i",
            str(in_path),
            "-o",
            str(out_path),
            "-n",
            "realesrgan-x4plus-anime",
            "-s",
            "4",
            "-g",
            "0",
            "-m",
            str(MODELS_DIR),
            "-f",
            "png",
        ]
        proc = subprocess.run(
            args,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            timeout=15,
            check=False,
        )
        for line in proc.stderr.splitlines():
            m = _GPU_LINE_RE.match(line.strip())
            if m:
                detected[int(m.group(1))] = m.group(2).strip()
    except Exception:
        detected = {}
    finally:
        shutil.rmtree(probe_dir, ignore_errors=True)

    if len(detected) >= 1:
        cfg["gpu_map"] = {str(k): v for k, v in sorted(detected.items())}
        try:
            save_config(cfg)
        except OSError:
            pass
        return [_make_gpu_info(k, v) for k, v in sorted(detected.items())]

    return _fallback_gpus()


def _read_nvidia_stats(gpu: GpuInfo) -> GpuStats:
    try:
        proc = subprocess.run(
            [
                "nvidia-smi",
                "--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu",
                "--format=csv,noheader,nounits",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=2,
            check=False,
        )
        if proc.returncode != 0 or not proc.stdout.strip():
            raise RuntimeError(proc.stderr.strip() or "nvidia-smi unavailable")
        line = proc.stdout.strip().splitlines()[0]
        parts = [p.strip() for p in line.split(",")]
        util = int(float(parts[0])) if len(parts) > 0 and parts[0].isdigit() else None
        mem_used = int(float(parts[1])) if len(parts) > 1 and parts[1].replace(".", "", 1).isdigit() else None
        mem_total = int(float(parts[2])) if len(parts) > 2 and parts[2].replace(".", "", 1).isdigit() else None
        temp = int(float(parts[3])) if len(parts) > 3 and parts[3].replace(".", "", 1).isdigit() else None
        return GpuStats(
            index=gpu.index,
            name=gpu.name,
            short_name=gpu.short_name,
            utilization=util,
            vram_used_mb=mem_used,
            vram_total_mb=mem_total,
            temp_c=temp,
            is_nvidia=True,
        )
    except Exception as exc:
        return GpuStats(
            index=gpu.index,
            name=gpu.name,
            short_name=gpu.short_name,
            utilization=None,
            vram_used_mb=None,
            vram_total_mb=None,
            temp_c=None,
            is_nvidia=True,
            error=str(exc),
        )


def _read_amd_stats(gpu: GpuInfo) -> GpuStats:
    try:
        busy_paths = sorted(glob.glob("/sys/class/drm/card*/device/gpu_busy_percent"))
        if not busy_paths:
            raise FileNotFoundError("sysfs gpu_busy_percent not found")
        busy_file = Path(busy_paths[0])
        dev_dir = busy_file.parent
        util = int(busy_file.read_text(encoding="utf-8").strip())

        temp_c: int | None = None
        temp_paths = sorted(glob.glob(str(dev_dir / "hwmon" / "hwmon*" / "temp1_input")))
        if temp_paths:
            raw_temp = int(Path(temp_paths[0]).read_text(encoding="utf-8").strip())
            temp_c = raw_temp // 1000

        return GpuStats(
            index=gpu.index,
            name=gpu.name,
            short_name=gpu.short_name,
            utilization=max(0, min(100, util)),
            vram_used_mb=None,
            vram_total_mb=None,
            temp_c=temp_c,
            is_nvidia=False,
        )
    except Exception as exc:
        return GpuStats(
            index=gpu.index,
            name=gpu.name,
            short_name=gpu.short_name,
            utilization=None,
            vram_used_mb=None,
            vram_total_mb=None,
            temp_c=None,
            is_nvidia=False,
            error=str(exc),
        )


def read_gpu_stats(gpu: GpuInfo) -> GpuStats:
    """Read current utilization, VRAM (NVIDIA), and temperature for a GPU."""
    if gpu.is_nvidia:
        return _read_nvidia_stats(gpu)
    return _read_amd_stats(gpu)


class GpuMonitor:
    """Background 1-second polling thread emitting GPU stats via GLib.idle_add."""

    def __init__(self, gpu: GpuInfo, on_stats: Callable[[GpuStats], None], use_idle_add: bool = True) -> None:
        self._gpu = gpu
        self._on_stats = on_stats
        self._use_idle_add = use_idle_add
        self._stop_event = threading.Event()
        self._lock = threading.Lock()
        self._thread: threading.Thread | None = None

    def start(self) -> None:
        if self._thread is not None and self._thread.is_alive():
            return
        self._stop_event.clear()
        self._thread = threading.Thread(target=self._loop, name="gpu-monitor", daemon=True)
        self._thread.start()

    def set_gpu(self, gpu: GpuInfo) -> None:
        with self._lock:
            self._gpu = gpu
        self._emit_once()

    def stop(self) -> None:
        self._stop_event.set()

    def _emit_once(self) -> None:
        with self._lock:
            gpu = self._gpu
        stats = read_gpu_stats(gpu)
        if self._use_idle_add:
            try:
                from gi.repository import GLib
                GLib.idle_add(self._dispatch, stats)
                return
            except Exception:
                pass
        self._on_stats(stats)

    def _dispatch(self, stats: GpuStats) -> bool:
        if not self._stop_event.is_set():
            self._on_stats(stats)
        return False

    def _loop(self) -> None:
        while not self._stop_event.is_set():
            self._emit_once()
            self._stop_event.wait(1.0)
