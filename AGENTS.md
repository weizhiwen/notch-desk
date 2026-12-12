# wtools

常驻菜单栏的个人工作台：翻译、JSON 格式化、随机密码、计算器、截图取字、文本对比。Swift + WKWebView，窗口 UI 全在 `Resources/ui/`。

## 必读

改 `Resources/ui/` 之前先读 [`docs/DESIGN.md`](docs/DESIGN.md)。它是设计交互规范的唯一口径：视觉令牌与字号六档、组件形态、七个页面的规则、动效时长与曲线、原生桥接契约、改动前必查清单。规范和代码冲突时以规范为准，并顺手把代码改到一致。

## 硬约束

- 不做任何 git 写操作（commit / push / reset / checkout / add），除非用户明确要求。
- 改 UI 只动 `Resources/ui/index.html`、`app.css`、`app.js`。窗口尺寸与边框、显示/隐藏、材质、跟随系统强调色、全局快捷键都在 `Sources/wtools/`，不要在 Web 层重复实现。
- 桥接契约（`window.nd.emit` / `nd.onExpand` / `nd.mem` / 全局 `selectPane` / 元素 id）见 `docs/DESIGN.md` 第 6 节，改名或删除会让原生层静默失效。
- `index.html` 里 `<link rel="stylesheet" href="app.css">` 和 `<script src="app.js"></script>` 两行被 `AppDelegate` 逐字替换成内联版本，不能改写、不能加属性。
- 不加依赖，不引入构建步骤。动效只用 CSS transition 和 Web Animations API。

## 自检

改完 Web 层至少跑这两项再报告：

1. `node --check Resources/ui/app.js` 通过。
2. 用无头浏览器把七个页面（含设置）各截一张图，自己看图确认无溢出、无重叠、信息文字对比度达标。窗口可缩放，880×544 和最小 520×400 两种尺寸都要看。

## 目录

| 路径 | 内容 |
| --- | --- |
| `Sources/wtools/` | 原生层：窗口、材质、快捷键、翻译、OCR、桥接 |
| `Resources/ui/` | Web 层：`index.html`、`app.css`、`app.js` |
| `docs/DESIGN.md` | 设计交互规范 |
| `build.sh` | 本地构建 |
