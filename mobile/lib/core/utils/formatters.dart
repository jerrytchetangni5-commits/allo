/// `mm:ss` (ou `h:mm:ss` au-delà d'une heure).
String formatClock(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final hours = total ~/ 3600;
  final minutes = ((total % 3600) ~/ 60).toString().padLeft(2, '0');
  final seconds = (total % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

/// `mm:ss.d` avec le dixième de seconde, pour le chronomètre d'enregistrement.
String formatClockPrecise(Duration d) {
  final ms = d.inMilliseconds < 0 ? 0 : d.inMilliseconds;
  final tenths = (ms % 1000) ~/ 100;
  return '${formatClock(Duration(milliseconds: ms))}.$tenths';
}

/// Durée dite à voix haute pour les lecteurs d'écran : « 2 minutes 14 secondes ».
String spokenDuration(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final minutes = total ~/ 60;
  final seconds = total % 60;
  final parts = <String>[];
  if (minutes > 0) parts.add('$minutes minute${minutes > 1 ? 's' : ''}');
  parts.add('$seconds seconde${seconds > 1 ? 's' : ''}');
  return parts.join(' ');
}
