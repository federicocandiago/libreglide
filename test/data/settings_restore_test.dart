import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:libreglide/data/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final widget = jsonEncode([
    {'id': 7, 'label': 'Clock', 'package': 'clock', 'height': 120.0},
  ]);

  test('settings from another phone: widgets go, new apps wait', () async {
    // Detox on, "new" counted from a moment on the old phone.
    SharedPreferences.setMockInitialValues({
      'detoxEnabled': true,
      'detoxNewSince': 1_700_000_000_000,
      'widgets': widget,
      'homeWidgets': widget,
    });
    final settings = await SettingsController.load();
    expect(settings.widgets, hasLength(1));

    const graceUntil = 1_800_000_000_000;
    settings.restoredFromAnotherPhone(graceUntil);
    expect(settings.detoxNewSince, graceUntil);
    expect(settings.widgets, isEmpty);
    expect(settings.homeWidgets, isEmpty);

    // Saved: the next start sees the same.
    final again = await SettingsController.load();
    expect(again.detoxNewSince, graceUntil);
    expect(again.widgets, isEmpty);
  });

  test('a later starting point for new apps is kept', () async {
    SharedPreferences.setMockInitialValues({
      'detoxNewSince': 1_900_000_000_000,
    });
    final settings = await SettingsController.load();
    settings.restoredFromAnotherPhone(1_800_000_000_000);
    expect(settings.detoxNewSince, 1_900_000_000_000);
  });
}
