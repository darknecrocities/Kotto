#!/usr/bin/env bash
set -euo pipefail

# Downloads official k2-fsa SenseVoice-Small INT8 (ZH/EN/JA/KO/YUE, 2025-09-09)
# for 100% offline, ultra-fast (~0.4s) Japanese + English + code-switching ASR.
MODEL_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2025-09-09.tar.bz2"
TARGET_DIR="$(cd "$(dirname "$0")/.." && pwd)/assets/models/sensevoice"
TMP_DIR="$(mktemp -d)"

trap 'rm -rf "$TMP_DIR"' EXIT

mkdir -p "$TARGET_DIR"

if [[ -f "$TARGET_DIR/model.int8.onnx" && -f "$TARGET_DIR/tokens.txt" ]]; then
  echo "SenseVoice-Small INT8 already present in $TARGET_DIR"
  exit 0
fi

echo "Downloading SenseVoice-Small INT8 (~228 MB)..."
curl -fL "$MODEL_URL" -o "$TMP_DIR/sensevoice.tar.bz2"
tar -xjf "$TMP_DIR/sensevoice.tar.bz2" -C "$TMP_DIR"

EXTRACTED_DIR="$(find "$TMP_DIR" -maxdepth 1 -type d -name 'sherpa-onnx-sense-voice*' | head -n 1)"
cp "$EXTRACTED_DIR/model.int8.onnx" "$TARGET_DIR/model.int8.onnx"
cp "$EXTRACTED_DIR/tokens.txt" "$TARGET_DIR/tokens.txt"

echo "SenseVoice-Small INT8 ready in $TARGET_DIR:"
ls -lh "$TARGET_DIR"
