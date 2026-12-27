import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private static let appleWindowChannelName = "courselens/apple_window"
  private static let nativeGlassViewType = "courselens/native_glass_view"
  private static let nativeGlassPluginKey = "CourseLensNativeGlassView"

  private struct LiquidGlassState: Equatable {
    let enabled: Bool
    let isDark: Bool
    let highContrast: Bool
  }

  private struct WindowDefaults {
    let hasFullSizeContentView: Bool
    let titleVisibility: NSWindow.TitleVisibility
    let titlebarAppearsTransparent: Bool
    let titlebarSeparatorStyle: NSTitlebarSeparatorStyle
    let isOpaque: Bool
    let hasShadow: Bool
    let backgroundColor: NSColor?
  }

  private var flutterViewController: FlutterViewController?
  private var windowBackdropView: NSVisualEffectView?
  private var appleWindowChannel: FlutterMethodChannel?
  private var menuBarController: MenuBarController?
  private var windowDefaults: WindowDefaults?
  private var currentLiquidGlassState: LiquidGlassState?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.flutterViewController = flutterViewController

    let windowFrame = self.frame
    // Keep FlutterViewController directly as window.contentViewController so AppKit
    // routes mouseDown/mouseUp/keyboard events directly to FlutterViewController.
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    captureDefaultWindowState()

    RegisterGeneratedPlugins(registry: flutterViewController)
    setupAppleWindowBridge(for: flutterViewController)

    super.awakeFromNib()
  }

  private func captureDefaultWindowState() {
    self.windowDefaults = WindowDefaults(
      hasFullSizeContentView: self.styleMask.contains(.fullSizeContentView),
      titleVisibility: self.titleVisibility,
      titlebarAppearsTransparent: self.titlebarAppearsTransparent,
      titlebarSeparatorStyle: self.titlebarSeparatorStyle,
      isOpaque: self.isOpaque,
      hasShadow: self.hasShadow,
      backgroundColor: self.backgroundColor
    )
  }

  private func setupAppleWindowBridge(for flutterViewController: FlutterViewController) {
    let messenger = flutterViewController.engine.binaryMessenger
    let channel = FlutterMethodChannel(
      name: Self.appleWindowChannelName,
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      self.handleAppleWindowMethodCall(call, result: result)
    }
    self.appleWindowChannel = channel
    self.menuBarController = MenuBarController(binaryMessenger: messenger)

    let registrar = flutterViewController.registrar(forPlugin: Self.nativeGlassPluginKey)
    registrar.register(
      NativeGlassViewFactory(messenger: messenger),
      withId: Self.nativeGlassViewType
    )
  }

  private func handleAppleWindowMethodCall(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    switch call.method {
    case "getCapabilities":
      result([
        "supportsNativeLiquidGlass": Self.supportsNativeLiquidGlass,
        "osMajorVersion": ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
      ])

    case "setLiquidGlass":
      guard
        let args = call.arguments as? [String: Any],
        let enabled = args["enabled"] as? Bool,
        let isDark = args["isDark"] as? Bool
      else {
        result(
          FlutterError(
            code: "INVALID_ARGUMENTS",
            message: "Expected {enabled: Bool, isDark: Bool} for setLiquidGlass.",
            details: nil
          )
        )
        return
      }

      if Thread.isMainThread {
        self.applyLiquidGlass(enabled: enabled, isDark: isDark)
        result(nil)
      } else {
        DispatchQueue.main.async { [weak self] in
          self?.applyLiquidGlass(enabled: enabled, isDark: isDark)
          result(nil)
        }
      }

    case "showPopupMenu":
      let args = call.arguments as? [String: Any] ?? [:]
      if Thread.isMainThread {
        self.presentNativePopupMenu(args: args, result: result)
      } else {
        DispatchQueue.main.async { [weak self] in
          guard let self else {
            result(nil)
            return
          }
          self.presentNativePopupMenu(args: args, result: result)
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func presentNativePopupMenu(
    args: [String: Any],
    result: @escaping FlutterResult
  ) {
    guard let hostView = flutterViewController?.view else {
      result(nil)
      return
    }
    let entries = args["items"] as? [[String: Any]] ?? []
    guard !entries.isEmpty else {
      result(nil)
      return
    }

    let isDark = args["isDark"] as? Bool ?? false
    let x = CGFloat((args["x"] as? NSNumber)?.doubleValue ?? 0.0)
    let y = CGFloat((args["y"] as? NSNumber)?.doubleValue ?? 0.0)
    let height = CGFloat((args["height"] as? NSNumber)?.doubleValue ?? 0.0)

    let menu = NSMenu(title: "")
    menu.autoenablesItems = false
    menu.appearance = Self.resolvedAppearance(isDark: isDark)

    let target = PopupMenuSelectionTarget()
    var lastWasSeparator = true

    for entry in entries {
      let kind = entry["type"] as? String ?? "item"
      if kind == "divider" {
        if !lastWasSeparator {
          menu.addItem(.separator())
          lastWasSeparator = true
        }
        continue
      }

      guard let itemIndex = (entry["index"] as? NSNumber)?.intValue else { continue }
      let title = entry["title"] as? String ?? ""
      let subtitle = entry["subtitle"] as? String
      let sfSymbol = entry["sfSymbol"] as? String
      let checked = entry["checked"] as? Bool ?? false
      let enabled = entry["enabled"] as? Bool ?? true

      let displayTitle =
        (subtitle != nil && !subtitle!.isEmpty) ? "\(title)  (\(subtitle!))" : title
      let menuItem = NSMenuItem(
        title: displayTitle,
        action: enabled ? #selector(PopupMenuSelectionTarget.handleSelect(_:)) : nil,
        keyEquivalent: ""
      )
      menuItem.tag = itemIndex
      menuItem.target = enabled ? target : nil
      menuItem.isEnabled = enabled
      menuItem.state = checked ? .on : .off
      if let sfSymbol, !sfSymbol.isEmpty,
         let image = NSImage(systemSymbolName: sfSymbol, accessibilityDescription: nil)
      {
        menuItem.image = image
      }
      menu.addItem(menuItem)
      lastWasSeparator = false
    }

    if let lastItem = menu.items.last, lastItem.isSeparatorItem {
      menu.removeItem(lastItem)
    }

    let flutterBottomY = y + height + 4.0
    let appKitY = hostView.isFlipped ? flutterBottomY : (hostView.bounds.height - flutterBottomY)
    let anchorPoint = NSPoint(x: x, y: appKitY)
    _ = menu.popUp(positioning: nil, at: anchorPoint, in: hostView)
    result(target.selectedIndex)
  }

  private func applyLiquidGlass(enabled: Bool, isDark: Bool) {
    guard let flutterViewController else {
      return
    }

    let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    let nextState = LiquidGlassState(
      enabled: enabled,
      isDark: isDark,
      highContrast: highContrast
    )
    if currentLiquidGlassState == nextState {
      return
    }

    let targetAppearance = Self.resolvedAppearance(isDark: isDark, highContrast: highContrast)
    self.appearance = targetAppearance

    if enabled {
      self.styleMask.insert(.fullSizeContentView)
      self.titlebarAppearsTransparent = true
      self.titleVisibility = .hidden
      self.titlebarSeparatorStyle = .none
      self.isOpaque = false
      self.hasShadow = true
      // Keep a tiny non-zero alpha on the window background so WindowServer never
      // treats translucent regions as click-through to windows behind CourseLens.
      self.backgroundColor = NSColor(white: isDark ? 0.0 : 1.0, alpha: 0.002)
      flutterViewController.backgroundColor = .clear
      setWindowBackdropEnabled(
        true,
        in: flutterViewController.view,
        appearance: targetAppearance
      )
    } else {
      let defaults = self.windowDefaults
      setWindowBackdropEnabled(
        false,
        in: flutterViewController.view,
        appearance: targetAppearance
      )

      if defaults?.hasFullSizeContentView != true {
        self.styleMask.remove(.fullSizeContentView)
      }
      self.titlebarAppearsTransparent = defaults?.titlebarAppearsTransparent ?? false
      self.titleVisibility = defaults?.titleVisibility ?? .visible
      self.titlebarSeparatorStyle = defaults?.titlebarSeparatorStyle ?? .automatic
      self.isOpaque = defaults?.isOpaque ?? true
      self.hasShadow = defaults?.hasShadow ?? true

      let opaqueBackground = Self.resolvedOpaqueBackgroundColor(for: targetAppearance)
      self.backgroundColor = defaults?.backgroundColor ?? opaqueBackground
      flutterViewController.backgroundColor = opaqueBackground
    }

    self.invalidateShadow()
    currentLiquidGlassState = nextState
  }

  private func setWindowBackdropEnabled(
    _ enabled: Bool,
    in hostView: NSView,
    appearance: NSAppearance?
  ) {
    if enabled {
      let backdrop: NSVisualEffectView
      if let existing = windowBackdropView {
        backdrop = existing
      } else {
        backdrop = NonInteractiveWindowBackdropView(frame: hostView.bounds)
        if let firstSubview = hostView.subviews.first {
          hostView.addSubview(backdrop, positioned: .below, relativeTo: firstSubview)
        } else {
          hostView.addSubview(backdrop)
        }
        windowBackdropView = backdrop
      }
      backdrop.frame = hostView.bounds
      backdrop.appearance = appearance
      backdrop.isHidden = false
    } else {
      windowBackdropView?.removeFromSuperview()
      windowBackdropView = nil
    }
  }

  fileprivate static var supportsNativeLiquidGlass: Bool {
    #if compiler(>=6.2)
      if #available(macOS 26.0, *) {
        return true
      }
    #endif
    return false
  }

  static func resolvedAppearance(
    isDark: Bool,
    highContrast: Bool = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
  ) -> NSAppearance? {
    let preferredName: NSAppearance.Name
    if highContrast {
      preferredName = isDark
        ? .accessibilityHighContrastDarkAqua
        : .accessibilityHighContrastAqua
    } else {
      preferredName = isDark ? .darkAqua : .aqua
    }
    return NSAppearance(named: preferredName)
      ?? NSAppearance(named: isDark ? .darkAqua : .aqua)
  }

  private static func resolvedOpaqueBackgroundColor(for appearance: NSAppearance?) -> NSColor {
    guard let appearance else {
      return .windowBackgroundColor
    }
    var resolved = NSColor.windowBackgroundColor
    appearance.performAsCurrentDrawingAppearance {
      resolved = NSColor.windowBackgroundColor.usingColorSpace(.sRGB) ?? .windowBackgroundColor
    }
    return resolved
  }
}

/// Subtle window-level native translucency behind `FlutterView` (never intercepts input).
private final class NonInteractiveWindowBackdropView: NSVisualEffectView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    self.autoresizingMask = [.width, .height]
    self.material = .underWindowBackground
    self.blendingMode = .behindWindow
    self.state = .followsWindowActiveState
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    return nil
  }
}

private final class PopupMenuSelectionTarget: NSObject {
  var selectedIndex: Int?

  @objc func handleSelect(_ sender: NSMenuItem) {
    selectedIndex = sender.tag
  }
}

private func macColorFromArgb(_ argb: Int) -> NSColor {
  let a = CGFloat((argb >> 24) & 0xFF) / 255.0
  let r = CGFloat((argb >> 16) & 0xFF) / 255.0
  let g = CGFloat((argb >> 8) & 0xFF) / 255.0
  let b = CGFloat(argb & 0xFF) / 255.0
  return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

/// PlatformView factory for `'courselens/native_glass_view'` backing top-level shell & toolbar chrome.
private final class NativeGlassViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    let params = args as? [String: Any] ?? [:]
    let cornerRadius = CGFloat((params["cornerRadius"] as? NSNumber)?.doubleValue ?? 24.0)
    let isDark = params["isDark"] as? Bool ?? false
    let styleName = (params["style"] as? String ?? "regular").lowercased()
    let tintColor = (params["tintColorArgb"] as? NSNumber).map { macColorFromArgb($0.intValue) }
    let hidden = params["hidden"] as? Bool ?? false
    let appearance = MainFlutterWindow.resolvedAppearance(isDark: isDark)

    #if compiler(>=6.2)
      if #available(macOS 26.0, *) {
        return NonInteractiveNativeGlassView(
          frame: .zero,
          viewId: viewId,
          cornerRadius: cornerRadius,
          appearance: appearance,
          styleName: styleName,
          tintColor: tintColor,
          hidden: hidden,
          messenger: messenger
        )
      }
    #endif

    return NonInteractiveVisualEffectGlassView(
      frame: .zero,
      viewId: viewId,
      cornerRadius: cornerRadius,
      appearance: appearance,
      hidden: hidden,
      messenger: messenger
    )
  }

  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

#if compiler(>=6.2)
  @available(macOS 26.0, *)
  private final class NonInteractiveNativeGlassView: NSGlassEffectView {
    private var requestedCornerRadius: CGFloat
    private let channel: FlutterMethodChannel

    init(
      frame: NSRect,
      viewId: Int64,
      cornerRadius: CGFloat,
      appearance: NSAppearance?,
      styleName: String,
      tintColor: NSColor?,
      hidden: Bool,
      messenger: FlutterBinaryMessenger
    ) {
      self.requestedCornerRadius = max(0, cornerRadius)
      self.channel = FlutterMethodChannel(
        name: "courselens/native_glass_view_\(viewId)",
        binaryMessenger: messenger
      )
      super.init(frame: frame)
      self.autoresizingMask = [.width, .height]
      self.wantsLayer = true
      self.style = (styleName == "clear") ? .clear : .regular
      self.tintColor = tintColor
      self.cornerRadius = self.requestedCornerRadius
      self.appearance = appearance
      self.isHidden = hidden

      self.channel.setMethodCallHandler { [weak self] call, result in
        guard let self else {
          result(nil)
          return
        }
        if call.method == "updateState", let update = call.arguments as? [String: Any] {
          DispatchQueue.main.async { [weak self] in
            self?.applyUpdate(update)
            result(nil)
          }
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }

    deinit {
      channel.setMethodCallHandler(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    private func applyUpdate(_ params: [String: Any]) {
      if let isDark = params["isDark"] as? Bool {
        self.appearance = MainFlutterWindow.resolvedAppearance(isDark: isDark)
      }
      if let style = (params["style"] as? String)?.lowercased() {
        self.style = (style == "clear") ? .clear : .regular
      }
      if params["clearTint"] as? Bool == true {
        self.tintColor = nil
      } else if let argb = (params["tintColorArgb"] as? NSNumber)?.intValue {
        self.tintColor = macColorFromArgb(argb)
      }
      if let cornerRadius = (params["cornerRadius"] as? NSNumber)?.doubleValue {
        self.requestedCornerRadius = max(0, CGFloat(cornerRadius))
        self.needsLayout = true
      }
      if let hidden = params["hidden"] as? Bool {
        self.isHidden = hidden
      }
    }

    override func layout() {
      super.layout()
      let maxRadius = min(bounds.width, bounds.height) * 0.5
      self.cornerRadius =
        maxRadius > 0 ? min(requestedCornerRadius, maxRadius) : requestedCornerRadius
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      return nil
    }
  }
#endif

private final class NonInteractiveVisualEffectGlassView: NSVisualEffectView {
  private var requestedCornerRadius: CGFloat
  private let channel: FlutterMethodChannel

  init(
    frame: NSRect,
    viewId: Int64,
    cornerRadius: CGFloat,
    appearance: NSAppearance?,
    hidden: Bool,
    messenger: FlutterBinaryMessenger
  ) {
    self.requestedCornerRadius = max(0, cornerRadius)
    self.channel = FlutterMethodChannel(
      name: "courselens/native_glass_view_\(viewId)",
      binaryMessenger: messenger
    )
    super.init(frame: frame)
    self.autoresizingMask = [.width, .height]
    self.material = .sidebar
    self.blendingMode = .behindWindow
    self.state = .active
    self.wantsLayer = true
    self.layer?.masksToBounds = true
    self.layer?.cornerRadius = self.requestedCornerRadius
    self.appearance = appearance
    self.isHidden = hidden

    self.channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "updateState", let update = call.arguments as? [String: Any] {
        DispatchQueue.main.async { [weak self] in
          self?.applyUpdate(update)
          result(nil)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func applyUpdate(_ params: [String: Any]) {
    if let isDark = params["isDark"] as? Bool {
      self.appearance = MainFlutterWindow.resolvedAppearance(isDark: isDark)
    }
    if let cornerRadius = (params["cornerRadius"] as? NSNumber)?.doubleValue {
      self.requestedCornerRadius = max(0, CGFloat(cornerRadius))
      self.needsLayout = true
    }
    if let hidden = params["hidden"] as? Bool {
      self.isHidden = hidden
    }
  }

  override func layout() {
    super.layout()
    let maxRadius = min(bounds.width, bounds.height) * 0.5
    self.layer?.cornerRadius =
      maxRadius > 0 ? min(requestedCornerRadius, maxRadius) : requestedCornerRadius
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    return nil
  }
}
