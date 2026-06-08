import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gym_motion_capture/main.dart';

void main() {
  testWidgets('renders capture layout from pen design', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: GymMotionCaptureApp()));

    expect(find.text('动作模板'), findsOneWidget);
    expect(find.text('AI动作建议'), findsOneWidget);
    expect(find.text('开始'), findsOneWidget);
  });
}
