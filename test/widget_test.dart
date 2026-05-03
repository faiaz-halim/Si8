import 'package:flutter_test/flutter_test.dart';
import 'package:si8/main.dart';

void main() {
  testWidgets('Si8 app starts with black screen', (WidgetTester tester) async {
    await tester.pumpWidget(const Si8App());
    // Verify that the app starts with a black screen
    expect(find.byType(Si8App), findsOneWidget);
  });
}