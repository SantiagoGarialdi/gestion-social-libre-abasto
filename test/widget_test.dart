import 'package:flutter_test/flutter_test.dart';
import 'package:abasto/main.dart';

void main() {
  testWidgets('AbastoApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const AbastoApp());
    expect(find.text('Gestión Social Libre'), findsOneWidget);
  });
}
