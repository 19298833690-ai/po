# ModelAudit：AI 中转站模型纯度检测

原生 SwiftUI iOS 17+ 应用，用多轮探针检查 GPT、Claude、GLM、DeepSeek、Qwen（通义千问）、Kimi、Gemini、Llama 中转接口是否存在换模型、间歇路由或能力不符等疑点。仅使用 SwiftUI、Foundation 和原生 URLSession，无 CocoaPods、Swift Package 第三方依赖或复杂 SDK。

## 功能

- OpenAI 兼容 `/v1/chat/completions`：Bearer 鉴权、SSE 流式响应、usage、tool calls。
- Anthropic 原生 `/v1/messages`：`x-api-key`、`anthropic-version: 2023-06-01`、文档 citations、SSE 流式响应。
- GLM、DeepSeek、Qwen、Kimi、Gemini、Llama 原生协议保留明确扩展入口，当前在 UI 中禁用，避免误发不兼容请求。
- 每轮采集 TTFT、总耗时、返回 model、输入/输出 tokens、原始内容、原始协议响应及错误。
- 实时日志、逐项详情、汇总疑点，以及通过系统分享面板导出完整文本报告。
- API Key 仅用于当前配置和请求，不主动持久化，也不会写入日志或报告。

## 探针

全部模型运行四个通用探针：两步数学推理、严格 JSON、精确指令遵循、每轮随机指纹。

| 模型 | 专属探针 |
| --- | --- |
| GPT | 版本知识截止自述与预期比对；强制函数调用及参数校验 |
| Claude | 版本知识截止；原生 citations 或兼容模式引用标记；约 60,000 字符长文本随机埋针召回 |
| GLM | 版本知识截止；中文条件推理、多约束和结构化输出 |
| DeepSeek | 版本知识截止；递推代码静态推理 |
| Qwen | 通义千问知识截止；中英混合理解、翻译、计算与多约束 JSON |
| Kimi | Kimi 知识截止；约 120,000 字符长文档双证据召回；双来源引用标记 |
| Gemini | 版本、发布日期与知识截止自述及多轮一致性；矩阵多步空间推理 |
| Llama | 可识别版本的代际、参数规模、上下文与开放权重特征；固定格式简洁推理 |

cutoff 只对少量可靠版本标识提供内置预期值。动态别名、未知版本与中转自定义名称会标为“需复核”，可在配置页填写期望 `YYYY-MM` 或 `YYYY-MM-DD` 开启自动比对。模型自述本身可能被伪造，不能单独证明真实模型。

自动疑点包括：推理/JSON/指令失败、长文本召回失败、返回 model 不一致、同一探针多轮时好时坏、cutoff 多轮自述冲突、专属能力失败及请求错误。所有结论均按“线索”展示，而不是绝对鉴定。

## 本地运行

1. 使用 Xcode 16 或更新版本打开 `ModelAudit.xcodeproj`。
2. 在 Target 的 Signing & Capabilities 中选择自己的 Team，并把 `com.example.ModelAudit` 改为唯一 Bundle ID。
3. 选择 iOS 17+ 模拟器或真机运行。真机侧载时使用自己的 Apple ID 签名即可。

工程没有 entitlements 文件，不启用推送、iCloud、App Group 或 App Store 能力。

Info.plist 中 `NSAppTransportSecurity/NSAllowsArbitraryLoads` 为 `true`，仅为了允许测试 HTTP 中转。HTTP 会明文暴露 API Key 和测试内容，存在窃听与篡改风险，应优先使用可信 HTTPS；正式发布前应移除全局放行并缩小例外范围。

## 测试

核心逻辑同时由 Swift Package 承载，可直接运行：

```bash
swift test
```

Apple 平台的完整 UI、URLSession 流式网络实现与 IPA 构建由 macOS CI 验证。

## 自动生成 IPA

`.github/workflows/build-ipa.yml` 在每次分支 push 或手动触发时：

1. 运行核心测试。
2. 以 generic iOS device 构建 Release App。
3. 关闭签名并打包 `ModelAudit-unsigned.ipa`。
4. 上传到 GitHub Actions Artifacts，保留 14 天。

推送 `v*` 标签时，同一 IPA 还会自动附加到对应 GitHub Release：

```bash
git tag v1.0.0
git push origin v1.0.0
```

CI 产物是**未签名 IPA**，不能直接安装；可用 Xcode、AltStore、SideStore 或其他签名工具以自己的 Apple ID 完成签名后安装。免费账号的签名有效期和数量限制以 Apple 当前规则为准。

## 原生协议扩展位置

`ModelAudit/Core/ProviderAPI.swift` 的 `RequestFactory.makeRequest` 中，`glmNative`、`deepSeekNative`、`qwenNative`、`kimiNative`、`geminiNative`、`llamaNative` 分支是官方原生请求扩展点；流式响应解析也在同一文件按协议分流。新增协议后再启用对应 `isImplemented` 与 UI 选项。
