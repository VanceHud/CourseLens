import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/courselens_core.dart';
import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'grab_ui_helpers.dart';

/// 候选教学班实时状态面板（支持按状态维度筛选：全部 / 已抢入 / 进行中 / 异常）。
class GrabCandidatesSection extends StatefulWidget {
  const GrabCandidatesSection({
    super.key,
    required this.snapshot,
  });

  final GrabSnapshotView snapshot;

  @override
  State<GrabCandidatesSection> createState() => _GrabCandidatesSectionState();
}

class _GrabCandidatesSectionState extends State<GrabCandidatesSection> {
  GrabCandidateFilter _filter = GrabCandidateFilter.all;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final candidates = widget.snapshot.candidates;

    var succeededCount = 0;
    var activeCount = 0;
    var attentionCount = 0;
    for (final c in candidates) {
      switch (grabOutcomeVisual(c.outcomeName).category) {
        case GrabCandidateFilter.succeeded:
          succeededCount++;
        case GrabCandidateFilter.active:
          activeCount++;
        case GrabCandidateFilter.attention:
          attentionCount++;
        case GrabCandidateFilter.all:
          break;
      }
    }

    final filtered = _filter == GrabCandidateFilter.all
        ? candidates
        : candidates
            .where((c) => grabOutcomeVisual(c.outcomeName).category == _filter)
            .toList(growable: false);

    return Column(
      key: const Key('grab-candidates-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '候选教学班实时状态（${candidates.length}）',
          subtitle: '与上方任务队列同步更新；超时未决仅只读核实已选名单',
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              LiquidGlassChoicePill(
                key: const Key('grab-candidate-filter-all'),
                compact: true,
                label: '全部 ${candidates.length}',
                selected: _filter == GrabCandidateFilter.all,
                onTap: () =>
                    setState(() => _filter = GrabCandidateFilter.all),
              ),
              LiquidGlassChoicePill(
                key: const Key('grab-candidate-filter-succeeded'),
                compact: true,
                icon: LucideIcons.circleCheck,
                label: '已抢入 $succeededCount',
                selected: _filter == GrabCandidateFilter.succeeded,
                onTap: () =>
                    setState(() => _filter = GrabCandidateFilter.succeeded),
              ),
              LiquidGlassChoicePill(
                key: const Key('grab-candidate-filter-active'),
                compact: true,
                icon: LucideIcons.radar,
                label: '进行中 $activeCount',
                selected: _filter == GrabCandidateFilter.active,
                onTap: () =>
                    setState(() => _filter = GrabCandidateFilter.active),
              ),
              LiquidGlassChoicePill(
                key: const Key('grab-candidate-filter-attention'),
                compact: true,
                icon: LucideIcons.triangleAlert,
                label: '异常 $attentionCount',
                selected: _filter == GrabCandidateFilter.attention,
                onTap: () =>
                    setState(() => _filter = GrabCandidateFilter.attention),
              ),
            ],
          ),
        ),
        if (filtered.isEmpty)
          PaperGroup(
            subtle: true,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: Row(
              children: <Widget>[
                Icon(
                  LucideIcons.filterX,
                  size: 16,
                  color: cl.textTertiary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '当前筛选状态下暂无候选教学班',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cl.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => _filter = GrabCandidateFilter.all),
                  child: const Text('查看全部'),
                ),
              ],
            ),
          )
        else
          PaperGroup(
            children: <Widget>[
              for (final c in filtered) _CandidateRow(candidate: c),
            ],
          ),
      ],
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({required this.candidate});

  final GrabCandidateView candidate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final visual = grabOutcomeVisual(candidate.outcomeName);
    final (fg, bg, _) =
        CourseLensTheme.resolveSemanticTint(context, visual.color);

    final parts = candidate.label
        .split(' / ')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final primaryText = parts.isNotEmpty ? parts.first : candidate.label;
    final secondaryText = parts.length > 1 ? parts.sublist(1).join(' · ') : '';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 360;
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: CourseLensMetrics.space4,
            vertical: 10.5,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Icon(visual.icon, size: 14.5, color: fg),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      primaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cl.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (secondaryText.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        secondaryText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cl.textSecondary,
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isNarrow ? 136 : 210,
                ),
                child: StatusPill(
                  label: visual.label,
                  icon: visual.icon,
                  color: visual.color,
                  compact: true,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
