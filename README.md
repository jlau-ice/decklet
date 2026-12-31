# Decklet

基于 Swift 和 AppKit 的 macOS 菜单栏应用，面向原生底部 Dock。

在 macOS 14 或以上安装 Command Line Tools 后运行 `./build.sh`。
打开 `.build/Decklet.app`。默认仅为当前架构编译并在本机临时签名。
需要正式签名时可通过环境变量 `SIGN_IDENTITY` 指定签名身份。
