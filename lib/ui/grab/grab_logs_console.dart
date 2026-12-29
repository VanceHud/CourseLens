import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../state/app_controller.dart';
import 'grab_ui_helpers.dart';

/// 抢课执行流水日志控制台：
/// 支持按级别筛选（全部 / 成功 / 警告 / 错误，带计数徽标）、一键复制、等宽分层排版与安全嵌套滚动。
class GrabLogsConsole extends StatefulWidget {
  const GrabLogsConsole({
    super.key,
    required this.controller,
    required this.expandedHeight,
    this.viewportHeight = 800,
  });

  final AppController controller;
  final bool expandedHeight;
  final double viewportHeight;

  @override
  State<GrabLogsConsole> createState() => _GrabLogsConsoleState();
}

class _GrabLogsConsoleState extends State<GrabLogsConsole> {
  static const List<String> _monoFontFallback = <String>[
    'SF Mono',
    'JetBrains Mono',
    'Menlo',
    'Consolas',
    'Roboto Mono',
    'monospace',
  ];

  final ScrollController _logScrollCtrl = ScrollController();
  GrabLogFilter _filter = GrabLogFilter.all;
  bool _recentlyCopied = false;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    _logScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _copyLogs(BuildContext context, List<String> lines) async {
    if (lines.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    setState(() => _recentlyCopied = true);
    _copiedResetTimer?.cancel();
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _recentlyCopied = false);
      }
    });
    if (context.mounted) {
      showCourseLensSnackBar(
        context,
        '已复制 ${lines.length} 条执行流水日志',
        tone: InfoBannerTone.success,
      );
    }
  }

  bool _matchesFilter(GrabLogLevel level) {
    return switch (_filter) {
      GrabLogFilter.all => true,
      GrabLogFilter.success => level == GrabLogLevel.success,
      GrabLogFilter.warning => level == GrabLogLevel.warning,
      GrabLogFilter.error => level == GrabLogLevel.error,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cl = context.clColors;
    final logs = widget.controller.grabLogs;

    var successCount = 0;
    var warningCount = 0;
    var errorCount = 0;
    final classified = <(String line, GrabLogLevel level)>[];
    for (final line in logs) {
      final level = classifyGrabLog(line);
      classified.add((line, level));
      switch (level) {
        case GrabLogLevel.success:
          successCount++;
        case GrabLogLevel.warning:
          warningCount++;
        case GrabLogLevel.error:
          errorCount++;
        case GrabLogLevel.info:
          break;
      }
    }

    final filteredEntries = classified
        .where((entry) => _matchesFilter(entry.$2))
        .toList(growable: false);
    final filteredLines =
        filteredEntries.map((e) => e.$1).toList(growable: false);

    final double maxConsoleHeight = widget.expandedHeight
        ? (widget.viewportHeight * 0.48).clamp(320.0, 520.0)
        : 270.0;

    return Column(
      key: const Key('grab-logs-console'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSectionHeader(
          title: '执行流水日志（${logs.length}）',
          subtitle: logs.isEmpty
              ? '按时间倒序记录每拍状态机动作与协议回执'
              : '共 ${logs.length} 条 · 成功 $successCount / 警告 $warningCount / 错误 $errorCount',
          trailing: TextButton.icon(
            key: const Key('grab-logs-copy-btn'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              foregroundColor:
                  _recentlyCopied ? cl.successOnSubtle : cl.textPrimary,
            ),
            onPressed: filteredLines.isEmpty
                ? null
                : () => _copyLogs(context, filteredLines),
            icon: Icon(
              _recentlyCopied ? LucideIcons.check : LucideIcons.copy,
              size: 14,
            ),
            label: Text(
              _recentlyCopied ? '已复制' : '复制日志',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              LiquidGlassChoicePill(
                key: const Key('grab-log-filter-all'),
                compact: true,
                label: '全部 ${logs.length}',
                selected: _filter == GrabLogFilter.all,
                onTap: () => setState(() => _filter = GrabLogFilter.all),
              ),
              LiquidGlassChoicePill(
                key: const Key('grab-log-filter-success'),
                compact: true,
                icon: LucideIcons.circleCheck,
                label: '成功 $successCount',
                selected: _filter == GrabLogFilter.success,
                onTap: () => setState(() => _filter = GrabLogFilter.success),
              ),
              LiquidGlassChoicePill(
                key: const Key('grab-log-filter-warning'),
                compact: true,
                icon: LucideIcons.triangleAlert,
                label: '警告 $warningCount',
                selected: _filter == GrabLogFilter.warning,
                onTap: () => setState(() => _filter = GrabLogFilter.warning),
              ),
              LiquidGlassChoicePill(
                key: const Key('grab-log-filter-error'),
                compact: true,
                icon: LucideIcons.circleX,
                label: '错误 $errorCount',
                selected: _filter == GrabLogFilter.error,
                onTap: () => setState(() => _filter = GrabLogFilter.error),
              ),
            ],
          ),
        ),
        PaperGroup(
          subtle: true,
          padding: const EdgeInsets.all(12),
          child: logs.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 14,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        LucideIcons.terminal,
                        size: 22,
                        color: cl.textTertiary,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '暂无执行记录',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: cl.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '点击「启动轮询」或「单拍推进」后在此查看每拍协议动作。',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cl.textSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              : filteredEntries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 12,
                      ),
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
                              '当前日志级别下暂无记录',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cl.textSecondary,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => _filter = GrabLogFilter.all),
                            child: const Text('查看全部'),
                          ),
                        ],
                      ),
                    )
                  : ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: widget.expandedHeight ? 140 : 0,
                        maxHeight: maxConsoleHeight,
                      ),
                      child: Scrollbar(
                        controller: _logScrollCtrl,
                        thumbVisibility: filteredEntries.length > 6,
                        child: ListView.separated(
                          controller: _logScrollCtrl,
                          primary: false,
                          shrinkWrap: true,
                          itemCount: filteredEntries.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 12,
                            thickness: CourseLensMetrics.hairline,
                            color: cl.border,
                          ),
                          itemBuilder: (_, idx) {
                            final (rawLine, level) = filteredEntries[idx];
                            final (timestamp, message) =
                                splitGrabLogTimestamp(rawLine);
                            final indicatorColor =
                                grabLogLevelColor(level, cl);
                            final (badgeFg, badgeBg, _) =
                                CourseLensTheme.resolveSemanticTint(
                              context,
                              indicatorColor,
                            );

                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Container(
                                  width: 3,
                                  height: 16,
                                  margin: const EdgeInsets.only(
                                    top: 2,
                                    right: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: indicatorColor,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: <Widget>[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5.5,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: badgeBg,
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              grabLogLevelLabel(level),
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: badgeFg,
                                                height: 1.2,
                                              ),
                                            ),
                                          ),
                                          if (timestamp != null)
                                            Text(
                                              timestamp,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: cl.textTertiary,
                                                fontFamily: 'monospace',
                                                fontFamilyFallback:
                                                    _monoFontFallback,
                                                fontFeatures: CourseLensTheme
                                                    .tabularFeatures,
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        message,
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.45,
                                          color: cl.textPrimary,
                                          fontFamily: 'monospace',
                                          fontFamilyFallback: _monoFontFallback,
                                          fontFeatures:
                                              CourseLensTheme.tabularFeatures,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
        ),
      ],
    );
  }
}
