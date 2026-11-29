#!/usr/bin/env bash
set -euo pipefail

# 从瑞芯微官方仓库拉取最新 rkdeveloptool 源码，编译并安装到本地标准用户目录（默认 ~/.local/bin）。
for cmd in git clang++ brew; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: required command '$cmd' not found on PATH." >&2
    exit 1
  fi
done

LIBUSB_PREFIX="$(brew --prefix libusb)"
if [[ ! -d "$LIBUSB_PREFIX/include/libusb-1.0" ]]; then
  echo "ERROR: Homebrew libusb headers not found at $LIBUSB_PREFIX/include/libusb-1.0 (install with: brew install libusb)." >&2
  exit 1
fi

BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

git clone --depth=1 https://github.com/rockchip-linux/rkdeveloptool.git "$WORK_DIR/src"
printf '#define PACKAGE_VERSION "1.32"\n' > "$WORK_DIR/src/config.h"

mkdir -p "$BIN_DIR"
clang++ -std=c++11 -O2 \
  -I"$WORK_DIR/src" \
  -I"$LIBUSB_PREFIX/include/libusb-1.0" \
  "$WORK_DIR/src/"*.cpp \
  -L"$LIBUSB_PREFIX/lib" -lusb-1.0 -liconv \
  -o "$BIN_DIR/rkdeveloptool"

chmod 755 "$BIN_DIR/rkdeveloptool"
echo "Installed: $BIN_DIR/rkdeveloptool ($("$BIN_DIR/rkdeveloptool" -v | tr -d '\r'))"
