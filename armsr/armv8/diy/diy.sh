#!/bin/bash

set -euo pipefail

HONK_REPO="6106757-lab/honk-inbound"
HONK_TMP="$(mktemp -d ./.honk-tmp.XXXXXX)"
trap 'rm -rf "$HONK_TMP"' EXIT

# Clone packages
git clone https://github.com/QiuSimons/luci-app-daeuniverse --single-branch --depth=1 clone/daeuniverse
git clone https://github.com/ophub/luci-app-amlogic --single-branch --depth=1 clone/amlogic
git clone https://github.com/Openwrt-Passwall/openwrt-passwall --depth=1 clone/passwall
git clone https://github.com/Zerogiven-OpenWRT-Packages/luci-app-podman --single-branch --depth=1 feeds/luci/applications/luci-app-podman

# Replace the original dae packages with daeuniverse + honk only.
rm -rf feeds/luci/applications/luci-app-dae \
       feeds/luci/applications/luci-app-daeuniverse \
       feeds/luci/applications/luci-app-honk \
       feeds/luci/applications/luci-app-passwall \
       feeds/luci/libs/luci-lib-daeuniverse \
       feeds/packages/net/dae \
       feeds/packages/net/honk \
       feeds/packages/net/vmlinux-btf-builtin
cp -rf clone/amlogic/luci-app-amlogic clone/passwall/luci-app-passwall feeds/luci/applications/
cp -rf clone/daeuniverse/luci-app-daeuniverse feeds/luci/applications/
cp -rf clone/daeuniverse/honk feeds/packages/net/

# Download the latest honk-core release (including pre-releases) for N1.
# N1 uses AArch64 and the firmware is packaged with a Linux 6.12 kernel.
# Prefer the 6.12 build, then the generic build, and finally the 6.6 CO-RE build.
AUTH_ARGS=()
if [ -n "${GH_TOKEN:-}" ]; then
    AUTH_ARGS=(-H "Authorization: Bearer ${GH_TOKEN}")
fi
curl -fsSL --retry 3 \
    -H "Accept: application/vnd.github+json" \
    "${AUTH_ARGS[@]}" \
    "https://api.github.com/repos/${HONK_REPO}/releases?per_page=10" \
    -o "$HONK_TMP/releases.json"

mapfile -t HONK_META < <(python3 - "$HONK_TMP/releases.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    releases = json.load(f)


def priority(name):
    if "-6.12-" in name:
        return 0
    if "-6.6-" in name:
        return 2
    return 1


for release in releases:
    if release.get("draft"):
        continue
    assets = [
        asset for asset in release.get("assets", [])
        if asset["name"].startswith("honk-core-")
        and "aarch64-unknown-linux-musl" in asset["name"]
        and asset["name"].endswith("-full.tar.gz")
    ]
    if not assets:
        continue
    asset = min(assets, key=lambda item: priority(item["name"]))
    digest = asset.get("digest") or ""
    print(release["tag_name"])
    print(asset["browser_download_url"])
    print(digest.removeprefix("sha256:"))
    sys.exit(0)

sys.exit("No AArch64 honk-core release asset found")
PY
)

if [ "${#HONK_META[@]}" -ne 3 ]; then
    echo "diy: failed to resolve the honk-core release" >&2
    exit 1
fi
HONK_TAG="${HONK_META[0]%$'\r'}"
HONK_URL="${HONK_META[1]%$'\r'}"
HONK_SHA256="${HONK_META[2]%$'\r'}"

echo "diy: downloading honk-core ${HONK_TAG} (aarch64)"
curl -fSL --retry 3 "$HONK_URL" -o "$HONK_TMP/honk-core.tar.gz"
if [ -n "$HONK_SHA256" ]; then
    echo "${HONK_SHA256}  ${HONK_TMP}/honk-core.tar.gz" | sha256sum -c -
fi

mkdir -p "$HONK_TMP/extract"
tar -xzf "$HONK_TMP/honk-core.tar.gz" -C "$HONK_TMP/extract"
HONK_CORE="$(find "$HONK_TMP/extract" -type f -name honk-core -print -quit)"
if [ -z "$HONK_CORE" ]; then
    echo "diy: honk-core was not found in the release archive" >&2
    exit 1
fi

HONK_FILE_DESC="$(file -b "$HONK_CORE")"
grep -qi 'ARM aarch64' <<< "$HONK_FILE_DESC" || {
    echo "diy: invalid honk-core architecture: ${HONK_FILE_DESC}" >&2
    exit 1
}
grep -qi 'statically linked' <<< "$HONK_FILE_DESC" || {
    echo "diy: honk-core must be statically linked: ${HONK_FILE_DESC}" >&2
    exit 1
}

mkdir -p feeds/packages/net/honk/files
install -m 0755 "$HONK_CORE" feeds/packages/net/honk/files/honk-core.bin
printf '%s\n' "$HONK_TAG" > feeds/packages/net/honk/files/.honk-release

# The core is already built; skip the upstream Rust/Zig build invocation.
sed -i '/build_honk_core\.sh/d' feeds/packages/net/honk/Makefile
if grep -q 'build_honk_core\.sh' feeds/packages/net/honk/Makefile; then
    echo "diy: failed to disable the honk source build" >&2
    exit 1
fi

# rust host 构建（shadowsocks-rust 依赖）默认带 llvm.download-ci-llvm=true，
# bootstrap 会去 ci-artifacts.rust-lang.org 拉对应版本+commit 的预编译 LLVM。
# 该构件在 rust 刚发版、或被 ci 清理时会 404，整个编译直接 Error 2：
#   ERROR: failed to download llvm from ci
# 这里先探测一次，探不到就退回源码编译 LLVM（慢一些，但不会失败）。
RUST_MK="feeds/packages/lang/rust/Makefile"
if [ -f "$RUST_MK" ] && grep -q 'llvm\.download-ci-llvm=true' "$RUST_MK"; then
    RUST_VER="$(sed -n 's/^PKG_VERSION:=//p' "$RUST_MK" | head -1 | tr -d ' \r')"
    RUST_COMMIT="$(curl -fsSL --retry 3 \
        "https://static.rust-lang.org/dist/channel-rust-${RUST_VER}.toml" \
        | sed -n 's/^git_commit_hash = "\(.*\)"/\1/p' | sort -u | head -1)"
    RUST_CI_URL="https://ci-artifacts.rust-lang.org/rustc-builds/${RUST_COMMIT}/rust-dev-${RUST_VER}-x86_64-unknown-linux-gnu.tar.xz"
    RUST_CI_CODE="$(curl -s -o /dev/null -w '%{http_code}' -r 0-0 "$RUST_CI_URL" || true)"
    if [ "$RUST_CI_CODE" = "200" ] || [ "$RUST_CI_CODE" = "206" ]; then
        echo "diy: rust ${RUST_VER} ci-llvm available (${RUST_CI_CODE}), keep download-ci-llvm=true"
    else
        sed -i 's/llvm\.download-ci-llvm=true/llvm.download-ci-llvm=false/' "$RUST_MK"
        echo "diy: rust ${RUST_VER} ci-llvm missing (HTTP ${RUST_CI_CODE}), switched to download-ci-llvm=false" >&2
    fi
fi

# Clean packages
rm -rf clone

echo "diy: integrated luci-app-daeuniverse with honk-core ${HONK_TAG}; dae is disabled"
