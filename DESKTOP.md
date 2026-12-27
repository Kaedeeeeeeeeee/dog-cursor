# Doudou Cursor · 桌面跟随

打开即在当前桌面显示豆豆和绿色网球环。**系统箭头始终标出真实点击点。** 移动时绿环跟随箭头。豆豆叼球时，点击点保留黑白准星。文本插入、链接、调整窗口和拖放继续使用目标应用指定的系统光标。

## 在 Mac 上使用

本地包适用于 Apple 芯片、macOS 14 或更新版本和 Metal。运行 `./script/desktop.sh --build` 后，可直接打开 `dist/DoudouCursor/DoudouCursor.app`，或解压同目录的 `DoudouCursor-app.zip`。本地包与 TestFlight 包使用不同的标识，不会覆盖彼此。一次运行一个版本，避免叠加两只豆豆。

当前桌面版与 TestFlight 内测目标都配置为 **1.0（Build 3）**。相比 Build 2，豆豆能自由追球、按速度改变步态，并在球停稳后靠近和拾放。桌面版始终保留系统指针。会隐藏系统指针的[网球 Lab](Experiments/BallLab/README.md) 有自己的应用和测试目标。

| 操作 | 可以看到的变化 |
| --- | --- |
| 在 Finder、浏览器和编辑器之间移动 | 球突然跳远时豆豆先看、再转身、加速追赶。它可以从不同方向接近，扑空后会落地再回头。临近目标时会放慢、观察和让开操作区。 |
| 点击小按钮 | 瞄准环中心透明，箭头尖端指向真实落点。按下时豆豆压低身体，轻点松开后扑球。 |
| 拖动文件、选文字、调整滑块 | 网球变淡。豆豆远离活动行，必要时淡出。松开后网球仍在指针位置。 |
| 停下几秒 | 豆豆赶到后会歪头观察。空间合适时会走近、闻球、叼起来玩、放回并退开坐下。移动、点击或拖动立即还球。减弱动态效果和低电量模式下不叼球。 |
| 点菜单栏的爪印 | 选择「暂停桌面跟随」「恢复桌面跟随」「豆豆大小」或「退出 Doudou Cursor」。大小有小、中、大三档，会记住上次选择。菜单被刘海遮住时，可再次打开应用调出菜单。 |
| 在爪印菜单选择「打开玩耍窗口」 | 桌面浮层收起，可玩[原网球游戏](TENNIS.md)。窗口内的 `M`、`F`、空格等快捷键仅在游戏获得焦点时生效。关窗回到此前的跟随或暂停状态。 |

桌面模式不会主动申请辅助功能、输入监控、屏幕录制或自动化权限。它不读取屏幕内容，因此豆豆可能经过附近的文字。长时间阅读或远程操作觉得干扰时，可暂停跟随。系统菜单、受保护的系统界面、独占全屏和部分远程客户端可能不显示浮层。UU 可能独立绘制指针，以远端客户端实际表现为准。

## 从源码运行与检查

```sh
./script/desktop.sh --run
./script/desktop.sh --verify
swift test
swift test -c release
./script/export_desktop.sh
python3 -B script/check_desktop.py
```

本地脚本在 `dist/DoudouCursor/` 生成应用和 ZIP，会更新同名本地包。配置[本地签名](README.md#本地签名)后优先使用匹配的 Developer ID Application，未配置或找不到匹配身份时临时签名。应用标识是 `local.dogcursor.DoudouCursor`，启用 App Sandbox 和 Hardened Runtime。脚本不提交公证，其他 Mac 上的 Gatekeeper 可能阻止从网络下载的副本。用 `--verify` 检查本体与解压副本的签名、内容一致性、独立启动、首个 Metal 帧、穿透与热点。需要可使用 WindowServer 和 Metal 的会话。

预览脚本需要 FFmpeg 和 libx264，输出 `DoudouCursor-desktop.mp4`、`.gif`、`.png`。片中轨迹与窗口内容由代码模拟，豆豆、网球和动作使用产品的同一套渲染逻辑。预览采用「大」尺寸，默认尺寸为「中」。

若只需要复查动作，下面的命令在仓库根目录运行，输出模拟场景的逐帧 CSV，不打开浮层或接管指针。`story` 覆盖转向、追球和拖动，`play` 检查停球后的叼放，`sprint` 覆盖高速奔跑。

```sh
swift build -c release --product RedCollar
bin="$(swift build -c release --show-bin-path)"
swiftc -target arm64-apple-macos14.0 -parse-as-library -O -I "$bin" \
    "$bin/WheatKit.o" "$bin/RedCollarKit.o" Sources/RedCollar/DesktopPanels.swift \
    script/desktop_scene_preview.swift -o "$bin/DesktopScenePreview"
mkdir -p .qa/desktop-v2
for scene in story play sprint; do
    "$bin/DesktopScenePreview" "$scene" --trace > ".qa/desktop-v2/$scene.csv"
done
```

`python3 -B script/archive_doudou_cursor.py` 按 `script/doudou-cursor.yml` 在独立目录导出 Apple 内测包。它使用 `com.kaede.doudoucursor`、发行签名、Mac App Store 描述文件和 `TFInternalTestingOnly` 标记。需要 XcodeGen、已配置的开发团队标识及对应的本地签名身份。导出脚本校验安装清单中的普通用户读取权限，不上传。PKG 留给后续 TestFlight 流程。

在同一构建号的本地包和视频均已生成后，可用 `python3 -B script/check_desktop.py --testflight-pkg "导出目录/Doudou Cursor.pkg"` 比对两个版本号、签名和权限，校验 ZIP 文件清单与视频解码。结果写到 `.qa/desktop-v2/validation.json`。校验只展开 PKG，不安装。

## 输入、窗口与资源

- `DesktopPanels.swift` 的两个透明 `NSPanel` 均设置为不可激活、忽略鼠标、不能成为主窗口或键盘焦点。浮层低于系统菜单。网球面板平时宽 26 pt，拾放时临时扩至 128 pt。同一绿色图层从热点移到嘴边，另一个黑白图层始终对齐真实热点。两个面板都补偿坐标取整。系统负责点击、焦点、滚动、快捷键和系统指针形态。
- `DesktopOverlay.swift` 通过 [AppKit 的异步只读鼠标通知](https://developer.apple.com/documentation/appkit/nsevent/addglobalmonitorforevents(matching:handler:)) 和定时采样读取鼠标位置与按键状态。短按可由左键累计计数补足。不注册键盘或滚轮监听，不设置事件 tap，不屏蔽、生成、移动或重放系统输入。正常操作时每次采样直接更新网球。静止拾球时只移动绘制图层，输入立即结束该动作。绘制和系统合成仍有延时。
- `DesktopChase` 和 `DesktopPursuit` 独立积分位置与速度，按每个 120 Hz 模拟步的实际屏幕位移驱动脚步。显示器可有负坐标，使用各自的 backing scale 绘制。活跃时目标 60 帧，低电量或减弱动态效果时 30 帧。空闲时降至 15 帧，静止满 4.5 秒且走完、坐稳后停止提交帧，仍保留输入唤醒与低频采样。
- `Stride.swift` 按实际位移、转向和速度调整四足相位与着地时间。慢走时四脚依次落地，小跑时对角腿配对，高速奔跑时会短暂腾空。停止后支撑脚保持在原地。分速步态、反向急停和跨屏时的落脚误差由 `DesktopStrideTests` 和 `DesktopSceneTests` 检查。
- `DesktopScene` 等鼠标和豆豆都停稳约 1.65 秒后才允许 `DesktopBallPlay` 决定是否拾球。首次可达的停顿会完整拾放，此后有 30 至 61 秒冷却，可能只闻一闻或略过。正在玩耍时仍以至少 30 帧更新。中断时从豆豆实际显示的位置继续追逐。
- `DesktopController.swift` 用原生状态项管理菜单，分别记录暂停、玩耍、休眠、关屏和会话切换。显示器配置、Space、电量或动态效果设置变化后重新选择屏幕。使用 [canJoinAllApplications](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/canjoinallapplications)、`canJoinAllSpaces` 和 `fullScreenAuxiliary` 请求加入其他应用的空间，是否允许取决于系统和目标窗口。

## 为什么保留系统箭头

Apple 的 [CGDisplayHideCursor](https://developer.apple.com/documentation/coregraphics/cgdisplayhidecursor(_:)) 文档说明调用方通常需要在前台。全局隐藏也会妨碍插入、链接、缩放等系统反馈。[currentSystem](https://developer.apple.com/documentation/appkit/nscursor/currentsystem) 已弃用。在本机后台沙盒测试中，隐藏和配平恢复都返回成功，显式带指针的截图仍然显示箭头。此观察仅限该环境。玩耍窗口可以在自己的活动区域里用 AppKit 的光标矩形设置真正的网球光标，离开后由系统恢复。

下列项目用 `gh` 按固定提交核对。借鉴了窗口分工、状态项、生命周期和反馈方式。桌面主程序未引入第三方代码、指针素材或私有接口。

| 对照源码 | 核查结果和取舍 |
| --- | --- |
| [wxwxOk/cat-cursor 的面板](https://github.com/wxwxOk/cat-cursor/blob/7f35ce1d55dd2d3234263f53fbb18a0c1cd153cf/Sources/CatCursor/UI/CatOverlayWindow.swift#L12-L40)与[更新循环](https://github.com/wxwxOk/cat-cursor/blob/7f35ce1d55dd2d3234263f53fbb18a0c1cd153cf/Sources/CatCursor/App/AppDelegate.swift#L199-L245) | 两个穿透窗口分别承载宠物和指示点。豆豆采用独立的热点与动作更新。 |
| [KeyCastr 鼠标可视化](https://github.com/keycastr/keycastr/blob/1e552a150afdf8f73fa4a12ba3cca1bbf09eb6ab/keycastr/KCMouseEventVisualizer.m#L161-L235) | 参考透明点击反馈，舍弃它的[全局事件 tap](https://github.com/keycastr/keycastr/blob/1e552a150afdf8f73fa4a12ba3cca1bbf09eb6ab/keycastr/KCEventTap.m#L130-L180)。 |
| MeetingBar 的[菜单项](https://github.com/leits/MeetingBar/blob/c8deee4907933883ba2bd08f5f425844d5611efd/MeetingBar/UI/StatusBar/StatusBarItemController.swift#L76-L92)及[生命周期](https://github.com/leits/MeetingBar/blob/c8deee4907933883ba2bd08f5f425844d5611efd/MeetingBar/App/LifecycleObserver.swift#L76-L93) | 参考菜单栏入口和休眠唤醒逻辑。 |
| [brocketdesign/cat-cursor](https://github.com/brocketdesign/cat-cursor/blob/320436985a25f86e9e4518ab54f4dce4d7f83117/Sources/Overlay.swift#L5-L27)和 [SpaceX-Vision/CatCursor](https://github.com/SpaceX-Vision/CatCursor/blob/d3b79dc2b3485dbce6aaf77b1a346c26fc9a3f5e/main.swift#L4-L14) | 在后台隐藏前先设置私有连接属性。后者也有[远程输入恢复](https://github.com/SpaceX-Vision/CatCursor/blob/d3b79dc2b3485dbce6aaf77b1a346c26fc9a3f5e/main.swift#L150-L175)。豆豆始终保留系统指针，无需恢复隐藏计数。 |
| [Mousecape 注册资源](https://github.com/alexzielenski/Mousecape/blob/184f87b5d8ba52e0529f0ca8a7bd15b25b101358/Mousecape/mousecloak/apply.m#L15-L35)与[还原](https://github.com/alexzielenski/Mousecape/blob/184f87b5d8ba52e0529f0ca8a7bd15b25b101358/Mousecape/mousecloak/restore.m#L17-L55) | 需要私有全局光标注册接口和备份恢复，不采用。 |
| [GLFW 的前台窗口](https://github.com/glfw/glfw/blob/92dcf4ce74f2e2554a98fea09be7c705c17daa5a/src/cocoa_window.m#L1669-L1682)及[移出处理](https://github.com/glfw/glfw/blob/92dcf4ce74f2e2554a98fea09be7c705c17daa5a/src/cocoa_window.m#L492-L506) | 公开接口足以控制自己的窗口。玩耍区域沿用本项目原有的 `NSCursor` 光标矩形。 |
