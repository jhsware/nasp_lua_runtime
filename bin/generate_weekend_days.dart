/// Generates `lib/src/weekend_days.dart`: the weekend of every zone whose
/// weekend is not Saturday and Sunday (day types, rule 2;
/// docs/design/day-types.md §3).
///
///     dart run bin/generate_weekend_days.dart <weekData.json> \
///         <zone1970.tab> <backward> <cldr-version> <tzdb-version> \
///         > lib/src/weekend_days.dart
///     dart format lib/src/weekend_days.dart
///
/// Download the three sources first, at fixed versions, and do not add them
/// to the package:
///  - CLDR supplemental week data, from the `unicode-org/cldr-json`
///    repository at the release tag `<cldr-version>`:
///    https://raw.githubusercontent.com/unicode-org/cldr-json/<cldr-version>/cldr-json/cldr-core/supplemental/weekData.json
///  - IANA tzdb `zone1970.tab` and `backward` at the release
///    `<tzdb-version>` (the GitHub mirror of the tz repository):
///    https://raw.githubusercontent.com/eggert/tz/<tzdb-version>/zone1970.tab
///    https://raw.githubusercontent.com/eggert/tz/<tzdb-version>/backward
///
/// The table of runtime 0.16.0 is generated from CLDR `49.0.0` and tzdb
/// `2026e`. 2026e is the tz data of `package:timezone` 0.11.2, the database
/// that `LocalTimeCodec` loads, so the zone names agree with it.
///
/// The join:
///  1. The weekend of a territory runs from its `weekendStart` to its
///     `weekendEnd`, inclusive, forward through the week. A territory that
///     has no value takes the value of the world (`001`), separately for the
///     start and the end. `weekendStart == weekendEnd` is a one-day weekend.
///  2. The country of a zone is the first country code of its line in
///     `zone1970.tab`.
///  3. A link name of `backward` takes the weekend of its target zone.
///     `package:timezone` stores a link as a location of its own name and
///     knows no canonical name, so the table lists the link names too.
///  4. Only the zones whose weekend is not Saturday and Sunday are printed,
///     sorted by name.
library;

import 'dart:convert';
import 'dart:io';

/// The ISO weekday (1 = Monday to 7 = Sunday) of a CLDR day name.
const Map<String, int> _isoWeekday = {
  'mon': 1,
  'tue': 2,
  'wed': 3,
  'thu': 4,
  'fri': 5,
  'sat': 6,
  'sun': 7,
};

void main(List<String> args) {
  if (args.length != 5) {
    stderr.writeln(
      'usage: dart run bin/generate_weekend_days.dart <weekData.json> '
      '<zone1970.tab> <backward> <cldr-version> <tzdb-version>',
    );
    exitCode = 64;
    return;
  }
  final [weekDataPath, zone1970Path, backwardPath, cldrVersion, tzdbVersion] =
      args;

  final weekendOf = _territoryWeekends(
    File(weekDataPath).readAsStringSync(),
    cldrVersion,
  );
  final countryOf = _zoneCountries(File(zone1970Path).readAsLinesSync());
  final links = _links(File(backwardPath).readAsLinesSync());

  // Rule 2: the canonical zones.
  final canonical = <String, List<int>>{};
  countryOf.forEach((zone, country) {
    final weekend = weekendOf(country);
    if (!_isSaturdaySunday(weekend)) canonical[zone] = weekend;
  });

  // Rule 3: the link names of those zones.
  final linked = <String, List<int>>{};
  links.forEach((name, target) {
    final weekend = canonical[_resolve(target, links)];
    if (weekend != null) linked[name] = weekend;
  });

  stdout.write(
    _render(
      canonical: canonical,
      linked: linked,
      cldrVersion: cldrVersion,
      tzdbVersion: tzdbVersion,
    ),
  );
}

/// The weekend of a territory, from the CLDR `weekData.json` [source].
/// Checks that the file is of the release [cldrVersion].
List<int> Function(String territory) _territoryWeekends(
  String source,
  String cldrVersion,
) {
  final supplemental = (jsonDecode(source) as Map)['supplemental'] as Map;
  final fileVersion = (supplemental['version'] as Map)['_cldrVersion'];
  if (fileVersion != cldrVersion.split('.').first) {
    throw FormatException(
      'weekData.json is CLDR $fileVersion, not $cldrVersion',
    );
  }
  final weekData = supplemental['weekData'] as Map;
  final start = (weekData['weekendStart'] as Map).cast<String, String>();
  final end = (weekData['weekendEnd'] as Map).cast<String, String>();

  int day(String name) =>
      _isoWeekday[name] ?? (throw FormatException('unknown day "$name"'));

  return (territory) {
    final first = day(start[territory] ?? start['001']!);
    final last = day(end[territory] ?? end['001']!);
    final days = <int>[first];
    for (var d = first; d != last;) {
      d = d % 7 + 1;
      days.add(d);
    }
    return days..sort();
  };
}

/// Zone -> the first country code of its line in `zone1970.tab`.
Map<String, String> _zoneCountries(List<String> lines) {
  final out = <String, String>{};
  for (final line in lines) {
    if (line.isEmpty || line.startsWith('#')) continue;
    // The first three columns hold no blank; the fourth (comments) can.
    final columns = line.split(RegExp(r'\s+'));
    if (columns.length < 3) throw FormatException('zone1970.tab: "$line"');
    out[columns[2]] = columns[0].split(',').first;
  }
  return out;
}

/// Link name -> target, from the `Link TARGET LINK-NAME` lines of
/// `backward`.
Map<String, String> _links(List<String> lines) {
  final out = <String, String>{};
  for (final line in lines) {
    final columns = line.trim().split(RegExp(r'\s+'));
    if (columns.first != 'Link') continue;
    if (columns.length < 3) throw FormatException('backward: "$line"');
    out[columns[2]] = columns[1];
  }
  return out;
}

/// The zone that [name] finally links to (a link to a link is resolved).
String _resolve(String name, Map<String, String> links) {
  var current = name;
  for (var i = 0; i <= links.length; i++) {
    final next = links[current];
    if (next == null) return current;
    current = next;
  }
  throw FormatException('backward: a link cycle through "$name"');
}

bool _isSaturdaySunday(List<int> days) =>
    days.length == 2 && days[0] == 6 && days[1] == 7;

String _render({
  required Map<String, List<int>> canonical,
  required Map<String, List<int>> linked,
  required String cldrVersion,
  required String tzdbVersion,
}) {
  final table = {...canonical, ...linked};
  final names = table.keys.toList()..sort();
  final entries = StringBuffer();
  for (final name in names) {
    entries.writeln("  '$name': {${table[name]!.join(', ')}},");
  }
  return '''
// GENERATED by bin/generate_weekend_days.dart. Do not edit by hand.
//
// Sources:
//  - CLDR $cldrVersion, supplemental week data (weekendStart, weekendEnd):
//    https://raw.githubusercontent.com/unicode-org/cldr-json/$cldrVersion/cldr-json/cldr-core/supplemental/weekData.json
//  - IANA tzdb $tzdbVersion, zone1970.tab (the country codes of a zone; the
//    first is the country of the zone) and backward (the link names):
//    https://raw.githubusercontent.com/eggert/tz/$tzdbVersion/zone1970.tab
//    https://raw.githubusercontent.com/eggert/tz/$tzdbVersion/backward
//
// tzdb $tzdbVersion is the tz data of package:timezone 0.11.2, which
// LocalTimeCodec loads. Regenerate with a new runtime tag; see the doc
// comment of bin/generate_weekend_days.dart for the command.

/// The weekend days of the country of a zone (day types, rule 2;
/// docs/design/day-types.md §3).
///
/// The table holds only the zones whose weekend is not Saturday and Sunday.
/// It rides on the tag of this package, like the tz data: the server and the
/// phone that pin the same tag read the same weekends.
library;

/// The weekend of a zone that [weekendExceptions] does not list: Saturday
/// (6) and Sunday (7).
const Set<int> defaultWeekendWeekdays = {6, 7};

/// The zones whose weekend is not Saturday and Sunday, with their weekend as
/// ISO weekdays (1 = Monday to 7 = Sunday).
///
/// ${canonical.length} zones of zone1970.tab take the weekend of the first
/// country of their line; ${linked.length} link names of backward take the
/// weekend of their target zone.
const Map<String, Set<int>> weekendExceptions = {
$entries};

/// The weekend weekdays of the country of [zone], as ISO weekdays
/// (1 = Monday to 7 = Sunday, the numbering of the Lua helper `local_time`).
///
/// [defaultWeekendWeekdays] (Saturday and Sunday) for every zone that
/// [weekendExceptions] does not list, including an unknown id, `UTC` and
/// `Etc/*`. A link name gives the weekend of its canonical zone. The id is
/// matched exactly, as `LocalTimeCodec` matches it. The returned set is
/// unmodifiable.
Set<int> weekendWeekdaysOf(String zone) =>
    weekendExceptions[zone] ?? defaultWeekendWeekdays;
''';
}
