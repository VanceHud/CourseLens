import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../schedule/custom_course_sheet.dart';
import '../shadcn/shadcn.dart';
import '../state/ai_controller.dart';
import '../state/app_controller.dart';

/// AI 受控写操作交互确认卡片（严守安全硬红线 2：所有教务/课表写操作必须由用户点击确认）。
class AiActionCard extends StatelessWidget {
  const AiActionCard({
    super.key,
    required this.messageId,
    required this.proposal,
  });

  final String messageId;
  final AiActionProposal proposal;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    final ai = context.read<AiController>();
    final shad = context.shad;
    final cl = context.clColors;
    final isGlass = context.isLiquidGlassEnabled;

    final batchDrafts = <CustomCourseItem>[];
    if (proposal.kind == AiActionKind.batchAddCustomCourses) {
      final rawList = proposal.payload['courses'];
      if (rawList is List) {
        for (final item in rawList) {
          if (item is Map) {
            batchDrafts.add(
              CustomCourseItem.fromJson(Map<String, dynamic>.from(item)),
            );
          }
        }
      }
    }

    final (icon, kindLabel, accentColor, confirmLabel) = switch (proposal.kind) {
      AiActionKind.addCustomCourse => (
          LucideIcons.calendarPlus,
          '添加自定义课程',
          cl.brand,
          '确认添加到课表',
        ),
      AiActionKind.batchAddCustomCourses => (
          LucideIcons.calendarPlus,
          '批量导入日程',
          cl.brand,
          '确认导入 ${batchDrafts.length} 条日程',
        ),
      AiActionKind.selectCourse => (
          LucideIcons.bookPlus,
          '教务选课确认',
          cl.brand,
          '确认提交选课',
        ),
      AiActionKind.dropCourse => (
          LucideIcons.triangleAlert,
          '高危退课确认',
          cl.danger,
          '确认退选课程',
        ),
      AiActionKind.enqueueGrab => (
          LucideIcons.zap,
          '加入抢课队列',
          cl.warning,
          '确认加入抢课队列',
        ),
      AiActionKind.exportIcs => (
          LucideIcons.calendarArrowDown,
          '导出日历 (.ics)',
          cl.teal,
          '立即导出 .ics',
        ),
    };

    Future<void> handleConfirm() async {
      // 硬红线 2：退课（任意模式）以及实连选课必须经过二次弹窗确认。
      final needsDialog = proposal.kind == AiActionKind.dropCourse ||
          (proposal.kind == AiActionKind.selectCourse && !app.isDemoMode);
      if (needsDialog) {
        final isDrop = proposal.kind == AiActionKind.dropCourse;
        final ok = await showGlassConfirmDialog(
          context: context,
          icon: isDrop ? LucideIcons.triangleAlert : LucideIcons.shieldCheck,
          iconColor: isDrop ? cl.danger : cl.textPrimary,
          title: isDrop ? '二次确认：确定退选该课程？' : '二次确认：正式向教务提交选课？',
          message:
              '${proposal.title}\n${proposal.subtitle}\n\n'
              '${proposal.warnings.isNotEmpty ? proposal.warnings.join("\n") : "确认后将立即执行此教务操作。"}',
          confirmLabel: confirmLabel,
          destructive: isDrop,
        );
        if (ok != true || !context.mounted) return;
      }

      final result = await ai.confirmProposal(messageId, proposal.id);
      if (!context.mounted) return;
      showCourseLensSnackBar(
        context,
        result.message,
        tone: result.ok ? InfoBannerTone.success : InfoBannerTone.danger,
      );
    }

    Future<void> handleEditCustomCourse() async {
      final draft = CustomCourseItem.fromJson(
        Map<String, dynamic>.from(proposal.payload),
      );
      final edited = await showCustomCourseSheet(
        context,
        existing: draft,
        draftOnly: true,
      );
      if (edited == null) return;
      await ai.updateCustomCourseProposal(messageId, proposal.id, edited);
    }

    Future<void> handleEditBatchItem(int index) async {
      if (index < 0 || index >= batchDrafts.length) return;
      final edited = await showCustomCourseSheet(
        context,
        existing: batchDrafts[index],
        draftOnly: true,
      );
      if (edited == null) return;
      final updated = List<CustomCourseItem>.of(batchDrafts);
      updated[index] = edited;
      await ai.updateBatchCustomCourseProposal(messageId, proposal.id, updated);
    }

    Future<void> handleRemoveBatchItem(int index) async {
      if (batchDrafts.length <= 1 || index < 0 || index >= batchDrafts.length) {
        return;
      }
      final updated = List<CustomCourseItem>.of(batchDrafts)..removeAt(index);
      await ai.updateBatchCustomCourseProposal(messageId, proposal.id, updated);
    }

    final borderColor = proposal.requiresDestructiveConfirm
        ? cl.danger.withValues(alpha: 0.42)
        : shad.border;

    final cardContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 15, color: accentColor),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    proposal.title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: cl.textPrimary,
                    ),
                  ),
                  if (proposal.subtitle.isNotEmpty)
                    Text(
                      proposal.subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cl.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            _ProposalStatusBadge(status: proposal.status, kindLabel: kindLabel),
          ],
        ),
        if (proposal.details.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isGlass
                  ? context.liquidGlass.fillTertiary
                  : shad.muted.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
            ),
            child: Column(
              children: <Widget>[
                for (final entry in proposal.details.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: 66,
                          child: Text(
                            entry.key,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: cl.textSecondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            entry.value,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: cl.textPrimary,
                              fontFeatures: CourseLensTheme.tabularFeatures,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (batchDrafts.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isGlass
                  ? context.liquidGlass.fillTertiary
                  : shad.muted.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var idx = 0; idx < batchDrafts.length; idx++)
                  Builder(
                    builder: (_) {
                      final item = batchDrafts[idx];
                      final dayName = AiAcademicAnalytics
                          .weekdayLabels[(item.day - 1).clamp(0, 6)];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '${idx + 1}. ${item.name}',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: cl.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '$dayName 第${item.startPeriod}-${item.endPeriod}节 · ${item.weeksText}'
                                    '${item.location.isNotEmpty ? " · ${item.location}" : ""}'
                                    '${item.teacher.isNotEmpty ? " · ${item.teacher}" : ""}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: cl.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (proposal.isActionable) ...<Widget>[
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: '编辑此条日程',
                                icon: const Icon(LucideIcons.pencil, size: 13.5),
                                onPressed: () => handleEditBatchItem(idx),
                              ),
                              if (batchDrafts.length > 1)
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: '剔除此条',
                                  icon: const Icon(LucideIcons.x, size: 13.5),
                                  onPressed: () => handleRemoveBatchItem(idx),
                                ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
        if (proposal.warnings.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: (proposal.requiresDestructiveConfirm
                      ? cl.dangerSubtle
                      : cl.warningSubtle)
                  .withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(ShadMetrics.radiusSm),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final warn in proposal.warnings)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          LucideIcons.triangleAlert,
                          size: 13,
                          color: proposal.requiresDestructiveConfirm
                              ? cl.danger
                              : cl.warning,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            warn,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.38,
                              color: proposal.requiresDestructiveConfirm
                                  ? cl.dangerOnSubtle
                                  : cl.warningOnSubtle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (proposal.resultMessage.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            proposal.resultMessage,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: proposal.status == AiActionProposalStatus.confirmed
                  ? cl.success
                  : (proposal.status == AiActionProposalStatus.failed
                      ? cl.danger
                      : cl.textSecondary),
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (proposal.status == AiActionProposalStatus.executing)
          Row(
            children: <Widget>[
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Text(
                '正在执行…',
                style: TextStyle(fontSize: 12, color: cl.textSecondary),
              ),
            ],
          )
        else if (proposal.isActionable &&
            proposal.kind == AiActionKind.enqueueGrab &&
            !app.isGrabFeatureEnabled)
          Row(
            children: <Widget>[
              Icon(LucideIcons.ban, size: 13.5, color: cl.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '当前版本未启用抢课功能，无法执行此历史提案',
                  style: TextStyle(fontSize: 12, color: cl.textSecondary),
                ),
              ),
              TextButton(
                key: Key('ai-proposal-cancel-${proposal.id}'),
                onPressed: () => ai.cancelProposal(messageId, proposal.id),
                child: const Text('移除'),
              ),
            ],
          )
        else if (proposal.isActionable)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            children: <Widget>[
              TextButton(
                key: Key('ai-proposal-cancel-${proposal.id}'),
                onPressed: () => ai.cancelProposal(messageId, proposal.id),
                child: const Text('取消'),
              ),
              if (proposal.kind == AiActionKind.addCustomCourse)
                OutlinedButton.icon(
                  key: Key('ai-proposal-edit-${proposal.id}'),
                  onPressed: handleEditCustomCourse,
                  icon: const Icon(LucideIcons.pencil, size: 13.5),
                  label: const Text('编辑'),
                ),
              FilledButton.icon(
                key: Key('ai-proposal-confirm-${proposal.id}'),
                onPressed: handleConfirm,
                style: proposal.requiresDestructiveConfirm
                    ? FilledButton.styleFrom(
                        backgroundColor: CourseLensTheme.dangerRed,
                        foregroundColor: Colors.white,
                      )
                    : null,
                icon: Icon(
                  proposal.requiresDestructiveConfirm
                      ? LucideIcons.trash2
                      : LucideIcons.check,
                  size: 14,
                ),
                label: Text(confirmLabel),
              ),
            ],
          )
        else if (proposal.status == AiActionProposalStatus.confirmed &&
            (proposal.kind == AiActionKind.addCustomCourse ||
                proposal.kind == AiActionKind.batchAddCustomCourses ||
                (proposal.kind == AiActionKind.enqueueGrab &&
                    app.isGrabFeatureEnabled)))
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () {
                if (proposal.kind == AiActionKind.addCustomCourse ||
                    proposal.kind == AiActionKind.batchAddCustomCourses) {
                  app.selectTab(CourseLensTabs.schedule);
                } else {
                  app.selectTab(CourseLensTabs.grab);
                }
              },
              icon: const Icon(LucideIcons.arrowUpRight, size: 14),
              label: Text(
                (proposal.kind == AiActionKind.addCustomCourse ||
                        proposal.kind == AiActionKind.batchAddCustomCourses)
                    ? '查看课表'
                    : '前往抢课队列',
              ),
            ),
          ),
      ],
    );

    if (isGlass) {
      return LiquidGlassSurface(
        variant: LiquidGlassVariant.card,
        enableBlur: false,
        enableShader: false,
        elevationShadow: false,
        borderColor: borderColor,
        borderRadius: BorderRadius.circular(context.liquidGlass.radiusCard),
        padding: const EdgeInsets.all(12),
        child: cardContent,
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: shad.card,
        borderRadius: BorderRadius.circular(ShadMetrics.radiusLg),
        border: Border.all(color: borderColor, width: ShadMetrics.borderWidth),
      ),
      child: cardContent,
    );
  }
}

class _ProposalStatusBadge extends StatelessWidget {
  const _ProposalStatusBadge({
    required this.status,
    required this.kindLabel,
  });

  final AiActionProposalStatus status;
  final String kindLabel;

  @override
  Widget build(BuildContext context) {
    final (label, variant) = switch (status) {
      AiActionProposalStatus.pending => (kindLabel, ShadBadgeVariant.outline),
      AiActionProposalStatus.executing => ('执行中', ShadBadgeVariant.secondary),
      AiActionProposalStatus.confirmed => ('已执行', ShadBadgeVariant.success),
      AiActionProposalStatus.cancelled => ('已取消', ShadBadgeVariant.secondary),
      AiActionProposalStatus.failed => ('执行失败', ShadBadgeVariant.destructive),
    };
    return ShadBadge(label: label, variant: variant, compact: true);
  }
}
