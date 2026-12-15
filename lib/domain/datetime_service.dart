import 'package:intl/intl.dart';

DateTime? toDate(Object? value) => switch (value) {
  DateTime date => date,
  int millis => DateTime.fromMillisecondsSinceEpoch(millis),
  String text when text.trim().isNotEmpty => DateTime.tryParse(text.trim()),
  _ => null,
};

/// Locale-aware date/time; `null` when the value is missing or invalid (never renders "null").
String? formatDateTime(Object? value, [String locale = 'en']) {
  final date = toDate(value)?.toLocal();
  if (date == null) return null;
  try {
    return DateFormat.yMMMd(locale).add_jm().format(date);
  } catch (_) {
    return date.toIso8601String();
  }
}

String? formatDateOnly(Object? value, [String locale = 'en']) {
  final date = toDate(value)?.toLocal();
  if (date == null) return null;
  try {
    return DateFormat.yMMMd(locale).format(date);
  } catch (_) {
    return date.toIso8601String().substring(0, 10);
  }
}

/// Rounds a date forward to the next quarter hour, so a new activity never defaults to the past.
DateTime nextQuarterHour([DateTime? from]) {
  final date = from ?? DateTime.now();
  final minutes = ((date.minute + 1) / 15).ceil() * 15;
  return DateTime(
    date.year,
    date.month,
    date.day,
    date.hour,
  ).add(Duration(minutes: minutes));
}
