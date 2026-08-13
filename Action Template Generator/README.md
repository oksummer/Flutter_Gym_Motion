# 动作模板生成器 Motion Template Studio

当前主程序采用 **Tauri + TypeScript/React + Three.js + Python sidecar**。旧版
`Action Template Generator.py` 暂时保留，作为 PySide 交互和算法迁移参照；新功能位于
`src/`、`src-tauri/` 与 `python/`。

## 架构

```text
React / Three.js
  ├─ 视频裁切时间轴、阶段范围与标准帧拖动
  ├─ 双列关节特征仪表盘
  ├─ 反馈规则与纠错知识库编辑
  ├─ .mp 工程恢复与实时保存
  └─ 提示词预设及优化条目
          │ Tauri command / progress event
Rust
  ├─ 启动、终止 Python 进程
  ├─ 转发 JSON Lines 轻量进度
  ├─ 按路径加载分析结果
  ├─ 原子保存、加载单文件工程包
  └─ 校验并原子生成严格 v2 .mb
          │ stdin args / stdout JSON Lines
Python sidecar
  ├─ motion_core.features：常用特征
  ├─ motion_core.phases：阶段建议
  ├─ motion_core.quality：质量分析
  └─ analyzer：MediaPipe 全帧分析及裁切视频
```

Python 不通过标准输出传输完整骨骼序列，只逐行输出状态、元数据和进度。完整
`sequence.json` 与对应 `video.mp4` 写入任务工作目录，避免长视频占满 IPC。

用于把标准动作视频制作成可由 Flutter 动作采集 App 直接导入的 `.mb` 模板包。生成器负责全片骨架分析、特征计算和关键帧建议；关键阶段、纠错阈值与建议文案由教练确认。

## 工作流程

1. 点击“导入视频”开始新工程，或点击“打开工程”继续已有工作。
2. 程序自动逐帧运行 MediaPipe，保存每一源视频帧对应的 2D/3D 关键点。
3. 程序计算膝、髋、肘、躯干倾斜、手脚幅度和左右对称等常用特征。
4. 峰值检测在时间轴标记“最低点”“伸展点”“手臂最高点”“最大展开点”等建议阶段。
5. 点击或拖动时间轴标记，在右侧“阶段与纠错”面板微调关键帧与阶段范围。
6. 选择标准指标、比较符和阈值，填写动作纠正建议。
7. 在“纠正库 / AI 提示词”中维护动作知识和大模型输出约束。
8. 校验后导出 `.mb`。

## 工程文件

`.mp` 是可继续编辑的单文件工程包。首次点击“保存工程”选择路径后，标题、
裁切范围、阶段、标准帧、反馈规则、提示词、仪表盘配置和当前编辑位置会在停止操作
约 1 秒后自动保存。工程包内嵌视频与完整分析序列，因此不依赖原视频路径。

```text
动作名称.mp
├── project.json             # 全部可编辑参数和界面状态
├── video/source.*           # 内嵌标准视频
└── analysis/sequence.json   # 骨骼与特征序列，未分析时不存在
```

工程格式固定使用 `motion_project.coach.v1`。程序会自动恢复上次成功打开或保存的工程；
也可通过顶栏“打开工程”手动选择。

## 模板包格式

Motion Bundle Coach v2 固定只包含四个业务文件：

```text
动作名称.mb
├── video.mp4         # 标准动作视频
├── sequence.json     # 标准动作序列、全帧特征、阶段、元数据和质量信息
├── rules.json        # 动作提示与纠错规则
└── coach_prompt.md   # 动作纠正知识库与大模型提示词
```

`.mb` 是 ZIP 容器，但 App 只接受 `sequence.json` 中 `schema` 为 `motion_bundle.coach.v2` 的严格 v2 模板。

## sequence.json

```json
{
  "schema": "motion_bundle.coach.v2",
  "metadata": {
    "title": "深蹲",
    "action_type": "squat",
    "fps": 30,
    "total_frames": 120,
    "valid_frames": 116,
    "recommended_sampling_fps": 15
  },
  "sequence": [
    {
      "frame_index": 0,
      "timestamp_ms": 0,
      "detection_valid": true,
      "keypoints": [],
      "world_keypoints": []
    }
  ],
  "feature_schema": {
    "version": "2.0",
    "sampling_fps": 15,
    "coordinate_source": "world_keypoints/keypoints"
  },
  "feature_sequence": [],
  "feature_sequence_full_fps": [],
  "template_phases": [
    {
      "id": "lowest_1",
      "label": "最低点",
      "category": "lowest",
      "start_frame": 54,
      "peak_frame": 60,
      "end_frame": 66,
      "peak_timestamp_ms": 2000,
      "keyframes": [
        {
          "id": "lowest_1_anchor",
          "label": "最低点",
          "frame": 60,
          "timestamp_ms": 2000,
          "primary": true
        }
      ],
      "source": "manual"
    }
  ],
  "quality_report": {}
}
```

`sequence` 必须与原视频逐帧对应。检测失败帧仍会保留，关键点数组为空且 `detection_valid=false`，因此阶段帧号不会发生偏移。

## 常用特征

- `mean_knee_angle_deg`：左右膝平均角度
- `mean_hip_angle_deg`：左右髋平均角度
- `mean_elbow_angle_deg`：左右肘平均角度
- `trunk_forward_lean_deg`：身体前倾角
- `trunk_lateral_lean_deg`：身体侧倾角
- `foot_width_norm`：双脚间距，相对身体尺度归一化
- `hand_width_norm`：双手间距，相对身体尺度归一化
- `wrist_above_shoulder_norm`：手腕相对肩部高度
- `shoulder_level_error_norm`、`hip_level_error_norm`：肩线与髋线倾斜
- `arm_symmetry_error_norm`、`leg_symmetry_error_norm`：左右动作不对称

同时保留左右侧膝、髋、肘角度，便于配置单侧纠错规则。

## rules.json

教练可通过右侧表单生成规则，不必手写 JSON。

```json
[
  {
    "id": "rule_1",
    "metric": "mean_knee_angle_deg",
    "scope": "keyframe",
    "phase_id": "lowest_1",
    "keyframe_id": "lowest_1_anchor",
    "window_frames": 2,
    "operator": "gt",
    "threshold": 95,
    "severity": "medium",
    "message": "下蹲深度不够，请继续屈膝降低重心。"
  }
]
```

支持的 `operator`：

- `gt`：大于
- `gte`：大于等于
- `lt`：小于
- `lte`：小于等于
- `abs_diff_gt`：与当前 DTW 对齐标准帧的绝对差大于阈值

`scope` 固定为 `action`、`phase` 或 `keyframe`。阶段规则必须提供稳定的
`phase_id`；标准帧规则还必须提供同一阶段内的 `keyframe_id` 和 0–12 帧的
`window_frames`。程序不再接受旧的 `phase: open/close/all` 格式。

## coach_prompt.md

此文件用于保存动作纠正知识库和大模型提示词。建议明确：

- 动作目标、关键技术和安全要求
- 常见错误的原因与纠正方法
- 只能根据已触发规则和训练日志给建议，不得编造问题
- 输出需要引用阶段、标准值、学生值和偏差
- 最多输出三条可执行建议

## 运行新版桌面程序

环境要求：Node.js 20+、Rust stable、Python 3.11/3.12，以及 Windows WebView2。
建议安装 FFmpeg；存在时 sidecar 会将裁切视频输出为 WebView2 与移动端更稳定的
H.264/yuv420p，未安装时回退到 OpenCV `mp4v`。

```bash
pip install -r requirements-sidecar.txt
npm install
npm run tauri -- dev
```

仅预览 React 界面：

```bash
npm run dev
```

Python 核心测试、前端生产构建和 Rust 检查：

```bash
set PYTHONPATH=python
python -m unittest discover -s python/tests -v
npm run build
cd src-tauri && cargo test --lib && cargo check
```

首次分析需要目录中的 `pose_landmarker_heavy.task`。Tauri 打包时会将 Python 模块与
模型作为资源一并携带。启动分析时，桌面端会依次探测显式配置、
`MOTION_STUDIO_PYTHON`、当前虚拟环境、
Windows 已安装的 Python 与 `py` 启动器，并只选择能够同时导入 `cv2` 和
`mediapipe` 的解释器。仍可通过 `MOTION_STUDIO_PYTHON` 指定解释器绝对路径；若
所有候选环境均缺少依赖，界面会显示已检查的环境和对应安装命令。
