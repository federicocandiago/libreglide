import 'package:flutter_test/flutter_test.dart';
import 'package:libreglide/core/rhythm.dart';
import 'package:libreglide/core/time_context.dart';

void main() {
  // November 2026: the 5th is a Thursday, the 7th a Saturday.
  DateTime d(int day, int h, [int m = 0]) => DateTime(2026, 11, day, h, m);
  int hm(int h, [int m = 0]) => h * 60 + m;

  UsualTimes workday(Rhythm r) => r.usual[DayType.workday]!;
  UsualTimes holiday(Rhythm r) => r.usual[DayType.holiday]!;

  /// A rhythm that has already learned many nights at 7:00 and 23:00.
  Rhythm settled() => Rhythm(
    usual: {for (final t in DayType.values) t: UsualTimes(nights: 10)},
  );

  Slot slotAt(Rhythm r, DateTime t) =>
      slotFor(t, rhythm: r.todayAt(t, r.usualAt(t)));

  test('a night moves the usual times toward what was seen', () {
    final r = Rhythm()
      ..seen(d(5, 21))
      ..seen(d(5, 22, 30));
    expect(r.seen(d(6, 6, 30)), isTrue);
    // First night: half of the difference.
    expect(workday(r).nights, 1);
    expect(workday(r).wake, hm(6, 45));
    expect(workday(r).sleep, hm(22, 45));
    expect(holiday(r).nights, 0);
    expect(r.wokeAt, d(6, 6, 30));
  });

  test('a night out moves bedtime only a little', () {
    final r = settled()..seen(d(5, 22));
    // Out until 3:00, using the phone all along.
    for (final t in [d(6, 1), d(6, 1, 40), d(6, 2, 20), d(6, 3)]) {
      r.seen(t);
    }
    r.seen(d(6, 7));
    // 4 hours late, but the difference counts at most 90 minutes, 20% of it.
    expect(workday(r).sleep, hm(23, 18));
    expect(workday(r).wake, hm(7));
  });

  test('a short look at the phone in the night does not split it', () {
    final r = Rhythm()
      ..seen(d(5, 23, 30))
      ..seen(d(6, 3))
      ..seen(d(6, 3, 5))
      ..seen(d(6, 6, 40));
    expect(workday(r).nights, 1);
    expect(workday(r).sleep, hm(23, 15));
    expect(workday(r).wake, hm(6, 50));
  });

  test('a look at the phone before dawn, then back to sleep', () {
    final r = Rhythm()
      ..seen(d(5, 22, 40))
      ..seen(d(6, 5));
    // Well before the usual wake-up: wait and see; it's still night.
    expect(workday(r).nights, 0);
    expect(slotAt(r, d(6, 5, 2)), Slot.night);
    r
      ..seen(d(6, 5, 3))
      ..seen(d(6, 7, 10));
    expect(workday(r).nights, 1);
    expect(r.wokeAt, d(6, 7, 10));
  });

  test('up early for real: learned after 20 minutes of use', () {
    final r = Rhythm()
      ..seen(d(5, 22, 40))
      ..seen(d(6, 5))
      ..seen(d(6, 5, 10));
    expect(workday(r).nights, 0);
    r.seen(d(6, 5, 25));
    expect(workday(r).nights, 1);
    expect(r.wokeAt, d(6, 5));
    // 2 hours early: counts 90 minutes, half of it.
    expect(workday(r).wake, hm(6, 15));
    expect(slotAt(r, d(6, 5, 30)), Slot.wakeUp);
  });

  test('earlier activity reported late moves the wake-up earlier', () {
    final r = Rhythm()
      ..seen(d(5, 22, 40))
      ..seen(d(6, 5, 30))
      // From Android's usage history, after the launcher saw 5:30.
      ..seen(d(6, 5, 20))
      ..seen(d(6, 5, 45));
    expect(workday(r).nights, 1);
    expect(r.wokeAt, d(6, 5, 20));
  });

  test('phone put away after dinner: only the wake-up is learned', () {
    final r = Rhythm()
      ..seen(d(5, 18))
      ..seen(d(5, 18, 30))
      ..seen(d(6, 6, 30));
    expect(workday(r).nights, 1);
    expect(workday(r).wake, hm(6, 45));
    expect(workday(r).sleep, hm(23));
    expect(r.wokeAt, d(6, 6, 30));
  });

  test('one night per morning: going back to bed is a nap', () {
    final r = Rhythm()
      ..seen(d(5, 23))
      ..seen(d(6, 5))
      ..seen(d(6, 5, 30));
    expect(workday(r).nights, 1);
    r.seen(d(6, 9, 45));
    expect(workday(r).nights, 1);
    expect(r.wokeAt, d(6, 5));
  });

  test('a nap is not a night', () {
    final r = Rhythm()
      ..seen(d(5, 14))
      ..seen(d(5, 18, 30));
    expect(r.nights, 0);
  });

  test('Friday night is learned as a holiday night', () {
    final r = Rhythm()
      ..seen(d(6, 23, 50))
      ..seen(d(7, 9, 20));
    expect(holiday(r).nights, 1);
    expect(workday(r).nights, 0);
    // Friday evening uses the bedtime before Saturday, the morning the
    // workday wake-up.
    expect(r.usualAt(d(6, 22)).sleepMinute, holiday(r).sleep.round());
    expect(r.usualAt(d(6, 22)).wakeMinute, workday(r).wake.round());
    // Sunday evening: Monday is a workday.
    expect(r.usualAt(d(8, 22)).sleepMinute, workday(r).sleep.round());
  });

  test("today's wake-up starts the Wake-up slot, for 2 hours", () {
    final r = settled()
      ..seen(d(7, 0, 30))
      ..seen(d(7, 9, 30));
    expect(slotAt(r, d(7, 9, 40)), Slot.wakeUp);
    expect(slotAt(r, d(7, 11, 29)), Slot.wakeUp);
    expect(slotAt(r, d(7, 11, 30)), Slot.morning);
    // Without today's wake-up 9:40 would be morning.
    expect(slotFor(d(7, 9, 40), rhythm: r.usualAt(d(7, 9, 40))), Slot.morning);
  });

  test('leaving the place where you woke up ends the Wake-up slot', () {
    final r = settled()
      ..seen(d(5, 23), place: 1)
      ..seen(d(6, 7), place: 1);
    expect(slotAt(r, d(6, 7, 30)), Slot.wakeUp);
    r.moved(d(6, 7, 45), 2);
    expect(slotAt(r, d(6, 7, 50)), Slot.morning);
    // Coming back doesn't start it again.
    r.moved(d(6, 8, 10), 1);
    expect(slotAt(r, d(6, 8, 15)), Slot.morning);
  });

  test('first use of the morning already somewhere else: no Wake-up', () {
    final r = settled()
      ..seen(d(5, 23), place: 1)
      ..seen(d(6, 8), place: 2);
    expect(r.wokeAt, d(6, 8));
    expect(slotAt(r, d(6, 8, 5)), Slot.morning);
  });

  test('changing place confirms an early wake-up', () {
    final r = settled()
      ..seen(d(5, 23), place: 1)
      ..seen(d(6, 5), place: 1);
    expect(r.nights, 10 + 10);
    r.moved(d(6, 5, 10), 2);
    expect(workday(r).nights, 11);
    expect(r.wokeAt, d(6, 5));
    expect(slotAt(r, d(6, 5, 15)), Slot.morning);
  });

  test('the usual times stay within sensible bounds', () {
    final r = Rhythm();
    for (var day = 1; day <= 25; day++) {
      // Up at 4:00 and to bed at 20:30, a month long.
      r
        ..seen(DateTime(2026, 10, day, 20, 30))
        ..seen(DateTime(2026, 10, day + 1, 4))
        ..seen(DateTime(2026, 10, day + 1, 4, 30));
    }
    for (final u in r.usual.values) {
      expect(u.wake, greaterThanOrEqualTo(hm(4)));
      expect(u.sleep, greaterThanOrEqualTo(hm(21)));
    }
  });

  test('the state survives a restart', () {
    final r = Rhythm()
      ..seen(d(5, 22, 40), place: 3)
      ..seen(d(6, 5))
      ..seen(d(6, 5, 2));
    final copy = Rhythm.fromJson(r.toJson());
    expect(copy.toJson(), r.toJson());
    // The night being observed goes on after the restart.
    copy
      ..seen(d(6, 5, 3))
      ..seen(d(6, 7, 10));
    expect(copy.wokeAt, d(6, 7, 10));
    expect(workday(copy).nights, 1);
  });
}
