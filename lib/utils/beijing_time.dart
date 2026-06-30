import 'package:intl/intl.dart';

DateTime toBeijingTime(DateTime time) {
  return time.toUtc().add(const Duration(hours: 8));
}

String formatBeijingTime(DateTime time) {
  return DateFormat('yyyy-MM-dd HH:mm:ss.SSS').format(toBeijingTime(time));
}
