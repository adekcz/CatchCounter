import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'listener_controller.dart';
import 'run_entry.dart';
import 'run_store.dart';
import 'sheets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.store, required this.controller});

  final RunStore store;
  final ListenerController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('CatchCounter'),
        actions: [
          IconButton(
            tooltip: 'Detection settings',
            icon: const Icon(Icons.tune),
            onPressed: () => showSettingsSheet(context, store, controller),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) => CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) =>
                      _ListenPanel(store: store, controller: controller),
                ),
              ),
              if (store.saveError != null)
                const SliverToBoxAdapter(
                  child: ListTile(
                    leading: Icon(Icons.warning_amber),
                    title: Text('The latest changes could not be saved.'),
                    subtitle: Text('Check that the phone has free storage.'),
                  ),
                ),
              ..._history(context),
              const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _history(BuildContext context) {
    final runs = store.runs;
    if (runs.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Start listening, put the phone within a couple of metres and '
              'juggle. Every run is saved here by itself.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ];
    }
    final rows = <Widget>[];
    DateTime? day;
    final locale = MaterialLocalizations.of(context);
    for (final run in runs) {
      final d = DateUtils.dateOnly(run.start);
      if (d != day) {
        day = d;
        final sameDay = runs.where((r) => DateUtils.isSameDay(r.start, d));
        final total = sameDay.fold(0, (sum, r) => sum + r.catches);
        rows.add(
          _DayHeader(
            title: DateUtils.isSameDay(d, DateTime.now())
                ? 'Today'
                : locale.formatMediumDate(d),
            summary:
                '${sameDay.length} ${sameDay.length == 1 ? 'run' : 'runs'}, '
                '$total catches',
          ),
        );
      }
      rows.add(
        _RunTile(
          key: ValueKey(run.id),
          run: run,
          isBest: store.longest(run.pattern)?.id == run.id,
          store: store,
        ),
      );
    }
    return [
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (_, i) => rows[i],
      ),
    ];
  }
}

class _ListenPanel extends StatelessWidget {
  const _ListenPanel({required this.store, required this.controller});

  final RunStore store;
  final ListenerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final run = controller.current;
    final active = run != null;
    final listening = controller.isListening;
    final best = store.longest(store.pattern);
    final foreground = active ? colors.onPrimary : colors.onSurface;

    final status = switch (controller.state) {
      ListenState.listening when active =>
        '${run.catchesPerSecond.toStringAsFixed(1)} catches per second',
      ListenState.listening => 'Listening for juggling',
      ListenState.starting => 'Starting',
      ListenState.denied =>
        'Microphone access is off. Allow it for CatchCounter in the phone '
            'settings, then try again.',
      ListenState.failed =>
        'The microphone stopped. Another app may be using it.',
      ListenState.stopped => 'Not listening',
    };

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      color: active ? colors.primary : colors.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: foreground),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (listening && !active) ...[
                    // Blinks with every catch-like sound, to check placement.
                    Icon(
                      Icons.circle,
                      size: 12,
                      color: controller.hearsSomething
                          ? colors.primary
                          : colors.outlineVariant,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(child: Text(status, textAlign: TextAlign.center)),
                ],
              ),
              const SizedBox(height: 12),
              FittedBox(
                child: Text(
                  formatDuration(
                    Duration(
                      milliseconds: ((run?.duration ?? 0) * 1000).round(),
                    ),
                  ),
                  style: theme.textTheme.displayLarge?.copyWith(
                    fontSize: 88,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Text(
                '${run?.catches ?? 0} catches',
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: foreground,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.edit, size: 18),
                    label: Text(
                      store.pattern.isEmpty
                          ? 'Name the pattern'
                          : store.pattern,
                    ),
                    onPressed: () async {
                      final name = await askForPattern(
                        context,
                        store,
                        store.pattern,
                      );
                      if (name != null) await store.setPattern(name);
                    },
                  ),
                  if (best != null)
                    Text(
                      'Best ${formatDuration(best.duration)}, '
                      '${best.catches} catches',
                    ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: listening
                    ? FilledButton.tonalIcon(
                        icon: const Icon(Icons.stop),
                        label: const Text('Stop listening'),
                        onPressed: () => controller.stop(),
                      )
                    : FilledButton.icon(
                        icon: const Icon(Icons.mic),
                        label: const Text('Start listening'),
                        onPressed: controller.state == ListenState.starting
                            ? null
                            : controller.start,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.title, required this.summary});

  final String title, summary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
      child: Row(
        children: [
          Expanded(child: Text(title, style: text.titleMedium)),
          Text(summary, style: text.bodySmall),
        ],
      ),
    );
  }
}

class _RunTile extends StatelessWidget {
  const _RunTile({
    super.key,
    required this.run,
    required this.isBest,
    required this.store,
  });

  final RunEntry run;
  final bool isBest;
  final RunStore store;

  @override
  Widget build(BuildContext context) {
    final time = TimeOfDay.fromDateTime(run.start).format(context);
    final messenger = ScaffoldMessenger.of(context);
    return Dismissible(
      key: ValueKey(run.id),
      background: ColoredBox(
        color: Theme.of(context).colorScheme.errorContainer,
      ),
      onDismissed: (_) {
        store.remove(run);
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: const Text('Run deleted'),
              persist: false,
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => store.restore(run),
              ),
            ),
          );
      },
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        title: Row(
          children: [
            Text(
              formatDuration(run.duration),
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            if (isBest) ...[
              const SizedBox(width: 6),
              Icon(
                Icons.emoji_events,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
                semanticLabel: 'Longest run',
              ),
            ],
          ],
        ),
        subtitle: Text(
          [
            time,
            if (run.pattern.isNotEmpty) run.pattern,
            '${run.catchesPerSecond.toStringAsFixed(1)}/s',
            if (run.uncertain) 'experimental',
          ].join(', '),
        ),
        trailing: Text(
          '${run.catches} catches',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        onTap: () {
          HapticFeedback.selectionClick();
          showEditSheet(context, store, run);
        },
      ),
    );
  }
}
