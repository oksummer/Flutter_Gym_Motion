# 体操动作识别

这是一个将两个现有 Flutter 项目重新整合后的新应用：

- 保留 gym_motion_capture 中可运行的相机与 ML Kit 姿态检测链路
- 引入 flutter_smart_coach 中更适合扩展的状态管理思路
- 将原本偏静态的首页改造成实时训练仪表盘

## 当前能力

- 实时相机采集与人体关键点检测
- 体操动作规则识别：起始举臂、展臂定姿、屈膝蓄力、弓步稳定
- 实时指标面板：姿态评分、稳定性、对称性、FPS
- 教练提示与动作记录列表
- 首页与相机页通过 Riverpod 同步共享训练状态

## 目录重点

```text
lib/
  constants/                      颜色与视觉常量
  models/gymnastics_analysis.dart 识别结果模型
  providers/training_session_provider.dart 训练状态管理
  screens/home_screen.dart        多标签训练首页
  screens/camera_screen.dart      实时识别页
  services/camera_service.dart    摄像头服务
  services/pose_detection_service.dart     姿态检测服务
  services/gymnastics_action_analyzer.dart 动作规则分析器
  widgets/                        首页与训练面板组件
```

## 快速开始

```bash
cd gym_motion_capture
flutter pub get
flutter run
```

推荐优先在 Android 真机或模拟器上运行。当前识别链路基于 ML Kit Pose Detection，移动端支持最好。

## 已完成的重构点

- 主入口接入 Riverpod ProviderScope
- 首页由静态文案升级为实时识别数据面板
- 新增动作分析器，对关键点进行规则识别和训练反馈生成
- 相机页检测结果实时回写到全局状态
- 替换默认测试为首页烟雾测试

## 后续可继续增强

- 接入动作分段录制与历史回放
- 引入更细的体操动作模板和评分曲线
- 支持训练报告导出与多用户档案
