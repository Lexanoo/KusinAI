// The admin's tools: every recipe in the app (add, edit with photos and steps, remove), and the review
// queue of AI recipes cooks sent in. Gemini can draft a whole recipe; the admin checks it and publishes.
// The server (Supabase Row Level Security) decides who is an admin; this screen is only the door.

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/models.dart';
import '../data/recipe_data.dart';
import '../data/recipe_store.dart';
import '../logic/ai_recipes.dart';
import '../logic/cloud.dart';
import '../theme.dart';
import '../widgets/glass.dart';
import '../widgets/ingredient_sheet.dart';
import '../widgets/skeleton.dart';
import '../widgets/ui.dart';

Future<void> openAdmin(BuildContext context) => Navigator.of(context, rootNavigator: true).push(CupertinoPageRoute<void>(builder: (_) => const AdminScreen()));

/// Opens the editor for one recipe (the admin's Edit button on a recipe page).
Future<bool?> openRecipeEditor(BuildContext context, Recipe recipe) => _openEditor(context, recipe: recipe, reviewing: recipe.isAi);

Future<bool?> _openEditor(BuildContext context, {Recipe? recipe, bool reviewing = false}) => Navigator.of(context, rootNavigator: true).push(
  CupertinoPageRoute<bool>(
    builder: (_) => RecipeEditorScreen(recipe: recipe, reviewing: reviewing),
  ),
);

/// Runs in a background isolate, so it must stay top-level: a closure made inside a State would
/// drag the whole screen along, and Flutter objects can't be sent to an isolate.
Uint8List? _toJpeg(Uint8List raw) {
  final decoded = img.decodeImage(raw);
  return decoded == null ? null : img.encodeJpg(decoded, quality: 85);
}

void _toast(BuildContext context, String text) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating, margin: const EdgeInsets.fromLTRB(16, 0, 16, 24)));
}

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  String _tab = 'recipes';
  Future<List<Recipe>>? _pending;

  /// The recipe list's search and category filter.
  final _search = TextEditingController();
  String _query = '';
  String _category = 'All';
  static const _filters = ['All', 'Breakfast', 'Lunch', 'Dinner', 'Soup', 'Merienda', 'Dessert'];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(Recipe r) {
    if (_category != 'All' && r.category != _category) return false;
    final q = _query.trim().toLowerCase();
    return q.isEmpty || r.name.toLowerCase().contains(q) || (r.tagalog?.toLowerCase().contains(q) ?? false);
  }

  @override
  void initState() {
    super.initState();
    _loadPending();
  }

  void _loadPending() {
    final pending = Cloud.configured ? Cloud.pendingRecipes() : Future.value(const <Recipe>[]);
    setState(() {
      _pending = pending;
    });
  }

  Future<void> _reject(Recipe r) async {
    try {
      await Cloud.rejectRecipe(r.id);
      if (mounted) _toast(context, '${r.name} went back to its cook.');
    } on CloudError catch (e) {
      if (mounted) _toast(context, e.message);
    }
    _loadPending();
  }

  Future<void> _restore(String id) async {
    try {
      await Cloud.restoreRecipe(id);
    } on CloudError catch (e) {
      if (mounted) _toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: p.bg,
      body: ScrollBackBar(
        onBack: () => Navigator.of(context).pop(),
        child: GlassBackdrop(
          child: ListenableBuilder(
            listenable: RecipeStore.changes,
            builder: (context, _) {
              final all = [
                for (final r in recipes)
                  if (!r.isAi) r,
              ];
              final list = all.where(_matches).toList();
              final removed = [
                for (final r in builtInRecipes)
                  if (RecipeStore.hidden.contains(r.id)) r,
              ];
              return ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.only(bottom: pad.bottom + 32),
                children: [
                  PageHeader(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            HeaderButton(icon: LucideIcons.chevronLeft, onTap: () => Navigator.of(context).pop(), label: 'Back'),
                            const Spacer(),
                            HeaderButton(icon: LucideIcons.plus, onTap: () => _openEditor(context), label: 'New recipe'),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const LargeTitle('Manage recipes'),
                        const SizedBox(height: 14),
                        FutureBuilder<List<Recipe>>(
                          future: _pending,
                          builder: (context, snap) => Segmented<String>(
                            values: const ['recipes', 'review'],
                            selected: _tab,
                            label: (v) => v == 'recipes' ? 'Recipes' : 'Review${(snap.data?.isNotEmpty ?? false) ? ' (${snap.data!.length})' : ''}',
                            onChanged: (v) => setState(() => _tab = v),
                            segmentWidth: 110,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!Cloud.configured)
                    _Notice(
                      icon: LucideIcons.cloudOff,
                      text: "This build isn't connected to the cloud, so changes can't be published. Build with --dart-define=SUPABASE_URL=… and SUPABASE_ANON_KEY=… (see README → Admin).",
                    ),
                  if (_tab == 'recipes') ...[
                    // Find a recipe instead of scrolling through all of them
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: _SearchBox(controller: _search, onChanged: (v) => setState(() => _query = v)),
                    ),
                    SizedBox(
                      height: 36,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        children: [
                          for (final c in _filters)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _FilterChip(label: c, selected: c == _category, onTap: () => setState(() => _category = c)),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _GroupTitle(list.length == all.length ? '${all.length} recipes' : '${list.length} of ${all.length} recipes'),
                    if (list.isEmpty)
                      _Notice(icon: LucideIcons.searchX, text: 'No recipes match. Try another name or category, or tap + to add it.')
                    else
                      _Group(
                        children: [
                          for (final r in list)
                            _RecipeLine(
                              recipe: r,
                              badge: switch (r.source) {
                                RecipeSource.official when !builtInRecipes.any((b) => b.id == r.id) => 'New',
                                _ => null,
                              },
                              onTap: () => _openEditor(context, recipe: r),
                            ),
                        ],
                      ),
                    if (removed.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      const _GroupTitle('Removed from the app'),
                      _Group(
                        children: [
                          for (final r in removed)
                            _RecipeLine(
                              recipe: r,
                              trailing: Tap(
                                label: 'Restore ${r.name}',
                                onTap: () => _restore(r.id),
                                child: Text(
                                  'Restore',
                                  style: ts(14, weight: FontWeight.w600, color: p.primaryText),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ] else
                    FutureBuilder<List<Recipe>>(
                      future: _pending,
                      builder: (context, snap) {
                        if (snap.connectionState != ConnectionState.done) {
                          return const Padding(
                            padding: EdgeInsets.all(40),
                            child: Center(child: CupertinoActivityIndicator()),
                          );
                        }
                        if (snap.hasError) return _Notice(icon: LucideIcons.triangleAlert, text: '${snap.error}');
                        final pending = snap.data ?? const [];
                        if (pending.isEmpty) return const _Notice(icon: LucideIcons.inbox, text: 'Nothing to review. When cooks send in AI recipes, they show up here.');
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _GroupTitle('AI recipes sent by cooks'),
                            _Group(
                              children: [
                                for (final r in pending)
                                  _RecipeLine(
                                    recipe: r,
                                    badge: 'AI',
                                    onTap: () async {
                                      final published = await _openEditor(context, recipe: r, reviewing: true);
                                      if (published == true) _loadPending();
                                    },
                                    trailing: Tap(
                                      label: 'Reject ${r.name}',
                                      onTap: () => _reject(r),
                                      child: Text(
                                        'Reject',
                                        style: ts(14, weight: FontWeight.w600, color: p.danger),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const Padding(padding: EdgeInsets.fromLTRB(36, 8, 36, 0), child: _Hint('Open one to check and fix it, then publish. Rejecting sends it back to the cook privately.')),
                          ],
                        );
                      },
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      child: Glass(
        radius: 20,
        blur: 0,
        elevation: 1,
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: p.textSubtle),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text, style: ts(13.5, color: p.textMuted, height: 1.5)),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(36, 0, 36, 8),
    child: Text(
      text,
      style: ts(13.5, weight: FontWeight.w600, color: context.palette.textSubtle),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: ts(12.5, color: context.palette.textSubtle, height: 1.45));
}

/// An iOS inset grouped list: rows in one rounded card, with hairlines between them.
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Glass(
        radius: 20,
        blur: 0,
        elevation: 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 76),
                  child: Divider(height: 1, thickness: 0.6, color: p.divider),
                ),
              c,
            ],
          ],
        ),
      ),
    );
  }
}

class _RecipeLine extends StatelessWidget {
  const _RecipeLine({required this.recipe, this.badge, this.onTap, this.trailing});

  final Recipe recipe;

  /// A small tag after the name, only when it says something ("New", "AI").
  final String? badge;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
      child: Row(
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(10), child: RecipeImage(recipe.image, width: 44, height: 44)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        recipe.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(15, weight: FontWeight.w500),
                      ),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: 6),
                      Box(
                        radius: 6,
                        color: p.primarySoft,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        child: Text(
                          badge!,
                          style: ts(11, weight: FontWeight.w600, color: p.primaryText),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${recipe.category}, ${recipe.difficulty.toLowerCase()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts(12.5, color: p.textSubtle),
                ),
              ],
            ),
          ),
          trailing ?? Icon(LucideIcons.chevronRight, size: 16, color: p.textFaint),
        ],
      ),
    );
    return onTap == null ? row : Tap(scale: 0.98, label: recipe.name, onTap: onTap, child: row);
  }
}

class _SearchBox extends StatelessWidget {
  const _SearchBox({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 44,
      padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
      decoration: BoxDecoration(color: p.isDark ? const Color(0xFF1C1C1E) : const Color(0x1F767680), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(LucideIcons.search, size: 17, color: p.textSubtle),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: ts(15),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                hintText: 'Search recipes',
                hintStyle: ts(15, color: p.textSubtle),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            Tap(
              scale: 0.85,
              label: 'Clear search',
              onTap: () {
                controller.clear();
                onChanged('');
              },
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.cancel_rounded, size: 18, color: p.textFaint),
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tap(
      scale: 0.94,
      label: label,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: selected ? p.text : (p.isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7)), borderRadius: BorderRadius.circular(999)),
        child: Text(
          label,
          style: ts(13.5, weight: FontWeight.w600, color: selected ? p.bg : p.textMuted),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The recipe editor
// ---------------------------------------------------------------------------

class _IngredientFields {
  _IngredientFields({String name = '', String amount = '', String alternative = '', this.image = '', this.altImage = '', this.id})
    : name = TextEditingController(text: name),
      amount = TextEditingController(text: amount),
      alternative = TextEditingController(text: alternative);

  final TextEditingController name;
  final TextEditingController amount;
  final TextEditingController alternative;
  String image;
  bool uploading = false;

  /// The substitute's own photo; empty uses the automatic one for its name.
  String altImage;
  bool altUploading = false;

  /// The original ingredient id, so its Filipino translation still lines up.
  final String? id;

  void dispose() {
    name.dispose();
    amount.dispose();
    alternative.dispose();
  }
}

class RecipeEditorScreen extends StatefulWidget {
  const RecipeEditorScreen({super.key, this.recipe, this.reviewing = false});

  /// Null for a new recipe.
  final Recipe? recipe;

  /// An AI recipe a cook sent in: publishing approves it.
  final bool reviewing;

  @override
  State<RecipeEditorScreen> createState() => _RecipeEditorScreenState();
}

class _RecipeEditorScreenState extends State<RecipeEditorScreen> {
  static const _categories = ['Breakfast', 'Lunch', 'Dinner', 'Soup', 'Merienda', 'Dessert'];
  static const _difficulties = ['Beginner', 'Intermediate', 'Advanced'];
  static const _islands = ['Luzon', 'Visayas', 'Mindanao'];

  final _ask = TextEditingController();
  final _name = TextEditingController();
  final _tagalog = TextEditingController();
  final _description = TextEditingController();
  final _region = TextEditingController();
  final _prep = TextEditingController();
  final _cook = TextEditingController();
  final _servings = TextEditingController();
  final _tags = TextEditingController();
  String _category = 'Lunch';
  String _difficulty = 'Beginner';
  String _island = 'Luzon';
  String _image = '';
  List<_IngredientFields> _ingredients = [];
  List<TextEditingController> _steps = [];
  List<TextEditingController> _tips = [];

  /// What the editor started from (a recipe, or Gemini's draft): its translation, nutrition and names
  /// are kept when the steps weren't changed.
  Recipe? _base;

  bool _drafting = false;

  /// Draft with AI starts open for a new recipe, folded away when editing one.
  late bool _showAi = widget.recipe == null;
  bool _uploading = false;
  bool _saving = false;
  String? _error;

  late final String _id = widget.recipe?.id ?? 'c-${DateTime.now().millisecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    if (widget.recipe case final r?) _fill(r);
    if (widget.recipe == null) {
      _steps = [TextEditingController()];
      _servings.text = '4';
    }
  }

  @override
  void dispose() {
    for (final c in [_ask, _name, _tagalog, _description, _region, _prep, _cook, _servings, _tags, ..._steps, ..._tips]) {
      c.dispose();
    }
    for (final i in _ingredients) {
      i.dispose();
    }
    super.dispose();
  }

  void _fill(Recipe r) {
    _base = r;
    _name.text = r.name;
    _tagalog.text = r.tagalog ?? '';
    _description.text = r.description;
    _region.text = r.region;
    _prep.text = '${r.prepTime}';
    _cook.text = '${r.cookTime}';
    _servings.text = '${r.servings}';
    _tags.text = r.tags.join(', ');
    _category = _categories.contains(r.category) ? r.category : 'Lunch';
    _difficulty = _difficulties.contains(r.difficulty) ? r.difficulty : 'Beginner';
    _island = _islands.contains(r.island) ? r.island : 'Luzon';
    if (r.image.isNotEmpty) _image = r.image;
    for (final i in _ingredients) {
      i.dispose();
    }
    _ingredients = [for (final i in r.ingredients) _IngredientFields(name: i.name, amount: i.amount, alternative: i.alternative ?? '', image: i.image, altImage: i.alternativeImage ?? '', id: i.id)];
    _steps = [for (final s in r.steps) TextEditingController(text: s)];
    _tips = [for (final t in r.tips) TextEditingController(text: t)];
  }

  Future<void> _draft() async {
    final ask = _ask.text.trim().isNotEmpty ? _ask.text.trim() : _name.text.trim();
    if (ask.isEmpty) {
      setState(() => _error = 'Type the dish first, e.g. "Chicken Inasal".');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _drafting = true;
      _error = null;
    });
    try {
      final r = await generateRecipe(ask);
      if (!mounted) return;
      setState(() => _fill(r));
      _toast(context, 'Gemini drafted ${r.name}. Check every amount and step before publishing.');
    } on AiRecipeError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _drafting = false);
    }
  }

  Future<void> _pickPhoto() => _pickAndUpload(maxSide: 1600, uploading: (on) => _uploading = on, done: (url) => _image = url);

  /// An ingredient's own picture (smaller: it's shown as a thumbnail).
  Future<void> _pickIngredientPhoto(_IngredientFields ing) => _pickAndUpload(maxSide: 600, uploading: (on) => ing.uploading = on, done: (url) => ing.image = url);

  /// A photo for the ingredient's substitute (same size as an ingredient's).
  Future<void> _pickAlternativePhoto(_IngredientFields ing) => _pickAndUpload(maxSide: 600, uploading: (on) => ing.altUploading = on, done: (url) => ing.altImage = url);

  Future<void> _pickAndUpload({required double maxSide, required void Function(bool) uploading, required void Function(String url) done}) async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: maxSide, maxHeight: maxSide, imageQuality: 88);
    if (picked == null || !mounted) return;
    setState(() {
      uploading(true);
      _error = null;
    });
    try {
      // Always a JPEG, whatever the gallery gave us
      final jpeg = await compute(_toJpeg, await picked.readAsBytes());
      if (jpeg == null) throw const CloudError("That photo couldn't be read.");
      final url = await Cloud.uploadRecipePhoto(_id, jpeg);
      if (mounted) setState(() => done(url));
    } on CloudError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Upload failed: $e');
    } finally {
      if (mounted) setState(() => uploading(false));
    }
  }

  Recipe? _build() {
    final steps = [
      for (final s in _steps)
        if (s.text.trim().isNotEmpty) s.text.trim(),
    ];
    final ingredients = [
      for (final (n, i) in _ingredients.indexed)
        if (i.name.text.trim().isNotEmpty)
          Ingredient(
            id: i.id ?? 'n${n + 1}',
            name: i.name.text.trim(),
            amount: i.amount.text.trim(),
            image: i.image.isNotEmpty ? i.image : photoForIngredient(i.name.text),
            alternative: i.alternative.text.trim().isEmpty ? null : i.alternative.text.trim(),
            alternativeImage: i.alternative.text.trim().isEmpty || i.altImage.isEmpty ? null : i.altImage,
          ),
    ];
    if (_name.text.trim().isEmpty) return _fail('Give the recipe a name.');
    if (ingredients.isEmpty) return _fail('Add at least one ingredient.');
    if (steps.isEmpty) return _fail('Add at least one step.');
    final base = _base;
    // The Filipino version only still fits if the English steps weren't changed
    final sameSteps = base != null && base.steps.length == steps.length && [for (final (i, s) in steps.indexed) s == base.steps[i]].every((x) => x);
    return Recipe(
      id: _id,
      name: _name.text.trim(),
      tagalog: _tagalog.text.trim().isEmpty ? null : _tagalog.text.trim(),
      image: _image,
      category: _category,
      difficulty: _difficulty,
      prepTime: int.tryParse(_prep.text.trim()) ?? 0,
      cookTime: int.tryParse(_cook.text.trim()) ?? 0,
      servings: (int.tryParse(_servings.text.trim()) ?? 4).clamp(1, 50),
      description: _description.text.trim(),
      ingredients: ingredients,
      steps: steps,
      tips: [
        for (final t in _tips)
          if (t.text.trim().isNotEmpty) t.text.trim(),
      ],
      tags: [
        for (final t in _tags.text.split(','))
          if (t.trim().isNotEmpty) t.trim(),
      ],
      region: _region.text.trim().isEmpty ? 'Nationwide' : _region.text.trim(),
      island: _island,
      source: RecipeSource.official,
      nutrition: base == null ? null : nutritionOf(base),
      fil: sameSteps ? filFor(base) : null,
      aliases: base?.aliases ?? const [],
    );
  }

  Recipe? _fail(String message) {
    setState(() => _error = message);
    return null;
  }

  Future<void> _publish() async {
    FocusScope.of(context).unfocus();
    final r = _build();
    if (r == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Cloud.publishRecipe(r);
      if (!mounted) return;
      _toast(context, widget.reviewing ? '${r.name} is approved and live for everyone.' : '${r.name} is published.');
      Navigator.of(context).pop(true);
    } on CloudError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove() async {
    final r = widget.recipe;
    if (r == null) return;
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text('Remove ${r.name}?'),
        content: Text(r.source == RecipeSource.builtIn ? 'It disappears from the app for everyone. You can restore it later.' : 'It is deleted for everyone.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.of(context).pop(true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await Cloud.removeRecipe(r);
      if (!mounted) return;
      _toast(context, '${r.name} was removed.');
      Navigator.of(context).pop(true);
    } on CloudError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  // --- Pieces -----------------------------------------------------------------

  /// A photo thumbnail with a camera badge; tap to choose a new photo.
  Widget _photoButton({required double size, required String label, required String image, required bool uploading, VoidCallback? onTap}) => Tap(
    scale: 0.92,
    label: label,
    onTap: onTap,
    child: SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(size / 4),
            child: RecipeImage(image, width: size, height: size),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: Box(
              width: size * 0.42,
              height: size * 0.42,
              radius: size * 0.21,
              color: Colors.black.withValues(alpha: 0.55),
              alignment: Alignment.center,
              child: uploading
                  ? SizedBox(
                      width: size * 0.23,
                      height: size * 0.23,
                      child: const CircularProgressIndicator(strokeWidth: 1.5, color: Colors.white),
                    )
                  : Icon(LucideIcons.camera, size: size * 0.23, color: Colors.white),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController c, String hint, {int lines = 1, TextInputType? keyboard, ValueChanged<String>? onSubmit, ValueChanged<String>? onChanged}) {
    final p = context.palette;
    return TextField(
      controller: c,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 4,
      keyboardType: keyboard ?? (lines > 1 ? TextInputType.multiline : TextInputType.text),
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: onSubmit,
      onChanged: onChanged,
      style: ts(15, height: 1.4),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: p.isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7),
        hintText: hint,
        hintStyle: ts(15, color: p.textFaint),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6, top: 12),
    child: Text(
      text,
      style: ts(12.5, weight: FontWeight.w600, color: context.palette.textSubtle),
    ),
  );

  Widget _choices(List<String> values, String selected, ValueChanged<String> onPick) {
    final p = context.palette;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          Tap(
            scale: 0.94,
            label: v,
            onTap: () => setState(() => onPick(v)),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(color: v == selected ? p.text : (p.isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7)), borderRadius: BorderRadius.circular(999)),
              child: Text(
                v,
                style: ts(13, weight: FontWeight.w600, color: v == selected ? p.bg : p.textMuted),
              ),
            ),
          ),
      ],
    );
  }

  Widget _card(String title, List<Widget> children, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
    child: Glass(
      radius: 22,
      blur: 0,
      elevation: 1,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: ts(17, weight: FontWeight.w700, spacing: -0.3)),
              ),
              ?trailing,
            ],
          ),
          ...children,
        ],
      ),
    ),
  );

  Widget _iconButton(IconData icon, String label, VoidCallback? onTap, {Color? color}) {
    final p = context.palette;
    return Tap(
      scale: 0.85,
      label: label,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 18, color: onTap == null ? p.textFaint.withValues(alpha: 0.4) : (color ?? p.textSubtle)),
      ),
    );
  }

  Widget _addButton(String text, VoidCallback onTap) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Tap(
        scale: 0.97,
        label: text,
        onTap: onTap,
        child: Row(
          children: [
            Icon(LucideIcons.circlePlus, size: 20, color: p.primary),
            const SizedBox(width: 8),
            Text(
              text,
              style: ts(14.5, weight: FontWeight.w600, color: p.primaryText),
            ),
          ],
        ),
      ),
    );
  }

  /// Move or delete one step or tip, from its ⋯ button.
  Future<void> _lineMenu(List<TextEditingController> list, int i, String what) => showCupertinoModalPopup<void>(
    context: context,
    builder: (sheet) => CupertinoActionSheet(
      title: Text('$what ${i + 1}'),
      actions: [
        if (i > 0)
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(sheet).pop();
              setState(() => list.insert(i - 1, list.removeAt(i)));
            },
            child: const Text('Move up'),
          ),
        if (i < list.length - 1)
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(sheet).pop();
              setState(() => list.insert(i + 1, list.removeAt(i)));
            },
            child: const Text('Move down'),
          ),
        CupertinoActionSheetAction(
          isDestructiveAction: true,
          onPressed: () {
            Navigator.of(sheet).pop();
            setState(() => list.removeAt(i).dispose());
          },
          child: Text('Delete ${what.toLowerCase()}'),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(), child: const Text('Cancel')),
    ),
  );

  /// A numbered list of text (steps or tips), each with one ⋯ button to move or delete it.
  List<Widget> _lines(List<TextEditingController> list, String hint, String what) => [
    for (final (i, c) in list.indexed)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 9, right: 10),
              child: Box(
                width: 24,
                height: 24,
                radius: 12,
                color: context.palette.primarySoft,
                alignment: Alignment.center,
                child: Text(
                  '${i + 1}',
                  style: ts(12, weight: FontWeight.w700, color: context.palette.primaryText),
                ),
              ),
            ),
            Expanded(child: _field(c, hint, lines: 2)),
            Padding(padding: const EdgeInsets.only(top: 4, left: 2), child: _iconButton(LucideIcons.ellipsisVertical, 'More for $what ${i + 1}', () => _lineMenu(list, i, what))),
          ],
        ),
      ),
  ];

  // --- Ingredients: a tidy list; each one is edited in its own sheet -----------

  Widget _ingredientRow(int i, _IngredientFields ing) {
    final p = context.palette;
    final name = ing.name.text.trim();
    final amount = ing.amount.text.trim();
    final alt = ing.alternative.text.trim();
    return Tap(
      scale: 0.98,
      label: 'Edit ${name.isEmpty ? 'ingredient' : name}',
      onTap: () => _editIngredient(ing),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(10), child: RecipeImage(ing.image.isNotEmpty ? ing.image : photoForIngredient(ing.name.text), width: 40, height: 40)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.isEmpty ? 'New ingredient' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(14.5, weight: FontWeight.w500, color: name.isEmpty ? p.textFaint : p.text),
                  ),
                  if (amount.isNotEmpty || alt.isNotEmpty)
                    Text(
                      [if (amount.isNotEmpty) amount, if (alt.isNotEmpty) 'or $alt'].join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(12.5, color: p.textSubtle),
                    ),
                ],
              ),
            ),
            if (ing.uploading || ing.altUploading) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) else Icon(LucideIcons.pencil, size: 15, color: p.textFaint),
          ],
        ),
      ),
    );
  }

  /// Adds a blank ingredient and opens it; it's dropped again if it's left without a name.
  Future<void> _addIngredient() async {
    final ing = _IngredientFields();
    setState(() => _ingredients.add(ing));
    await _editIngredient(ing, isNew: true);
  }

  Future<void> _editIngredient(_IngredientFields ing, {bool isNew = false}) async {
    final p = context.palette;
    var deleted = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) {
          // Runs a photo pick, then redraws the sheet too (the editor redraws itself)
          Future<void> pick(Future<void> Function(_IngredientFields) picker) async {
            final run = picker(ing);
            setSheet(() {});
            await run;
            if (sheet.mounted) setSheet(() {});
          }

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
            child: Glass(
              radius: 28,
              elevation: 3,
              fill: p.isDark ? const Color(0xFF1C1C1E) : Colors.white,
              padding: EdgeInsets.fromLTRB(20, 10, 20, MediaQuery.paddingOf(sheet).bottom + 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: Box(width: 36, height: 5, radius: 3, color: p.textFaint.withValues(alpha: 0.4))),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(isNew ? 'Add ingredient' : 'Edit ingredient', style: ts(18, weight: FontWeight.w700, spacing: -0.3)),
                      ),
                      Tap(
                        scale: 0.94,
                        label: 'Done',
                        onTap: () => Navigator.of(sheet).pop(),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(
                            'Done',
                            style: ts(15, weight: FontWeight.w600, color: p.primaryText),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _photoButton(
                        size: 64,
                        label: 'Change ingredient photo',
                        image: ing.image.isNotEmpty ? ing.image : photoForIngredient(ing.name.text),
                        uploading: ing.uploading,
                        onTap: ing.uploading ? null : () => pick(_pickIngredientPhoto),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _field(ing.name, 'Name, e.g. Chicken leg quarters', onChanged: (_) => setSheet(() {})),
                            const SizedBox(height: 8),
                            _field(ing.amount, 'Amount, e.g. 1 kg'),
                          ],
                        ),
                      ),
                    ],
                  ),
                  _label('SUBSTITUTE (OPTIONAL)'),
                  Row(
                    children: [
                      _photoButton(
                        size: 44,
                        label: 'Change substitute photo',
                        image: ing.altImage.isNotEmpty ? ing.altImage : (alternativeImage(ing.alternative.text) ?? ''),
                        uploading: ing.altUploading,
                        onTap: ing.altUploading ? null : () => pick(_pickAlternativePhoto),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: _field(ing.alternative, 'e.g. Salt', onChanged: (_) => setSheet(() {}))),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Tap(
                    scale: 0.97,
                    label: 'Delete ingredient',
                    onTap: () {
                      deleted = true;
                      Navigator.of(sheet).pop();
                    },
                    child: Box(
                      radius: 14,
                      color: p.dangerSoft,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(LucideIcons.trash2, size: 16, color: p.danger),
                          const SizedBox(width: 8),
                          Text(
                            'Delete ingredient',
                            style: ts(14.5, weight: FontWeight.w600, color: p.danger),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted) return;
    // Deleted, or a new one left blank: take it out of the recipe
    if (deleted || (isNew && ing.name.text.trim().isEmpty && !ing.uploading)) {
      setState(() => _ingredients.remove(ing));
      ing.dispose();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pad = MediaQuery.paddingOf(context);
    final r = widget.recipe;
    final busy = _saving || _drafting || _uploading || _ingredients.any((i) => i.uploading);
    final topButtons = Row(
      children: [
        HeaderButton(icon: LucideIcons.chevronLeft, onTap: () => Navigator.of(context).pop(), label: 'Back'),
        const Spacer(),
        if (r != null && !widget.reviewing) HeaderButton(icon: LucideIcons.trash2, onTap: busy ? null : _remove, label: 'Remove recipe'),
      ],
    );
    return Scaffold(
      backgroundColor: p.bg,
      body: ScrollBackBar(
        buttons: topButtons,
        child: GlassBackdrop(
          child: Stack(
            children: [
              ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.only(bottom: pad.bottom + 110),
                children: [
                  PageHeader(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        topButtons,
                        const SizedBox(height: 14),
                        LargeTitle(widget.reviewing ? 'Review' : (r == null ? 'New recipe' : 'Edit recipe'), caption: widget.reviewing ? 'AI recipe from a cook' : 'Admin'),
                      ],
                    ),
                  ),

                  if (widget.reviewing)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 0, 20, 16),
                      child: _AiWarning('Gemini wrote this for a cook. Check every amount, time and doneness cue, fix anything off, add a photo, then publish it for everyone.'),
                    ),

                  // Gemini drafts it
                  if (!_showAi)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      child: Tap(
                        scale: 0.98,
                        label: 'Redo with AI',
                        onTap: () => setState(() => _showAi = true),
                        child: Glass(
                          radius: 18,
                          blur: 0,
                          elevation: 1,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                          child: Row(
                            children: [
                              Icon(LucideIcons.sparkles, size: 17, color: p.primaryText),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text('Redo with AI', style: ts(14.5, weight: FontWeight.w600)),
                              ),
                              Icon(LucideIcons.chevronDown, size: 16, color: p.textFaint),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    _card('Draft with AI', [
                      const SizedBox(height: 4),
                      const _Hint('Name the dish (and any notes). Gemini fills in everything below, in English and Filipino. You check it before it goes live.'),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: _field(_ask, 'e.g. Chicken Inasal, Bacolod style', onSubmit: (_) => _draft())),
                          const SizedBox(width: 10),
                          Tap(
                            scale: 0.92,
                            label: 'Draft with AI',
                            onTap: busy ? null : _draft,
                            child: Box(
                              height: 42,
                              radius: 12,
                              gradient: brandGradient,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              alignment: Alignment.center,
                              child: _drafting
                                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                  : const Icon(LucideIcons.sparkles, size: 18, color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                      if (!aiRecipesAvailable) ...[const SizedBox(height: 8), Text('Sign in (with Firebase set up) to use Gemini.', style: ts(12.5, color: p.danger))],
                    ]),

                  // Photo
                  _card('Photo', [
                    const SizedBox(height: 10),
                    Tap(
                      scale: 0.98,
                      label: 'Choose a photo',
                      onTap: busy ? null : _pickPhoto,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: AspectRatio(
                          aspectRatio: 16 / 10,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RecipeImage(_image),
                              Align(
                                alignment: Alignment.bottomCenter,
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Glass(
                                    radius: 999,
                                    elevation: 0,
                                    fill: Colors.black.withValues(alpha: 0.35),
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (_uploading)
                                          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                        else
                                          const Icon(LucideIcons.imagePlus, size: 15, color: Colors.white),
                                        const SizedBox(width: 6),
                                        Text(
                                          _uploading ? 'Uploading…' : (_image.isEmpty ? 'Choose a photo' : 'Change photo'),
                                          style: ts(13, weight: FontWeight.w600, color: Colors.white),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ]),

                  // The basics
                  _card('Details', [
                    _label('NAME'),
                    _field(_name, 'Chicken Inasal'),
                    _label('TAGALOG NAME'),
                    _field(_tagalog, 'Inasal na Manok'),
                    _label('DESCRIPTION'),
                    _field(_description, 'One or two sentences about the dish', lines: 2),
                    _label('CATEGORY'),
                    _choices(_categories, _category, (v) => _category = v),
                    _label('DIFFICULTY'),
                    _choices(_difficulties, _difficulty, (v) => _difficulty = v),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _label('PREP (MIN)'),
                              _field(_prep, '15', keyboard: TextInputType.number),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _label('COOK (MIN)'),
                              _field(_cook, '40', keyboard: TextInputType.number),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _label('SERVINGS'),
                              _field(_servings, '4', keyboard: TextInputType.number),
                            ],
                          ),
                        ),
                      ],
                    ),
                    _label('TAGS (COMMA-SEPARATED)'),
                    _field(_tags, 'Ilonggo, Grilled, Dinner'),
                  ]),

                  // Ingredients
                  _card('Ingredients', [
                    const SizedBox(height: 4),
                    for (final (i, ing) in _ingredients.indexed) ...[if (i > 0) Divider(height: 1, thickness: 0.6, color: p.divider), _ingredientRow(i, ing)],
                    _addButton('Add ingredient', _addIngredient),
                  ], trailing: Text('${_ingredients.length}', style: ts(14, color: p.textSubtle))),

                  // Steps
                  _card('Step by step', [
                    const SizedBox(height: 4),
                    const _Hint('One action per step, with how long and what to look for ("until golden brown"). KusinAI reads them aloud and sets timers from them.'),
                    ..._lines(_steps, 'Describe this step', 'Step'),
                    _addButton('Add step', () => setState(() => _steps.add(TextEditingController()))),
                  ]),

                  // Tips
                  _card('Tips', [..._lines(_tips, 'A tip from the kitchen', 'Tip'), _addButton('Add tip', () => setState(() => _tips.add(TextEditingController())))]),

                  if (_base?.fil != null || (_base != null && filFor(_base!) != null))
                    const Padding(
                      padding: EdgeInsets.fromLTRB(36, 0, 36, 16),
                      child: _Hint(
                        'The Filipino version is kept as long as the steps stay the same. If you change the steps, KusinAI reads them in English until they are translated again (Draft with AI translates).',
                      ),
                    ),
                ],
              ),

              // Publish, always in reach
              Positioned(
                left: 20,
                right: 20,
                bottom: pad.bottom + 16,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Glass(
                          radius: 16,
                          elevation: 2,
                          fill: p.dangerSoft,
                          padding: const EdgeInsets.all(12),
                          child: Text(_error!, style: ts(13.5, color: p.danger, height: 1.4)),
                        ),
                      ),
                    Tap(
                      scale: 0.97,
                      label: widget.reviewing ? 'Approve and publish' : 'Publish',
                      onTap: busy ? null : _publish,
                      child: Box(
                        radius: 20,
                        gradient: brandGradient,
                        shadows: shadow(4, Brand.accent),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_saving)
                              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                            else
                              const Icon(LucideIcons.cloudUpload, size: 20, color: Colors.white),
                            const SizedBox(width: 10),
                            Text(
                              widget.reviewing ? 'Approve and publish' : 'Publish',
                              style: ts(16, weight: FontWeight.w600, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Written by AI, not yet checked" — on AI recipes, so cooks know to use their judgement.
class _AiWarning extends StatelessWidget {
  const _AiWarning(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => AiNotice(text: text);
}

/// The notice on AI recipes (used here and on the recipe page).
class AiNotice extends StatelessWidget {
  const AiNotice({super.key, required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Glass(
      radius: 20,
      blur: 0,
      elevation: 1,
      fill: p.accentSoft,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.sparkles, size: 18, color: p.accentText),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text, style: ts(13, color: p.textMuted, height: 1.5)),
              ),
            ],
          ),
          if (action != null) ...[const SizedBox(height: 10), action!],
        ],
      ),
    );
  }
}
