const _months = <String>[
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

const _weekdays = <String>[
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

final RegExp _yearFirstFileDate = RegExp(
  r'(?:^|\D)((?:19|20)\d{2})[-_. ]?([01]\d)[-_. ]?([0-3]\d)(?:[-_. T]+([0-2]\d)[-_.:]?([0-5]\d)(?:[-_.:]?([0-5]\d))?)?(?:\D|$)',
);
final RegExp _dayFirstFileDate = RegExp(
  r'(?:^|\D)([0-3]\d)[-_. ]([01]\d)[-_. ]((?:19|20)\d{2})(?:\D|$)',
);

DateTime galleryBestDate(
  DateTime storedDate, {
  String? fileName,
  bool hasTakenMetadata = true,
}) {
  if (hasTakenMetadata || fileName == null || fileName.isEmpty) {
    return storedDate;
  }

  final yearFirst = _yearFirstFileDate.firstMatch(fileName);
  if (yearFirst != null) {
    return _validatedFileDate(
          year: int.parse(yearFirst.group(1)!),
          month: int.parse(yearFirst.group(2)!),
          day: int.parse(yearFirst.group(3)!),
          hour: int.tryParse(yearFirst.group(4) ?? '') ?? storedDate.hour,
          minute: int.tryParse(yearFirst.group(5) ?? '') ?? storedDate.minute,
          second: int.tryParse(yearFirst.group(6) ?? '') ?? storedDate.second,
        ) ??
        storedDate;
  }

  final dayFirst = _dayFirstFileDate.firstMatch(fileName);
  if (dayFirst != null) {
    return _validatedFileDate(
          year: int.parse(dayFirst.group(3)!),
          month: int.parse(dayFirst.group(2)!),
          day: int.parse(dayFirst.group(1)!),
          hour: storedDate.hour,
          minute: storedDate.minute,
          second: storedDate.second,
        ) ??
        storedDate;
  }
  return storedDate;
}

bool galleryLooksImported(String? relativePath) {
  final path = (relativePath ?? '').toLowerCase().replaceAll('\\', '/');
  return path.contains('download') ||
      path.contains('whatsapp') ||
      path.contains('telegram') ||
      path.contains('bluetooth') ||
      path.contains('instagram') ||
      path.contains('messenger') ||
      path.contains('snapchat') ||
      path.contains('discord') ||
      path.contains('signal') ||
      path.contains('shareit') ||
      path.contains('nearby') ||
      path.contains('received') ||
      path.contains('screenshots') ||
      path.contains('pictures/');
}

DateTime galleryEffectiveDate(
  DateTime storedDate, {
  String? fileName,
  String? relativePath,
  int? reliableTakenMilliseconds,
  int? manualOverrideMilliseconds,
  bool legacyManualOverride = false,
}) {
  if (manualOverrideMilliseconds != null && manualOverrideMilliseconds > 0) {
    return DateTime.fromMillisecondsSinceEpoch(manualOverrideMilliseconds);
  }
  if (legacyManualOverride) return storedDate;
  if (reliableTakenMilliseconds != null && reliableTakenMilliseconds > 0) {
    return DateTime.fromMillisecondsSinceEpoch(reliableTakenMilliseconds);
  }
  return galleryBestDate(
    storedDate,
    fileName: fileName,
    hasTakenMetadata: !galleryLooksImported(relativePath),
  );
}

DateTime? _validatedFileDate({
  required int year,
  required int month,
  required int day,
  required int hour,
  required int minute,
  required int second,
}) {
  if (year < 1970 || year > DateTime.now().year + 1) return null;
  final value = DateTime(year, month, day, hour, minute, second);
  if (value.year != year || value.month != month || value.day != day) {
    return null;
  }
  return value;
}

DateTime galleryDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String galleryDayLabel(DateTime value, {DateTime? now}) {
  final day = galleryDay(value);
  final today = galleryDay(now ?? DateTime.now());
  final distance = today.difference(day).inDays;
  if (distance == 0) return "Aujourd’hui";
  if (distance == 1) return 'Hier';

  final weekday = _weekdays[day.weekday - 1];
  final month = _months[day.month - 1];
  final year = day.year == today.year ? '' : ' ${day.year}';
  return '${_capitalized(weekday)} ${day.day} $month$year';
}

String galleryLongDate(DateTime value) {
  final weekday = _weekdays[value.weekday - 1];
  final month = _months[value.month - 1];
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '${_capitalized(weekday)} ${value.day} $month ${value.year} · $hour:$minute';
}

String galleryShortDate(DateTime value) =>
    '${value.day} ${_months[value.month - 1]} ${value.year}';

String galleryCountLabel(int count) => count == 1 ? '1 photo' : '$count photos';

String gallerySectionCountLabel(int count) =>
    count == 1 ? '1 souvenir' : '$count souvenirs';

String friendlyAlbumName(String value) {
  final normalized = value.trim().toLowerCase();
  if (normalized == 'camera' || normalized == 'dcim') return 'Appareil photo';
  if (normalized.contains('screenshot') || normalized.contains('capture')) {
    return 'Captures d’écran';
  }
  if (normalized == 'download' || normalized == 'downloads') {
    return 'Téléchargements';
  }
  if (normalized == 'pictures') return 'Images';
  if (normalized.contains('whatsapp')) return 'WhatsApp';
  if (normalized.contains('instagram')) return 'Instagram';
  if (normalized.contains('telegram')) return 'Telegram';
  return value;
}

String _capitalized(String value) =>
    '${value.substring(0, 1).toUpperCase()}${value.substring(1)}';
