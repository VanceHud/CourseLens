import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/runtime/apple_window_bridge.dart';
import '../state/app_controller.dart';
import 'motion.dart';

/// 仅在当前主标签页处于前台可见态（`AppleNativeGlassScope.isPageActiveOf(context) == true`）时
/// 响应 [AppController] 内容变更的轻量构建器：
/// - 切出标签页时自动解除监听并保留最后一次构建的子树（`O(1)` 切出零重建）；
/// - 离屏期间屏蔽非本页相关的 `notifyListeners()`，彻底消除隐藏大页同步重建风暴；
/// - 再次切回时仅当 `contentRevision`、附加监听源、主题或视口指标变化时才触发重建，
///   纯切页往返直接零开销复用缓存子树与 `RepaintBoundary` 离屏纹理。
class ActiveAppControllerBuilder extends StatefulWidget {
  const ActiveAppControllerBuilder({
    super.key,
    required this.builder,
    this.extraListenable,
  });

  final Widget Function(BuildContext context, AppController controller) builder;

  /// 可选附加变更源（如 AI 对话页同时监听 `AiController`）。
  final ChangeNotifier? extraListenable;

  @override
  State<ActiveAppControllerBuilder> createState() =>
      _ActiveAppControllerBuilderState();
}

class _ActiveAppControllerBuilderState
    extends State<ActiveAppControllerBuilder> {
  AppController? _controller;
  ChangeNotifier? _extra;
  bool _isActive = true;
  bool _listeningController = false;

  Widget? _cachedChild;
  int _builtContentRevision = -1;
  int _extraTick = 0;
  int _builtExtraTick = -1;
  ThemeData? _builtTheme;
  Size? _builtSize;
  EdgeInsets? _builtPadding;
  TextScaler? _builtTextScaler;
  CourseLensMotionSpec? _builtMotion;
  bool? _builtHighContrast;
  bool _dirtyFromWidgetUpdate = true;

  @override
  void initState() {
    super.initState();
    _syncExtraListenable(widget.extraListenable);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextController = context.read<AppController>();
    final nextActive = AppleNativeGlassScope.isPageActiveOf(context);

    if (!identical(_controller, nextController)) {
      _detachController();
      _controller = nextController;
      _builtContentRevision = -1;
    }

    _isActive = nextActive;
    if (_isActive) {
      _attachController();
    } else {
      _detachController();
    }
  }

  @override
  void didUpdateWidget(covariant ActiveAppControllerBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _dirtyFromWidgetUpdate = true;
    if (!identical(oldWidget.extraListenable, widget.extraListenable)) {
      _syncExtraListenable(widget.extraListenable);
      _extraTick++;
    }
  }

  @override
  void dispose() {
    _detachController();
    _syncExtraListenable(null);
    super.dispose();
  }

  void _attachController() {
    final ctrl = _controller;
    if (ctrl == null || _listeningController) return;
    ctrl.addListener(_onControllerChanged);
    _listeningController = true;
  }

  void _detachController() {
    final ctrl = _controller;
    if (ctrl == null || !_listeningController) return;
    ctrl.removeListener(_onControllerChanged);
    _listeningController = false;
  }

  void _syncExtraListenable(ChangeNotifier? next) {
    if (identical(_extra, next)) return;
    _extra?.removeListener(_onExtraChanged);
    _extra = next;
    _extra?.addListener(_onExtraChanged);
  }

  void _onControllerChanged() {
    if (!mounted || !_isActive) return;
    final ctrl = _controller;
    if (ctrl != null && ctrl.contentRevision == _builtContentRevision) {
      // 纯导航切页 / 分栏开关未变更业务数据，无需重建当前业务页。
      return;
    }
    setState(() {});
  }

  void _onExtraChanged() {
    _extraTick++;
    if (!mounted || !_isActive) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!_isActive && _cachedChild != null) {
      return _cachedChild!;
    }

    final controller = _controller ?? context.read<AppController>();
    final theme = Theme.of(context);
    final mediaSize = MediaQuery.sizeOf(context);
    final mediaPadding = MediaQuery.paddingOf(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final motion = CourseLensMotion.of(context);

    final canReuse = _cachedChild != null &&
        !_dirtyFromWidgetUpdate &&
        _builtContentRevision == controller.contentRevision &&
        _builtExtraTick == _extraTick &&
        _builtTheme == theme &&
        _builtSize == mediaSize &&
        _builtPadding == mediaPadding &&
        _builtTextScaler == textScaler &&
        _builtHighContrast == highContrast &&
        _builtMotion == motion;

    if (canReuse) {
      return _cachedChild!;
    }

    _dirtyFromWidgetUpdate = false;
    _builtContentRevision = controller.contentRevision;
    _builtExtraTick = _extraTick;
    _builtTheme = theme;
    _builtSize = mediaSize;
    _builtPadding = mediaPadding;
    _builtTextScaler = textScaler;
    _builtHighContrast = highContrast;
    _builtMotion = motion;

    final built = widget.builder(context, controller);
    _cachedChild = built;
    return built;
  }
}
