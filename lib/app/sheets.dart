import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'listener_controller.dart';
import 'run_entry.dart';
import 'run_store.dart';

/// Asks what is being juggled. Returns null if cancelled.
Future<String?> askForPattern(
  BuildContext context,
  RunStore store,
  String initial,
) => showDialog<String>(
  context: context,
  builder: (_) => _PatternDialog(known: store.patterns, initial: initial),
);

class _PatternDialog extends StatefulWidget {
  const _PatternDialog({required this.known, required this.initial});

  final List<String> known;
  final String initial;

  @override
  State<_PatternDialog> createState() => _PatternDialogState();
}

class _PatternDialogState extends State<_PatternDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('What are you juggling?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _text,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '5 balls',
                helperText: 'Best runs are kept per pattern',
              ),
              onSubmitted: (v) => Navigator.pop(context, v),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final p in widget.known.take(8))
                  ActionChip(
                    label: Text(p),
                    onPressed: () => Navigator.pop(context, p),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _text.text),
          child: const Text('Use'),
        ),
      ],
    );
  }
}

Future<void> showEditSheet(
  BuildContext context,
  RunStore store,
  RunEntry run,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _EditSheet(store: store, run: run),
);

class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.store, required this.run});

  final RunStore store;
  final RunEntry run;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final _catches = TextEditingController(text: '${widget.run.catches}');
  late final _pattern = TextEditingController(text: widget.run.pattern);

  @override
  void dispose() {
    _catches.dispose();
    _pattern.dispose();
    super.dispose();
  }

  void _save() {
    final catches = int.tryParse(_catches.text);
    if (catches == null || catches < 1) return;
    widget.store.update(
      widget.run.copyWith(
        catches: catches,
        pattern: _pattern.text.trim(),
        uncertain: false,
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.run.uncertain)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Found by the experimental detection. Check the catches and '
                'save the run to let it count as a best run.',
              ),
            ),
          TextField(
            controller: _catches,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            decoration: const InputDecoration(labelText: 'Catches'),
          ),
          TextField(
            controller: _pattern,
            decoration: const InputDecoration(labelText: 'Pattern'),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _save,
              child: const Text('Save run'),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showSettingsSheet(
  BuildContext context,
  RunStore store,
  ListenerController controller,
) async {
  final before = store.settings;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ListenableBuilder(
      listenable: store,
      builder: (context, _) => _Settings(store: store),
    ),
  );
  // The detector takes its settings when it starts.
  if (!identical(before, store.settings)) await controller.restart();
}

class _Settings extends StatelessWidget {
  const _Settings({required this.store});

  final RunStore store;

  @override
  Widget build(BuildContext context) {
    final s = store.settings;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _choice(
            context,
            'Shortest run to save, in catches',
            {10: '10', 20: '20', 50: '50', 100: '100'},
            s.minCatches,
            (v) => store.setSettings(s.copyWith(minCatches: v)),
          ),
          _choice(
            context,
            'Pause that ends a run',
            {1.0: '1 s', 1.3: '1.3 s', 2.0: '2 s'},
            s.endGapSeconds,
            (v) => store.setSettings(s.copyWith(endGapSeconds: v)),
          ),
          _choice(
            context,
            'Microphone sensitivity',
            {0.6: 'Low', 0.3: 'Normal', 0.18: 'High'},
            s.threshold,
            (v) => store.setSettings(s.copyWith(threshold: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Uneven patterns (experimental)'),
            subtitle: const Text(
              'Also looks for siteswaps with holds or gaps, such as 423. Counts '
              'only the catches it hears, needs at least 16, and can mistake '
              'other sounds for juggling.',
            ),
            value: s.unevenPatterns,
            onChanged: (v) => store.setSettings(s.copyWith(unevenPatterns: v)),
          ),
          const SizedBox(height: 16),
          Text(
            'Sound is analysed on the phone and never recorded or sent.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _choice<T>(
    BuildContext context,
    String title,
    Map<T, String> options,
    T value,
    ValueChanged<T> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<T>(
          showSelectedIcon: false,
          segments: [
            for (final o in options.entries)
              ButtonSegment(value: o.key, label: Text(o.value)),
          ],
          selected: {value},
          onSelectionChanged: (v) => onChanged(v.single),
        ),
      ],
    ),
  );
}
