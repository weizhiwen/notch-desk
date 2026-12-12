# NotchDesk

常驻 MacBook 刘海的个人工作台，替代 uTools 的高频功能：翻译、JSON 格式化、随机密码、计算器、截图取字。

## 下载使用

从 [Releases](https://github.com/weizhiwen/notch-desk/releases) 下载 `NotchDesk-*.dmg`，双击挂载后把 `NotchDesk.app` 拖进 Applications（也提供 `NotchDesk-*.zip`，解压即用）。

应用没做 Apple 公证，首次打开会被 Gatekeeper 拦下。两种放行方式任选：

- 右键点 `NotchDesk.app` → 打开 → 再点「打开」；
- 或在终端执行 `xattr -dr com.apple.quarantine /Applications/NotchDesk.app`。

翻译功能需要自备 OpenAI 兼容接口的 API Key，在应用内设置里填（存本地文件，权限 0600）。

## 状态

五个功能页已能渲染：翻译（需填 API Key）、JSON、随机密码、计算器、文字识别。
文字识别走系统 Vision，本地运行、不联网、不需要「屏幕录制」等任何授权。
翻译走 OpenAI 兼容接口。

## 外观

- 面板用 `NSVisualEffectView`（`.hudWindow` + `.vibrantDark`）做壁纸材质，上面盖一层 82% 黑纱保证文字对比度。
- 刘海那一条保持纯黑，和物理刘海无缝；下方才透。
- 强调色读系统 `NSColor.controlAccentColor`，改系统设置里的颜色面板会跟着变。
- 界面 13px，翻译正文/译文 16px。

Key 存在 `~/Library/Application Support/NotchDesk/api-key`，权限 0600。
不用 Keychain 是因为 ad-hoc 签名每次重建都会变，Keychain 会因此反复弹授权框。

## 构建

```bash
./build.sh          # 只在本地构建，产物在 .build/NotchDesk.app
open .build/NotchDesk.app

./package.sh        # 只出 release 资产：dist/ 下同时生成 zip 和 dmg

./release.sh minor  # 一条命令发版：撞版本号 → 提交 → 打 tag → 推送 → 打包 → gh release
```

## 常用脚本

| 脚本 | 用途 |
|---|---|
| `./build.sh` | 只构建，产物 `.build/NotchDesk.app` |
| `./restart.command` | 构建 + 重启当前实例；双击也能跑，构建失败不会杀掉正在跑的进程 |
| `./restart.command --dev` | 同上，但界面从仓库 `Resources/ui` 直接读；改完 UI 在面板里按 `⌘R` 重载，不必重新构建 |
| `./package.sh` | 只出 release 资产（zip + dmg）到 `dist/`，不提交不发布 |
| `./release.sh [major\|minor\|patch\|X.Y.Z]` | 一键发版，默认 `patch`：改 `Info.plist` 版本 → 提交 → 打 annotated tag → 推送 → 打包 → `gh release create --generate-notes` |

T3 Code 的项目脚本里也放了这些按钮：重新生成 / 开发模式 / 发布（就是 `./release.sh`）。

首次运行后，把 `NotchDesk.app` 拖进「应用程序」或加进登录项即可常驻。

## 交互

| 操作 | 效果 |
|---|---|
| `⌥Space` | 展开 / 收起 |
| `Esc` | 收起 |
| `⌘1`–`⌘5` | 切到翻译 / JSON / 密码 / 计算 / 文字 |
| 粘图片 | 任意页粘贴截图或图片，自动切到「文字」并识别 |
| 拖图片 | 拖到「文字」页任意位置 |
| `⌘↵` | 翻译（翻译页）、格式化（JSON 页） |
| `↵` | 计算并复制结果（计算页） |
| 点击其他 app | 收起 |
| 菜单栏图标 | 点开菜单：展开 / 收起、设置…（模型与 Key）、退出 |

## 结构

```
Sources/NotchDesk/
├── main.swift            NSApplication 启动
├── AppDelegate.swift     面板、热键、菜单栏图标与菜单、生命周期
├── PanelWebView.swift    面板用的 WKWebView（去掉右键重新载入等浏览器菜单）
├── NotchPanel.swift      贴在刘海上的无边框 NSPanel
├── NotchGeometry.swift   刘海尺寸与两种 rect
├── NotchPath.swift       漏斗形遮罩路径
├── HotKey.swift          Carbon 全局热键（无需辅助功能权限）
├── WebBridge.swift       JS ↔ Swift 消息通道 + API Key 存储
├── OCR.swift             Vision 文字识别（中英，本地）
└── Translator.swift      SSE 流式翻译请求

Resources/ui/             界面（纯 HTML/CSS/JS）
├── index.html
├── app.css
└── app.js                JSON / 密码 / 计算器全在前端，无网络
```

CLT 装的 Swift 不带 SwiftUI 宏插件，所以界面走 WKWebView 而不是 SwiftUI。
WKWebView 对 `file://` 子资源不可靠，加载时把 css/js 内联进 HTML。

## 已知限制

- 只处理主屏（`NSScreen.main`），多屏后续再加。
- 收起态鼠标穿透，暂不支持悬停展开。
- 无开发者签名（ad-hoc），换机器需要重新签名。
