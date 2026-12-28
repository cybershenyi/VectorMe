<img src="assets/app-icon/vectornohelp-128.png" alt="VectorMe应用图标" width="128" height="128">

# VectorMe

基于 [VectorCraft](https://github.com/storytold/vectorcraft) 的矢量绘图和 PDF 编辑工具，按照我自己的工作流，做了一些小小的优化，尤其是对于中文的PDF，可能不会长期更新，因为感觉大部分功能都被隔壁Figcraft所替代了。

- 点击顶栏 MCP，把指令粘贴给 AI，再补充任务。客户端需先通过应用自带的 `vectorcraft-cli mcp` 接入本机服务。AI 控制默认开启，可在偏好设置中关闭。
- 打开和编辑 PDF，减少部分中英文混排文件的文字重影。
- Mac 按 ⌘7 创建剪贴蒙版，按 ⌘⌥7 解除。Windows 对应 Ctrl+7 和 Ctrl+Alt+7。
- 双击文档标签或右键选择「重命名」即可修改名称。
- 首次导出先保存设置，以后按 F12 即可按上次设置快速导出。
- 导出 PDF 时可保留原始元数据和加密方式、清除元数据，或写入本软件的编码信息。
- 正式版和测试版可同时安装，设置互相独立。

[下载正式版](https://github.com/cybershenyi/VectorMe/releases/latest)（支持 Windows x64 和搭载苹果芯片的 Mac）。

Windows 可选安装版（Setup.exe）或便携版（Portable.zip，解压后运行 VectorMe.exe）。Windows 版未签名。

源代码沿用 [MIT](LICENSE-MIT) 或 [Apache 2.0](LICENSE-APACHE) 许可。
