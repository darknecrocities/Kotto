#!/usr/bin/env bash
set -euo pipefail

# Provision Sherpa-ONNX Whisper-tiny INT8 multilingual (EN + JA) offline ASR (~40 MB).
MODEL_NAME="sherpa-onnx-whisper-tiny"
ARCHIVE_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/${MODEL_NAME}.tar.bz2"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${ROOT_DIR}/assets/models/whisper"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

if [[ -f "${TARGET_DIR}/tiny-encoder.int8.onnx" && -f "${TARGET_DIR}/tiny-decoder.int8.onnx" && -f "${TARGET_DIR}/tiny-tokens.txt" ]]; then
  echo "Whisper-tiny INT8 ASR model already provisioned at ${TARGET_DIR}"
  exit 0
fi

echo "Downloading ${MODEL_NAME}.tar.bz2..."
curl -fL --retry 3 --retry-delay 2 "${ARCHIVE_URL}" -o "${TMP_DIR}/${MODEL_NAME}.tar.bz2"

echo "Extracting INT8 Whisper-tiny files..."
tar -xjf "${TMP_DIR}/${MODEL_NAME}.tar.bz2" -C "${TMP_DIR}"

SRC_DIR="${TMP_DIR}/${MODEL_NAME}"
mkdir -p "${TARGET_DIR}"
cp -f "${SRC_DIR}/tiny-encoder.int8.onnx" "${TARGET_DIR}/tiny-encoder.int8.onnx"
cp -f "${SRC_DIR}/tiny-decoder.int8.onnx" "${TARGET_DIR}/tiny-decoder.int8.onnx"
cp -f "${SRC_DIR}/tiny-tokens.txt" "${TARGET_DIR}/tiny-tokens.txt"

ls -lh "${TARGET_DIR}"
echo "Whisper-tiny INT8 ASR provisioned cleanly in ${TARGET_DIR}."
