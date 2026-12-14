/// The user's daily rhythm (wake-up and bedtime), learned from phone use
/// without keeping a sleep diary.
///
/// - **Usual times**: they start at 7:00 and 23:00 and, after each night,
///   move toward what was observed by a fraction of the difference
///   ([learnRate], faster for the first nights), counting at most [maxStep]
///   of it: a night out moves bedtime by a few minutes, a new habit is
///   picked up in about a week. Workdays and holidays (weekends, public
///   holidays) are learned apart, by the day the user wakes up on: Friday
///   night belongs to Saturday.
/// - **The night**: from the last use of the phone in the evening to the
///   first in the morning, at least [minNight], one per morning. A short
///   look at the phone in the middle of the night (less than [shortBurst],
///   then back to sleep) doesn't split it. If the phone was put away early
///   (before 20:00), only the wake-up is learned.
/// - **Today**: the Wake-up slot starts at today's real wake-up and lasts 2
///   hours, or ends earlier when the user leaves the place where they woke
///   up.
///
/// Only the current state is kept: the usual times, the last activity, the
/// night being observed and today's wake-up.
library;

import 'dart:math' as math;

import 'time_context.dart';

/// A pause in phone use this long ends a burst of activity.
const Duration quietGap = Duration(hours: 1);

/// The shortest and longest night.
const Duration minNight = Duration(hours: 4);
const Duration maxNight = Duration(hours: 14);

/// A burst of use shorter than this, in the middle of the night, is a look
/// at the phone: the night goes on. Longer, the user is up.
const Duration shortBurst = Duration(minutes: 20);

/// Share of the difference between the observed night and the usual times
/// that is learned each night (more for the first nights, see [_rate]).
const double learnRate = 0.2;

/// The difference counts at most this much, in minutes.
const double maxStep = 90;

/// Plausible observations: wake-up from 4:00 to 12:00, bedtime from 20:00
/// to 4:00 (minutes from the midnight before the night).
const int _wakeFrom = 4 * 60, _wakeTo = 12 * 60;
const int _sleepFrom = 20 * 60, _sleepTo = 28 * 60;

/// Range of the usual times.
const double _usualWakeMin = 4 * 60, _usualWakeMax = 11 * 60;
const double _usualSleepMin = 21 * 60, _usualSleepMax = 27 * 60;

/// Usual wake-up and bedtime for one kind of day, in minutes. Bedtime is
/// counted from the midnight before the night (0:30 is 24 * 60 + 30).
class UsualTimes {
  UsualTimes({this.wake = 7 * 60, this.sleep = 23 * 60, this.nights = 0});

  factory UsualTimes.fromJson(Map<String, dynamic> j) => UsualTimes(
    wake: (j['wake'] as num).toDouble(),
    sleep: (j['sleep'] as num).toDouble(),
    nights: j['nights'] as int,
  );

  double wake;
  double sleep;

  /// Nights learned so far.
  int nights;

  Map<String, dynamic> toJson() => {
    'wake': wake,
    'sleep': sleep,
    'nights': nights,
  };
}

int _minuteOfDay(DateTime t) => t.hour * 60 + t.minute;

/// Minutes from the midnight before the night: after midnight (before
/// noon) the count goes on past 24 hours.
int _eveningMinute(DateTime t) =>
    t.hour < 12 ? _minuteOfDay(t) + 24 * 60 : _minuteOfDay(t);

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

class Rhythm {
  Rhythm({Map<DayType, UsualTimes>? usual})
    : usual = usual ?? {for (final d in DayType.values) d: UsualTimes()};

  factory Rhythm.fromJson(Map<String, dynamic> j) {
    DateTime? time(String key) => j[key] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(j[key] as int);
    final usual = (j['usual'] as Map?)?.cast<String, dynamic>() ?? const {};
    return Rhythm(
        usual: {
          for (final d in DayType.values)
            d: usual[d.name] == null
                ? UsualTimes()
                : UsualTimes.fromJson(
                    (usual[d.name] as Map).cast<String, dynamic>(),
                  ),
        },
      )
      ..lastActive = time('last')
      ..burstStart = time('burst')
      ..quietFrom = time('quiet')
      ..pendingSleep = time('pendingSleep')
      ..pendingWake = time('pendingWake')
      ..wokeAt = time('woke')
      ..leftAt = time('left')
      ..wakePlace = j['wakePlace'] as int?
      ..lastPlace = j['place'] as int?;
  }

  final Map<DayType, UsualTimes> usual;

  /// Last moment the user was seen using the phone, and the start of that
  /// burst of use.
  DateTime? lastActive;
  DateTime? burstStart;

  /// Start of the current pause in phone use: the night, if it lasts.
  DateTime? quietFrom;

  /// The night just observed, before it is learned: if the morning use is
  /// only a look at the phone, the user goes back to sleep and it changes.
  DateTime? pendingSleep;
  DateTime? pendingWake;

  /// Today's real wake-up, and when the user left the place where they woke
  /// up ([wakePlace]).
  DateTime? wokeAt;
  DateTime? leftAt;
  int? wakePlace;

  /// Last place known (a place id from places.dart).
  int? lastPlace;

  int get nights => usual.values.fold(0, (n, u) => n + u.nights);

  Map<String, dynamic> toJson() {
    int? ms(DateTime? t) => t?.millisecondsSinceEpoch;
    return {
      'usual': {for (final e in usual.entries) e.key.name: e.value.toJson()},
      'last': ms(lastActive),
      'burst': ms(burstStart),
      'quiet': ms(quietFrom),
      'pendingSleep': ms(pendingSleep),
      'pendingWake': ms(pendingWake),
      'woke': ms(wokeAt),
      'left': ms(leftAt),
      'wakePlace': wakePlace,
      'place': lastPlace,
    };
  }

  /// Usual times for the moment [t]: the wake-up of its day; the bedtime of
  /// the coming night after noon, of the night just ended before noon.
  DailyRhythm usualAt(DateTime t) {
    final day = DateTime(t.year, t.month, t.day);
    final wakeDay = dayTypeFor(day);
    final nightDay = t.hour >= 12
        ? dayTypeFor(DateTime(t.year, t.month, t.day + 1))
        : wakeDay;
    return DailyRhythm(
      wakeMinute: usual[wakeDay]!.wake.round(),
      sleepMinute: usual[nightDay]!.sleep.round(),
    );
  }

  /// The rhythm at [t]: the usual times ([usual], learned or set by hand)
  /// with today's real wake-up, and the Wake-up slot ending when the user
  /// left the place where they woke up.
  DailyRhythm todayAt(DateTime t, DailyRhythm usual) {
    final woke = wokeAt;
    if (woke == null || !_sameDay(woke, t) || woke.isAfter(t)) return usual;
    var length = usual.wakeUpLength;
    final left = leftAt;
    if (left != null && _sameDay(left, t) && !left.isBefore(woke)) {
      length = math.min(length, left.difference(woke).inMinutes);
    }
    return DailyRhythm(
      wakeMinute: _minuteOfDay(woke),
      sleepMinute: usual.sleepMinute,
      wakeUpLength: length,
    );
  }

  /// The user used the phone at [t], at place [place] if known. Returns
  /// whether a night was learned.
  bool seen(DateTime t, {int? place}) {
    final last = lastActive;
    if (last == null) {
      lastActive = burstStart = t;
      return moved(t, place);
    }
    if (t.isBefore(last)) {
      _seenEarlier(t);
      return false;
    }
    final before = nights;
    if (t.difference(last) >= quietGap) {
      final start = burstStart ?? last;
      // A short look at the phone in the middle of the night: the night
      // goes on from where it started.
      final glance =
          quietFrom != null &&
          last.difference(start) < shortBurst &&
          _inTheNight(start);
      if (glance) {
        pendingSleep = pendingWake = null;
      } else {
        _learn();
        quietFrom = last;
      }
      burstStart = t;
      final from = quietFrom!;
      // One night per morning: a later pause is a nap.
      final wokeToday = wokeAt != null && _sameDay(wokeAt!, t);
      if (!wokeToday && _isNight(from, t)) {
        pendingSleep = from;
        pendingWake = t;
        // Around the usual time the user is up; earlier, wait and see.
        if (!_inTheNight(t)) _learn();
      }
    } else if (pendingWake != null &&
        t.difference(burstStart ?? t) >= shortBurst) {
      // Up for a while: not just a look at the phone.
      _learn();
    }
    lastActive = t;
    // After the night: the first use may already be somewhere else.
    final movedNow = moved(t, place);
    return movedNow || nights != before;
  }

  /// The place is now [place] (a place id, null if unknown). Leaving the
  /// place where the user woke up ends the Wake-up slot and means the user
  /// is up. Returns whether a night was learned.
  bool moved(DateTime t, int? place) {
    if (place == null) return false;
    final from = lastPlace;
    final before = nights;
    // Changing place means being up (the night's place becomes the place
    // where the user woke up).
    if (from != null && from != place) _learn();
    lastPlace = place;
    final woke = wokeAt;
    if (woke != null && _sameDay(woke, t)) {
      final at = wakePlace;
      if (at == null) {
        wakePlace = place;
      } else if (at != place) {
        leftAt ??= t;
      }
    }
    return nights != before;
  }

  /// Activity reported late (Android's usage history) can only move the
  /// wake-up of the night being observed earlier.
  void _seenEarlier(DateTime t) {
    final sleep = pendingSleep, wake = pendingWake;
    if (sleep == null || wake == null) return;
    if (t.isBefore(wake) && t.difference(sleep) >= minNight) {
      pendingWake = t;
      if (burstStart == wake) burstStart = t;
    }
  }

  /// A night is a pause 4 to 14 hours long that ends in the morning.
  bool _isNight(DateTime from, DateTime to) {
    final d = to.difference(from);
    if (d < minNight || d > maxNight) return false;
    final wake = _minuteOfDay(to);
    return wake >= _wakeFrom && wake <= _wakeTo;
  }

  /// The pause started at a plausible bedtime. If not (the phone was put
  /// away after dinner), only the wake-up is learned.
  static bool _plausibleBedtime(DateTime t) {
    final m = _eveningMinute(t);
    return m >= _sleepFrom && m <= _sleepTo;
  }

  /// [t] falls well inside the usual night: more than an hour after the
  /// usual bedtime and more than an hour before the usual wake-up.
  bool _inTheNight(DateTime t) {
    final u = usualAt(t);
    final sleep = u.sleepMinute < 12 * 60
        ? u.sleepMinute + 24 * 60
        : u.sleepMinute;
    final m = _eveningMinute(t);
    return m > sleep + 60 && m < u.wakeMinute + 24 * 60 - 60;
  }

  /// Learns the night being observed, if any, and makes it today's wake-up.
  void _learn() {
    final sleep = pendingSleep, wake = pendingWake;
    if (sleep == null || wake == null) return;
    pendingSleep = pendingWake = null;
    final u = usual[dayTypeFor(wake)]!;
    final rate = _rate(u.nights);
    u.wake = _step(
      u.wake,
      _minuteOfDay(wake),
      rate,
    ).clamp(_usualWakeMin, _usualWakeMax);
    if (_plausibleBedtime(sleep)) {
      u.sleep = _step(
        u.sleep,
        _eveningMinute(sleep),
        rate,
      ).clamp(_usualSleepMin, _usualSleepMax);
    }
    u.nights += 1;
    wokeAt = wake;
    leftAt = null;
    wakePlace = lastPlace;
    // The pause is over: the same night can't be learned twice.
    quietFrom = null;
  }

  /// 1/2, 1/3, 1/4, then [learnRate]: the first nights count more, so the
  /// defaults are left behind quickly.
  static double _rate(int nights) => math.max(learnRate, 1 / (nights + 2));

  static double _step(double usual, int observed, double rate) =>
      usual + rate * (observed - usual).clamp(-maxStep, maxStep);
}
