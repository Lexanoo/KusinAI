// On-screen wording for the voice assistant, in English and Tagalog.

import '../data/assistant_text_data.dart';
import 'lang.dart';

/// UI text for [lang]; `t(lang)['listening']`.
Map<String, String> uiText(Lang lang) => lang == Lang.fil ? uiTextFil : uiTextEn;

List<String> defaultSuggestions(Lang lang) => lang == Lang.fil ? defaultSuggestionsFil : defaultSuggestionsEn;

/// Fills "{name}"-style placeholders.
String fill(String template, Map<String, Object> values) =>
    template.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => '${values[m[1]] ?? ''}');
