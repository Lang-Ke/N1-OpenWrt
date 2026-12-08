# 项目简介

本固件适配斐讯 N1 旁路由模式，追求轻量，不具备 PPPoE、WiFi 相关功能。仅包含默认皮肤及以下 luci-app：

- [luci-app-amlogic](https://github.com/ophub/luci-app-amlogic)：系统更新、文件传输、CPU 调频等
- [luci-app-daeuniverse](https://github.com/QiuSimons/luci-app-daeuniverse)：基于 eBPF 分流的代理工具，仅集成 [honk](https://github.com/daeuniverse/honk) 核心，不再包含原有 luci-app-dae 与 dae 核心。构建时自动下载适配 N1 AArch64、Linux 6.12 的[预编译 honk-core](https://github.com/6106757-lab/honk-inbound/releases)
- [luci-app-passwall](https://github.com/Openwrt-Passwall/openwrt-passwall)：传统代理工具。内存占用稍低、简单易用
- [luci-app-podman](https://github.com/Zerogiven-OpenWRT-Packages/luci-app-podman)：容器管理
- luci-app-samba4：存储共享

# 致谢

本项目基于 [ImmortalWrt-25.12](https://github.com/immortalwrt/immortalwrt/tree/openwrt-25.12) 源码编译，使用 ophub 的[脚本](https://github.com/ophub/amlogic-s9xxx-openwrt)和 flippy 的[内核](https://github.com/ophub/kernel/releases/tag/kernel_flippy)打包成完整固件，感谢开发者们的无私分享。

flippy 固件的更多细节参考[恩山论坛帖子](https://www.right.com.cn/forum/thread-4076037-1-1.html)。
