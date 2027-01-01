# 异星探险家 3D 歌词试验版 1

### Astroneer 3D Lyrics — Experimental Build 1

在《异星探险家》（Astroneer，Steam 版 / UE 4.27 / UE4SS v4.0.0）**游戏画面内**渲染真正的 3D 悬浮歌词：锚定在玩家头顶上方约 1 米的世界坐标，随相机视角产生透视缩放与跟随。

> 当前标记稳定版：**v1.4.1**（2027-01-02）
> 模组脚本 `Astro3DLyrics/Scripts/main.lua` SHA256：`9F33F9739FA7D8DF7FCFEEE474C31245D4CA5FDA0279C88FEC86C386CEA9E7D0`

## 效果 / Features

- **当前句**：游戏官方圆润字体 `NDAstroneer-Bold`，金色已唱 + 暖白未唱逐字卡拉OK，居中显示。
- **下一句**：同款官方字体小字号、浅蓝色，显示在右下角（相机右 55cm、下 64cm）。
- **位置**：玩家头顶沿相机上方向 +300cm，整组歌词约在头顶 1 米处；随相机距离缩放（`1020/depth`，限制 0.45–1.75）。
- **防崩溃**：Esc 打开暂停菜单只隐藏（Collapse）同一 UMG 控件，再按 Esc 恢复显示，不重复创建/移除控件；连续暂停/恢复已实机测试通过。
- 主菜单不创建控件，进入存档并稳定后创建。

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
3. 启动桌面歌词伴侣（`AstroneerLyricCompanion.exe`），它会通过桥接文件持续写入歌词状态：
   `%LOCALAPPDATA%\AstroneerLyric3D\lyrics_state.txt`
4. 启动游戏并载入存档。

## 桥接文件格式 / Bridge File

`lyrics_state.txt` 为 `key=value` 文本，约每 80ms 覆盖，主要字段：

| 字段 | 说明 |
|---|---|
| `ts` | 毫秒时间戳（用于判断是否过期 `staleSec=8`） |
| `hasMedia` / `playing` / `status` | 播放状态 |
| `current` | 当前句全文 |
| `sung` / `rest` | 当前句已唱/未唱部分（逐字卡拉OK） |
| `next` | 下一句全文 |
| `karaoke` | 是否启用逐字 |
| `lyricSource` / `timingSource` | 歌词/时间轴来源 |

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

- **v1.4.1（2027-01-02，标记稳定版）**：官方字体 `NDAstroneer-Bold` 两行统一；锚点 300cm；保留 Esc 防崩溃逻辑。
- v1.4.0：切换官方 UI 字体 `NDAstroneer-*`。
- v1.3.x：Esc 同控件折叠/恢复修复；锚点 300cm；相机 Up + Roll 矩阵 + DPI 修正。
- v1.2.x：完成头顶锚定与金色逐字 + 浅蓝下一句布局。

## 致谢 / Credits

参考了 GitHub 上的 UE4SS/UMG 用法文档与开源歌词生命周期实现（如 `ZHIZHU4410/PeakDangoMusic` 的 `WorldLyrics` 行生命周期思路）。本项目未包含游戏本体资源，仅通过游戏内已加载字体资产路径引用官方字体。