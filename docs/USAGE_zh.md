# TomoKoreMod 使用说明

## 系统要求

- macOS 13 或更高版本。
- 首次转换图片时需要 Python 依赖：Pillow、numpy、zstandard。应用可以在设置页自动安装或修复依赖。

## 安装 DMG 版本

1. 打开 `TomoKoreMod_1.0.dmg`。
2. 将 `TomoKoreMod.app` 拖入 `Applications`。
3. 双击 `TomoKoreMod.app` 启动。
4. 将图片、文件夹、`.canvas`、`.canvas.zs`、`.ugctex` 或 `.ugctex.zs` 拖入应用。
5. 选择转换模式。
6. 点击开始转换。

## 默认设置

- 默认语言：中文。
- 默认主题：白天模式。
- 默认输出目录：系统桌面。
- Release 版本的设置、日志、素材库和 Python 运行环境位于 `~/Library/Application Support/TomoKoreMod/`。

## 转换模式

TomoKoreMod 只保留三个清晰模式：

- `texture_to_png`：将 `.canvas`、`.canvas.zs`、`.ugctex`、`.ugctex.zs` 转为 PNG。
- `png_to_raw_pair`：将 PNG、JPEG、WEBP、BMP、TIFF 等图片转为原始 `.canvas` 和 `.ugctex`。
- `png_to_compressed_pair`：将 PNG、JPEG、WEBP、BMP、TIFF 等图片转为压缩 `.canvas.zs` 和 `.ugctex.zs`。

图片转贴图时，输入图片必须是正方形。非正方形图片不会自动裁剪，会被拒绝并显示错误。应用会按目标格式自动调整正方形图片尺寸。

## 从源码运行

```bash
bash scripts/setup_env.sh
python3 run.py
```

后端命令示例：

```bash
python3 run.py bridge self-test
python3 run.py bridge convert --input input.png --output DESKTOP --mode png_to_compressed_pair
python3 run.py bridge batch --input folder --output DESKTOP --mode texture_to_png
```

## 构建发布 DMG

```bash
bash scripts/build_release_dmg.sh
```

生成文件：`release/TomoKoreMod_1.0.dmg`。

## 清理本地生成文件

```bash
bash scripts/clean_generated.sh
```

该命令会清理本地虚拟环境、Swift build 缓存、运行日志、素材库副本、临时输出和调试状态，但不会删除 `release/` 中已经生成的 DMG。
