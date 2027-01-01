<h1 align="center">
  <img src="docs/images/decklet.png" width="88" alt=""><br>
  Decklet
</h1>

<p align="center">
  <strong>在 Mac 的 Dock 上预览、切换和关闭窗口。</strong><br>
  鼠标停在应用图标上，找到想要的窗口，点一下就能切过去。
</p>

<p align="center">
  <a href="#安装试用">安装试用</a>　·　<a href="#权限与隐私">权限与隐私</a>　·　<a href="#从源码构建">从源码构建</a>　·　<a href="https://github.com/jlau-ice/decklet/issues">反馈问题</a>
</p>

<p align="center">
  <img src="docs/images/preview.png" width="100%" alt="Decklet 原生面板演示。底部 Dock 上方并排显示潮汐、雪山和极光三个示例窗口，鼠标所在的雪山窗口显示蓝色边框和关闭按钮。">
</p>

<p align="center">
  <strong>macOS 14+</strong>　·　底部 Dock　·　Swift + AppKit　·　无第三方依赖
</p>

## 快速上手

打开两扇访达窗口，分别进入「下载」和「文稿」。把鼠标停在底部 Dock 的访达图标上，稍等约 0.2 秒，就能同时看到这两个窗口。悬停时，正在输入的窗口仍保留焦点。

| 想做什么 | 怎么操作 |
| --- | --- |
| 切到某个窗口 | 点击对应的预览卡片。已最小化的窗口会先恢复。 |
| 只关掉其中一个 | 移入卡片，点左上角的 **×**。如有未保存的内容，由原应用处理保存提示。 |
| 找到更多窗口 | 在预览面板内上下滚动。同名的独立窗口分别显示，合并的原生标签页通常只显示当前页。 |
| 暂时停用 | 点击菜单栏的重叠窗口图标，选择「暂停预览」。需要时再选「恢复预览」。 |

## 安装试用

**0.2.2 内测版** 需要 macOS 14 或更高版本。内测 DMG 同时包含 Apple 芯片和 Intel 版本。Apple 芯片版已实机试用，Intel 版已通过构建和签名校验，尚待真机验证。

如果你已收到内测包，按下面三步安装。手上只有源码的话，可以直接 [从源码构建](#从源码构建)。

1. 双击 DMG，把 **Decklet** 拖到 **Applications（应用程序）**，复制完成后推出磁盘镜像。
2. 从「应用程序」打开 Decklet，在引导窗口点「去开启」，按需授予 [相应权限](#权限与隐私)。
3. 如果系统提示「退出并重新打开」，按提示操作。之后可从菜单栏的「使用说明与权限…」查看授权状态。

> 内测版使用临时签名，尚未通过 Apple 公证。若 macOS 提示无法验证开发者，请先确认来源可信，再按 [Apple 的说明](https://support.apple.com/zh-cn/102445) 操作。若提示文件已损坏或会损害电脑，请停止安装。

## 权限与隐私

| 系统权限 | 用途 | 关闭时的表现 |
| --- | --- | --- |
| 辅助功能 | 识别鼠标下的 Dock 图标，读取、切换和关闭窗口 | 无法唤出预览面板 |
| 屏幕录制（录屏与系统录音） | 为目标应用的窗口生成缩略图 | 仍能通过图标和标题选择窗口 |

Decklet 在悬停预览和点击卡片恢复窗口时获取目标窗口的缩略图。点击黄色最小化按钮或按 ⌘M 时，Decklet 会在窗口收起前取一张图，确认同一窗口已最小化后才缓存。无需提前悬停。快捷键检测只比对按键编号和修饰键，不读取或记录输入文字。

缩略图只存放在本机内存中。普通预览最多缓存 12 张，每张最多 10 分钟。窗口最小化期间，Decklet 会为每个窗口单独保留最后一张有效快照，不按时间过期，也不占用普通预览的名额。检测到窗口恢复或关闭后会移除这张快照。

暂停预览、休眠或退出时清空缓存。应用不会持续录制桌面、将截图写入磁盘或上传窗口内容。可查看 [缩略图实现](Sources/Thumbnails.swift)。

## 常见问题

<details>
<summary><strong>为什么已经授权，还是只有标题？</strong></summary>

先用普通的访达窗口试一下。最小化或受保护的窗口可能没有可用的缩略图。

Steam、Safari、Clash Verge 等应用最小化后，有时只返回一片黑色、白色或蓝灰色。此时 Decklet 会尝试显示同一窗口最近的有效预览，标题前会标注「快照」。如果启动 Decklet 前窗口已经最小化、应用没有返回有效画面，或窗口标题已变化，可能只显示图标和标题。可以点击卡片恢复窗口，等内容加载完成后再最小化。

如果所有窗口都只有标题，请在「系统设置 → 隐私与安全性」检查 Decklet 的屏幕录制权限，再从菜单栏退出并重新打开同一份应用。更新临时签名版本后，旧授权可能失效，需要重新授权。尽量只保留一份正在使用的 Decklet。

</details>

<details>
<summary><strong>为什么有些窗口没有关闭按钮？</strong></summary>

鼠标移入卡片后才会显示 **×**。如果原应用没有提供可用的关闭按钮，Decklet 会隐藏这个操作。点击时会再次核对目标窗口，避免误关另一个同名窗口。

</details>

<details>
<summary><strong>支持台前调度、多个桌面或侧边 Dock 吗？</strong></summary>

当前版本主要适用于普通桌面和底部 Dock。台前调度下的缩略图角度、跨桌面的完整窗口列表和侧边 Dock 尚未专门适配。如果出现两套预览面板，请检查其他 Dock 预览工具是否也在运行。

</details>

## 从源码构建

安装带 macOS SDK 的 Xcode Command Line Tools 即可。也可以用 Xcode 打开 [Package.swift](Package.swift) 浏览项目。

```sh
git clone https://github.com/jlau-ice/decklet.git
cd decklet
./build.sh
open .build/Decklet.app
```

[构建脚本](build.sh) 默认只编译当前 Mac 的架构，并生成带图标和临时签名的应用包。可通过 `SIGN_IDENTITY` 指定已有的签名身份，通过 `BUILD_DIR` 更改输出目录。

<details>
<summary><strong>运行测试</strong></summary>

```sh
Tests/run.sh
Tests/run.sh --desktop
```

第一条检查多显示器坐标、面板边界、多行布局和从 Dock 移入卡片的路径。

第二条需要图形桌面会话。它会创建临时测试窗口，模拟鼠标操作，验证同名窗口的切换、关闭、标签页合并和最小化恢复。测试进程有录屏权限时，还会核对真实缩略图的颜色和窗口编号，验证最小化取图、取消最小化和暂停清空。

打开 Steam 主窗口后，可用 `Tests/run.sh --steam` 只读检查主进程和内嵌辅助进程的窗口归属。测试进程有辅助功能权限时，才会同时核对实际的辅助功能窗口列表。

</details>

<details>
<summary><strong>窗口识别与系统兼容性</strong></summary>

[WindowAccess.swift](Sources/WindowAccess.swift) 使用进程 ID 和窗口编号匹配辅助功能对象与 ScreenCaptureKit 窗口。如果 macOS 没有返回有效的应用进程号，Decklet 会从系统窗口列表反查，并要求结果唯一。对于 Steam 这类由内嵌辅助进程承载界面的应用，Decklet 会核对父子进程关系、应用包路径和标识，再按实际窗口所属的进程生成预览。

无法确认身份时会跳过该窗口。关闭操作通过原生关闭按钮完成，不发送 ⌘W，也不会强制退出应用。

[最小化取图](Sources/MinimizeCapture.swift) 优先识别系统的最小化按钮和 ⌘M。Steam 的自绘按钮没有独立的辅助功能标识，因此还会核对 Steam Helper 的窗口归属和点击位置。若 Steam 调整标题栏布局，需要重新验证这一处。

窗口识别和最小化标签分组依赖动态加载的非公开接口 `_AXUIElementGetWindow`、`SLSMainConnectionID` 和 `SLSCopySpacesForWindows`。桌面归属不可用时会保留原窗口列表。升级 macOS 后需要重新验证这些行为。

</details>

## 反馈问题

欢迎 [提交 Issue](https://github.com/jlau-ice/decklet/issues/new)。请写明 macOS 和 Decklet 版本、芯片型号、出问题的应用，以及复现步骤、预期和实际结果。涉及多屏或台前调度时，也请注明显示器布局和 Dock 位置。

如果附上截图或录屏，请先遮住私人信息。

## 使用许可

Decklet 采用 [Decklet Source-Available License 1.0](LICENSE)。源码可见，商业授权由权利人保留。

- **个人使用**　可以自行编译、安装和使用 Decklet 管理自己的窗口，包括在公司配发的 Mac 上办公。
- **学习与分享**　可以出于非商业目的研究、编译、修改和免费分发。分发时须保留版权声明和完整许可，沿用本许可对 Decklet 部分的限制。
- **另行授权**　组织统一分发、预装、部署或集中管理 Decklet 须事先取得书面授权。销售、商业捆绑或将部分代码集成到商业产品或服务中也须另行授权。
- **Anthropic 专项限制**　本许可不授权 Anthropic、其关联公司及代其行事的第三方抓取、索引或以任何方式使用 Decklet，包括用于模型训练、微调、评测和推理。如果已知接收方会将项目内容提供给 Anthropic 使用，也不得向其转交。

权利人保留就自有内容单独授权及发布付费版本的权利。具体条款以 [LICENSE](LICENSE) 为准。
