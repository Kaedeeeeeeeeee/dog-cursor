# dog-cursor · 小麦和豆豆

用 Swift、AppKit 和 Metal 实现的四个 macOS 互动原型。小麦会追着指针跑，豆豆会歪头、握手，还能追球、叼球和把球送回来。交互只发生在应用窗口内。

## 从源码运行

开发环境需要 macOS 14 或更新版本、支持 Metal 的 Mac、兼容 Swift 5.10 的工具链和 macOS SDK。项目没有第三方 Swift 依赖。模型、动作、材质和图标均由代码生成，构建和测试无需原始照片、视频或预先导出的文件。

在仓库根目录构建并运行测试。窗口与渲染测试需要能使用 AppKit 和 Metal 的桌面会话。

```sh
swift build
swift test
swift test -c release
```

任选一个版本直接运行，或用对应脚本生成应用。

| 版本与操作说明 | 直接运行 | 构建应用 | 本地输出 |
| --- | --- | --- | --- |
| [小麦 · 柯基鼠标](REPORT.md) | `swift run Wheat` | `./script/build_and_run.sh --build` | `dist/Wheat.app` |
| [豆豆 · 第一版「红项圈」](REDCOLLAR.md) | `swift run RedCollar` | `./script/redcollar.sh --build` | `dist/RedCollar/RedCollar.app` |
| [豆豆 · 第二版，含握手](DOUDOU.md) | `swift run RedCollar --doudou` | `./script/doudou.sh --build` | `dist/Doudou/Doudou.app` |
| [豆豆 · 网球版](TENNIS.md) | `swift run RedCollar --tennis` | `./script/tennis.sh --build` | `dist/DoudouPlay/DoudouPlay.app` |

豆豆的三个版本共用 `RedCollar` 和 `RedCollarRender`，由启动参数或应用标识选择模型。打包脚本会在本机生成图标并临时签名，应用未经 Apple 公证。生成的 `dist/`、本机验证记录 `.qa/` 和原始参考媒体均不入库。各版本文档中的文件清单和测试数据记录了当时的本地验证结果。

## 试一试小麦

小麦是一只橙白柯基。构建后双击 `dist/Wheat.app`，也可以运行 `./script/build_and_run.sh` 构建并打开。应用可离线运行，无需 Xcode 或 FFmpeg。

启动时小麦会自动演示。在窗口中央移动鼠标，它会转身跟上来。试着慢慢画一个圈，突然向反方向移动，再停在它鼻尖前。按 `1` 看小尺寸，按 `2` 看脚步、表情和耳朵摆动。

| 操作 | 快捷键 |
| --- | --- |
| 跟随窗口内的鼠标 | `M` 或点击画面 |
| 从头自动演示，普通移动不打断 | `D` 或 `R` |
| 光标大小 / 放大 | `1` / `2` |
| 暂停 / 继续 | 空格 |
| 在演示中向前或向后逐帧查看，每步 1/60 秒 | `←` / `→` |

光标大小以侧身约 48 pt 为基准，转身和伸展会改变可见宽度。青色箭头只出现在自动演示中。跟随只接收当前窗口活动区域内的鼠标事件，系统指针始终正常显示。关闭窗口即可退出。

## 小麦的动作检查和媒体导出

要复现窗口内容和动作检查，可运行以下命令。窗口图由 AppKit 控件及离屏 Metal 画面合成，不含系统标题栏。

```sh
mkdir -p .qa
WHEAT_QA="$PWD/.qa" swift test -c release
swift build -c release --product WheatRender
"$(swift build -c release --show-bin-path)/WheatRender" --probe --skip 120
```

下列命令导出小麦的 12 秒演示，校验媒体，并压缩上面构建的应用。导出需要 FFmpeg、ffprobe 和 libx264，检查脚本需要 Python 3。豆豆各版本的导出命令见表中对应文档。

```sh
./script/export.sh all          # 也可单独选择 gif、small、mp4 或 cover
python3 script/check_exports.py
ditto -c -k --keepParent dist/Wheat.app dist/Wheat-app.zip
```

## 动作与渲染

- `Sources/WheatKit/Motion.swift` 每秒计算 120 次姿态。脚掌承重时固定在世界坐标，抬脚后预估下一次着地点。小尺寸模式下，远处的目标会触发一次跃进。
- `Sources/WheatKit/Rig.swift` 和 `Corgi.metal` 定义关节、三维形体、橙白花纹、领巾、光照与阴影。头部、耳朵、尾巴和吊牌分别运动。
- `Sources/WheatKit/Demo.swift` 预设指针路径，并驱动同一套动作逻辑生成 12 秒循环。应用和 `WheatRender` 共享模型与着色器，视频采用较高的采样质量。
- `Sources/Wheat` 提供 AppKit 窗口、键鼠输入与控件。验证结果和本地输出清单见 [REPORT.md](REPORT.md)。
