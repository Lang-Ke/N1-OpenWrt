#!/bin/bash
set -e

# Remove old packages
rm -rf feeds/luci/applications/luci-app-dae feeds/luci/applications/luci-app-passwall feeds/packages/net/dae

# Clone new packages
git clone https://github.com/daeuniverse/openwrt-packages --single-branch --depth=1 clone/daepkg
DAE_TAG="v$(sed -n 's/^PKG_VERSION:=//p' clone/daepkg/dae/Makefile | sed 's/.*,//; s/)$//')"
git clone --recurse-submodules --depth=1 --branch "$DAE_TAG" https://github.com/daeuniverse/dae clone/daepkg/dae/src
git clone https://github.com/Openwrt-Passwall/openwrt-passwall --depth=1 clone/passwall
git clone https://github.com/ophub/luci-app-amlogic --single-branch --depth=1 clone/amlogic
git clone https://github.com/Zerogiven-OpenWRT-Packages/luci-app-podman --single-branch --depth=1 feeds/luci/applications/luci-app-podman

# Adjust source code
awk '{ print } index($0, "$(LN) ../v2ray/geosite.dat") { print "\t$(INSTALL_DIR) $(1)/lib/upgrade/keep.d"; print "\techo /etc/dae > $(1)/lib/upgrade/keep.d/dae" }' clone/daepkg/dae/Makefile > clone/daepkg/dae/Makefile.new && mv clone/daepkg/dae/Makefile.new clone/daepkg/dae/Makefile
grep -q 'keep.d/dae' clone/daepkg/dae/Makefile || { echo 'diy: failed to add keep.d install line to dae Makefile'; exit 1; }
sed -i 's|^PKG_BUILD_DIR:=|PKG_BUILD_DEPENDS:=golang1.27/host\nPKG_BUILD_DIR:=|' clone/daepkg/dae/Makefile
grep -q 'PKG_BUILD_DEPENDS:=golang1.27/host' clone/daepkg/dae/Makefile || { echo 'diy: failed to inject golang build dep into dae Makefile'; exit 1; }
# rust host 工具链（podman / shadowsocks-rust 依赖）默认带 llvm.download-ci-llvm=true，
# bootstrap 会去 ci-artifacts.rust-lang.org 拉对应版本+commit 的预编译 LLVM，
# 能省下约 3 小时的 LLVM 源码编译（实测 rust host-compile 08:23 -> 11:54）。
# 该构件按「版本+commit」存放，刚发版或被 ci 清理时会 404（1.96.0 就是这样），
# 所以这里先探测一次：探得到就保持 true，探不到才退回源码编译 LLVM。
RUST_MK="feeds/packages/lang/rust/Makefile"
if [ -f "$RUST_MK" ] && grep -q 'llvm\.download-ci-llvm=true' "$RUST_MK"; then
    RUST_VER="$(sed -n 's/^PKG_VERSION:=//p' "$RUST_MK" | head -1 | tr -d ' \r')"
    RUST_COMMIT="$(curl -fsSL --retry 3 --max-time 60 \
        "https://static.rust-lang.org/dist/channel-rust-${RUST_VER}.toml" \
        | sed -n 's/^git_commit_hash = "\(.*\)"/\1/p' | sort -u | head -1)"
    RUST_CI_URL="https://ci-artifacts.rust-lang.org/rustc-builds/${RUST_COMMIT}/rust-dev-${RUST_VER}-x86_64-unknown-linux-gnu.tar.xz"
    RUST_CI_CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 60 -r 0-0 "$RUST_CI_URL" || true)"
    if [ "$RUST_CI_CODE" = "200" ] || [ "$RUST_CI_CODE" = "206" ]; then
        echo "diy: rust ${RUST_VER} ci-llvm available (HTTP ${RUST_CI_CODE}), keep download-ci-llvm=true"
    else
        sed -i 's/llvm\.download-ci-llvm=true/llvm.download-ci-llvm=false/' "$RUST_MK"
        echo "diy: rust ${RUST_VER} ci-llvm missing (HTTP ${RUST_CI_CODE}), fallback to download-ci-llvm=false" >&2
    fi
fi

# Adjust packages
cp -rf clone/amlogic/luci-app-amlogic clone/daepkg/luci-app-dae clone/passwall/luci-app-passwall feeds/luci/applications/
cp -rf clone/daepkg/dae clone/daepkg/vmlinux-btf-builtin feeds/packages/net/
cp -rf clone/daepkg/luci-lib-daeuniverse feeds/luci/libs/

# Clean packages
rm -rf clone
