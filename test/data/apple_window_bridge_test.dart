import 'dart:async';

import 'package:courselens/data/runtime/apple_window_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    AppleWindowBridge.resetCapabilitiesCacheForTest();
    messenger.setMockMethodCallHandler(AppleWindowBridge.channel, null);
  });

  group('AppleWindowBridge.syncLiquidGlass', () {
    test('safely no-ops on macOS when no channel handler is registered', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

      await expectLater(
        AppleWindowBridge.syncLiquidGlass(enabled: true, isDark: false),
        completes,
      );
      await expectLater(
        AppleWindowBridge.syncLiquidGlass(enabled: false, isDark: true),
        completes,
      );
    });

    test('forwards setLiquidGlass arguments on macOS', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(
        AppleWindowBridge.channel,
        (MethodCall call) async {
          calls.add(call);
          return null;
        },
      );

      await AppleWindowBridge.syncLiquidGlass(enabled: true, isDark: true);
      await AppleWindowBridge.syncLiquidGlass(enabled: false, isDark: false);

      expect(calls, hasLength(2));
      expect(calls[0].method, AppleWindowBridge.setLiquidGlassMethod);
      expect(calls[0].arguments, <String, Object>{
        'enabled': true,
        'isDark': true,
      });
      expect(calls[1].method, AppleWindowBridge.setLiquidGlassMethod);
      expect(calls[1].arguments, <String, Object>{
        'enabled': false,
        'isDark': false,
      });
    });

    test('swallows PlatformException cleanly on macOS', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      messenger.setMockMethodCallHandler(
        AppleWindowBridge.channel,
        (MethodCall call) async {
          throw PlatformException(code: 'TEST_ERROR', message: 'boom');
        },
      );

      await expectLater(
        AppleWindowBridge.syncLiquidGlass(enabled: true, isDark: false),
        completes,
      );
    });

    test('does not invoke channel on non-macOS platforms', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(
        AppleWindowBridge.channel,
        (MethodCall call) async {
          calls.add(call);
          return null;
        },
      );

      for (final platform in <TargetPlatform>[
        TargetPlatform.iOS,
        TargetPlatform.android,
        TargetPlatform.windows,
        TargetPlatform.linux,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        await AppleWindowBridge.syncLiquidGlass(enabled: true, isDark: true);
      }

      expect(calls, isEmpty);
    });
  });

  group('AppleWindowBridge.supportsNativeLiquidGlass', () {
    test('returns false without invoking channel on non-Apple platforms', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(
        AppleWindowBridge.channel,
        (MethodCall call) async {
          calls.add(call);
          return <String, Object>{
            'supportsNativeLiquidGlass': true,
            'osMajorVersion': 26,
          };
        },
      );

      for (final platform in <TargetPlatform>[
        TargetPlatform.android,
        TargetPlatform.windows,
        TargetPlatform.linux,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(AppleWindowBridge.cachedSupportsNativeLiquidGlass, isFalse);
        expect(await AppleWindowBridge.supportsNativeLiquidGlass(), isFalse);
      }

      expect(calls, isEmpty);
    });

    test('returns false cleanly when channel handler is missing on iOS/macOS', () async {
      for (final platform in <TargetPlatform>[
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      ]) {
        AppleWindowBridge.resetCapabilitiesCacheForTest();
        debugDefaultTargetPlatformOverride = platform;

        expect(AppleWindowBridge.cachedSupportsNativeLiquidGlass, isNull);
        expect(await AppleWindowBridge.supportsNativeLiquidGlass(), isFalse);
        expect(AppleWindowBridge.cachedSupportsNativeLiquidGlass, isFalse);
      }
    });

    test('queries getCapabilities once and caches true on iOS and macOS', () async {
      var callCount = 0;
      messenger.setMockMethodCallHandler(
        AppleWindowBridge.channel,
        (MethodCall call) async {
          callCount++;
          expect(call.method, AppleWindowBridge.getCapabilitiesMethod);
          return <String, Object>{
            'supportsNativeLiquidGlass': true,
            'osMajorVersion': 26,
          };
        },
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(AppleWindowBridge.cachedSupportsNativeLiquidGlass, isNull);
      expect(await AppleWindowBridge.supportsNativeLiquidGlass(), isTrue);
      expect(AppleWindowBridge.cachedSupportsNativeLiquidGlass, isTrue);
      expect(await AppleWindowBridge.supportsNativeLiquidGlass(), isTrue);
      expect(callCount, 1);

      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(AppleWindowBridge.cachedSupportsNativeLiquidGlass, isNull);
      expect(await AppleWindowBridge.supportsNativeLiquidGlass(), isTrue);
      expect(AppleWindowBridge.cachedSupportsNativeLiquidGlass, isTrue);
      expect(await AppleWindowBridge.supportsNativeLiquidGlass(), isTrue);
      expect(callCount, 2);
    });

    test('deduplicates concurrent capability probes and handles false/errors', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      var callCount = 0;
      final completer = Completer<Map<String, Object>>();
      messenger.setMockMethodCallHandler(
        AppleWindowBridge.channel,
        (MethodCall call) {
          callCount++;
          return completer.future;
        },
      );

      final first = AppleWindowBridge.supportsNativeLiquidGlass();
      final second = AppleWindowBridge.supportsNativeLiquidGlass();
      completer.complete(<String, Object>{
        'supportsNativeLiquidGlass': false,
        'osMajorVersion': 15,
      });

      expect(await first, isFalse);
      expect(await second, isFalse);
      expect(callCount, 1);
      expect(AppleWindowBridge.cachedSupportsNativeLiquidGlass, isFalse);

      AppleWindowBridge.resetCapabilitiesCacheForTest();
      messenger.setMockMethodCallHandler(
        AppleWindowBridge.channel,
        (MethodCall call) async {
          throw PlatformException(code: 'UNAVAILABLE');
        },
      );
      expect(await AppleWindowBridge.supportsNativeLiquidGlass(), isFalse);
      expect(AppleWindowBridge.cachedSupportsNativeLiquidGlass, isFalse);
    });
  });

  group('NativeAppleGlassBackdrop', () {
    testWidgets('renders SizedBox.shrink on non-Apple platforms', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: NativeAppleGlassBackdrop(
            cornerRadius: 28,
            isDark: false,
          ),
        ),
      );

      expect(find.byType(UiKitView), findsNothing);
      expect(find.byType(AppKitView), findsNothing);
      expect(find.byType(SizedBox), findsOneWidget);

      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('renders transparent IgnorePointer UiKitView on iOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 320,
            height: 64,
            child: NativeAppleGlassBackdrop(
              cornerRadius: 32,
              isDark: true,
              interactive: true,
            ),
          ),
        ),
      );

      final uiKitViewFinder = find.byType(UiKitView);
      expect(uiKitViewFinder, findsOneWidget);
      expect(
        find.ancestor(
          of: uiKitViewFinder,
          matching: find.byType(IgnorePointer),
        ),
        findsWidgets,
      );

      final uiKitView = tester.widget<UiKitView>(uiKitViewFinder);
      expect(uiKitView.viewType, AppleWindowBridge.nativeGlassViewType);
      expect(
        uiKitView.hitTestBehavior,
        PlatformViewHitTestBehavior.transparent,
      );
      expect(uiKitView.creationParams, <String, Object>{
        'cornerRadius': 32.0,
        'isDark': true,
        'interactive': true,
      });
      expect(uiKitView.creationParamsCodec, isA<StandardMessageCodec>());

      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('renders transparent IgnorePointer AppKitView on macOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 240,
            height: 600,
            child: NativeAppleGlassBackdrop(
              cornerRadius: 24,
              isDark: false,
              interactive: false,
            ),
          ),
        ),
      );

      final appKitViewFinder = find.byType(AppKitView);
      expect(appKitViewFinder, findsOneWidget);
      expect(
        find.ancestor(
          of: appKitViewFinder,
          matching: find.byType(IgnorePointer),
        ),
        findsWidgets,
      );

      final appKitView = tester.widget<AppKitView>(appKitViewFinder);
      expect(appKitView.viewType, AppleWindowBridge.nativeGlassViewType);
      expect(
        appKitView.hitTestBehavior,
        PlatformViewHitTestBehavior.transparent,
      );
      expect(appKitView.creationParams, <String, Object>{
        'cornerRadius': 24.0,
        'isDark': false,
        'interactive': false,
      });
      expect(appKitView.creationParamsCodec, isA<StandardMessageCodec>());

      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('NativeAppleTabBar', () {
    const sampleItems = <NativeAppleTabItem>[
      NativeAppleTabItem(
        label: '课程',
        sfSymbol: 'book.pages',
        selectedSfSymbol: 'book.pages.fill',
      ),
      NativeAppleTabItem(
        label: '课表',
        sfSymbol: 'calendar',
        selectedSfSymbol: 'calendar',
      ),
      NativeAppleTabItem(
        label: '抢课',
        sfSymbol: 'bolt',
        selectedSfSymbol: 'bolt.fill',
      ),
    ];

    testWidgets('renders SizedBox.shrink on non-iOS platforms', (tester) async {
      for (final platform in const <TargetPlatform>[
        TargetPlatform.macOS,
        TargetPlatform.android,
        TargetPlatform.windows,
      ]) {
        debugDefaultTargetPlatformOverride = platform;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: NativeAppleTabBar(
              items: sampleItems,
              selectedIndex: 1,
              isDark: true,
              onSelectTab: (_) {},
            ),
          ),
        );

        expect(find.byType(UiKitView), findsNothing);
        expect(find.byType(SizedBox), findsOneWidget);
      }

      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
      'renders UiKitView with nativeTabBarViewType, EagerGestureRecognizer, and badge payload on iOS',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 390,
              height: 64,
              child: NativeAppleTabBar(
                items: sampleItems,
                selectedIndex: 1,
                isDark: true,
                grabTaskCount: 3,
                isGrabRunning: true,
                onSelectTab: (_) {},
              ),
            ),
          ),
        );

        final uiKitViewFinder = find.byType(UiKitView);
        expect(uiKitViewFinder, findsOneWidget);

        final uiKitView = tester.widget<UiKitView>(uiKitViewFinder);
        expect(uiKitView.viewType, AppleWindowBridge.nativeTabBarViewType);
        expect(
          uiKitView.hitTestBehavior,
          PlatformViewHitTestBehavior.opaque,
        );
        expect(uiKitView.gestureRecognizers, isNotNull);
        expect(uiKitView.gestureRecognizers, hasLength(1));
        expect(uiKitView.creationParamsCodec, isA<StandardMessageCodec>());

        final params = uiKitView.creationParams as Map<String, Object?>;
        expect(params['selectedIndex'], 1);
        expect(params['isDark'], isTrue);
        expect(params['grabTaskCount'], 3);
        expect(params['isGrabRunning'], isTrue);
        expect(params['hidden'], isFalse);
        final serializedItems = params['items'] as List<Object?>;
        expect(serializedItems, hasLength(3));
        final thirdItem = serializedItems[2] as Map<String, Object?>;
        expect(thirdItem['label'], '抢课');
        expect(thirdItem['sfSymbol'], 'bolt');
        expect(thirdItem['selectedSfSymbol'], 'bolt.fill');

        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'releases hit-testing and goes Offstage when hidden=true so buttons underneath remain clickable',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        var underlyingTaps = 0;

        Widget buildStack({required bool hidden}) {
          return Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 390,
              height: 120,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 60,
                    child: GestureDetector(
                      key: const Key('underlying-button'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => underlyingTaps += 1,
                      child: const SizedBox.expand(),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 76,
                    child: NativeAppleTabBar(
                      items: sampleItems,
                      selectedIndex: 1,
                      isDark: false,
                      hidden: hidden,
                      onSelectTab: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // Hidden: NativeAppleTabBar must be Offstage + IgnorePointer + transparent
        // and must NOT block taps on buttons underneath.
        await tester.pumpWidget(buildStack(hidden: true));
        await tester.pump();

        expect(find.byType(UiKitView), findsNothing);
        final hiddenUiKitFinder = find.byType(UiKitView, skipOffstage: false);
        expect(hiddenUiKitFinder, findsOneWidget);
        final hiddenUiKit = tester.widget<UiKitView>(hiddenUiKitFinder);
        expect(
          hiddenUiKit.hitTestBehavior,
          PlatformViewHitTestBehavior.transparent,
        );
        expect(hiddenUiKit.gestureRecognizers, isEmpty);

        await tester.tap(find.byKey(const Key('underlying-button')));
        await tester.pump();
        expect(underlyingTaps, 1);

        // Visible again: restores onstage opaque UiKitView with EagerGestureRecognizer.
        await tester.pumpWidget(buildStack(hidden: false));
        await tester.pump();

        final visibleUiKitFinder = find.byType(UiKitView);
        expect(visibleUiKitFinder, findsOneWidget);
        final visibleUiKit = tester.widget<UiKitView>(visibleUiKitFinder);
        expect(
          visibleUiKit.hitTestBehavior,
          PlatformViewHitTestBehavior.opaque,
        );
        expect(visibleUiKit.gestureRecognizers, hasLength(1));

        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'toggles Offstage and hit-testing via appleModalRouteObserver on modal push/pop',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

        await tester.pumpWidget(
          MaterialApp(
            navigatorObservers: <NavigatorObserver>[appleModalRouteObserver],
            home: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Builder(
                    builder: (context) => Center(
                      child: FilledButton(
                        key: const Key('open-modal-btn'),
                        onPressed: () {
                          showModalBottomSheet<void>(
                            context: context,
                            builder: (_) => const SizedBox(
                              height: 160,
                              child: Center(child: Text('Modal Sheet')),
                            ),
                          );
                        },
                        child: const Text('Open'),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 76,
                    child: NativeAppleTabBar(
                      items: sampleItems,
                      selectedIndex: 0,
                      isDark: false,
                      onSelectTab: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(UiKitView), findsOneWidget);

        await tester.tap(find.byKey(const Key('open-modal-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Modal Sheet'), findsOneWidget);
        expect(find.byType(UiKitView), findsNothing);
        final offstageUiKit = tester.widget<UiKitView>(
          find.byType(UiKitView, skipOffstage: false),
        );
        expect(
          offstageUiKit.hitTestBehavior,
          PlatformViewHitTestBehavior.transparent,
        );

        Navigator.of(tester.element(find.text('Modal Sheet'))).pop();
        await tester.pumpAndSettle();

        expect(find.byType(UiKitView), findsOneWidget);
        final restoredUiKit = tester.widget<UiKitView>(find.byType(UiKitView));
        expect(
          restoredUiKit.hitTestBehavior,
          PlatformViewHitTestBehavior.opaque,
        );

        debugDefaultTargetPlatformOverride = null;
      },
    );
  });

  group('AppleWindowBridge.showNativePopupMenu', () {
    test('invokes showPopupMenu on macOS and returns selected index', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      MethodCall? captured;
      messenger.setMockMethodCallHandler(
        AppleWindowBridge.channel,
        (MethodCall call) async {
          captured = call;
          return 2;
        },
      );

      final result = await AppleWindowBridge.showNativePopupMenu(
        anchorRect: const Rect.fromLTWH(120, 48, 88, 36),
        items: <Map<String, Object>>[
          const NativeAppleMenuPayloadEntry.item(
            index: 0,
            title: '2025-2026-1 学期',
            sfSymbol: 'calendar',
            checked: true,
          ).toMap(),
          const NativeAppleMenuPayloadEntry.divider().toMap(),
          const NativeAppleMenuPayloadEntry.item(
            index: 2,
            title: '2025-2026-2 学期',
            sfSymbol: 'calendar',
          ).toMap(),
        ],
        isDark: true,
      );

      expect(result, 2);
      expect(captured, isNotNull);
      expect(captured!.method, AppleWindowBridge.showPopupMenuMethod);
      final args = captured!.arguments as Map<Object?, Object?>;
      expect(args['x'], 120.0);
      expect(args['y'], 48.0);
      expect(args['width'], 88.0);
      expect(args['height'], 36.0);
      expect(args['isDark'], isTrue);
      expect((args['items'] as List<Object?>), hasLength(3));
    });

    test('returns null cleanly on non-macOS or PlatformException', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(
        await AppleWindowBridge.showNativePopupMenu(
          anchorRect: const Rect.fromLTWH(0, 0, 40, 32),
          items: const <Map<String, Object>>[],
          isDark: false,
        ),
        isNull,
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      messenger.setMockMethodCallHandler(
        AppleWindowBridge.channel,
        (_) async => throw PlatformException(code: 'CANCELLED'),
      );
      expect(
        await AppleWindowBridge.showNativePopupMenu(
          anchorRect: const Rect.fromLTWH(0, 0, 40, 32),
          items: const <Map<String, Object>>[],
          isDark: false,
        ),
        isNull,
      );
    });
  });

  group('Native iOS 26 Controls & AppleNativeGlassScope', () {
    Future<void> dispatchNativeEvent(
      String channelName,
      String method, [
      Object? arguments,
    ]) async {
      final data = const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      );
      final completer = Completer<void>();
      messenger.handlePlatformMessage(channelName, data, (_) {
        completer.complete();
      });
      await completer.future;
    }

    testWidgets(
      'NativeAppleSegmentedControl mounts UiKitView, handles native onChanged, and hides in inactive AppleNativeGlassScope',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        int? selectedFromNative;

        Widget buildScoped({required bool isPageActive}) {
          return Directionality(
            textDirection: TextDirection.ltr,
            child: AppleNativeGlassScope(
              isPageActive: isPageActive,
              useNativeGlass: true,
              child: SizedBox(
                width: 320,
                height: 38,
                child: NativeAppleSegmentedControl(
                  items: const <NativeAppleSegmentItem>[
                    NativeAppleSegmentItem(label: '周视图'),
                    NativeAppleSegmentItem(label: '日视图'),
                    NativeAppleSegmentItem(label: '列表视图'),
                  ],
                  selectedIndex: 0,
                  isDark: false,
                  onChanged: (idx) => selectedFromNative = idx,
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildScoped(isPageActive: true));
        final uiKit = tester.widget<UiKitView>(find.byType(UiKitView));
        expect(uiKit.viewType, AppleWindowBridge.nativeSegmentedControlViewType);
        expect(uiKit.hitTestBehavior, PlatformViewHitTestBehavior.opaque);
        expect(uiKit.gestureRecognizers, hasLength(1));

        uiKit.onPlatformViewCreated!(101);
        await dispatchNativeEvent(
          'courselens/native_segmented_control_101',
          'onChanged',
          <String, Object>{'index': 2},
        );
        expect(selectedFromNative, 2);

        // Inactive IndexedStack tab puts PlatformView Offstage + transparent
        await tester.pumpWidget(buildScoped(isPageActive: false));
        await tester.pump();
        expect(find.byType(UiKitView), findsNothing);
        final offstageUiKit = tester.widget<UiKitView>(
          find.byType(UiKitView, skipOffstage: false),
        );
        expect(
          offstageUiKit.hitTestBehavior,
          PlatformViewHitTestBehavior.transparent,
        );
        expect(offstageUiKit.gestureRecognizers, isEmpty);

        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'NativeAppleSwitch, NativeAppleSlider, NativeApplePullDownButton, and NativeAppleGlassButton bridge creationParams and callbacks',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        bool? switchVal;
        double? sliderVal;
        int? menuIdx;
        var buttonPressed = 0;

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              children: <Widget>[
                NativeAppleSwitch(
                  value: false,
                  isDark: true,
                  activeColorArgb: 0xFF30D158,
                  onChanged: (v) => switchVal = v,
                ),
                SizedBox(
                  width: 240,
                  child: NativeAppleSlider(
                    value: 18,
                    min: 12,
                    max: 25,
                    divisions: 13,
                    isDark: false,
                    onChanged: (v) => sliderVal = v,
                  ),
                ),
                SizedBox(
                  width: 40,
                  height: 36,
                  child: NativeApplePullDownButton(
                    entries: const <NativeAppleMenuPayloadEntry>[
                      NativeAppleMenuPayloadEntry.item(
                        index: 0,
                        title: '刷新课表',
                        sfSymbol: 'arrow.clockwise',
                      ),
                      NativeAppleMenuPayloadEntry.divider(),
                      NativeAppleMenuPayloadEntry.item(
                        index: 1,
                        title: '导出 .ics 日历',
                        sfSymbol: 'square.and.arrow.down',
                      ),
                    ],
                    isDark: false,
                    onSelectedIndex: (i) => menuIdx = i,
                  ),
                ),
                SizedBox(
                  width: 84,
                  height: 36,
                  child: NativeAppleGlassButton(
                    label: '本周',
                    sfSymbol: 'calendar',
                    style: 'prominent',
                    compact: true,
                    isDark: false,
                    onPressed: () => buttonPressed += 1,
                  ),
                ),
              ],
            ),
          ),
        );

        final views = tester.widgetList<UiKitView>(find.byType(UiKitView)).toList();
        expect(views, hasLength(4));
        expect(views[0].viewType, AppleWindowBridge.nativeSwitchViewType);
        expect(views[1].viewType, AppleWindowBridge.nativeSliderViewType);
        expect(views[2].viewType, AppleWindowBridge.nativePullDownButtonViewType);
        expect(views[3].viewType, AppleWindowBridge.nativeGlassButtonViewType);

        views[0].onPlatformViewCreated!(201);
        views[1].onPlatformViewCreated!(202);
        views[2].onPlatformViewCreated!(203);
        views[3].onPlatformViewCreated!(204);

        await dispatchNativeEvent(
          'courselens/native_switch_201',
          'onChanged',
          <String, Object>{'value': true},
        );
        await dispatchNativeEvent(
          'courselens/native_slider_202',
          'onChanged',
          <String, Object>{'value': 20.0},
        );
        await dispatchNativeEvent(
          'courselens/native_pull_down_button_203',
          'onSelected',
          <String, Object>{'index': 1},
        );
        await dispatchNativeEvent(
          'courselens/native_glass_button_204',
          'onPressed',
        );

        expect(switchVal, isTrue);
        expect(sliderVal, 20.0);
        expect(menuIdx, 1);
        expect(buttonPressed, 1);

        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'lazy-defers PlatformView instantiation in initially inactive AppleNativeGlassScope and bridges native SF Symbol pull-down params',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

        Widget buildLazyScope({required bool isPageActive}) {
          return Directionality(
            textDirection: TextDirection.ltr,
            child: AppleNativeGlassScope(
              isPageActive: isPageActive,
              useNativeGlass: true,
              child: Column(
                children: <Widget>[
                  const SizedBox(
                    width: 120,
                    height: 40,
                    child: NativeAppleGlassBackdrop(
                      cornerRadius: 999,
                      isDark: false,
                      interactive: false,
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: NativeApplePullDownButton(
                      entries: const <NativeAppleMenuPayloadEntry>[
                        NativeAppleMenuPayloadEntry.item(
                          index: 0,
                          title: '刷新课表',
                          sfSymbol: 'arrow.clockwise',
                        ),
                      ],
                      sfSymbol: 'ellipsis',
                      foregroundColorArgb: 0xFF14161B,
                      symbolPointSize: 17.0,
                      isDark: false,
                      onSelectedIndex: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // Initially inactive background tab must not allocate any UiKitView yet.
        await tester.pumpWidget(buildLazyScope(isPageActive: false));
        expect(find.byType(UiKitView, skipOffstage: false), findsNothing);

        // Once activated, both native views mount with expected params.
        await tester.pumpWidget(buildLazyScope(isPageActive: true));
        await tester.pump();
        final mountedViews = tester.widgetList<UiKitView>(find.byType(UiKitView)).toList();
        expect(mountedViews, hasLength(2));
        final pullDownParams =
            mountedViews[1].creationParams as Map<String, Object?>;
        expect(pullDownParams['sfSymbol'], 'ellipsis');
        expect(pullDownParams['foregroundColorArgb'], 0xFF14161B);
        expect(pullDownParams['symbolPointSize'], 17.0);

        // Switching away again preserves the mounted instances Offstage.
        await tester.pumpWidget(buildLazyScope(isPageActive: false));
        await tester.pump();
        expect(find.byType(UiKitView), findsNothing);
        expect(find.byType(UiKitView, skipOffstage: false), findsNWidgets(2));

        // Verify updated iOS 26 headroom dimensions for switch and slider.
        expect(NativeAppleSwitch.intrinsicWidth, 74.0);
        expect(NativeAppleSwitch.intrinsicHeight, 42.0);
        expect(NativeAppleSlider.intrinsicHeight, 44.0);

        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'suspends all underlying UiKitViews Offstage across modal push and exit animation, then restores without unmount',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

        final backgroundKey = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            navigatorObservers: <NavigatorObserver>[appleModalRouteObserver],
            home: Scaffold(
              body: Column(
                key: backgroundKey,
                children: <Widget>[
                  const SizedBox(
                    width: 120,
                    height: 40,
                    child: NativeAppleGlassBackdrop(
                      cornerRadius: 999,
                      isDark: true,
                    ),
                  ),
                  SizedBox(
                    width: 280,
                    height: 44,
                    child: NativeAppleSegmentedControl(
                      items: const <NativeAppleSegmentItem>[
                        NativeAppleSegmentItem(label: '成绩单'),
                        NativeAppleSegmentItem(label: '考试安排'),
                      ],
                      selectedIndex: 0,
                      isDark: true,
                      onChanged: (_) {},
                    ),
                  ),
                  NativeAppleSwitch(
                    value: true,
                    isDark: true,
                    onChanged: (_) {},
                  ),
                  SizedBox(
                    width: 220,
                    child: NativeAppleSlider(
                      value: 0.5,
                      isDark: true,
                      onChanged: (_) {},
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    height: 36,
                    child: NativeApplePullDownButton(
                      entries: const <NativeAppleMenuPayloadEntry>[
                        NativeAppleMenuPayloadEntry.item(
                          index: 0,
                          title: '按学期倒序',
                        ),
                      ],
                      isDark: true,
                      onSelectedIndex: (_) {},
                    ),
                  ),
                  Builder(
                    builder: (context) => FilledButton(
                      key: const Key('open-sheet-btn'),
                      onPressed: () {
                        showModalBottomSheet<void>(
                          context: context,
                          builder: (_) => SizedBox(
                            height: 220,
                            child: Column(
                              children: <Widget>[
                                const Text('Sheet Body'),
                                SizedBox(
                                  width: 220,
                                  child: NativeAppleSlider(
                                    value: 0.8,
                                    isDark: true,
                                    onChanged: (_) {},
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                      child: const Text('Open Sheet'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final bgOnstageBefore = find.descendant(
          of: find.byKey(backgroundKey),
          matching: find.byType(UiKitView),
        );
        expect(bgOnstageBefore, findsNWidgets(5));

        // Push modal sheet: all 5 background UiKitViews move Offstage (keeping Elements alive),
        // leaving only the sheet's own UiKitView onstage.
        await tester.tap(find.byKey(const Key('open-sheet-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Sheet Body'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(backgroundKey),
            matching: find.byType(UiKitView),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(backgroundKey),
            matching: find.byType(UiKitView, skipOffstage: false),
            skipOffstage: false,
          ),
          findsNWidgets(5),
        );
        expect(find.byType(UiKitView), findsOneWidget);

        // Start pop transition: mid-exit animation, background UiKitViews stay Offstage.
        Navigator.of(tester.element(find.text('Sheet Body'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          find.descendant(
            of: find.byKey(backgroundKey),
            matching: find.byType(UiKitView),
          ),
          findsNothing,
        );

        // Once exit animation settles, all 5 background UiKitViews return onstage.
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(backgroundKey),
            matching: find.byType(UiKitView),
          ),
          findsNWidgets(5),
        );

        debugDefaultTargetPlatformOverride = null;
      },
    );
  });
}
