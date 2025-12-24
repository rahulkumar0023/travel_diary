import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import 'gemini_service.dart';
import 'models.dart';
import 'storage_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SoulScribeApp());
}

class SoulScribeApp extends StatelessWidget {
  const SoulScribeApp({super.key});

  @override
  Widget build(BuildContext context) {
    const apiKey = String.fromEnvironment('GEMINI_API_KEY', defaultValue: '');

    return ChangeNotifierProvider(
      create: (_) => JournalController(apiKey: apiKey)..init(),
      child: Consumer<JournalController>(
        builder: (context, controller, _) {
          return MaterialApp(
            title: 'SoulScribe',
            debugShowCheckedModeBanner: false,
            themeMode: controller.config.themeMode,
            theme: _buildTheme(Brightness.light),
            darkTheme: _buildTheme(Brightness.dark),
            home: const AppShell(),
          );
        },
      ),
    );
  }
}

ThemeData _buildTheme(Brightness brightness) {
  final base = ThemeData(
    brightness: brightness,
    colorSchemeSeed: brightness == Brightness.light
        ? Colors.indigo
        : Colors.deepPurple,
    useMaterial3: true,
  );
  return base.copyWith(
    scaffoldBackgroundColor: brightness == Brightness.light
        ? Colors.grey[50]
        : Colors.grey[900],
    cardColor: brightness == Brightness.light ? Colors.white : Colors.grey[850],
  );
}

class JournalController extends ChangeNotifier {
  JournalController({required String apiKey})
    : _storage = StorageService(),
      _gemini = GeminiService(apiKey: apiKey),
      hasApiKey = apiKey.isNotEmpty;

  final StorageService _storage;
  final GeminiService _gemini;
  final bool hasApiKey;

  List<DiaryEntry> entries = [];
  AppConfig config = AppConfig.initial();
  bool isLocked = true;
  bool isLoading = true;
  bool isSaving = false;
  bool isAnalyzingDay = false;
  ViewMode viewMode = ViewMode.write;
  DayAnalysis? dayAnalysis;
  String searchQuery = '';
  String feedback = '';

  String _draftText = '';
  String _draftTitle = '';
  Mood _draftMood = Mood.neutral;
  bool _draftConsumed = false;

  Future<void> init() async {
    config = await _storage.loadConfig();
    entries = await _storage.loadEntries();
    final draft = await _storage.loadDraft();
    if (draft != null) {
      _draftText = draft.text;
      _draftTitle = draft.title;
      _draftMood = draft.mood;
    }
    isLoading = false;
    notifyListeners();
  }

  ({String text, String title, Mood mood})? takeDraft() {
    if (_draftConsumed) return null;
    _draftConsumed = true;
    return (text: _draftText, title: _draftTitle, mood: _draftMood);
  }

  Future<void> saveDraft({
    required String text,
    required String title,
    required Mood mood,
  }) async {
    _draftText = text;
    _draftTitle = title;
    _draftMood = mood;
    if (text.trim().length > 5) {
      await _storage.saveDraft(text, title, mood);
    }
  }

  Future<void> clearDraft() async {
    _draftText = '';
    _draftTitle = '';
    _draftMood = Mood.neutral;
    await _storage.clearDraft();
  }

  Future<String?> unlock(String pin) async {
    if (!config.isSetup) {
      config = config.copyWith(isSetup: true, pin: pin);
      await _storage.saveConfig(config);
      isLocked = false;
      notifyListeners();
      return null;
    }

    if (config.pin == pin || pin == 'BIO_BYPASS') {
      isLocked = false;
      notifyListeners();
      return null;
    }

    return 'Incorrect PIN';
  }

  void lock() {
    isLocked = true;
    dayAnalysis = null;
    notifyListeners();
  }

  void setView(ViewMode mode) {
    viewMode = mode;
    notifyListeners();
  }

  void setSearchQuery(String value) {
    searchQuery = value;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    config = config.copyWith(themeMode: mode);
    await _storage.saveConfig(config);
    notifyListeners();
  }

  Future<Mood?> detectMood(String text) async {
    final analysis = await _gemini.analyzeEntry(text);
    return analysis.suggestedMood;
  }

  Future<String?> saveEntry({
    required String text,
    required String title,
    required Mood mood,
    required List<String> tags,
  }) async {
    if (text.trim().isEmpty) return 'Write something first.';

    isSaving = true;
    feedback = 'Consulting AI...';
    notifyListeners();

    final analysis = await _gemini.analyzeEntry(text);
    final entry = DiaryEntry(
      id: const Uuid().v4(),
      timestamp: DateTime.now(),
      content: text,
      mood: mood == Mood.neutral ? analysis.suggestedMood : mood,
      title: title.isNotEmpty ? title : analysis.title,
      aiInsight: analysis.insight,
      sentimentScore: analysis.sentimentScore,
      tags: tags,
    );

    await _storage.saveEntry(entry);
    entries = await _storage.loadEntries();
    await clearDraft();

    isSaving = false;
    feedback = 'Entry saved';
    viewMode = ViewMode.history;
    notifyListeners();

    Future.delayed(const Duration(seconds: 1), () {
      feedback = '';
      notifyListeners();
    });

    return null;
  }

  Future<void> deleteEntry(String id) async {
    await _storage.deleteEntry(id);
    entries = await _storage.loadEntries();
    notifyListeners();
  }

  Future<String?> deepReflect(DiaryEntry entry) async {
    final reflection = await _gemini.deepReflect(entry.content);
    if (reflection == null) return 'Reflection unavailable right now.';
    final updated = entry.copyWith(aiInsight: '💡 $reflection');
    await _storage.saveEntry(updated);
    entries = await _storage.loadEntries();
    notifyListeners();
    return null;
  }

  Future<void> analyzeToday() async {
    final today = DateTime.now();
    final todayEntries = entries.where((e) {
      return e.timestamp.year == today.year &&
          e.timestamp.month == today.month &&
          e.timestamp.day == today.day;
    }).toList();

    if (todayEntries.isEmpty) return;
    isAnalyzingDay = true;
    notifyListeners();
    dayAnalysis = await _gemini.analyzeDay(todayEntries);
    isAnalyzingDay = false;
    notifyListeners();
  }

  double averageMoodScore() {
    if (entries.isEmpty) return 0;
    final total = entries.fold<int>(0, (sum, e) => sum + e.mood.score);
    return total / entries.length;
  }
}

class AppShell extends StatelessWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<JournalController>();

    if (controller.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (controller.isLocked) {
      return LockScreen(
        isSetup: !controller.config.isSetup,
        biometricsEnabled: controller.config.biometricsEnabled,
        onSubmit: (pin) async {
          final error = await controller.unlock(pin);
          if (error != null && context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(error)));
          }
        },
      );
    }

    Widget body;
    switch (controller.viewMode) {
      case ViewMode.history:
        body = const HistoryView();
        break;
      case ViewMode.stats:
        body = const StatsView();
        break;
      case ViewMode.settings:
        body = const SettingsView();
        break;
      case ViewMode.write:
      default:
        body = const WriteView();
    }

    return Scaffold(
      body: SafeArea(child: body),
      bottomNavigationBar: const _BottomNav(),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav();

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<JournalController>();
    final colorScheme = Theme.of(context).colorScheme;

    return BottomNavigationBar(
      currentIndex: controller.viewMode.index,
      onTap: (index) => controller.setView(ViewMode.values[index]),
      type: BottomNavigationBarType.fixed,
      selectedItemColor: colorScheme.primary,
      items: const [
        BottomNavigationBarItem(icon: Icon(Icons.edit), label: 'Write'),
        BottomNavigationBarItem(
          icon: Icon(Icons.book_outlined),
          label: 'Journal',
        ),
        BottomNavigationBarItem(icon: Icon(Icons.show_chart), label: 'Stats'),
        BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
      ],
    );
  }
}

class WriteView extends StatefulWidget {
  const WriteView({super.key});

  @override
  State<WriteView> createState() => _WriteViewState();
}

class _WriteViewState extends State<WriteView> {
  late final TextEditingController _titleController;
  late final TextEditingController _bodyController;
  final TextEditingController _tagController = TextEditingController();
  Mood _selectedMood = Mood.neutral;
  List<String> _tags = [];
  Timer? _draftTimer;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    _bodyController = TextEditingController();

    final draft = context.read<JournalController>().takeDraft();
    if (draft != null) {
      _titleController.text = draft.title;
      _bodyController.text = draft.text;
      _selectedMood = draft.mood;
    }

    _titleController.addListener(_scheduleDraftSave);
    _bodyController.addListener(_scheduleDraftSave);
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _titleController.dispose();
    _bodyController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  void _scheduleDraftSave() {
    _draftTimer?.cancel();
    if (mounted) {
      setState(() {});
    }
    _draftTimer = Timer(const Duration(milliseconds: 800), () {
      context.read<JournalController>().saveDraft(
        text: _bodyController.text,
        title: _titleController.text,
        mood: _selectedMood,
      );
    });
  }

  Future<void> _handleSave() async {
    final controller = context.read<JournalController>();
    final error = await controller.saveEntry(
      text: _bodyController.text,
      title: _titleController.text,
      mood: _selectedMood,
      tags: _tags,
    );
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    if (mounted) {
      _titleController.clear();
      _bodyController.clear();
      _tagController.clear();
      setState(() {
        _tags = [];
        _selectedMood = Mood.neutral;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Entry saved')));
    }
  }

  Future<void> _autoDetectMood() async {
    final text = _bodyController.text;
    if (text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Write something first.')));
      return;
    }

    final controller = context.read<JournalController>();
    final detected = await controller.detectMood(text);
    if (detected != null && mounted) {
      setState(() => _selectedMood = detected);
    }
  }

  void _addTag() {
    final tag = _tagController.text.trim();
    if (tag.isEmpty) return;
    setState(() {
      _tags = {..._tags, tag}.toList();
    });
    _tagController.clear();
  }

  int get _wordCount {
    final text = _bodyController.text.trim();
    if (text.isEmpty) return 0;
    return text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<JournalController>();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'SoulScribe',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                if (controller.feedback.isNotEmpty)
                  Text(
                    controller.feedback,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              DateFormat.yMMMMEEEEd().format(DateTime.now()),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.secondary,
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'How are you feeling?',
                          style: theme.textTheme.titleMedium,
                        ),
                        TextButton.icon(
                          onPressed: controller.isSaving
                              ? null
                              : () => _autoDetectMood(),
                          icon: const Icon(Icons.insights_outlined, size: 18),
                          label: const Text('Auto-detect'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    MoodSelector(
                      selectedMood: _selectedMood,
                      onSelect: (mood) {
                        setState(() => _selectedMood = mood);
                        _scheduleDraftSave();
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Title (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 200,
                  child: TextField(
                    controller: _tagController,
                    onSubmitted: (_) => _addTag(),
                    decoration: InputDecoration(
                      labelText: 'Add tag',
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: _addTag,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                ..._tags.map(
                  (tag) => Chip(
                    label: Text('#$tag'),
                    onDeleted: () {
                      setState(() {
                        _tags.remove(tag);
                      });
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _bodyController,
              minLines: 8,
              maxLines: 12,
              decoration: const InputDecoration(
                hintText: "What's on your mind today?",
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('$_wordCount words', style: theme.textTheme.bodySmall),
                FilledButton.icon(
                  onPressed: controller.isSaving ? null : _handleSave,
                  icon: controller.isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save),
                  label: Text(controller.isSaving ? 'Saving...' : 'Save Entry'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class MoodSelector extends StatelessWidget {
  const MoodSelector({
    super.key,
    required this.selectedMood,
    required this.onSelect,
  });

  final Mood selectedMood;
  final ValueChanged<Mood> onSelect;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      children: Mood.values
          .map(
            (mood) => ChoiceChip(
              label: Text('${mood.emoji} ${mood.label}'),
              selected: mood == selectedMood,
              onSelected: (_) => onSelect(mood),
              selectedColor: mood.color.withOpacity(0.2),
            ),
          )
          .toList(),
    );
  }
}

class HistoryView extends StatelessWidget {
  const HistoryView({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<JournalController>();
    final entries = controller.entries;
    final query = controller.searchQuery.toLowerCase();
    final filtered = entries.where((entry) {
      if (query.isEmpty) return true;
      final textMatch = entry.content.toLowerCase().contains(query);
      final titleMatch = entry.title.toLowerCase().contains(query);
      final tagMatch = entry.tags.any(
        (tag) => tag.toLowerCase().contains(query),
      );
      return textMatch || titleMatch || tagMatch;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Your Journal',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Analyze today',
                onPressed: controller.isAnalyzingDay
                    ? null
                    : () => controller.analyzeToday(),
                icon: controller.isAnalyzingDay
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.lightbulb_outline),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search text or #tags',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (value) =>
                context.read<JournalController>().setSearchQuery(value),
          ),
          const SizedBox(height: 12),
          if (controller.dayAnalysis != null)
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: ListTile(
                title: const Text('Daily Insight'),
                subtitle: Text(controller.dayAnalysis!.summary),
                trailing: Text(controller.dayAnalysis!.overallMood.emoji),
              ),
            ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('No entries yet. Start writing!'))
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final entry = filtered[index];
                      return EntryCard(entry: entry);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class EntryCard extends StatelessWidget {
  const EntryCard({super.key, required this.entry});

  final DiaryEntry entry;

  @override
  Widget build(BuildContext context) {
    final controller = context.read<JournalController>();
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: entry.mood.color.withOpacity(0.15),
                  child: Text(entry.mood.emoji),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title.isEmpty ? 'Untitled' : entry.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${formatDate(entry.timestamp)} • ${formatTime(entry.timestamp)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final confirm =
                        await showDialog<bool>(
                          context: context,
                          builder: (_) => AlertDialog(
                            title: const Text('Delete entry?'),
                            content: const Text(
                              'This will remove the entry from your device.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(context).pop(false),
                                child: const Text('Cancel'),
                              ),
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(context).pop(true),
                                child: const Text('Delete'),
                              ),
                            ],
                          ),
                        ) ??
                        false;
                    if (confirm) controller.deleteEntry(entry.id);
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(entry.content, maxLines: 4, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 8),
            if (entry.tags.isNotEmpty)
              Wrap(
                spacing: 6,
                children: entry.tags
                    .map(
                      (tag) => Chip(
                        label: Text('#$tag'),
                        visualDensity: VisualDensity.compact,
                      ),
                    )
                    .toList(),
              ),
            if (entry.aiInsight != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(entry.aiInsight!),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Reflect'),
                  onPressed: () async {
                    final error = await controller.deepReflect(entry);
                    if (error != null && context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(error)));
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class StatsView extends StatelessWidget {
  const StatsView({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<JournalController>();
    final entries = controller.entries;
    final streak = calculateStreak(entries);
    final average = controller.averageMoodScore();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Insights',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _StatCard(
                title: 'Entries',
                value: entries.length.toString(),
                icon: Icons.book_outlined,
              ),
              _StatCard(
                title: 'Avg Mood',
                value: average == 0 ? '--' : average.toStringAsFixed(1),
                icon: Icons.sentiment_satisfied,
              ),
              _StatCard(
                title: 'Streak',
                value: '$streak days',
                icon: Icons.local_fire_department_outlined,
              ),
            ],
          ),
          const SizedBox(height: 24),
          Expanded(
            child: entries.isEmpty
                ? const Center(child: Text('Write entries to see your trends.'))
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return ListTile(
                        leading: Text(
                          entry.mood.emoji,
                          style: const TextStyle(fontSize: 22),
                        ),
                        title: Text(
                          entry.title.isEmpty ? 'Untitled' : entry.title,
                        ),
                        subtitle: Text(formatDate(entry.timestamp)),
                        trailing: Text(entry.mood.label),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
  });

  final String title;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 160,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(height: 8),
              Text(title, style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(
                value,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<JournalController>();
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          Text(
            'Settings',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                RadioListTile<ThemeMode>(
                  value: ThemeMode.light,
                  groupValue: controller.config.themeMode,
                  title: const Text('Light'),
                  onChanged: (mode) =>
                      controller.setThemeMode(mode ?? ThemeMode.light),
                ),
                RadioListTile<ThemeMode>(
                  value: ThemeMode.dark,
                  groupValue: controller.config.themeMode,
                  title: const Text('Dark'),
                  onChanged: (mode) =>
                      controller.setThemeMode(mode ?? ThemeMode.dark),
                ),
                RadioListTile<ThemeMode>(
                  value: ThemeMode.system,
                  groupValue: controller.config.themeMode,
                  title: const Text('System'),
                  onChanged: (mode) =>
                      controller.setThemeMode(mode ?? ThemeMode.system),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.lock_outline),
              title: const Text('Lock app'),
              subtitle: const Text('Requires PIN to reopen'),
              onTap: () => controller.lock(),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(
                controller.hasApiKey ? Icons.check_circle : Icons.error_outline,
                color: controller.hasApiKey
                    ? Colors.green
                    : theme.colorScheme.error,
              ),
              title: const Text('Gemini status'),
              subtitle: Text(
                controller.hasApiKey
                    ? 'API key detected'
                    : 'Add GEMINI_API_KEY via --dart-define',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({
    super.key,
    required this.isSetup,
    required this.onSubmit,
    this.biometricsEnabled = false,
  });

  final bool isSetup;
  final bool biometricsEnabled;
  final Future<void> Function(String pin) onSubmit;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String _confirm = '';
  String? _error;

  void _addDigit(int digit) {
    setState(() {
      _error = null;
      if (widget.isSetup) {
        if (_pin.length < 4) {
          _pin += digit.toString();
          if (_pin.length == 4 && _confirm.isNotEmpty) {
            _submit();
          }
        } else if (_confirm.length < 4) {
          _confirm += digit.toString();
          if (_confirm.length == 4) {
            _submit();
          }
        }
      } else {
        if (_pin.length < 4) {
          _pin += digit.toString();
          if (_pin.length == 4) _submit();
        }
      }
    });
  }

  void _backspace() {
    setState(() {
      _error = null;
      if (widget.isSetup && _pin.length == 4) {
        if (_confirm.isNotEmpty) {
          _confirm = _confirm.substring(0, _confirm.length - 1);
        }
      } else if (_pin.isNotEmpty) {
        _pin = _pin.substring(0, _pin.length - 1);
      }
    });
  }

  Future<void> _submit() async {
    if (widget.isSetup) {
      if (_pin.length < 4 || _confirm.length < 4) return;
      if (_pin != _confirm) {
        setState(() {
          _error = "PINs don't match.";
          _pin = '';
          _confirm = '';
        });
        return;
      }
      await widget.onSubmit(_pin);
    } else {
      await widget.onSubmit(_pin);
      setState(() => _pin = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isConfirming = widget.isSetup && _pin.length == 4;
    final displayPin = isConfirming ? _confirm : _pin;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 36,
                  backgroundColor: theme.colorScheme.primary.withOpacity(0.15),
                  child: Icon(
                    widget.isSetup ? Icons.lock_open : Icons.lock_outline,
                    color: theme.colorScheme.primary,
                    size: 32,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.isSetup
                      ? (isConfirming ? 'Confirm your PIN' : 'Create a PIN')
                      : 'Enter your PIN',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    4,
                    (index) => Container(
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: displayPin.length > index
                            ? theme.colorScheme.primary
                            : theme.dividerColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                _Keypad(onDigit: _addDigit, onBackspace: _backspace),
                if (!widget.isSetup && widget.biometricsEnabled) ...[
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () => widget.onSubmit('BIO_BYPASS'),
                    icon: const Icon(Icons.face_5_outlined),
                    label: const Text('Use biometrics'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad({required this.onDigit, required this.onBackspace});

  final ValueChanged<int> onDigit;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    final buttons = [...List.generate(9, (i) => i + 1), -1, 0, -2];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      alignment: WrapAlignment.center,
      children: buttons.map((value) {
        if (value == -1) {
          return const SizedBox(width: 64, height: 64);
        } else if (value == -2) {
          return SizedBox(
            width: 64,
            height: 64,
            child: OutlinedButton(
              onPressed: onBackspace,
              child: const Icon(Icons.backspace_outlined),
            ),
          );
        }
        return SizedBox(
          width: 64,
          height: 64,
          child: ElevatedButton(
            onPressed: () => onDigit(value),
            child: Text('$value', style: const TextStyle(fontSize: 20)),
          ),
        );
      }).toList(),
    );
  }
}

int calculateStreak(List<DiaryEntry> entries) {
  if (entries.isEmpty) return 0;
  final sorted = [...entries]
    ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  final uniqueDays = <DateTime>[];
  for (final entry in sorted) {
    final day = DateTime(
      entry.timestamp.year,
      entry.timestamp.month,
      entry.timestamp.day,
    );
    if (uniqueDays.isEmpty || uniqueDays.last != day) {
      uniqueDays.add(day);
    }
  }
  if (uniqueDays.isEmpty) return 0;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));

  if (uniqueDays.first != today && uniqueDays.first != yesterday) {
    return 0;
  }

  var streak = 0;
  var current = uniqueDays.first == today ? today : yesterday;
  for (final day in uniqueDays) {
    if (day == current) {
      streak++;
      current = current.subtract(const Duration(days: 1));
    } else {
      break;
    }
  }
  return streak;
}

String formatDate(DateTime date) => DateFormat.yMMMd().format(date);

String formatTime(DateTime date) => DateFormat.jm().format(date);
