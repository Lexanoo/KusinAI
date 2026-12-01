// "What should I cook now?" — picks dishes that fit the time of day and the local weather, each with
// a short reason. Pure logic (time and weather are passed in), so it's easy to test.

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../data/recipe_store.dart';
import 'kitchen_context.dart';
import 'lang.dart';

enum Meal { breakfast, lunch, merienda, dinner, lateNight }

Meal mealAt(DateTime t) => switch (t.hour) {
      >= 5 && < 10 => Meal.breakfast,
      >= 10 && < 13 => Meal.lunch,
      >= 13 && < 16 => Meal.merienda, // hapon, 1-4 PM only
      >= 16 && < 21 => Meal.dinner,
      _ => Meal.lateNight,
    };

/// What each dish is like, by recipe id.
const _soup = {'2', '4', '13', '20', '34', '53', '54', '56', '71'}; // Sinigang, Bulalo, Batchoy, Tinola, Sinampalukang Manok
const _hearty = {'1', '6', '25', '33', '38', '39', '40', '41', '43', '44', '46', '47', '48', '49', '50', '52', '64', '65', '66', '67', '68', '69', '75'}; // Adobo, Sisig, Laing, Bistek, Kare-Kare, Lechon Kawali, Menudo, Caldereta, Bicol Express
const _light = {'7', '20', '31', '42', '45', '55', '73', '76'}; // Pinakbet, Tinola, Ginataang Kalabasa, Ginisang Monggo
const _breakfast = {'1', '13', '30', '37', '55', '63'}; // Adobo with rice, Batchoy, Tapsilog, Puto Biñan
const _merienda = {'13', '32', '35', '36', '51', '58', '59', '60', '61', '62'}; // Batchoy (the Iloilo merienda favorite), Turon, Buko Pie, Espasol
const _spicy = {'6', '25', '41', '43', '74'}; // Sisig, Laing, Caldereta, Bicol Express
const _pulutan = {'6', '39', '48', '49', '52', '64', '71', '72', '74'}; // Sisig, Lechon Kawali

/// A few words on each dish, for the reasons ("Dinner pick: sizzling chopped pork from Pampanga.").
const _blurb = <String, (String, String)>{
  '1': ('the classic soy-and-vinegar braise', 'ang klasikong adobo sa toyo at suka'),
  '2': ('sour tamarind soup with pork', 'maasim na sabaw na may baboy'),
  '4': ('beef marrow soup from Batangas', 'sabaw ng bulalo mula Batangas'),
  '6': ('sizzling chopped pork from Pampanga', 'sizzling na sisig ng Pampanga'),
  '7': ('Ilocano vegetables with bagoong', 'gulay ng Ilocos na may bagoong'),
  '13': ('Iloilo noodle soup with chicharon', 'mami ng Iloilo na may chicharon'),
  '20': ('gingery chicken soup with papaya', 'mainit na sabaw ng manok na may luya at papaya'),
  '25': ('Bicol taro leaves in spicy coconut milk', 'dahon ng gabi sa maanghang na gata'),
  '30': ('beef tapa with garlic rice and egg', 'tapa, sinangag, at itlog'),
  '31': ('squash and string beans in coconut milk', 'kalabasa at sitaw sa gata'),
  '32': ('caramelized banana spring rolls', 'saging na saba sa lumpia na may caramel'),
  '33': ('beef in soy-calamansi sauce with onions', 'baka sa toyo at kalamansi na may sibuyas'),
  '34': ('Laguna chicken soup soured with tamarind leaves', 'sabaw ng manok ng Laguna na may talbos ng sampalok'),
  '35': ('the young coconut pie of Los Baños', 'buko pie ng Los Baños'),
  '36': ('chewy Laguna rice cake rolled in toasted flour', 'kakaning malagkit ng Laguna'),
  '37': ('the cheesy rice cake of Biñan', 'puto ng Biñan na may kesong puti'),
  '38': ('oxtail in thick peanut sauce with bagoong', 'buntot ng baka sa malapot na sarsang mani'),
  '39': ('crackling deep-fried pork belly', 'malutong na liempo'),
  '40': ('saucy tomato pork stew with liver', 'nilagang baboy sa kamatis na may atay'),
  '41': ('beef braised in tomato and liver sauce', 'baka sa sarsang kamatis at atay'),
  '42': ('creamy mung beans with malunggay', 'munggo na may malunggay'),
  '43': ('fiery pork in coconut milk from Bicol', 'maanghang na baboy sa gata ng Bicol'),
  '44': ('crisp-skinned roast pork, Cebu style', 'malutong na lechon, estilong Cebu'),
  '45': ('mild tomato chicken stew with peas', 'manok sa sarsang kamatis na may gisantes'),
  '46': ('beef stewed in tomato, soy, and calamansi', 'baka sa kamatis, toyo, at kalamansi'),
  '47': ("rich pork stew in pig's blood", 'malinamnam na dinuguan'),
  '48': ('deep-fried pork leg with crackling skin', 'malutong na pata'),
  '49': ('twice-fried Ilocos pork belly', 'dalawang beses na pritong liempo ng Ilocos'),
  '50': ('Bacolod grilled chicken with annatto oil', 'inihaw na manok ng Bacolod'),
  '51': ('sweet sticky pork skewers', 'matamis na barbecue'),
  '52': ('smoky grilled pork belly', 'inihaw na liempo'),
  '53': ('clear beef soup with saba and cabbage', 'malinaw na sabaw ng baka'),
  '54': ('golden chicken glass-noodle soup', 'mainit na sotanghon na may manok'),
  '55': ('charred eggplant omelet', 'tortang talong'),
  '56': ('sour tamarind soup with shrimp', 'maasim na sabaw na may hipon'),
  '57': ('birthday rice noodles for long life', 'pansit bihon pang-birthday'),
  '58': ('party egg noodles with shrimp', 'pansit canton pang-handaan'),
  '59': ('noodles in orange shrimp sauce', 'pansit sa sarsang hipon'),
  '60': ('sweet Pinoy party spaghetti', 'matamis na spaghetting Pinoy'),
  '61': ('crispy pork spring rolls', 'malutong na lumpiang shanghai'),
  '62': ('fresh crepe spring rolls with garlic sauce', 'lumpiang sariwa na may sarsang bawang'),
  '63': ('longganisa with garlic rice and egg', 'longganisa, sinangag, at itlog'),
  '64': ('fried tofu and pork in soy-vinegar', "tokwa at baboy sa toyo't suka"),
  '65': ('steamed pork meatloaf with eggs and raisins', 'embutidong may itlog at pasas'),
  '66': ('festive beef roll in tomato sauce', 'pang-handaang morcon'),
  '67': ('tripe, chorizo, and chickpeas in tomato sauce', 'tuwalya, chorizo, at garbanzos sa kamatis'),
  '68': ('tender beef tongue in mushroom sauce', 'malambot na dila ng baka sa sarsang kabute'),
  '69': ('pork stew with saba and chickpeas', 'nilagang baboy na may saba at garbanzos'),
  '70': ('Ilocano pork and liver in vinegar', 'igadong Ilocano sa suka'),
  '71': ('bitter Ilocano innards soup with ginger', 'mapait na sabaw ng Ilocos'),
  '72': ('grilled pork tossed with onions and chili', 'inihaw na baboy na may sibuyas at sili'),
  '73': ('stuffed tilapia wrapped in banana leaves', 'tilapiang may palaman, balot sa dahon ng saging'),
  '74': ('spicy minced pork lungs and heart', 'maanghang na bopis'),
  '75': ('sweet Visayan braised pork with black beans', 'humba ng Bisaya na may tausi'),
  '76': ('stir-fried vegetables with quail eggs', 'ginisang gulay na may itlog ng pugo'),
};

class Suggestion {
  const Suggestion(this.recipe, this.reasonEn, this.reasonFil, this.score);
  final Recipe recipe;
  final String reasonEn;
  final String reasonFil;
  final double score;

  String reason(Lang lang) => lang == Lang.fil ? reasonFil : reasonEn;
}

/// The best dishes for [now] and [weather] (null = time of day only), best first.
List<Suggestion> suggestDishes(DateTime now, Weather? weather, {int count = 3}) {
  final meal = mealAt(now);
  final where = weather?.city;
  final inEn = where != null ? ' in $where' : '';
  final inFil = where != null ? ' diyan sa $where' : '';
  final temp = weather != null ? '${weather.tempC.round()}°C' : '';

  final scored = <Suggestion>[];
  for (final r in recipes) {
    final id = r.id;
    final (bEn, bFil) = _blurb[id] ?? ('a Filipino favorite', 'paboritong ulam');
    var score = 0.0;
    // Why this dish, strongest reason wins
    var why = (score: 0.0, en: '', fil: '');
    void add(double points, String en, String fil) {
      score += points;
      if (points > why.score) why = (score: points, en: en, fil: fil);
    }

    // Time of day
    switch (meal) {
      case Meal.breakfast:
        if (_breakfast.contains(id)) add(5, 'Breakfast pick: $bEn.', 'Pang-almusal: $bFil.');
        if (_soup.contains(id)) add(1, 'Breakfast pick: $bEn.', 'Pang-almusal: $bFil.');
        if (_hearty.contains(id) && !_breakfast.contains(id)) score -= 2;
      case Meal.lunch:
        if (_hearty.contains(id) || _light.contains(id)) add(3, 'Lunch pick: $bEn.', 'Pang-tanghalian: $bFil.');
        if (_soup.contains(id)) add(2, 'Lunch pick: $bEn.', 'Pang-tanghalian: $bFil.');
      case Meal.merienda:
        if (_merienda.contains(id)) add(5, 'Merienda pick: $bEn.', 'Pang-merienda: $bFil.');
        if (_light.contains(id)) add(1, 'Merienda pick: $bEn.', 'Pang-merienda: $bFil.');
        if (_hearty.contains(id)) score -= 2;
      case Meal.dinner:
        if (_hearty.contains(id)) add(3, 'Dinner pick: $bEn.', 'Pang-hapunan: $bFil.');
        if (_soup.contains(id)) add(2, 'Dinner pick: $bEn.', 'Pang-hapunan: $bFil.');
        if (_light.contains(id)) add(1, 'Dinner pick: $bEn.', 'Pang-hapunan: $bFil.');
      case Meal.lateNight:
        if (_soup.contains(id)) add(3, 'Late-night pick: $bEn.', 'Pang-gabi: $bFil.');
        if (_pulutan.contains(id)) add(3, 'Late-night pick: $bEn.', 'Pang-gabi: $bFil.');
    }
    // Merienda dishes (Turon, Buko Pie, Pancit Canton...) only in the afternoon, never at night
    if (meal != Meal.merienda && r.category == 'Merienda') score -= 100;

    // Weather
    if (weather != null) {
      if (weather.wet) {
        if (_soup.contains(id)) add(4.5, "It's raining$inEn, so a hot bowl of ${r.name} will warm you up.", 'Umuulan$inFil, kaya swak ang mainit na ${r.name}.');
        if (_spicy.contains(id)) add(1.5, 'Rainy weather calls for something spicy.', 'Masarap ang maanghang kapag maulan.');
      } else if (weather.cool) {
        if (_soup.contains(id)) add(3.5, "It's a cool $temp$inEn, perfect weather for ${r.name}.", 'Malamig-lamig, $temp$inFil. Bagay na bagay ang ${r.name}.');
        if (_hearty.contains(id)) add(1, 'Something rich for cool weather.', 'Malinamnam para sa malamig na panahon.');
      } else if (weather.hot) {
        if (_light.contains(id)) add(3.5, "It's $temp$inEn, so something fresh and light like ${r.name} hits the spot.", 'Mainit, $temp$inFil, kaya presko at magaan na ${r.name} ang swak.');
        if (_soup.contains(id) && !_light.contains(id)) score -= 2;
        if (_hearty.contains(id)) score -= 1;
      }
    }

    // A little day-to-day variety among equally good picks
    score += ((stableNumber(id) * 7 + now.day * 3) % 10) / 100;
    final reasonEn = why.en.isEmpty ? 'A Filipino favorite worth cooking today.' : why.en;
    final reasonFil = why.fil.isEmpty ? 'Paboritong ulam na sulit lutuin ngayon.' : why.fil;
    scored.add(Suggestion(r, reasonEn, reasonFil, score));
  }
  scored.sort((a, b) => b.score.compareTo(a.score));
  return scored.take(count).toList();
}

/// "Good afternoon! It's 4:30 PM, 26°C and raining in Davao." — the opening of her suggestion.
String contextLine(DateTime now, Weather? weather, Lang lang) {
  final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
  final time = '$h:${now.minute.toString().padLeft(2, '0')} ${now.hour < 12 ? 'AM' : 'PM'}';
  final fil = lang == Lang.fil;
  final mealName = switch (mealAt(now)) {
    Meal.breakfast => fil ? 'almusal' : 'breakfast',
    Meal.lunch => fil ? 'tanghalian' : 'lunch',
    Meal.merienda => 'merienda',
    Meal.dinner => fil ? 'hapunan' : 'dinner',
    Meal.lateNight => fil ? 'midnight snack' : 'late-night snack',
  };
  if (weather == null) return fil ? '$time na, oras na ng $mealName.' : "It's $time, $mealName time.";
  final where = weather.city != null ? (fil ? ' diyan sa ${weather.city}' : ' in ${weather.city}') : '';
  return fil ? '$time na, ${weather.describe(lang)}$where.' : "It's $time, ${weather.describe(lang)}$where.";
}

/// "Magandang umaga / tanghali / hapon / gabi" for the hour.
String timeGreeting(DateTime now) => switch (now.hour) {
      >= 5 && < 11 => 'Magandang umaga',
      >= 11 && < 13 => 'Magandang tanghali',
      >= 13 && < 16 => 'Magandang hapon', // 1-4 PM, same as merienda time
      _ => 'Magandang gabi',
    };
