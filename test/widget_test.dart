// Basic smoke test: the app boots and shows the home screen's title and
// quick-add buttons without crashing. Uses the FFI sqflite backend since
// this runs on the host, not a real Android/iOS device.

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:vitalink/main.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('VitaLink app boots and shows the home screen', (tester) async {
    await tester.pumpWidget(const VitaLinkApp());
    await tester.pump();

    expect(find.text('VitaLink'), findsOneWidget);
    expect(find.text('Meal'), findsOneWidget);
    expect(find.text('Insulin'), findsOneWidget);
    expect(find.text('Exercise'), findsOneWidget);
    expect(find.text('Symptom'), findsOneWidget);
  });
}
