# Flutter 应用开发指南

## 项目生成信息

此 Flutter 应用是基于 Pencil 设计文件生成的体操运动传捉应用。

### 生成日期
2026年3月4日

### 设计来源
- Pencil 文件: `pencil-new.pen`
- 设计名称: Gym Motion Capture Mobile

## 项目配置详情

### 依赖包管理

当前应用已配置的基础依赖（在 `pubspec.yaml` 中）:

```yaml
dependencies:
  flutter:
    sdk: flutter
  cupertino_icons: ^1.0.2
```

### 推荐添加的包

根据功能需求，可以添加以下包：

#### 相机和图像处理
```yaml
camera: ^0.10.0
image_picker: ^1.0.0
image: ^4.2.0
```

#### 视频处理
```yaml
video_player: ^2.8.0
flutter_ffmpeg: ^0.4.1
```

#### 网络请求
```yaml
http: ^1.1.0
dio: ^5.3.0
```

#### 状态管理
```yaml
provider: ^6.0.0
riverpod: ^2.4.0
getx: ^4.6.0
```

#### AI/ML 集成
```yaml
tflite_flutter: ^0.10.0
google_mlkit_pose_detection: ^0.5.0
mediapipe_hands: ^0.1.0
```

#### 数据库
```yaml
sqflite: ^2.3.0
hive: ^2.2.0
firebase_database: ^10.3.0
```

### 添加依赖步骤

1. 打开 `pubspec.yaml`
2. 在 `dependencies:` 下添加所需的包
3. 运行 `flutter pub get`

示例：
```bash
flutter pub add camera
flutter pub add video_player
flutter pub add provider
```

## 项目文件说明

### 核心文件

| 文件 | 说明 |
|------|------|
| `lib/main.dart` | 应用入口点和主题配置 |
| `lib/screens/home_screen.dart` | 主屏幕实现 |
| `lib/constants/app_colors.dart` | 颜色常量定义 |
| `lib/widgets/` | UI 组件库 |

### Widget 组件

| Widget | 功能 |
|--------|------|
| `BottomNavBar` | 底部导航栏 |
| `VideoFeedSection` | 视频源显示区 |
| `StatsSection` | 统计数据展示 |
| `MotionListSection` | 动作识别列表 |
| `ActionButtonsSection` | 控制按钮 |

## 开发工作流

### 1. 本地开发

```bash
# 启用调试输出
flutter run -v

# 热重载（修改代码后）
r

# 热重启（修改常量后）
R

# 退出
q
```

### 2. 测试

```bash
# 运行所有测试
flutter test

# 运行特定测试文件
flutter test test/widget_test.dart

# 生成测试覆盖率
flutter test --coverage
```

### 3. 构建应用

#### 开发构建
```bash
flutter build apk --debug
```

#### 发布构建
```bash
flutter build apk --release
flutter build ios --release
```

#### Web 构建
```bash
flutter build web --web-renderer canvaskit
```

## 项目扩展建议

### 添加新屏幕

1. 在 `lib/screens/` 创建新文件，例如 `video_screen.dart`
2. 在 `BottomNavBar` 中添加新标签
3. 在 `HomeScreen` 的 `_selectedTabIndex` 中处理导航逻辑

### 集成真实功能

#### 相机集成示例
```dart
import 'package:camera/camera.dart';

// 初始化相机
final cameras = await availableCameras();
```

#### API 集成示例
```dart
import 'package:http/http.dart' as http;

final response = await http.get(
  Uri.parse('https://api.example.com/data'),
  headers: {'Authorization': 'Bearer $token'},
);
```

### 自定义主题

在 `main.dart` 中修改 `ThemeData`:

```dart
theme: ThemeData(
  primaryColor: Colors.blue,
  useMaterial3: true,
  // 其他主题配置...
),
```

## 调试技巧

### 1. 启用调试模式
```bash
flutter run -v  # 冗长输出
```

### 2. 查看布局边框
在 `main.dart` 中添加：
```dart
debugPaintSizeEnabled = true;
```

### 3. 性能分析
```bash
flutter run --profile
flutter run --trace-startup
```

### 4. 内存泄漏检测
```bash
flutter run --profile --trace-memory
```

## 常见问题解决

### 构建失败
```bash
# 清理并重建
flutter clean
flutter pub get
flutter run
```

### gradle 缓存问题
```bash
cd android
./gradlew clean
cd ..
flutter run
```

### pub 包冲突
```bash
flutter pub upgrade
flutter clean
flutter pub get
```

## 性能优化建议

1. **图像优化**: 使用合适的图片格式和尺寸
2. **列表优化**: 使用 `ListView.builder` 而不是 `Column`
3. **状态管理**: 考虑使用 Provider 或 Riverpod
4. **代码分割**: 使用延迟加载模块
5. **监控**: 使用 DevTools 监控性能

## 部署指南

### Google Play Store
1. 创建 Android 签名密钥
2. 配置 `build.gradle`
3. 运行 `flutter build appbundle`

### Apple App Store
1. 创建 App ID 和证书
2. 配置 Xcode 签名
3. 运行 `flutter build ios`

## 资源链接

- [Flutter 官方文档](https://docs.flutter.dev/)
- [Flutter Pub.dev](https://pub.dev/)
- [Material Design 指南](https://material.io/design/)
- [Dart 官方文档](https://dart.dev/)

## 支持和反馈

遇到问题？参考以下资源：
- Flutter GitHub Issues: https://github.com/flutter/flutter/issues
- Stack Overflow: https://stackoverflow.com/questions/tagged/flutter
- Flutter 中文社区: https://flutter.cn/

---

**最后更新**: 2026年3月4日
