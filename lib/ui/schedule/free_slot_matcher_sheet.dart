import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../core/courselens_core.dart';
import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';
import '../state/app_controller.dart';

Future<void> showFreeSlotMatcherSheet(BuildContext context) {
  return showShadSheet<void>(
    context: context,
    builder: (_) => const FreeSlotMatcherSheet(),
  );
}

/// 零 PII 多人空闲时段比对与一键约自习查空教室工作台。
class FreeSlotMatcherSheet extends StatefulWidget {
  const FreeSlotMatcherSheet({super.key});

  @override
  State<FreeSlotMatcherSheet> createState() => _FreeSlotMatcherSheetState();
}

class _FreeSlotMatcherSheetState extends State<FreeSlotMatcherSheet> {
  static const List<String> _dayLabels = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  final TextEditingController _aliasCtrl = TextEditingController(text: '我');
  final TextEditingController _peerTokenCtrl = TextEditingController();
  bool _includeSelf = true;
  int? _selectedWeek;
  int _minConsecutive = 2;

  @override
  void dispose() {
    _aliasCtrl.dispose();
    _peerTokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _copyMyToken(AppController controller) async {
    final alias = _aliasCtrl.text.trim().isEmpty ? '我' : _aliasCtrl.text.trim();
    final token = controller.buildSelfFreeSlotShareToken(alias: alias);
    await Clipboard.setData(ClipboardData(text: token));
    if (!mounted) return;
    showCourseLensSnackBar(
      context,
      '已复制零隐私空课口令（不含课程名与学号），发给好友粘贴即可比对',
      tone: InfoBannerTone.success,
    );
  }

  Future<void> _importPeerToken(AppController controller) async {
    final raw = _peerTokenCtrl.text.trim();
    if (raw.isEmpty) return;
    final added = await controller.addFreeSlotPeerToken(raw);
    if (!mounted) return;
    if (added == null) {
      showCourseLensSnackBar(
        context,
        '未识别到有效的 cl-free1: 空课口令，请检查粘贴内容',
        tone: InfoBannerTone.danger,
      );
      return;
    }
    _peerTokenCtrl.clear();
    showCourseLensSnackBar(
      context,
      '已导入成员「${added.alias}」的占用时段',
      tone: InfoBannerTone.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final cl = context.clColors;
    final shad = context.shad;
    final week = (_selectedWeek ?? controller.currentWeek)
        .clamp(1, controller.totalWeeks);
    final maxPeriod = controller.periodTimes.isEmpty
        ? 12
        : controller.periodTimes
            .map((p) => p.period)
            .reduce((a, b) => a > b ? a : b)
            .clamp(1, 14);

    final participants = <FreeSlotParticipant>[
      if (_includeSelf)
        FreeSlotParticipant.fromSchedule(
          entries: controller.displayIcsEntries,
          alias: _aliasCtrl.text.trim().isEmpty ? '我' : _aliasCtrl.text.trim(),
          totalWeeks: controller.totalWeeks,
          maxPeriod: maxPeriod,
        ),
      ...controller.freeSlotPeers,
    ];

    final matchResult = FreeSlotMatcher.matchWeek(
      participants: participants,
      week: week,
      periodTimes: controller.periodTimes,
      maxPeriod: maxPeriod,
      minConsecutivePeriods: _minConsecutive,
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      minChildSize: 0.52,
      builder: (_, scrollCtrl) => SheetScaffold(
        title: '多人空课比对 · 约自习排班',
        subtitle: '纯本地位掩码口令 · 零课程名/零学号泄露 · 一键带入空教室检索',
        child: ListView(
          key: const Key('free-slot-matcher-list'),
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            ShadMetrics.space5,
            ShadMetrics.space4,
            ShadMetrics.space5,
            MediaQuery.viewInsetsOf(context).bottom + ShadMetrics.space6,
          ),
          children: <Widget>[
            // 1. 生成自己的脱敏口令 & 导入好友口令
            ShadCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _aliasCtrl,
                          decoration: const InputDecoration(
                            labelText: '我的展示昵称',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          key: const Key('free-slot-copy-my-token-btn'),
                          onPressed: () => _copyMyToken(controller),
                          icon: const Icon(LucideIcons.copy, size: 15),
                          label: const Text('复制我的脱敏空课口令'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          key: const Key('free-slot-import-input'),
                          controller: _peerTokenCtrl,
                          decoration: const InputDecoration(
                            labelText: '粘贴室友/社团成员的 cl-free1: 口令',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        key: const Key('free-slot-import-btn'),
                        onPressed: () => _importPeerToken(controller),
                        icon: const Icon(LucideIcons.userPlus, size: 15),
                        label: const Text('导入'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      LiquidGlassChoicePill(
                        compact: true,
                        selected: _includeSelf,
                        icon: LucideIcons.userCheck,
                        label: '包含我自己',
                        onTap: () =>
                            setState(() => _includeSelf = !_includeSelf),
                      ),
                      for (var i = 0; i < controller.freeSlotPeers.length; i++)
                        LiquidGlassChoicePill(
                          compact: true,
                          selected: true,
                          icon: LucideIcons.x,
                          label: controller.freeSlotPeers[i].alias,
                          onTap: () => controller.removeFreeSlotPeerAt(i),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: ShadMetrics.space4),

            // 2. 周次与连堂节数筛选
            Row(
              children: <Widget>[
                Expanded(
                  child: StyledDropdownField<int>(
                    labelText: '比对教学周',
                    value: week,
                    items: <DropdownMenuItem<int>>[
                      for (var w = 1; w <= controller.totalWeeks; w++)
                        DropdownMenuItem<int>(
                          value: w,
                          child: Text('第 $w 教学周'),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedWeek = v);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StyledDropdownField<int>(
                    labelText: '最短连续空闲',
                    value: _minConsecutive,
                    items: const <DropdownMenuItem<int>>[
                      DropdownMenuItem(value: 1, child: Text('≥ 1 节即可')),
                      DropdownMenuItem(value: 2, child: Text('≥ 2 节连堂')),
                      DropdownMenuItem(value: 3, child: Text('≥ 3 节长时段')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _minConsecutive = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: ShadMetrics.space4),

            // 3. 7天×12节全员空闲热力矩阵
            SectionGroupLabel(
              label:
                  '第 $week 周空闲热力矩阵（共 ${participants.length} 人参与 · 绿格为全员没课）',
            ),
            ShadCard(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const SizedBox(width: 34),
                      for (final dLabel in _dayLabels)
                        Expanded(
                          child: Center(
                            child: Text(
                              dLabel,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: shad.mutedForeground,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (var p = 1; p <= maxPeriod; p++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1.5),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: 34,
                            child: Text(
                              '第$p节',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: cl.textTertiary,
                                fontFeatures: CourseLensTheme.tabularFeatures,
                              ),
                            ),
                          ),
                          for (var d = 1; d <= 7; d++)
                            Expanded(
                              child: Builder(
                                builder: (_) {
                                  final free = matchResult.freeCountAt(d, p);
                                  final total = matchResult.participantCount;
                                  final allFree = total > 0 && free == total;
                                  final partialFree = free > 0 && free < total;
                                  final cellColor = allFree
                                      ? CourseLensTheme.successGreen
                                          .withValues(alpha: 0.22)
                                      : partialFree
                                          ? CourseLensTheme.warningAmber
                                              .withValues(alpha: 0.14)
                                          : shad.muted.withValues(alpha: 0.45);
                                  final textColor = allFree
                                      ? CourseLensTheme.successGreen
                                      : partialFree
                                          ? CourseLensTheme.warningAmber
                                          : cl.textTertiary;
                                  return Container(
                                    height: 22,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cellColor,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      total == 0 ? '-' : '$free/$total',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: allFree
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: textColor,
                                        fontFeatures:
                                            CourseLensTheme.tabularFeatures,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: ShadMetrics.space4),

            // 4. 共同空闲时段推荐列表 + 一键查空教室
            SectionGroupLabel(
              label: '全员共同空闲时段（${matchResult.allFreeBlocks.length} 段）',
            ),
            if (matchResult.allFreeBlocks.isEmpty)
              PaperGroup(
                subtle: true,
                padding: const EdgeInsets.all(14),
                child: Text(
                  participants.isEmpty
                      ? '请先勾选「包含我自己」或导入好友空课口令。'
                      : '当前周没有满足 ≥$_minConsecutive 节连堂的全员共同空课，可尝试调低最短连堂节数。',
                  style: TextStyle(fontSize: 12.5, color: cl.textSecondary),
                ),
              )
            else
              PaperGroup(
                children: <Widget>[
                  for (final block in matchResult.allFreeBlocks)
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
                                  '${_dayLabels[block.day - 1]} · 第 ${block.startPeriod}-${block.endPeriod} 节（共 ${block.spanLength} 节）',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: cl.textPrimary,
                                  ),
                                ),
                                if (block.startClock.isNotEmpty &&
                                    block.endClock.isNotEmpty)
                                  Text(
                                    '${block.startClock}–${block.endClock} · ${block.totalParticipants} 人全员空闲',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: cl.textSecondary,
                                      fontFeatures:
                                          CourseLensTheme.tabularFeatures,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            key: Key(
                              'free-slot-jump-room-${block.day}-${block.startPeriod}',
                            ),
                            onPressed: () {
                              Navigator.of(context).pop();
                              controller.openEmptyClassroomsWithPrefill(
                                EmptyClassroomPrefill(
                                  week: block.week,
                                  dayOfWeek: block.day,
                                  startPeriod: block.startPeriod,
                                  endPeriod: block.endPeriod,
                                ),
                              );
                            },
                            icon: const Icon(LucideIcons.building2, size: 14),
                            label: const Text('查空教室'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
