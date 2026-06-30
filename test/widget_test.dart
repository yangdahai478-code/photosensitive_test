import 'package:flutter_test/flutter_test.dart';

import 'package:photosensitive_test/main.dart';

void main() {
  testWidgets('Test page loads', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    expect(find.text('光敏测试'), findsOneWidget);
    expect(find.text('开始测试'), findsOneWidget);
    expect(find.text('导出excel表格'), findsOneWidget);
  });
}
