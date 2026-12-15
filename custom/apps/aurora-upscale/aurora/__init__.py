"""Aurora Upscale package constants."""

from __future__ import annotations

from pathlib import Path

APP_ID = "io.github.hafidz.AuroraUpscale"
APP_NAME = "Aurora Upscale"
APP_VERSION = "0.1.0"

ROOT_DIR = Path(__file__).resolve().parent.parent
BINARY_PATH = ROOT_DIR / "vendor" / "realesrgan" / "realesrgan-ncnn-vulkan"
MODELS_DIR = ROOT_DIR / "vendor" / "realesrgan" / "models"

CACHE_DIR = Path.home() / ".cache" / "aurora-upscale"
JOBS_DIR = CACHE_DIR / "jobs"
LAST_RUN_LOG = CACHE_DIR / "last-run.log"
