# 体操动作模板生成器 & 编辑器

一个功能完整的体操动作模板生成与编辑工具，支持从视频提取骨骼关键点、编辑动作模板、打包导出为 `.mb` 格式模板包。

## 📋 功能特性

### 核心功能
- **视频导入与播放**: 支持 MP4、MOV、AVI 视频格式，实时视频预览与进度控制
- **骨骼关键点提取**: 基于 MediaPipe Pose Landmarker 高精度模型，自动提取 33 个人体关键点（3D 世界坐标）
- **实时 2D/3D 预览**: 
  - 左侧：原视频叠加关键点可视化
  - 右侧：可交互的 Matplotlib 3D 骨架（鼠标拖拽旋转）
- **模板编辑器**: 
  - 编辑知识库 (KB.md) 与关键点序列 (JSON)
  - 支持手动插入当前帧关键点
  - 实时保存与打包
- **模板包导出/导入**: 
  - 导出为 `.mb` 格式（ZIP 容器），包含视频、JSON、MD、元数据
  - 导入模板包并在编辑器中预览、修改

## 📦 .mb 模板包规范

### 什么是 .mb 文件？

`.mb` (Motion Bundle) 是一个 ZIP 容器，包含单个体操动作的完整模板数据。它被设计用于与动作对比分析程序集成，支持动作教学、评估和学习。

### 文件结构

```
template_name.mb
├── video.mp4              # 原始视频文件
├── sequence.json          # 关键点序列数据
├── KB.md                  # 动作建议知识库
└── metadata.json          # 元数据
```

### 详细格式说明

#### 1. **metadata.json** - 元数据
```json
{
  "title": "平衡木走步",
  "fps": 30.0,
  "total_frames": 120,
  "valid_frames": 100,
  "keypoint_count": 33,
  "generator": "动作模板生成器 - Pro 3D版",
  "version": "0.1",
  "author": "示例作者",
  "description": "基础平衡动作"
}
```

**字段说明**:
- `title` (string): 动作名称
- `fps` (float): 视频帧率
- `total_frames` (int): 视频总帧数
- `valid_frames` (int): 成功识别关键点的帧数
- `keypoint_count` (int): 每帧关键点数（固定 33）
- `generator` (string): 生成工具名称
- `version` (string): 模板版本
- `author` (string): 作者名称
- `description` (string): 动作描述

#### 2. **sequence.json** - 关键点序列

```json
{
  "metadata": { /* 与 metadata.json 相同 */ },
  "sequence": [
    {
      "timestamp_ms": 0,
      "keypoints": [
        { "x": 0.5, "y": 0.4, "z": 0.3, "visibility": 0.95 },
        ...
        // 共 33 个关键点
      ]
    },
    ...
  ]
}
```

**关键点坐标系**:
- **坐标系统**: 3D 世界坐标系（单位：米），以臀部为中心
- `x`: 水平向右
- `y`: 垂直向上（原始数据反转为 -y）
- `z`: 深度方向（原始数据反转为 -z）
- `visibility`: 关键点可见度 (0.0 - 1.0)

**MediaPipe 33 个关键点定义** ([详见 MediaPipe 文档](https://developers.google.com/mediapipe/solutions/vision/pose_landmarker)):

| 索引 | 关键点名称 | 索引 | 关键点名称 |
|------|----------|------|----------|
| 0 | 头部 | 17 | 右小腿 |
| 1 | 左眼 | 18 | 右脚踝 |
| 2 | 右眼 | 19 | 右脚跟 |
| 3 | 左耳 | 20 | 右脚尖 |
| 4 | 右耳 | 21 | 右脚食指 |
| 5 | 左肩 | 22 | 左骨盆 |
| 6 | 右肩 | 23 | 右骨盆 |
| 7 | 左肘 | 24 | 左髋 |
| 8 | 右肘 | 25 | 右髋 |
| 9 | 左腕 | 26 | 左膝 |
| 10 | 右腕 | 27 | 右膝 |
| 11 | 左手食指 | 28 | 左脚踝 |
| 12 | 右手食指 | 29 | 右脚踝 |
| 13 | 左手中指 | 30 | 左脚跟 |
| 14 | 右手中指 | 31 | 右脚跟 |
| 15 | 左手小指 | 32 | 右脚尖 |
| 16 | 右手小指 | | |

#### 3. **KB.md** - 知识库

Markdown 格式的动作建议文档，用于教学和评估指导。

**推荐结构**:
```markdown
# 动作建议库

## 基本信息
- 动作名称
- 难度等级
- 动作时长

## 动作概述
动作的基本描述与目标

## 关键要点
- 身体姿态
- 步伐控制
- ...

## 常见错误与纠正
### 错误 1: 描述
- 表现: 
- 纠正方法:

## 训练建议
- 初级
- 中级
- 高级

## 安全提示
⚠️ 重要安全提示
```

#### 4. **video.mp4** - 原始视频
MP4 格式的原始视频文件，用于动作对比程序的参考。

## 🚀 使用指南

### 安装依赖

```bash
pip install -r requirements.txt
```

**主要依赖**:
- `tkinter` - GUI 框架（通常已包含在 Python 中）
- `opencv-python` - 视频处理
- `mediapipe` - 骨骼识别
- `pillow` - 图像处理
- `matplotlib` - 3D 可视化

### 快速开始

#### 1. 从视频生成模板

```bash
python 动作模板生成器.py
```

**步骤**:
1. 点击 "**1. 打开视频**" 导入 MP4/MOV/AVI 视频
2. 使用 "**播放 / 暂停**" 和进度条预览
3. 点击 "**2. 一键极速生成模板**" 
4. 选择保存位置，等待处理完毕
5. 得到 `.mb` 文件

#### 2. 编辑模板

在主窗口点击 "**编辑模板**":

- **KB.md 标签页**: 编辑动作描述和建议
- **sequence.json 标签页**: 查看/编辑关键点序列
- **插入当前帧**: 将当前播放帧的关键点插入序列
- **打包为 .mb**: 从编辑器直接导出新的模板包
- **保存并关闭**: 保存编辑到内存并关闭编辑器

#### 3. 导入与修改已有模板

点击 "**导入模板包**":

1. 选择已有的 `.mb` 文件
2. 自动打开编辑器进行预览
3. 修改内容后打包为新模板包

### 示例工作流

**场景：创建自定义平衡木动作模板**

```bash
# 1. 启动程序
python 动作模板生成器.py

# 2. 打开视频
# → 选择平衡木视频 (~/video/beam_walking.mp4)

# 3. 预览并生成模板
# → 点击 "一键极速生成模板"
# → 保存为 beam_template.mb

# 4. 编辑模板
# → 点击 "编辑模板"
# → 在 KB.md 中添加训练建议
# → 删除错误帧，插入关键帧
# → 打包为 beam_template_v2.mb

# 5. 在对比程序中使用
# → 导入 beam_template_v2.mb
# → 与学生动作进行实时对比
```

## 🔧 高级配置

### 修改姿态识别模型参数

编辑 `动作模板生成器.py` 中的 `__init__` 方法：

```python
options = vision.PoseLandmarkerOptions(
    base_options=base_options,
    running_mode=vision.RunningMode.IMAGE,
    min_pose_detection_confidence=0.6,  # 提高 → 更严格
    min_pose_presence_confidence=0.6,   # 提高 → 更严格
    min_tracking_confidence=0.6         # 提高 → 更严格
)
```

- **提高阈值**: 更精确但可能遗漏帧
- **降低阈值**: 捕获更多帧但精度可能下降

### 自定义 3D 显示

修改 `_setup_3d_axes` 方法来调整 3D 坐标轴范围和视角。

## 📂 文件列表

| 文件 | 说明 |
|------|------|
| `动作模板生成器.py` | 主程序 |
| `pose_landmarker_heavy.task` | MediaPipe 姿态模型（自动下载） |
| `test_mb_example.py` | 示例模板包生成脚本 |
| `test_import_mb.py` | .mb 导入测试脚本 |
| `README.md` | 本文档 |
| `requirements.txt` | Python 依赖列表 |

## ❓ 常见问题

### Q: 程序启动时下载模型很慢？
**A**: 模型文件 (pose_landmarker_heavy.task) 约 170 MB，首次运行会从 Google 服务器下载。建议在网络良好的环境下首次运行，之后会缓存到本地。

### Q: 某些帧无法识别关键点？
**A**: 这是正常的。如果视频中某些帧的人体不够清晰、光线不足或角度不佳，模型可能无法检测。`valid_frames < total_frames` 是预期行为。

### Q: 可以手动调整关键点坐标吗？
**A**: 可以。在模板编辑器的 "sequence.json" 标签页中，你可以直接编辑 JSON，修改任何关键点的 x/y/z 坐标和 visibility 值。保存后导出为新模板。

### Q: .mb 包中的视频必须是 MP4 格式吗？
**A**: 当前版本默认命名为 `video.mp4`。对比程序应该支持 MP4 以及其他常见视频格式（由对比程序决定）。

### Q: 如何在对比程序中集成 .mb 模板包？
**A**: 对比程序需要实现 .mb 解析逻辑：
1. 使用 `zipfile` 模块打开 .mb（因为它是 ZIP 文件）
2. 读取 `sequence.json` 获取关键点数据
3. 读取 `video.mp4` 进行视频播放
4. 读取 `KB.md` 显示动作建议
5. 读取 `metadata.json` 获取元数据

**Python 示例**:
```python
import zipfile
import json

def load_mb_template(mb_path):
    with zipfile.ZipFile(mb_path, 'r') as zf:
        metadata = json.loads(zf.read('metadata.json'))
        sequence = json.loads(zf.read('sequence.json'))
        kb = zf.read('KB.md').decode('utf-8')
        # 使用这些数据进行动作对比...
```

## 🎬 演示示例

项目已包含示例模板包 `示例动作_平衡木走步.mb`，可直接在程序中导入预览。

生成示例包：
```bash
python test_mb_example.py
```

验证导入：
```bash
python test_import_mb.py
```

## 📝 License & Credits

- **MediaPipe**: Google 开源 AI 解决方案
- **OpenCV**: 计算机视觉库
- **Tkinter**: Python GUI 标准库

## 🔗 相关资源

- [MediaPipe Pose Landmarker](https://developers.google.com/mediapipe/solutions/vision/pose_landmarker)
- [MediaPipe 关键点定义](https://developers.google.com/mediapipe/solutions/vision/pose_landmarker#pose_landmarker_bundle_asset)

---

**版本**: 0.1  
**最后更新**: 2026-05-05
