import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../apple/apple_native_controls.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

Future<void> showScheduleSandboxSheet(BuildContext context) {
  return showShadSheet<void>(
    context: context,
    builder: (_) => const ScheduleSandboxSheet(),
  );
}

/// 选课沙盘工作台（对比备选教学班排课效果、早八/晚课统计、冲突检测与一键转入抢课队列）。
class ScheduleSandboxSheet extends StatelessWidget {
  const ScheduleSandboxSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final cl = context.clColors;
    final candidates = controller.sandboxCourses;
    final report = controller.sandboxReport;
    final allWarnings = <String>[
      ...report.baseConflicts,
      ...report.mutualConflicts,
    ];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      maxChildSize: 0.94,
      minChildSize: 0.48,
      builder: (_, scrollCtrl) => SheetScaffold(
        title: '选课沙盘预览（Schedule Sandbox）',
        subtitle: controller.isGrabFeatureEnabled
            ? '零网络发包排课推演 · 不污染本地闹钟与日历导出 · 满意后一键转抢课队列'
            : '零网络发包排课推演 · 不污染本地闹钟与日历导出',
        child: ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            ShadMetrics.space5,
            ShadMetrics.space4,
            ShadMetrics.space5,
            MediaQuery.viewInsetsOf(context).bottom + ShadMetrics.space6,
          ),
          children: <Widget>[
            PaperGroup(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '在周课表中叠加显示沙盘图层',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: cl.textPrimary,
                              ),
                            ),
                            Text(
                              '开启后在课表页以「[沙盘]」标记预演排课与撞课位置',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cl.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AppleGlassSwitch(
                        value: controller.showSandboxOnSchedule,
                        semanticLabel: '在课表显示沙盘图层',
                        onChanged: controller.setShowSandboxOnSchedule,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: <Widget>[
                      StatusPill(
                        label:
                            '启用 ${report.enabledCandidates}/${report.totalCandidates} 门',
                        color: cl.brand,
                        compact: true,
                      ),
                      StatusPill(
                        label:
                            '合计 ${GradeMath.formatFixed(report.totalCredits, 1)} 学分',
                        color: CourseLensTheme.tealAccent,
                        compact: true,
                      ),
                      StatusPill(
                        label: '早八 ${report.earlyMorningCount} 节次',
                        color: report.earlyMorningCount > 0
                            ? CourseLensTheme.warningAmber
                            : CourseLensTheme.successGreen,
                        compact: true,
                      ),
                      StatusPill(
                        label: '晚课 ${report.eveningCount} 节次',
                        color: report.eveningCount > 0
                            ? CourseLensTheme.warningAmber
                            : CourseLensTheme.successGreen,
                        compact: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            if (allWarnings.isNotEmpty) ...<Widget>[
              const SizedBox(height: ShadMetrics.space3),
              InfoBanner(
                tone: InfoBannerTone.warning,
                icon: LucideIcons.triangleAlert,
                message: allWarnings.join('\n'),
              ),
            ],

            const SizedBox(height: ShadMetrics.space4),
            Row(
              children: <Widget>[
                Expanded(
                  child: SectionGroupLabel(
                    label: '沙盘候选教学班（${candidates.length} 门）',
                  ),
                ),
                if (candidates.isNotEmpty)
                  TextButton(
                    onPressed: controller.clearSandboxCandidates,
                    child: const Text('清空沙盘'),
                  ),
              ],
            ),
            if (candidates.isEmpty)
              PaperGroup(
                subtle: true,
                padding: const EdgeInsets.all(16),
                child: Text(
                  '沙盘暂为空。前往「课程 -> 自主选课」展开任意课程教学班，点击「加入沙盘」即可在此对比排课方案。',
                  style: TextStyle(fontSize: 12.5, color: cl.textSecondary),
                ),
              )
            else
              PaperGroup(
                children: <Widget>[
                  for (final item in candidates)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '${item.courseName}'
                                  '${item.credits.isNotEmpty ? " (${item.credits}学分)" : ""}',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: cl.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  <String>[
                                    if (item.sectionName.isNotEmpty)
                                      item.sectionName,
                                    if (item.teacher.isNotEmpty) item.teacher,
                                    if (item.rawTime.isNotEmpty) item.rawTime,
                                    if (item.location.isNotEmpty) item.location,
                                  ].join(' · '),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: cl.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AppleGlassSwitch(
                            value: item.enabled,
                            semanticLabel: '预览 ${item.courseName}',
                            onChanged: (v) =>
                                controller.setSandboxCandidateEnabled(item.id, v),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(LucideIcons.trash2, size: 15),
                            onPressed: () =>
                                controller.removeSandboxCandidate(item.id),
                          ),
                        ],
                      ),
                    ),
                ],
              ),

            if (candidates.isNotEmpty) ...<Widget>[
              const SizedBox(height: ShadMetrics.space5),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: () {
                      controller.setShowSandboxOnSchedule(true);
                      Navigator.of(context).pop();
                      controller.selectTab(CourseLensTabs.schedule);
                    },
                    icon: const Icon(LucideIcons.calendar, size: 15),
                    label: const Text('去课表查看排布'),
                  ),
                  if (controller.isGrabFeatureEnabled)
                    FilledButton.icon(
                      key: const Key('sandbox-export-to-grab-btn'),
                      onPressed: () async {
                        final count = await controller.exportSandboxToGrabQueue();
                        if (!context.mounted) return;
                        if (count <= 0) {
                          showCourseLensSnackBar(
                            context,
                            '暂无可转入的新候选课（可能未勾选启用或已在已选名单中）',
                            tone: InfoBannerTone.warning,
                          );
                          return;
                        }
                        Navigator.of(context).pop();
                        controller.selectTab(CourseLensTabs.grab);
                        showCourseLensSnackBar(
                          context,
                          '已将 $count 门沙盘候选转入抢课队列（可在抢课页确认启动）',
                          tone: InfoBannerTone.success,
                        );
                      },
                      icon: const Icon(LucideIcons.zap, size: 15),
                      label: const Text('一键转入抢课队列'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
