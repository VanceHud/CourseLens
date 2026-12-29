import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../apple/apple_glass.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../shadcn/shadcn.dart';

/// 零外部依赖的轻量纯 Flutter Markdown 渲染器：
/// 支持标题、段落、加粗/斜体/删除线/行内代码、可点击复制的链接、多级有序/无序列表、引用块、水平线、
/// 带复制按钮的代码块以及可横向滚动、支持列对齐的 GFM 表格（专为课表/成绩/选课对比优化）。
///
/// 为流式输出优化：仅当 [markdown] 变化时重新解析，且源文本未变的块会复用同一个 widget 实例，
/// 因此逐 Token 追加时只有最后一个块需要重建与重新排版。
class AiMarkdownView extends StatefulWidget {
  const AiMarkdownView({
    super.key,
    required this.markdown,
    this.compact = false,
  });

  final String markdown;
  final bool compact;

  /// 仅供测试观察：每次真正执行 Markdown 解析时回调被解析的全文。
  @visibleForTesting
  static void Function(String markdown)? debugOnParse;

  @override
  State<AiMarkdownView> createState() => _AiMarkdownViewState();
}

class _AiMarkdownViewState extends State<AiMarkdownView> {
  List<_MdBlock> _blocks = const <_MdBlock>[];
  List<Widget> _blockViews = const <Widget>[];

  @override
  void initState() {
    super.initState();
    _reparse(reuseUnchanged: false);
  }

  @override
  void didUpdateWidget(covariant AiMarkdownView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final compactChanged = oldWidget.compact != widget.compact;
    if (compactChanged || oldWidget.markdown != widget.markdown) {
      _reparse(reuseUnchanged: !compactChanged);
    }
  }

  void _reparse({required bool reuseUnchanged}) {
    AiMarkdownView.debugOnParse?.call(widget.markdown);
    final nextBlocks = _MdParser.parse(widget.markdown);
    final nextViews = <Widget>[];
    for (var i = 0; i < nextBlocks.length; i++) {
      if (reuseUnchanged &&
          i < _blocks.length &&
          _blocks[i].sameAs(nextBlocks[i])) {
        nextViews.add(_blockViews[i]);
      } else {
        nextViews.add(
          _MdBlockView(block: nextBlocks[i], compact: widget.compact),
        );
      }
    }
    _blocks = nextBlocks;
    _blockViews = nextViews;
  }

  @override
  Widget build(BuildContext context) {
    if (_blockViews.isEmpty) return const SizedBox.shrink();
    final gap = SizedBox(height: widget.compact ? 7 : 9);
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < _blockViews.length; i++) ...<Widget>[
            if (i > 0) gap,
            _blockViews[i],
          ],
        ],
      ),
    );
  }
}

/// 单个 Markdown 块的渲染组件（主题色在自身 build 中读取，主题切换时由框架自动重建）。
class _MdBlockView extends StatelessWidget {
  const _MdBlockView({required this.block, required this.compact});

  final _MdBlock block;
  final bool compact;

  static const List<String> _bulletGlyphs = <String>['•', '◦', '▪'];

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;
    final cl = context.clColors;
    final baseStyle = TextStyle(
      fontSize: compact ? 13.0 : 13.8,
      height: 1.56,
      color: cl.textPrimary,
    );
    final block = this.block;

    return switch (block) {
      _MdHeading(:final level, :final text) => _MdInlineText(
          text,
          style: baseStyle.copyWith(
            fontSize: switch (level) {
              1 => compact ? 16.0 : 17.5,
              2 => compact ? 14.8 : 15.8,
              _ => compact ? 13.8 : 14.5,
            },
            fontWeight: FontWeight.w700,
            letterSpacing: -0.25,
            height: 1.35,
          ),
        ),
      _MdParagraph(:final text) => _MdInlineText(text, style: baseStyle),
      _MdRule() => Divider(
          height: 8,
          thickness: ShadMetrics.borderWidth,
          color: shad.border,
        ),
      _MdQuote(:final text) => Container(
          padding: const EdgeInsets.fromLTRB(11, 6, 10, 6),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: shad.primary.withValues(alpha: 0.45),
                width: 2.5,
              ),
            ),
            color: shad.muted.withValues(alpha: 0.45),
            borderRadius: const BorderRadius.only(
              topRight: Radius.circular(ShadMetrics.radiusSm),
              bottomRight: Radius.circular(ShadMetrics.radiusSm),
            ),
          ),
          child: _MdInlineText(
            text,
            style: baseStyle.copyWith(color: cl.textSecondary),
          ),
        ),
      _MdList(:final items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: EdgeInsets.only(
                  top: i == 0 ? 0 : 4,
                  left: items[i].level * 16.0,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: items[i].ordered
                          ? 8.0 + 7.0 * '${items[i].displayNumber}.'.length
                          : 14,
                      child: Text(
                        items[i].ordered
                            ? '${items[i].displayNumber}.'
                            : _bulletGlyphs[items[i].level.clamp(0, 2)],
                        style: baseStyle.copyWith(
                          color: cl.textSecondary,
                          fontWeight: FontWeight.w600,
                          fontFeatures: CourseLensTheme.tabularFeatures,
                        ),
                      ),
                    ),
                    Expanded(
                      child: _MdInlineText(items[i].text, style: baseStyle),
                    ),
                  ],
                ),
              ),
          ],
        ),
      _MdCodeBlock(:final language, :final code) => _CodeBlockCard(
          language: language,
          code: code,
          compact: compact,
        ),
      _MdTable(:final headers, :final rows, :final alignments) =>
        _MarkdownTableCard(
          headers: headers,
          rows: rows,
          alignments: alignments,
          baseStyle: baseStyle,
        ),
    };
  }
}

/// 承载行内 Markdown（加粗/斜体/删除线/行内代码/链接）的文本组件，并负责链接点击识别器的生命周期。
class _MdInlineText extends StatefulWidget {
  const _MdInlineText(this.text, {required this.style, this.textAlign});

  final String text;
  final TextStyle style;
  final TextAlign? textAlign;

  @override
  State<_MdInlineText> createState() => _MdInlineTextState();
}

class _MdInlineTextState extends State<_MdInlineText> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];
  TextSpan? _span;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _invalidate();
  }

  @override
  void didUpdateWidget(covariant _MdInlineText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _invalidate();
    }
  }

  void _invalidate() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
    _span = null;
  }

  Future<void> _copyLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    showCourseLensSnackBar(
      context,
      '链接已复制到剪贴板',
      tone: InfoBannerTone.success,
    );
  }

  @override
  void dispose() {
    _invalidate();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final span = _span ??= _MdInline.build(
      widget.text,
      widget.style,
      codeBackground: context.shad.muted,
      codeColor: context.shad.foreground,
      linkColor: context.clColors.brand,
      onLinkTap: _copyLink,
      recognizers: _recognizers,
    );
    return Text.rich(span, textAlign: widget.textAlign);
  }
}

/// 行内 Markdown 词法解析（单次正则扫描 + 有限深度递归处理嵌套强调）。
abstract final class _MdInline {
  static const int _maxDepth = 4;

  static final RegExp _token = RegExp(
    r'\\([\\`*_{}\[\]()#+\-.!~|>])' // 1 转义字符
    r'|`([^`\n]+)`' // 2 行内代码
    r'|\[([^\]\n]+)\]\(([^)\s]+)(?:\s+"[^"\n]*")?\)' // 3 链接文字 4 链接地址
    r'|\*\*\*(?!\*)([^\n]+?)\*\*\*' // 5 粗斜体
    r'|\*\*(?!\*)([^\n]+?)\*\*' // 6 加粗
    r'|__([^_\n]+)__' // 7 下划线加粗
    r'|~~([^~\n]+)~~' // 8 删除线
    r'|\*(?![\s*])([^*\n]*[^\s*])\*' // 9 斜体（两侧不得为空白，避免误伤乘号）
    r'|<(https?://[^>\s]+)>' // 10 尖括号自动链接
    r'''|(https?://[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]+)''', // 11 裸链接
  );

  static final RegExp _trailingUrlPunctuation = RegExp(r'''[.,;:!?'")\]*]+$''');

  static TextSpan build(
    String text,
    TextStyle style, {
    required Color codeBackground,
    required Color codeColor,
    required Color linkColor,
    required void Function(String url) onLinkTap,
    required List<TapGestureRecognizer> recognizers,
  }) {
    final ctx = _InlineContext(
      codeBackground: codeBackground,
      codeColor: codeColor,
      linkColor: linkColor,
      onLinkTap: onLinkTap,
      recognizers: recognizers,
    );
    return TextSpan(children: _spans(text, style, ctx, 0), style: style);
  }

  static List<InlineSpan> _spans(
    String text,
    TextStyle style,
    _InlineContext ctx,
    int depth,
  ) {
    if (depth >= _maxDepth) {
      return <InlineSpan>[TextSpan(text: text, style: style)];
    }
    final spans = <InlineSpan>[];
    var cursor = 0;
    void addPlain(String plain) {
      if (plain.isNotEmpty) spans.add(TextSpan(text: plain, style: style));
    }

    for (final match in _token.allMatches(text)) {
      addPlain(text.substring(cursor, match.start));
      cursor = match.end;

      final escaped = match.group(1);
      final code = match.group(2);
      final linkLabel = match.group(3);
      final boldItalic = match.group(5);
      final bold = match.group(6) ?? match.group(7);
      final strike = match.group(8);
      final italic = match.group(9);
      final autoLink = match.group(10);
      final bareLink = match.group(11);

      if (escaped != null) {
        addPlain(escaped);
      } else if (code != null) {
        spans.add(
          TextSpan(
            text: code,
            style: style.copyWith(
              fontFamily: 'monospace',
              fontSize: (style.fontSize ?? 13.5) - 1.0,
              backgroundColor: ctx.codeBackground,
              color: ctx.codeColor,
            ),
          ),
        );
      } else if (linkLabel != null) {
        spans.add(_link(linkLabel, match.group(4)!, style, ctx));
      } else if (boldItalic != null) {
        spans.addAll(
          _spans(
            boldItalic,
            style.copyWith(
              fontWeight: FontWeight.w700,
              fontStyle: FontStyle.italic,
            ),
            ctx,
            depth + 1,
          ),
        );
      } else if (bold != null) {
        spans.addAll(
          _spans(
            bold,
            style.copyWith(fontWeight: FontWeight.w700),
            ctx,
            depth + 1,
          ),
        );
      } else if (strike != null) {
        spans.addAll(
          _spans(
            strike,
            style.copyWith(decoration: TextDecoration.lineThrough),
            ctx,
            depth + 1,
          ),
        );
      } else if (italic != null) {
        // 数字之间的星号（如 3*4*2）是乘号而非强调标记，按原文输出。
        if (_isAsciiDigitAt(text, match.start - 1) &&
            _isAsciiDigitAt(text, match.end)) {
          addPlain(match.group(0)!);
        } else {
          spans.addAll(
            _spans(
              italic,
              style.copyWith(fontStyle: FontStyle.italic),
              ctx,
              depth + 1,
            ),
          );
        }
      } else if (autoLink != null) {
        spans.add(_link(autoLink, autoLink, style, ctx));
      } else if (bareLink != null) {
        // 句末标点不属于链接本身，剥离后按普通文本输出。
        final url = bareLink.replaceFirst(_trailingUrlPunctuation, '');
        if (url.length <= 'https://'.length) {
          addPlain(bareLink);
        } else {
          spans.add(_link(url, url, style, ctx));
          addPlain(bareLink.substring(url.length));
        }
      }
    }
    addPlain(text.substring(cursor));
    return spans;
  }

  static bool _isAsciiDigitAt(String text, int index) {
    if (index < 0 || index >= text.length) return false;
    final unit = text.codeUnitAt(index);
    return unit >= 0x30 && unit <= 0x39;
  }

  static TextSpan _link(
    String label,
    String url,
    TextStyle style,
    _InlineContext ctx,
  ) {
    final recognizer = TapGestureRecognizer()
      ..onTap = () => ctx.onLinkTap(url);
    ctx.recognizers.add(recognizer);
    return TextSpan(
      text: label,
      style: style.copyWith(
        color: ctx.linkColor,
        fontWeight: FontWeight.w500,
        decoration: TextDecoration.underline,
        decorationColor: ctx.linkColor.withValues(alpha: 0.55),
      ),
      recognizer: recognizer,
      mouseCursor: SystemMouseCursors.click,
    );
  }
}

class _InlineContext {
  const _InlineContext({
    required this.codeBackground,
    required this.codeColor,
    required this.linkColor,
    required this.onLinkTap,
    required this.recognizers,
  });

  final Color codeBackground;
  final Color codeColor;
  final Color linkColor;
  final void Function(String url) onLinkTap;
  final List<TapGestureRecognizer> recognizers;
}

/// 块级 Markdown 解析器（全部正则预编译为静态常量）。
abstract final class _MdParser {
  static const int _maxListDepth = 3;

  static final RegExp _fenceOpen = RegExp(r'^\s*(`{3,}|~{3,})(.*)$');
  static final RegExp _rule = RegExp(r'^\s*([-*_])(?:\s*\1){2,}\s*$');
  static final RegExp _heading =
      RegExp(r'^\s{0,3}(#{1,6})\s+(.+?)(?:\s+#+)?\s*$');
  static final RegExp _unorderedItem = RegExp(r'^(\s*)[-*+]\s+(.*)$');
  static final RegExp _orderedItem = RegExp(r'^(\s*)(\d{1,9})[.)]\s+(.*)$');
  static final RegExp _tableDivider =
      RegExp(r'^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$');
  static final RegExp _quotePrefix = RegExp(r'^\s*>\s?');
  static final RegExp _lineBreakTag = RegExp(r'<br\s*/?>', caseSensitive: false);

  static List<_MdBlock> parse(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final blocks = <_MdBlock>[];
    var i = 0;

    String sourceOf(int start, int end) =>
        lines.sublist(start, end).join('\n');

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }
      final start = i;

      // 围栏代码块（未闭合时一直延伸到文末，便于流式输出期间即时呈现）
      final fenceMarker = _fenceMarkerOf(line);
      if (fenceMarker != null) {
        final language = _fenceOpen.firstMatch(line)!.group(2)!.trim();
        final indent = _indentOf(line);
        final codeLines = <String>[];
        i++;
        while (i < lines.length && !_isFenceClose(lines[i], fenceMarker)) {
          codeLines.add(_stripIndent(lines[i], indent));
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(
          _MdCodeBlock(
            sourceOf(start, i),
            language: language,
            code: codeLines.join('\n'),
          ),
        );
        continue;
      }

      // 水平线
      if (_rule.hasMatch(line)) {
        i++;
        blocks.add(_MdRule(sourceOf(start, i)));
        continue;
      }

      // 标题
      final headingMatch = _heading.firstMatch(line);
      if (headingMatch != null) {
        i++;
        blocks.add(
          _MdHeading(
            sourceOf(start, i),
            level: headingMatch.group(1)!.length,
            text: headingMatch.group(2)!.trim(),
          ),
        );
        continue;
      }

      // GFM 管道表格
      if (_isTableHeaderAt(lines, i)) {
        final headers = _splitTableRow(line);
        final alignments = _parseAlignments(lines[i + 1], headers.length);
        i += 2;
        final rows = <List<String>>[];
        while (i < lines.length &&
            lines[i].trim().isNotEmpty &&
            lines[i].contains('|')) {
          rows.add(_splitTableRow(lines[i]));
          i++;
        }
        blocks.add(
          _MdTable(
            sourceOf(start, i),
            headers: headers,
            rows: rows,
            alignments: alignments,
          ),
        );
        continue;
      }

      // 引用块
      if (trimmed.startsWith('>')) {
        final quoteLines = <String>[];
        while (i < lines.length && lines[i].trimLeft().startsWith('>')) {
          quoteLines.add(lines[i].replaceFirst(_quotePrefix, ''));
          i++;
        }
        blocks.add(_MdQuote(sourceOf(start, i), quoteLines.join('\n')));
        continue;
      }

      // 有序 / 无序列表（支持嵌套、松散列表与缩进续行）
      if (_matchListItem(line) != null) {
        final (items, end) = _parseList(lines, i);
        i = end;
        blocks.add(_MdList(sourceOf(start, i), items));
        continue;
      }

      // 普通段落
      final paraLines = <String>[trimmed];
      i++;
      while (i < lines.length) {
        if (lines[i].trim().isEmpty || _startsNonParagraphBlock(lines, i)) {
          break;
        }
        paraLines.add(lines[i].trim());
        i++;
      }
      blocks.add(_MdParagraph(sourceOf(start, i), paraLines.join('\n')));
    }
    return blocks;
  }

  /// 行首缩进的列数（Tab 按 4 列计；不改写原文，代码块内的 Tab 得以原样保留）。
  static int _indentOf(String line) {
    var columns = 0;
    for (var k = 0; k < line.length; k++) {
      final unit = line.codeUnitAt(k);
      if (unit == 0x20) {
        columns += 1;
      } else if (unit == 0x09) {
        columns += 4;
      } else {
        break;
      }
    }
    return columns;
  }

  static String _stripIndent(String line, int indent) {
    var removed = 0;
    while (removed < indent && removed < line.length && line[removed] == ' ') {
      removed++;
    }
    return line.substring(removed);
  }

  /// 返回围栏起始标记（如 ```` ``` ````）；不是围栏起始行时返回 `null`。
  static String? _fenceMarkerOf(String line) {
    final match = _fenceOpen.firstMatch(line);
    if (match == null) return null;
    final marker = match.group(1)!;
    // 形如 ```code``` 的单行写法属于行内代码而非围栏。
    if (marker.startsWith('`') && match.group(2)!.contains('`')) return null;
    return marker;
  }

  static bool _isFenceClose(String line, String marker) {
    final trimmed = line.trim();
    return trimmed.startsWith(marker) &&
        trimmed.replaceAll(marker[0], '').isEmpty;
  }

  static bool _isTableHeaderAt(List<String> lines, int index) =>
      lines[index].contains('|') &&
      index + 1 < lines.length &&
      lines[index + 1].contains('|') &&
      _tableDivider.hasMatch(lines[index + 1]);

  /// 该行是否会开启一个非段落块（用于终止段落与列表续行）。
  static bool _startsNonParagraphBlock(List<String> lines, int index) {
    final line = lines[index];
    return _fenceMarkerOf(line) != null ||
        _rule.hasMatch(line) ||
        _heading.hasMatch(line) ||
        line.trimLeft().startsWith('>') ||
        _matchListItem(line) != null ||
        _isTableHeaderAt(lines, index);
  }

  static ({int indent, bool ordered, int number, String text})? _matchListItem(
    String line,
  ) {
    if (_rule.hasMatch(line)) return null;
    final ordered = _orderedItem.firstMatch(line);
    if (ordered != null) {
      return (
        indent: _indentOf(line),
        ordered: true,
        number: int.tryParse(ordered.group(2)!) ?? 1,
        text: ordered.group(3)!.trim(),
      );
    }
    final unordered = _unorderedItem.firstMatch(line);
    if (unordered != null) {
      return (
        indent: _indentOf(line),
        ordered: false,
        number: 0,
        text: unordered.group(2)!.trim(),
      );
    }
    return null;
  }

  /// 从 [start] 行起解析一个列表块，返回扁平化的条目（带层级）与块结束行号。
  static (List<_MdListItem>, int) _parseList(List<String> lines, int start) {
    final items = <_MdListItem>[];
    final indentStack = <int>[];
    var i = start;
    var end = start;
    var sawBlank = false;

    while (i < lines.length) {
      final line = lines[i];
      if (line.trim().isEmpty) {
        sawBlank = true;
        i++;
        continue;
      }

      final item = _matchListItem(line);
      if (item != null) {
        if (indentStack.isEmpty) {
          indentStack.add(item.indent);
        } else {
          while (indentStack.length > 1 && item.indent < indentStack.last) {
            indentStack.removeLast();
          }
          if (item.indent >= indentStack.last + 2 &&
              indentStack.length < _maxListDepth) {
            indentStack.add(item.indent);
          }
        }
        items.add(
          _MdListItem(
            level: indentStack.length - 1,
            ordered: item.ordered,
            number: item.number,
            text: item.text,
          ),
        );
        sawBlank = false;
        i++;
        end = i;
        continue;
      }

      // 续行：缩进文本，或紧跟在条目后的非块起始文本（惰性续行）。
      // 缩进的代码块、表格等仍交回顶层解析，保证其按块正常渲染。
      final continues = !_startsNonParagraphBlock(lines, i) &&
          (_indentOf(line) >= 2 || !sawBlank);
      if (!continues) break;
      final last = items.last;
      last.text = last.text.isEmpty ? line.trim() : '${last.text}\n${line.trim()}';
      sawBlank = false;
      i++;
      end = i;
    }

    _assignDisplayNumbers(items);
    return (items, end);
  }

  /// 为有序条目确定显示序号：同级连续条目的源序号严格递增时原样保留
  /// （兼容被代码块等打断后从 2、3 继续的列表），否则按首项序号顺延（兼容全部写成 `1.` 的惰性编号）。
  static void _assignDisplayNumbers(List<_MdListItem> items) {
    for (var level = 0; level < _maxListDepth; level++) {
      final run = <_MdListItem>[];
      void flush() {
        if (run.isEmpty) return;
        var increasing = true;
        for (var k = 1; k < run.length; k++) {
          if (run[k].number <= run[k - 1].number) {
            increasing = false;
            break;
          }
        }
        for (var k = 0; k < run.length; k++) {
          run[k].displayNumber =
              increasing ? run[k].number : run.first.number + k;
        }
        run.clear();
      }

      for (final item in items) {
        if (item.level < level) {
          flush();
        } else if (item.level == level) {
          if (item.ordered) {
            run.add(item);
          } else {
            flush();
          }
        }
      }
      flush();
    }
  }

  static List<TextAlign> _parseAlignments(String dividerLine, int columns) {
    final cells = _splitTableRow(dividerLine);
    return <TextAlign>[
      for (var c = 0; c < columns; c++)
        if (c >= cells.length)
          TextAlign.start
        else if (cells[c].startsWith(':') && cells[c].endsWith(':'))
          TextAlign.center
        else if (cells[c].endsWith(':'))
          TextAlign.end
        else
          TextAlign.start,
    ];
  }

  /// 按未转义的 `|` 拆分表格行（`\|` 视为单元格内的字面竖线，`<br>` 视为单元格内换行）。
  static List<String> _splitTableRow(String line) {
    var s = line.trim();
    if (s.startsWith('|')) s = s.substring(1);
    if (s.endsWith('|') && !s.endsWith(r'\|')) {
      s = s.substring(0, s.length - 1);
    }
    final cells = <String>[];
    final buf = StringBuffer();
    void flush() {
      cells.add(buf.toString().trim().replaceAll(_lineBreakTag, '\n'));
      buf.clear();
    }

    for (var k = 0; k < s.length; k++) {
      final ch = s[k];
      if (ch == r'\' && k + 1 < s.length && s[k + 1] == '|') {
        buf.write('|');
        k++;
      } else if (ch == '|') {
        flush();
      } else {
        buf.write(ch);
      }
    }
    flush();
    return cells;
  }
}

sealed class _MdBlock {
  const _MdBlock(this.source);

  /// 该块对应的原始 Markdown 片段，用作跨次解析复用渲染结果的等价签名。
  final String source;

  bool sameAs(_MdBlock other) =>
      runtimeType == other.runtimeType && source == other.source;
}

final class _MdHeading extends _MdBlock {
  const _MdHeading(super.source, {required this.level, required this.text});
  final int level;
  final String text;
}

final class _MdParagraph extends _MdBlock {
  const _MdParagraph(super.source, this.text);
  final String text;
}

final class _MdRule extends _MdBlock {
  const _MdRule(super.source);
}

final class _MdQuote extends _MdBlock {
  const _MdQuote(super.source, this.text);
  final String text;
}

final class _MdList extends _MdBlock {
  const _MdList(super.source, this.items);
  final List<_MdListItem> items;
}

class _MdListItem {
  _MdListItem({
    required this.level,
    required this.ordered,
    required this.number,
    required this.text,
  }) : displayNumber = number;

  final int level;
  final bool ordered;
  final int number;
  String text;
  int displayNumber;
}

final class _MdCodeBlock extends _MdBlock {
  const _MdCodeBlock(
    super.source, {
    required this.language,
    required this.code,
  });
  final String language;
  final String code;
}

final class _MdTable extends _MdBlock {
  const _MdTable(
    super.source, {
    required this.headers,
    required this.rows,
    required this.alignments,
  });
  final List<String> headers;
  final List<List<String>> rows;
  final List<TextAlign> alignments;
}

class _CodeBlockCard extends StatefulWidget {
  const _CodeBlockCard({
    required this.language,
    required this.code,
    required this.compact,
  });

  final String language;
  final String code;
  final bool compact;

  @override
  State<_CodeBlockCard> createState() => _CodeBlockCardState();
}

class _CodeBlockCardState extends State<_CodeBlockCard> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;
    final isGlass = context.isLiquidGlassEnabled;
    final bg = isGlass
        ? context.liquidGlass.fillTertiary
        : shad.muted.withValues(alpha: 0.72);

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
        border: Border.all(color: shad.border, width: ShadMetrics.borderWidth),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 5, 6, 4),
            child: Row(
              children: <Widget>[
                Text(
                  widget.language.isEmpty ? 'code' : widget.language,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: shad.mutedForeground,
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: _copy,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          _copied ? LucideIcons.check : LucideIcons.copy,
                          size: 12,
                          color: shad.mutedForeground,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? '已复制' : '复制',
                          style: TextStyle(
                            fontSize: 11,
                            color: shad.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: ShadMetrics.borderWidth, color: shad.border),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(10),
            child: Text(
              widget.code,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: widget.compact ? 11.8 : 12.2,
                height: 1.48,
                color: shad.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MarkdownTableCard extends StatelessWidget {
  const _MarkdownTableCard({
    required this.headers,
    required this.rows,
    required this.alignments,
    required this.baseStyle,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final List<TextAlign> alignments;
  final TextStyle baseStyle;

  @override
  Widget build(BuildContext context) {
    final shad = context.shad;
    final colCount = headers.length;
    if (colCount == 0) return const SizedBox.shrink();

    final cellStyle = baseStyle.copyWith(
      fontSize: (baseStyle.fontSize ?? 13.5) - 0.8,
      fontFeatures: CourseLensTheme.tabularFeatures,
    );
    final headerStyle = cellStyle.copyWith(fontWeight: FontWeight.w600);
    TextAlign alignOf(int column) =>
        column < alignments.length ? alignments[column] : TextAlign.start;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ShadMetrics.radiusMd),
        border: Border.all(color: shad.border, width: ShadMetrics.borderWidth),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder(
            horizontalInside: BorderSide(
              color: shad.border,
              width: ShadMetrics.borderWidth,
            ),
            verticalInside: BorderSide(
              color: shad.border.withValues(alpha: 0.6),
              width: ShadMetrics.borderWidth,
            ),
          ),
          children: <TableRow>[
            TableRow(
              decoration: BoxDecoration(color: shad.muted.withValues(alpha: 0.7)),
              children: <Widget>[
                for (var c = 0; c < colCount; c++)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: _MdInlineText(
                      headers[c],
                      style: headerStyle,
                      textAlign: alignOf(c),
                    ),
                  ),
              ],
            ),
            for (final row in rows)
              TableRow(
                children: <Widget>[
                  for (var c = 0; c < colCount; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6.5,
                      ),
                      child: _MdInlineText(
                        c < row.length ? row[c] : '',
                        style: cellStyle,
                        textAlign: alignOf(c),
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
