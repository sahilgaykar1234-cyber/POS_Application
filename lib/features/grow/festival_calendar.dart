import 'poster_models.dart';

/// Festivals with their dates, so greetings are suggested 2 days ahead.
/// Lunar festivals move every year: dates checked for 2026–27 (Eid and
/// Janmashtami can differ by a day by moon sighting / tradition, which is
/// why every suggestion can be edited or skipped). Add the next year here.
class DatedFestival {
  const DatedFestival(this.date, this.festival);
  final DateTime date;
  final Festival festival;
}

Festival _f(String en) => Festival.all.firstWhere((f) => f.en == en);

final List<DatedFestival> kFestivalCalendar = [
  DatedFestival(DateTime(2026, 12, 25), _f('Merry Christmas')),
  DatedFestival(DateTime(2027, 1, 1), _f('Happy New Year')),
  DatedFestival(DateTime(2027, 1, 14), _f('Happy Uttarayan')),
  DatedFestival(DateTime(2027, 1, 26), _f('Happy Republic Day')),
  DatedFestival(DateTime(2027, 3, 10), _f('Eid Mubarak')),
  DatedFestival(DateTime(2027, 3, 22), _f('Happy Holi')),
  DatedFestival(DateTime(2027, 8, 15), _f('Happy Independence Day')),
  DatedFestival(DateTime(2027, 8, 17), _f('Happy Raksha Bandhan')),
  DatedFestival(DateTime(2027, 8, 25), _f('Happy Janmashtami')),
  DatedFestival(DateTime(2027, 9, 4), _f('Happy Ganesh Chaturthi')),
  DatedFestival(DateTime(2027, 9, 30), _f('Happy Navratri')),
  DatedFestival(DateTime(2027, 10, 9), _f('Happy Dussehra')),
  DatedFestival(DateTime(2027, 10, 29), _f('Happy Diwali')),
  DatedFestival(DateTime(2027, 12, 25), _f('Merry Christmas')),
  DatedFestival(DateTime(2028, 1, 1), _f('Happy New Year')),
  DatedFestival(DateTime(2028, 1, 14), _f('Happy Uttarayan')),
];

/// Festivals from [day] to [day] + [ahead] days (day-of first).
List<(DatedFestival, int)> festivalsSoon(DateTime day, {int ahead = 2}) {
  final d0 = DateTime(day.year, day.month, day.day);
  final out = <(DatedFestival, int)>[];
  for (final f in kFestivalCalendar) {
    final days = f.date.difference(d0).inDays;
    if (days >= 0 && days <= ahead) out.add((f, days));
  }
  out.sort((a, b) => a.$2.compareTo(b.$2));
  return out;
}
