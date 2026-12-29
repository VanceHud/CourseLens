import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

Future<void> showSelfTestSheet(BuildContext context) {
  final ctrl = context.read<AppController>();
  if (ctrl.selfTestSteps.isEmpty && !ctrl.isRunningSelfTest) {
    ctrl.runSelfTest();
  }
  return showShadSheet<void>(
    context: context,
    builder: (_) => const SelfTestSheet(),
  );
}

/// 打包环境内离线全链路自检诊断面板。
class SelfTestSheet extends StatelessWidget {
  const SelfTestSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final steps = controller.selfTestSteps;
    final passedCount = steps.where((s) => s.passed).length;
    final stepTotal = steps.isEmpty ? 28 : steps.length;
    final theme = Theme.of(context);
    final shad = context.shad;
    final allPassed = steps.isNotEmpty && passedCount == steps.length;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (_, scrollCtrl) => SheetScaffold(
        title: '$stepTotal 步离线全链路自检',
        subtitle:
            '覆盖 RSA 加密、CAS/正方/强智协议解析、双路径 Cookie 隔离、选课安全门与 .ics 导出',
        isBusy: controller.isRunningSelfTest,
        maxWidth: 680,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (steps.isNotEmpty)
              ShadBadge(
                label: '$passedCount / ${steps.length} 通过',
                variant: allPassed
                    ? ShadBadgeVariant.success
                    : ShadBadgeVariant.destructive,
                compact: true,
              ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: '重新执行自检',
              visualDensity: VisualDensity.compact,
              onPressed: controller.isRunningSelfTest
                  ? null
                  : controller.runSelfTest,
              icon: Icon(
                LucideIcons.rotateCcw,
                size: 16,
                color: shad.mutedForeground,
              ),
            ),
          ],
        ),
        child: steps.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      ShadMetrics.space5,
                      ShadMetrics.space4,
                      ShadMetrics.space5,
                      ShadMetrics.space2,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: passedCount / steps.length,
                        minHeight: 4,
                        backgroundColor: shad.muted,
                        color: allPassed ? shad.success : shad.destructive,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.all(ShadMetrics.space5),
                      itemCount: steps.length,
                      separatorBuilder: (_, _) => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: ShadSeparator(),
                      ),
                      itemBuilder: (_, idx) {
                        final step = steps[idx];
                        final badgeColor =
                            step.passed ? shad.success : shad.destructive;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(
                                step.passed
                                    ? LucideIcons.check
                                    : LucideIcons.x,
                                size: 15,
                                color: badgeColor,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '${step.index}. ${step.title}',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: shad.foreground,
                                      fontFeatures:
                                          CourseLensTheme.tabularFeatures,
                                    ),
                                  ),
                                  if (step.detail.trim().isNotEmpty) ...<Widget>[
                                    const SizedBox(height: 2),
                                    Text(
                                      step.detail,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: shad.mutedForeground,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
