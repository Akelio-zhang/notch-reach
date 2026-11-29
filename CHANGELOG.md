# 更新日志

## 未发布

- 修复部分 Xcode 工具链对菜单栏图标类型发出的 Swift 并发编译告警。

## v0.1.2 - 2026-11-29

### 修复

- 修复打开菜单栏项目时触发的 Swift 并发编译告警。菜单读取和点击继续在后台执行。

### 发布

- GitHub Release 正文现在包含对应版本的变更说明。

## v0.1.1 - 2026-11-29

- 推送版本标签后，GitHub Actions 自动测试、构建并验证包含 Apple Silicon 和 Intel 架构的 macOS 通用 ZIP，再发布到 GitHub Releases。

## v0.1.0 - 2026-11-29

- 首次发布拾栏，支持用快捷键打开面板，搜索、收藏和操作隐藏或可见的菜单栏项目。
- 提供适用于 macOS 14 及以上版本的 Apple Silicon 和 Intel 通用 ZIP。
