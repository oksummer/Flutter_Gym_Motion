import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gym_motion_capture/main.dart';

void main() {
  testWidgets('renders gymnastics recognition dashboard', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: GymMotionCaptureApp()));

    expect(find.text('体操动作识别'), findsWidgets);
    expect(find.text('启动识别'), findsOneWidget);
    expect(find.text('实时训练指标'), findsOneWidget);
  });
}
