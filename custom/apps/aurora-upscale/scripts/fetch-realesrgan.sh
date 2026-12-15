#!/usr/bin/env bash
set -euo pipefail

URL="https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesrgan-ncnn-vulkan-20220424-ubuntu.zip"
EXPECTED_SHA256="e5aa6eb131234b87c0c51f82b89390f5e3e642b7b70f2b9bbe95b6a285a40c96"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENDOR_DIR="$REPO_ROOT/vendor/realesrgan"
STAMP_FILE="$VENDOR_DIR/.sha256"
ZIP_PATH="$REPO_ROOT/vendor/realesrgan-ncnn-vulkan-20220424-ubuntu.zip"

cleanup() {
    rm -f "$ZIP_PATH"
}
trap cleanup EXIT INT TERM

models_ready() {
    [ -x "$VENDOR_DIR/realesrgan-ncnn-vulkan" ] &&
    [ -f "$VENDOR_DIR/models/realesrgan-x4plus-anime.bin" ] &&
    [ -f "$VENDOR_DIR/models/realesrgan-x4plus-anime.param" ] &&
    [ -f "$VENDOR_DIR/models/realesrgan-x4plus.bin" ] &&
    [ -f "$VENDOR_DIR/models/realesrgan-x4plus.param" ]
}

if models_ready && [ -f "$STAMP_FILE" ] && [ "$(cat "$STAMP_FILE")" = "$EXPECTED_SHA256" ]; then
    echo "realesrgan-ncnn-vulkan is already ready (SHA-256 verified)."
    exit 0
fi

mkdir -p "$VENDOR_DIR"

echo "Downloading realesrgan-ncnn-vulkan v0.2.5.0..."
curl -fL --retry 3 -o "$ZIP_PATH" "$URL"

ACTUAL_SHA256="$(sha256sum "$ZIP_PATH" | awk '{print $1}')"
echo "ZIP SHA-256: $ACTUAL_SHA256"
if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]; then
    echo "FAILED: SHA-256 mismatch (expected $EXPECTED_SHA256)" >&2
    exit 1
fi

echo "Extracting binary and models/ to $VENDOR_DIR..."
unzip -qo "$ZIP_PATH" realesrgan-ncnn-vulkan 'models/*' -d "$VENDOR_DIR"
chmod +x "$VENDOR_DIR/realesrgan-ncnn-vulkan"

if ! models_ready; then
    echo "FAILED: required binary or models missing after extraction." >&2
    exit 1
fi

printf '%s\n' "$EXPECTED_SHA256" > "$STAMP_FILE"
rm -f "$ZIP_PATH"
echo "Done: realesrgan-ncnn-vulkan and models/ installed in $VENDOR_DIR."
