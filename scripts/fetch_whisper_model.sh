#!/usr/bin/env bash
set -euo pipefail

# Provision Sherpa-ONNX Whisper-base INT8 multilingual (EN + JA) offline ASR.
MODEL_NAME="sherpa-onnx-whisper-base"
ARCHIVE_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/${MODEL_NAME}.tar.bz2"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${ROOT_DIR}/assets/models/whisper"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

if [[ -f "${TARGET_DIR}/base-encoder.int8.onnx" && -f "${TARGET_DIR}/base-decoder.int8.onnx" && -f "${TARGET_DIR}/base-tokens.txt" ]]; then
  echo "Whisper-base INT8 ASR model already provisioned at ${TARGET_DIR}"
  exit 0
fi

echo "Downloading ${MODEL_NAME}.tar.bz2..."
curl -fL --retry 3 --retry-delay 2 "${ARCHIVE_URL}" -o "${TMP_DIR}/${MODEL_NAME}.tar.bz2"

echo "Extracting INT8 Whisper-base files..."
tar -xjf "${TMP_DIR}/${MODEL_NAME}.tar.bz2" -C "${TMP_DIR}"

SRC_DIR="${TMP_DIR}/${MODEL_NAME}"
mkdir -p "${TARGET_DIR}"
rm -f "${TARGET_DIR}"/*.onnx "${TARGET_DIR}"/*.txt
cp -f "${SRC_DIR}/base-encoder.int8.onnx" "${TARGET_DIR}/base-encoder.int8.onnx"
cp -f "${SRC_DIR}/base-decoder.int8.onnx" "${TARGET_DIR}/base-decoder.int8.onnx"
cp -f "${SRC_DIR}/base-tokens.txt" "${TARGET_DIR}/base-tokens.txt"

ls -lh "${TARGET_DIR}"
echo "Whisper-base INT8 ASR provisioned cleanly in ${TARGET_DIR}."
