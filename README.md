# 异星探险家 3D 歌词试验版 1

### Astroneer 3D Lyrics — Experimental Build 1

在《异星探险家》（Astroneer，Steam 版 / UE 4.27 / UE4SS v4.0.0）**游戏画面内**渲染真正的 3D 悬浮歌词：锚定在玩家头顶上方约 1 米的世界坐标，随相机视角产生透视缩放与跟随。

> 当前同步版本：**v1.6.0 应用包**（2027-01-02）
>
> 3D 歌词模组 `Astro3DLyrics/Scripts/main.lua` SHA256：`BA5A18CB3FE34DD802F06279D4691503D61109A1934653B40F9F6BB520C5197A`
>
> Windows 歌词伴侣 `AstroneerLyricCompanion.exe` v1.6.0 SHA256：`356F8A0B3040D8419A38E98076390011776C0C23E03C803F246C672A0C87F6EE`

## v1.6.0 更新 / What's New

- **歌词伴侣控制台重做**：类豆包简洁界面，实时歌词/播放状态预览，可调字体、字号、当前句/已唱/下一句颜色、面板宽度、置顶与穿透。
- **纯歌词面板**：砍掉多余功能，只显示歌词；支持拖动位置，锁定后不可拖动；面板间距贴近酷狗音乐，随字号变化保持比例；下一句固定宽度与位置，不再随歌词长短跳动。
- **窗口层级修复**：控制台和弹窗保持普通系统窗口层级，不再强制置顶，切换应用时行为与常规程序一致。
- **模组管理内置**：伴侣可直接定位游戏目录、安装/更新/启用/停用 Astro3DLyrics 与 SphericalFlatten；停用确认弹窗的“确定”按钮可正常点击。
- **桌面音乐卡片已移除**：按用户要求彻底删除该功能及关联代码/设置项。
- **保留功能**：外语歌词翻译（默认关闭）、全屏自动隐藏、低功耗模式、酷狗缓存 KRC 逐字歌词、LRCLIB/本地 LRC。
- **性能与稳定性**：内存占用进一步优化；伴侣自检 186 项全部通过。
- **3D 歌词模组**：新增 **F8** 显示/隐藏 3D 歌词（不改歌词时间轴）；Esc 暂停菜单继续使用同一 UMG 控件折叠/恢复，不重建、不崩溃；支持从桥接文件同步字体大小与歌词配色。

## 效果 / Features

- **当前句**：游戏官方圆润字体 `NDAstroneer-Bold`，金色已唱 + 暖白未唱逐字卡拉 OK，居中显示。
- **下一句**：同款官方字体小字号、浅蓝色，显示在右下角（相机右 55cm、下 64cm）；容器固定宽度，长句短句都不偏移。
- **位置**：玩家头顶沿相机上方向 +300cm，整组歌词约在头顶 1 米处；随相机距离缩放（`1020/depth`，限制 0.45–1.75）。
- **防崩溃**：Esc 打开暂停菜单只隐藏（Collapse）同一 UMG 控件，再按 Esc 或点继续后恢复显示，不重复创建/移除控件。
- **主菜单不创建控件**：进入存档并稳定后才创建；主菜单/读档过程不显示歌词。
- **游戏热键**：
  - `F8`：显示/隐藏 3D 歌词（再按一次恢复）。
  - `Esc`：暂停菜单期间临时隐藏，关闭菜单后自动恢复。

## 目录 / Layout

```
Astro3DLyrics/
  Scripts/main.lua     # UE4SS Lua 模组本体（UMG Canvas + TextBlock + 相机投影）
  config.lua           # 配置占位
  enabled.txt          # UE4SS 模组启用标记
mods.txt               # UE4SS mods.txt 示例（包含 Astro3DLyrics : 1）
```

## 安装 / Install

1. 将 `Astro3DLyrics` 文件夹放到：
   `...\ASTRONEER\Astro\Binaries\Win64\ue4ss\Mods\Astro3DLyrics\`
2. 确认 `ue4ss\Mods\mods.txt` 中包含：
   ```
   Astro3DLyrics : 1
   ```
3. 启动桌面歌词伴侣（`AstroneerLyricCompanion.exe` v1.6.0），它会通过桥接文件持续写入歌词状态：
   `%LOCALAPPDATA%\AstroneerLyric3D\lyrics_state.txt`
4. 启动游戏并载入存档，进入游戏画面后歌词自动出现；按 `F8` 可临时隐藏/恢复。

## 桥接文件格式 / Bridge File

`lyrics_state.txt` 为 `key=value` 文本，约每 80ms 覆盖，主要字段：

| 字段 | 说明 |
|---|---|
| `ts` | 毫秒时间戳（用于判断是否过期 `staleSec=8`） |
| `hasMedia` / `playing` / `status` | 播放状态 |
| `current` | 当前句全文 |
| `sung` / `rest` | 当前句已唱/未唱部分（逐字卡拉 OK） |
| `next` | 下一句全文 |
| `karaoke` | 是否启用逐字 |
| `lyricSource` / `timingSource` | 歌词/时间轴来源 |
| `mainHex` / `sungHex` / `nextHex` | 可选：未唱/已唱/下一句颜色（6 位十六进制） |
| `fontPx` | 可选：伴侣字号，映射到游戏内 27/16 基准字号 |

模组读取路径：`%LOCALAPPDATA%\AstroneerLyric3D\lyrics_state.txt`。

## 可调参数 / Config（`Scripts/main.lua` 顶部 `CFG`）

| 参数 | 默认 | 说明 |
|---|---:|---|
| `anchorHeightCm` | 300.0 | 锚点距玩家位置（相机上方向）高度，约头顶 1 米 |
| `nextOffsetRightCm` | 55.0 | 下一句向右偏移（相机坐标系） |
| `nextOffsetDownCm` | 64.0 | 下一句向下偏移（相机坐标系） |
| `refDistanceCm` | 1020.0 | 缩放参考距离（`scale = refDistanceCm / depth`） |
| `currentFont` | 27 | 当前句基础字号（设计单位，1.333 DPI 下约 36px） |
| `nextFont` | 16 | 下一句基础字号（设计单位，约 21px） |
| `minScale` / `maxScale` | 0.45 / 1.75 | 缩放上下限 |

## 实现要点 / Notes

- 用 UMG `UserWidget` + `CanvasPanel` + `HorizontalBox`/`TextBlock` 自建控件；当前句拆成“已唱/未唱”两个 TextBlock 保证逐字金色无缝。
- 投影同时处理 DPI 设计坐标（2560×1440 屏幕、`GetViewportScale=1.3333`，设计画布 1920×1080）与 UE `FRotationMatrix` 的 Roll 矩阵符号，避免文字偏移/错位。
- 头顶方向取**相机 Up**而非角色自身 Up 或世界 Z（星球曲面坐标系下世界轴可能倾斜/水平）。
- `AstroneerFont` 设置 `TypefaceFontName="Bold"` 会中断 BuildUI，故改用已加载的官方字体资产 `NDAstroneer-Bold_0_Font`。
- 不使用内存注入、不修改存档；`SphericalFlatten` 等其它模组互不影响。

## 版本 / Versions

- **v1.6.0（2027-01-02）**：伴侣控制台 UI/交互/内存全面优化；纯歌词可拖动锁定面板；间距与下一句位置固定；窗口层级正常化；内置模组管理；移除桌面音乐卡片；模组新增 F8 显示/隐藏与样式桥接。
- **v1.5.x**：3D 歌词加入 F8 显示/隐藏；Esc 同控件折叠/恢复稳定化；内置 UE4SS 载荷与模组管理。
- **v1.4.1（2027-01-02，稳定基线）**：官方字体 `NDAstroneer-Bold` 两行统一；锚点 300cm；保留 Esc 防崩溃逻辑。
- **v1.4.0**：切换官方 UI 字体 `NDAstroneer-*`。
- **v1.3.x**：Esc 同控件折叠/恢复修复；锚点 300cm；相机 Up + Roll 矩阵 + DPI 修正。
- **v1.2.x**：完成头顶锚定与金色逐字 + 浅蓝下一句布局。

## 实机验证 / Verified

- 《异星探险家》实机运行：3D 歌词正常渲染，位置、字号、金色逐字高亮与下一句浅蓝预告正常。
- `F8` 隐藏/恢复实测通过；`Esc` 暂停/恢复同一控件实测通过；无新增崩溃转储。
- 伴侣 `--selftest`：`passed=186 failed=0`。

## 致谢 / Credits

参考了 GitHub 上的 UE4SS/UMG 用法文档与开源歌词生命周期实现（如 `ZHIZHU4410/PeakDangoMusic` 的 `WorldLyrics` 行生命周期思路）。本项目未包含游戏本体资源，仅通过游戏内已加载字体资产路径引用官方字体。
