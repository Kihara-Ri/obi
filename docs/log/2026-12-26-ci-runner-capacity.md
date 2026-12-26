# 2026-12-26 · Swift CI runner 容量

- 主分支正式发布前的 CI 中，8 项已通过，但 macOS ARM64 的 ObiKit job 多次尝试后没有获得 runner，被 GitHub 取消；之前 PR 的同类失败也有相同原因。
- 此 job 仅执行架构检查、固定契约样本校验和 `swift test`，不依赖 iOS 模拟器或 ARM64 的指令集。改用 GitHub 标准 `macos-26-intel` runner，保持相同 macOS/Xcode 世代和全部测试，输出 Swift 版本供诊断。
- 官方支持的 runner 标签见 [GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)。本地 ARM 真机编译、Swift 测试和 iOS 应用测试已独立通过；远程重新运行 CI，正式版仍要求绿灯。
- 不改生产代码、接口、数据或视觉；未移除测试、未降低检查标准。

## 过渡检查
无 UI 改动。

## 三端检查
仅 CI runner 调整，网页、iOS、Android 运行代码都未修改。
