// What KusinAI answers with, and the cards shown under her caption.

sealed class AssistantCard {
  const AssistantCard();
}

class StepCard extends AssistantCard {
  const StepCard({required this.index, required this.total, required this.text});
  final int index;
  final int total;
  final String text;
}

class TimerCard extends AssistantCard {
  const TimerCard();
}

class IngredientsCard extends AssistantCard {
  const IngredientsCard(this.items);
  /// [image] is the ingredient's photo ('' when it has none).
  final List<({String name, String amount, String image})> items;
}

class SubstituteCard extends AssistantCard {
  const SubstituteCard({required this.from, required this.to});
  final String from;
  final String to;
}

class DoneCard extends AssistantCard {
  const DoneCard(this.recipe, {this.badges = const []});
  final String recipe;

  /// Badges this dish just earned (shown on the card, with a way to the profile's badges).
  final List<({String icon, String label})> badges;
}

class RecipeCard extends AssistantCard {
  const RecipeCard({required this.name, this.subtitle, required this.image, required this.minutes, required this.steps, required this.difficulty});
  final String name;
  final String? subtitle;
  final String image;
  final int minutes;
  final int steps;
  final String difficulty;
}

class MenuCard extends AssistantCard {
  const MenuCard(this.items);
  final List<({String name, String image, int minutes})> items;
}

/// A cooking answer found on the web (logic/web_answer.dart): the question, and the websites the
/// answer came from. While [searching], the search is still running.
class WebSourcesCard extends AssistantCard {
  const WebSourcesCard({required this.question, this.sources = const [], this.searching = false});
  final String question;
  final List<({String title, String url})> sources;
  final bool searching;
}

/// Dishes KusinAI suggests for the time and weather, each with a reason; [headline] is the weather line.
class SuggestionCard extends AssistantCard {
  const SuggestionCard({this.headline, required this.items});
  final String? headline;
  final List<({String name, String image, int minutes, String reason})> items;
}

class AssistantReply {
  const AssistantReply(this.speech, {this.card, this.close = false});
  final String speech;
  final AssistantCard? card;

  /// Dismiss the assistant once the reply has been spoken.
  final bool close;
}

class TimerView {
  const TimerView({this.seconds = 0, this.total = 0, this.active = false});
  final int seconds;
  final int total;
  final bool active;
}

/// 330 → "05:30"
/// A countdown as hours:minutes:seconds ("01:05:09").
String formatClock(int s) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(s ~/ 3600)}:${two(s % 3600 ~/ 60)}:${two(s % 60)}';
}
