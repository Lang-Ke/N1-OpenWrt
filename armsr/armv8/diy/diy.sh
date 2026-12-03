#!/bin/bash

set -e

# Clone packages
git clone https://github.com/ophub/luci-app-amlogic --single-branch --depth=1 clone/amlogic
git clone https://github.com/Openwrt-Passwall/openwrt-passwall --depth=1 clone/passwall
git clone https://github.com/Zerogiven-OpenWRT-Packages/luci-app-podman --single-branch --depth=1 feeds/luci/applications/luci-app-podman
git clone https://github.com/kenzok8/openwrt-honk --single-branch --depth=1 clone/honk

# Adjust packages
rm -rf feeds/luci/applications/luci-app-passwall feeds/luci/applications/luci-app-honk feeds/packages/net/honk
cp -rf clone/amlogic/luci-app-amlogic clone/passwall/luci-app-passwall feeds/luci/applications/
cp -rf clone/honk/honk feeds/packages/net/
cp -rf clone/honk/luci-app-honk feeds/luci/applications/
sed -i 's/--set=llvm.download-ci-llvm=true/--set=llvm.download-ci-llvm=false/' feeds/packages/lang/rust/Makefile

# Clean packages
rm -rf clone
