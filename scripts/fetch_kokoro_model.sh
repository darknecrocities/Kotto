#!/usr/bin/env bash
set -euo pipefail

# Provision the official Sherpa-ONNX Kokoro INT8 multilingual TTS model
# (includes natural Japanese male voice `jm_kumo`, speaker ID 41).
MODEL_NAME="kokoro-int8-multi-lang-v1_0"
ARCHIVE_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/${MODEL_NAME}.tar.bz2"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${ROOT_DIR}/assets/models/kokoro"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

if [[ -f "${TARGET_DIR}/model.int8.onnx" && -f "${TARGET_DIR}/voices.bin" && -f "${TARGET_DIR}/tokens.txt" ]]; then
  echo "Kokoro INT8 model already provisioned at ${TARGET_DIR}"
  exit 0
fi

echo "Downloading ${MODEL_NAME}.tar.bz2..."
curl -fL --retry 3 --retry-delay 2 "${ARCHIVE_URL}" -o "${TMP_DIR}/${MODEL_NAME}.tar.bz2"

echo "Extracting ${MODEL_NAME}..."
tar -xjf "${TMP_DIR}/${MODEL_NAME}.tar.bz2" -C "${TMP_DIR}"

SRC_DIR="${TMP_DIR}/${MODEL_NAME}"
mkdir -p "${TARGET_DIR}"

cp -f "${SRC_DIR}/model.int8.onnx" "${TARGET_DIR}/model.int8.onnx"
cp -f "${SRC_DIR}/voices.bin" "${TARGET_DIR}/voices.bin"
cp -f "${SRC_DIR}/tokens.txt" "${TARGET_DIR}/tokens.txt"
rm -rf "${TARGET_DIR}/espeak-ng-data" "${TARGET_DIR}/espeak-ng-data.zip" "${TARGET_DIR}/manifest.json"

echo "Kokoro INT8 model provisioned cleanly in ${TARGET_DIR}."
