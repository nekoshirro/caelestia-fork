#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_ID="io.github.hafidz.AuroraUpscale"
ICON_SRC="$ROOT_DIR/assets/${APP_ID}.svg"
ICON_DST="$HOME/.local/share/icons/hicolor/scalable/apps/${APP_ID}.svg"
APPS_DIR="$HOME/.local/share/applications"
DESKTOP_DST="$APPS_DIR/${APP_ID}.desktop"

install -Dm644 "$ICON_SRC" "$ICON_DST"
mkdir -p "$APPS_DIR"

cat > "$DESKTOP_DST" <<EOF
[Desktop Entry]
Type=Application
Name=Aurora Upscale
GenericName=AI Image & Video Upscaler
Comment=Upscale images and videos with Real-ESRGAN and RIFE on local GPU
Exec=${ROOT_DIR}/run.sh %f
Path=${ROOT_DIR}
Icon=${APP_ID}
Terminal=false
Categories=Graphics;2DGraphics;Utility;
Keywords=upscale;ai;esrgan;rife;image;video;fps;anime;photo;
MimeType=image/png;image/jpeg;image/webp;image/bmp;video/mp4;video/x-matroska;video/webm;video/quicktime;
StartupNotify=true
StartupWMClass=${APP_ID}
EOF

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APPS_DIR" || true
fi

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$DESKTOP_DST"
  echo "DESKTOP_VALIDATE_OK"
fi
