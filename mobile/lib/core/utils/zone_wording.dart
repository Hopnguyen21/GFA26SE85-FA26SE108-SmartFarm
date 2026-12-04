final _legacyZoneWording = RegExp('nhà màng', caseSensitive: false);

String zoneWording(String text) => text.replaceAllMapped(
  _legacyZoneWording,
  (match) => match[0]!.startsWith('n') ? 'khu vực' : 'Khu vực',
);
