# 豆豆网球 Lab 1.1（构建 2）

这是 Apple 芯片 Mac 上的独立实验版。最低系统版本为 macOS 14。双击 Doudou Ball Lab.app，选择「试用 15 秒」后，在 8 秒内移动本机鼠标或触控板。首次运行不会自动隐藏指针。移动时绿色网球的球心是点击点，按下时球缩小并露出中心，豆豆会避开正在操作的区域。

球突然跑远时豆豆先看、转身再加速，会从上下左右追球，扑空后落地折返。停稳后豆豆可能靠近、闻球、叼起来摇一摇、放回再退开。**球被叼走时，黑白准星中心就是点击点。** 移动、点击、拖动或滚动时球立即回到真实位置。第一次合适的停顿会完整拾球，此后有一段冷却。靠近边缘、减弱动态效果、低电量或按住按键时不拾球。

**紧急恢复时，同时按住 Control、Option、Command 约半秒。** 也可以在菜单栏网球里选择「暂停并恢复系统指针」或退出，重新打开应用会先暂停并显示说明。试用结束后，菜单里可以选择「持续开启」。程序卡住时先等待约一秒。必要时在活动监视器结束 DoudouBallLab，若 PointerGuard 仍在运行也将它退出。不要在远程会话、独占游戏或其他光标替换工具运行时开启。

本版只做桌面跟随。先退出 Doudou Cursor 再试。实验版与[桌面主程序](../../DESKTOP.md)使用不同的程序名、标识、偏好及交付目录。原游戏窗口和内测配置都留在原工程。

## 工程边界

- 这里的独立 Swift 包单向依赖根目录的 RedCollarKit 产品。与主工程共用 DesktopScene、DesktopChase、DesktopPursuit、DesktopBallPlay、分速步态、Artist 和图标生成程序。保护进程和隐藏指针接口仅存在于本独立包内。
- 主程序标识为 com.kaede.doudouballlab。只在其 Contents/Helpers/PointerGuard 内使用 WindowServer 非公开接口。独立程序启用 Hardened Runtime，未使用 App Sandbox，不注册登录项、LaunchAgent 或常驻服务。
- 球和豆豆分别使用不可激活、忽略鼠标的透明 NSPanel。球直接采样全局位置，在图层上补回窗口原点的小数误差。NSEvent 全局鼠标监视器只读，额外轮询用于校对。球面窗口平时为 26 pt，叼球时为 128 pt。只移动同一绿色图层，真实点击点改用黑白准星，准星丢失或偏移会触发暂停。无键盘事件监视、事件 tap、鼠标移位、输入重放、屏幕截图或录音。只检查修饰键掩码、鼠标事件来源和窗口元数据，不保存用户活动。
- 仅在确认本地移动、球面图层已提交、首帧 GPU 完成、热点位置正确且窗口在当前空间可见后拉起辅助进程。主循环通过匿名管道发送心跳。保护进程按自己的时钟检查截止时间、紧急按键、控制台和心跳。约 0.36 秒无响应、管道关闭、父进程已退出或失去有效会话时归还自己的隐藏计数并退出。
- 最多持有一次隐藏。系统指针重新出现时先归还，再尝试隐藏。短期持续冲突、已有其他应用隐藏指针、接口不可用或监控异常都放弃接管。睡眠、锁屏、Space、屏幕配置或指针所在显示器变化后需手动重新开启。
- 通过已知远控进程的鼠标事件来源、高层浮窗和前台应用识别远控。无法保证识别所有虚拟 HID、客户端自绘指针或系统保护界面。选择文字、链接和调整窗口仍由操作系统处理，原生 I 形、手形和缩放箭头在启用时也会隐藏。系统升级后非公开接口可能失效。

## 构建和验证

在仓库根目录执行。以下命令只需要 Swift 工具链、macOS SDK，以及能使用 AppKit、Metal 的桌面会话。独立构建会同时编译 `DoudouBallLab` 和 `PointerGuard`，测试用替身检查指针隐藏与恢复的配对，不会接管真实指针。

```sh
source Experiments/BallLab/QA/layout.sh
swift build --package-path "$pkg" --scratch-path "$scratch" -c release --jobs 2
swift test --package-path "$pkg" --scratch-path "$scratch" -c release --jobs 2
python3 -B Experiments/BallLab/QA/check-isolation.py --checkout
```

### 本地签名打包

准备好匹配的 Developer ID Application 身份并按[本地签名说明](../../README.md#本地签名)配置团队标识。打包脚本从本仓库的渲染器生成图标，不需要预存的桌面版应用或 `dist/`。它在独立目录创建和验证签名包，不会提交公证或发布。以下启动检查只加载资源、验证点击穿透和辅助进程位置，不隐藏指针。

```sh
source Experiments/BallLab/QA/layout.sh
Experiments/BallLab/build.sh
stage="$(cat "$qa/logs/signed-stage.txt")"
"$stage/Doudou Ball Lab.app/Contents/MacOS/DoudouBallLab" --check-bundle
```

签名暂存目录记在 `.qa/ball-lab-1.1-2/logs/signed-stage.txt`。只有已经单独完成公证、装订并重新压缩的 ZIP 才适合用 `python3 -B Experiments/BallLab/verify.py "归档路径.zip" --gatekeeper` 校验。不要把实验目录或保护进程加入商店目标。

## 实验验证边界

QA/ 下的代码没有进入应用。Isolated.swift 是独立测试入口，直接准备已经验证为空闲的白板，复用产品的 BallSession 和实际保护进程，以一秒上限代替正式的 15 秒。RealCapture.swift 只采集白板和测试浮层两个受控应用，分别让系统包含和排除真实指针。capture.py 比较原始像素，分别验证到期、暂停、强杀主进程和挂起主进程。没有用模拟箭头、模拟鼠标事件或成功返回值判断隐藏。

这些实验会短暂隐藏真实指针，故不随单元测试自动运行。只在本地空闲的隔离环境中执行。需要已有的屏幕录制预检通过，不能更改权限或接管正在使用的会话。先运行 QA/build.sh 并传入要核验的已签名应用路径，再在独立的空闲环境用 QA/capture.py 的 expiry、pause、crash 或 stall 模式各自单次验证。`surface` 模式只在白板内显示两个实际浮层，独立推进测试时钟到叼起与中断两帧。它不申请指针接管，不移动鼠标，不模拟系统输入，核验单球、黑白准星、裁切、点击穿透和立即归位。该项同样要求通过全部空闲与录屏预检。

版本隔离的验证目录为 `.qa/ball-lab-1.1-2/`。`QA/check-isolation.py --checkout` 扫描主项目源码和内测配置，可再传入主工程可执行文件路径一并检查隐藏指针接口。完整归档核对需去掉 `--checkout`，准备与待核版本匹配的 `logs/original.sha256`、本地桌面应用、内测归档及其导出包。默认按本地应用版本号和构建号匹配，存在多个导出时用 `--store-root` 指定同时包含 `DoudouCursor.xcarchive` 和 `export/` 的目录。原始记录、打包产物和屏幕录制均不随源码分发。
