import 'package:flutter_test/flutter_test.dart';
import 'package:abasto/main.dart';
import 'package:abasto/services/storage_service.dart';
import 'package:hive_flutter/hive_flutter.dart';

void main() {
  testWidgets('AbastoApp smoke test', (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Hive.initFlutter();
    await StorageService.init();

    await tester.pumpWidget(const AbastoApp());
    await tester.pump();
    expect(find.text('Gestión Social Libre'), findsOneWidget);
  });
}
