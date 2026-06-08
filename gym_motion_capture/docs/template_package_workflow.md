# 动作模板包工作流

模板包使用 `.gmtp` 后缀，本质是 zip 压缩包。一个模板包建议包含：

```text
manifest.json
video/source.mov
skeleton/sequence.json
knowledge/knowledge_base.json
```

## manifest.json

`manifest.json` 描述动作类型、采样率、骨架文件和知识库文件位置。App 导出的模板包会自动生成这个文件。

## skeleton/sequence.json

骨架序列不是原始视频帧，而是从姿态检测结果提取后的动作特征序列。当前前空翻陪练版本使用这些特征：

```text
v_norm
step_signal
trunk_lean
arm_swing
symmetry
knee_angle_diff_norm
hip_angle_diff_norm
hip_vertical_velocity_norm
shoulder_roll_norm
stance_width_norm
```

这些特征比原始关键点更适合做陪练级模板匹配，因为它们对身高、距离镜头远近和轻微速度差异更稳定。

## knowledge/knowledge_base.json

知识库把本地评分结果转换为训练建议。例如：

```text
tempo 分项偏低 -> 助跑节奏不稳定 -> 最后两步节奏练习
lean 分项偏低 -> 躯干前倾不足 -> 核心收紧前倾定格
armSwing 分项偏低 -> 摆臂幅度不足 -> 原地大幅摆臂
symmetry 分项偏低 -> 左右不对称 -> 地贴落点练习
```

## 如何把 `Timeline 1.mov` 转为模板

当前仓库不能在桌面直接调用 ML Kit 解析视频，因为 ML Kit Flutter 插件运行在 Android/iOS 原生端。推荐流程是：

1. 把 `Timeline 1.mov` 放入手机或应用可访问的位置。
2. 在 App 中进入模板录制模式，播放/拍摄这段标准动作。
3. App 以 15 FPS 左右采集姿态关键点，生成 `FeatureFrame` 序列。
4. 选择稳定片段，点击“保存模板包”。
5. App 导出 `.gmtp`，其中包含骨架序列和知识库。
6. 如需保留原始视频，使用 `tools/build_template_package.ps1` 把视频追加进模板包。

也可以先用已有 `assets/templates/front_roll_runup.json` 作为临时骨架序列，和 `Timeline 1.mov` 打成 seed 包，但这个 seed 包只能用于验证文件结构，不能代表真实前空翻模板。

## 本地打包脚本

示例：

```powershell
powershell -ExecutionPolicy Bypass -File tools/build_template_package.ps1 `
  -VideoPath "C:\Users\zcxcq\Desktop\Timeline 1.mov" `
  -SkeletonPath "assets\templates\front_roll_runup.json" `
  -OutputPath "build\template_packages\front_flip_seed.gmtp"
```

注意：如果 `SkeletonPath` 使用的是临时 JSON，App 可以加载包结构，但评测质量取决于后续真实采集的骨架序列。
