/// Formatage des dates en français, sans dépendance à `intl`.

const List<String> _weekdays = [
  'lun.',
  'mar.',
  'mer.',
  'jeu.',
  'ven.',
  'sam.',
  'dim.',
];

const List<String> _months = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.',
];

String _two(int n) => n.toString().padLeft(2, '0');

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// `14:05`
String formatTime(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// Étiquette d'un séparateur de jour : « Aujourd’hui », « Hier », « lun. 14 déc. ».
String formatDayLabel(DateTime day, {required DateTime now}) {
  if (isSameDay(day, now)) return 'Aujourd’hui';
  if (isSameDay(day, now.subtract(const Duration(days: 1)))) return 'Hier';
  final base = '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}';
  return day.year == now.year ? base : '$base ${day.year}';
}

/// Horodatage d'une liste : heure aujourd'hui, « Hier », jour de la semaine
/// dans la semaine écoulée, sinon la date.
String formatListStamp(DateTime at, {required DateTime now}) {
  if (isSameDay(at, now)) return formatTime(at);
  if (isSameDay(at, now.subtract(const Duration(days: 1)))) return 'Hier';
  final days = dayOnly(now).difference(dayOnly(at)).inDays;
  if (days > 0 && days < 7) return _weekdays[at.weekday - 1];
  return '${_two(at.day)}/${_two(at.month)}/${at.year}';
}

/// « Vu à l’instant », « Vu il y a 12 min », « Vu à 09:41 », « Vu hier à 18:03 ».
String formatLastSeen(DateTime at, {required DateTime now}) {
  final diff = now.difference(at);
  if (diff.inMinutes < 1) return 'Vu à l’instant';
  if (diff.inMinutes < 60) return 'Vu il y a ${diff.inMinutes} min';
  if (isSameDay(at, now)) return 'Vu à ${formatTime(at)}';
  if (isSameDay(at, now.subtract(const Duration(days: 1)))) {
    return 'Vu hier à ${formatTime(at)}';
  }
  return 'Vu le ${at.day} ${_months[at.month - 1]}';
}

/// « 14 déc. à 09:41 » pour l'historique des appels.
String formatDateTimeShort(DateTime at, {required DateTime now}) {
  final time = formatTime(at);
  if (isSameDay(at, now)) return 'Aujourd’hui à $time';
  if (isSameDay(at, now.subtract(const Duration(days: 1)))) {
    return 'Hier à $time';
  }
  return '${at.day} ${_months[at.month - 1]} à $time';
}
