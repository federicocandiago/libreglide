/// The user's daily rhythm: learns wake-up and bedtime from phone use (see
/// core/rhythm.dart) and gives the rhythm of the moment, or uses the times
/// set by hand. Its state is a handful of values in the database, excluded
/// from backup like the places.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/rhythm.dart';
import '../core/time_context.dart';
import '../data/launch_store.dart';
import '../data/settings.dart';
import '../platform/launcher_bridge.dart';

class RhythmController extends ChangeNotifier {
  RhythmController(
    this._bridge,
    this._store,
    this._settings, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LauncherBridge _bridge;
  final LaunchStore _store;
  final SettingsController _settings;
  final DateTime Function() _clock;

  static const _key = 'rhythm';

  Rhythm rhythm = Rhythm();
  Future<void>? _importing;

  Future<void> load() async {
    final raw = await _store.readKv(_key);
    if (raw == null) return;
    try {
      rhythm = Rhythm.fromJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
    } catch (e) {
      debugPrint('libreglide: rhythm unreadable, starting over: $e');
    }
  }

  Future<void> _save() => _store.writeKv(_key, jsonEncode(rhythm.toJson()));

  /// The user is using the phone now, at place [place] if known.
  void seen({int? place}) => _changed(rhythm.seen(_clock(), place: place));

  /// The current place changed.
  void moved(int? place) => _changed(rhythm.moved(_clock(), place));

  void _changed(bool learned) {
    unawaited(_save());
    if (learned) notifyListeners();
  }

  /// Phone use from Android's usage history (unlocks, apps in use) since
  /// the last activity seen: it also covers the times the user doesn't go
  /// through libreGLIDE. The first time it goes back two weeks, so the
  /// rhythm is learned right away. Only with "Learn from usage". A call
  /// made while an import is running waits for that one: activity must be
  /// seen in order.
  Future<void> importUsage() =>
      _importing ??= _import().whenComplete(() => _importing = null);

  Future<void> _import() async {
    if (!_settings.learnFromUsage) return;
    try {
      if (!await _bridge.hasUsageAccess()) return;
      final now = _clock();
      final since = rhythm.lastActive ?? now.subtract(const Duration(days: 14));
      final times = await _bridge.usagePresence(since);
      var learned = false;
      for (final t in times) {
        if (t.isAfter(now)) break;
        if (rhythm.seen(t)) learned = true;
      }
      if (times.isNotEmpty) await _save();
      if (learned) notifyListeners();
    } catch (e) {
      debugPrint('libreglide: usage history unavailable for the rhythm: $e');
    }
  }

  /// Usual times at [t]: set by hand, or learned.
  DailyRhythm usualAt(DateTime t) => _settings.rhythmManual
      ? DailyRhythm(
          wakeMinute: _settings.rhythmWake,
          sleepMinute: _settings.rhythmSleep,
        )
      : rhythm.usualAt(t);

  /// The rhythm at [t], with today's real wake-up.
  DailyRhythm at(DateTime t) => rhythm.todayAt(t, usualAt(t));

  /// Starts learning again from the default times.
  Future<void> reset() async {
    rhythm = Rhythm();
    await _store.deleteKv(_key);
    notifyListeners();
  }
}
