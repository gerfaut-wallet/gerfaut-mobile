// What the Android side does with an intent and with a notice, read from
// its sources: neither class exists outside a phone, so no unit test can
// hold one. Comments are dropped first: a rule written only in a comment
// is not one.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _sources = 'android/app/src/main/kotlin/com/gerfautwallet/gerfaut';

/// The code of [file] from [start] up to [end], without its comments.
String _code(String file, String start, String end) {
  final source = File('$_sources/$file')
      .readAsStringSync()
      .replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
  final from = source.indexOf(start);
  expect(from, isNonNegative, reason: '$file has "$start"');
  final to = source.indexOf(end, from);
  expect(to, isNonNegative, reason: '$file has "$end" after "$start"');
  return source.substring(from, to);
}

void main() {
  group('the intent that starts the activity', () {
    late final drop = _code(
      'MainActivity.kt',
      'private fun dropExtras(',
      'private fun parcelledSize(',
    );

    // In every build: what comes after the debuggable check is for a
    // release build alone.
    test('loses all but its action, flags, component and extras', () {
      final everyBuild = drop.substring(0, drop.indexOf('FLAG_DEBUGGABLE'));
      for (final line in [
        'intent.clipData = null',
        'intent.selector = null',
        'intent.setDataAndType(null, null)',
        'intent.categories?.toList()?.forEach { intent.removeCategory(it) }',
        'intent.identifier = null',
      ]) {
        expect(everyBuild, contains(line));
      }
    });

    test('a tap too heavy to read is logged in fixed words', () {
      final logged = RegExp(r'tooHeavy = \{ Log\.w\(LOG_TAG, "([^"]*)"\) \}')
          .firstMatch(drop);
      expect(logged, isNotNull);
      expect(logged![1], isNot(contains(r'$')));
      expect('Log.'.allMatches(drop), hasLength(1));
    });
  });

  // The visibility the transaction notices are posted with.
  test('the notice that Live stopped is private on the lock screen', () {
    expect(
      File('lib/src/notifications.dart').readAsStringSync(),
      contains('visibility: NotificationVisibility.private'),
    );
    expect(
      _code('LiveService.kt', 'fun tellStopped(', 'fun cancelStopped('),
      contains('.setVisibility(NotificationCompat.VISIBILITY_PRIVATE)'),
    );
  });
}
