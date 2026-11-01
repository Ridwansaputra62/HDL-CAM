import 'package:flutter_test/flutter_test.dart';
import 'package:hdl_cam/main.dart';

void main() {
  testWidgets('HDL-CAM App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const HdlCameraApp());
    expect(find.byType(HdlCameraApp), findsOneWidget);
  });
}
