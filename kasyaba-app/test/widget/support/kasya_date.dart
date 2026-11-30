// Choosing KasyaBa?'s date through the real calendar dialog.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'qa_harness.dart';

/// Today with no time, plus [days].
DateTime daysFromToday(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days);
}

Future<void> _press(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await qaSettle(tester);
  await tester.tap(finder);
  await qaSettle(tester);
}

/// Opens the calendar from the date field.
Future<void> openKasyaDate(WidgetTester tester) =>
    _press(tester, find.byKey(const ValueKey('kasya-date')));

/// Picks [date] by typing it into the calendar.
Future<void> pickKasyaDate(WidgetTester tester, DateTime date) async {
  await openKasyaDate(tester);
  Finder inDialog(Finder matching) =>
      find.descendant(of: find.byType(DatePickerDialog), matching: matching);
  await _press(tester, inDialog(find.byIcon(Icons.edit_outlined)));
  await tester.enterText(
    inDialog(find.byType(TextField)),
    DateFormat('MM/dd/yyyy').format(date),
  );
  await _press(tester, inDialog(find.text('OK')));
}

/// Picks today, which a payment plan has to be told like any other day.
Future<void> pickKasyaToday(WidgetTester tester) async {
  await openKasyaDate(tester);
  await _press(
    tester,
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.text('OK'),
    ),
  );
}

/// What the date field currently reads.
String kasyaDateText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('kasya-date'))).data!;
