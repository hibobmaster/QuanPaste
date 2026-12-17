# shellcheck shell=bash
# Shared by local, development and distribution packaging.
export QUANPASTE_VERSION=1.1.0
export QUANPASTE_BUILD=11
export QUANPASTE_BUNDLE_ID="${QUANPASTE_BUNDLE_ID:-com.bobmaster.quanpaste}"
export LIBWEBP_VERSION=1.6.0
export LIBWEBP_SHA256=e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564

require_arm64() {
  local arch
  arch=$(uname -m)
  if [[ "$arch" != "arm64" ]]; then
    echo "Error: QuanPaste currently supports Apple Silicon (arm64) Macs only; detected host architecture '$arch'." >&2
    exit 1
  fi
}

validate_bundle_id() {
  if [[ ! "$QUANPASTE_BUNDLE_ID" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9]$ ]]; then
    echo "Error: Invalid QUANPASTE_BUNDLE_ID '$QUANPASTE_BUNDLE_ID'. Expected a reverse-DNS identifier (e.g. com.example.quanpaste)." >&2
    exit 2
  fi
}
