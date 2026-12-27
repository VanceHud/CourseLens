import Flutter
import PhotosUI
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let appleWindowChannelName = "courselens/apple_window"
  private static let glanceChannelName = "courselens/glance"
  private static let nativeGlassViewType = "courselens/native_glass_view"
  private static let nativeTabBarViewType = "courselens/native_tab_bar"
  private static let nativeSegmentedControlViewType = "courselens/native_segmented_control"
  private static let nativeSwitchViewType = "courselens/native_switch"
  private static let nativeSliderViewType = "courselens/native_slider"
  private static let nativePullDownButtonViewType = "courselens/native_pull_down_button"
  private static let nativeGlassButtonViewType = "courselens/native_glass_button"

  static let deepLinkScheme = "courselens"

  private static weak var sharedInstance: AppDelegate?

  static var current: AppDelegate? {
    sharedInstance ?? (UIApplication.shared.delegate as? AppDelegate)
  }

  private var appleWindowChannel: FlutterMethodChannel?
  private var glanceChannel: FlutterMethodChannel?
  private let liveActivityManager = LiveActivityManager()
  private var activeImagePickerCoordinator: NativeImagePickerCoordinator?

  private var pendingInitialDeepLink: String?
  private var hasDartPolledInitialDeepLink = false
  private var lastDispatchedWarmDeepLink: (url: String, timestamp: TimeInterval)?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    Self.sharedInstance = self
    if let launchUrl = launchOptions?[.url] as? URL,
       launchUrl.scheme?.lowercased() == Self.deepLinkScheme
    {
      handleIncomingDeepLink(launchUrl)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if url.scheme?.lowercased() == Self.deepLinkScheme {
      handleIncomingDeepLink(url)
      return true
    }
    return super.application(app, open: url, options: options)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    Self.sharedInstance = self
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    setupAppleWindowBridge(with: engineBridge.applicationRegistrar)
    setupGlanceBridge(with: engineBridge.applicationRegistrar)
    liveActivityManager.register(with: engineBridge.applicationRegistrar)
  }

  func handleIncomingDeepLink(_ url: URL) {
    guard url.scheme?.lowercased() == Self.deepLinkScheme else { return }
    let rawUrl = url.absoluteString
    let deliver = { [weak self] in
      guard let self else { return }
      if self.hasDartPolledInitialDeepLink, let channel = self.glanceChannel {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = self.lastDispatchedWarmDeepLink,
           last.url == rawUrl,
           now - last.timestamp < 0.25
        {
          return
        }
        self.lastDispatchedWarmDeepLink = (rawUrl, now)
        channel.invokeMethod("onDeepLink", arguments: ["url": rawUrl])
      } else {
        self.pendingInitialDeepLink = rawUrl
      }
    }
    if Thread.isMainThread {
      deliver()
    } else {
      DispatchQueue.main.async(execute: deliver)
    }
  }

  private func setupGlanceBridge(with registrar: FlutterApplicationRegistrar) {
    let channel = FlutterMethodChannel(
      name: Self.glanceChannelName,
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      switch call.method {
      case "updateSnapshot":
        guard
          let args = call.arguments as? [String: Any],
          let snapshotJson = args["snapshotJson"] as? String
        else {
          result(
            FlutterError(
              code: "INVALID_ARGUMENTS",
              message: "Expected {snapshotJson: String, isDark: Bool}.",
              details: nil
            )
          )
          return
        }
        let isDark = args["isDark"] as? Bool
        GlanceSharedStore.saveSnapshotJson(snapshotJson, isDark: isDark)
        Self.reloadAllWidgetTimelines()
        result(true)

      case "clearSnapshot":
        GlanceSharedStore.clearSnapshot()
        Self.reloadAllWidgetTimelines()
        result(true)

      case "getDiagnostics":
        result(GlanceSharedStore.diagnosticsDictionary())

      case "getInitialDeepLink":
        let consume = { [weak self] in
          guard let self else {
            result(nil)
            return
          }
          self.hasDartPolledInitialDeepLink = true
          let url = self.pendingInitialDeepLink
          self.pendingInitialDeepLink = nil
          if let url {
            self.lastDispatchedWarmDeepLink = (url, ProcessInfo.processInfo.systemUptime)
          }
          result(url)
        }
        if Thread.isMainThread {
          consume()
        } else {
          DispatchQueue.main.async(execute: consume)
        }

      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.glanceChannel = channel
  }

  private static func reloadAllWidgetTimelines() {
    GlanceWidgetReloader.markDirtyAndReload()
  }

  private func setupAppleWindowBridge(with registrar: FlutterApplicationRegistrar) {
    let messenger = registrar.messenger()
    let channel = FlutterMethodChannel(
      name: Self.appleWindowChannelName,
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getCapabilities":
        result([
          "supportsNativeLiquidGlass": Self.supportsNativeLiquidGlass,
          "osMajorVersion": ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        ])
      case "setLiquidGlass":
        // Window translucency is macOS-specific; iOS renders edge-to-edge natively.
        result(nil)
      case "pickImages":
        let args = call.arguments as? [String: Any] ?? [:]
        self?.presentImagePicker(source: .photos, args: args, result: result)
      case "takePhoto":
        let args = call.arguments as? [String: Any] ?? [:]
        self?.presentImagePicker(source: .camera, args: args, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.appleWindowChannel = channel

    registrar.register(
      NativeGlassPlatformViewFactory(messenger: messenger),
      withId: Self.nativeGlassViewType
    )
    registrar.register(
      NativeTabBarPlatformViewFactory(messenger: messenger),
      withId: Self.nativeTabBarViewType
    )
    registrar.register(
      NativeSegmentedControlPlatformViewFactory(messenger: messenger),
      withId: Self.nativeSegmentedControlViewType
    )
    registrar.register(
      NativeSwitchPlatformViewFactory(messenger: messenger),
      withId: Self.nativeSwitchViewType
    )
    registrar.register(
      NativeSliderPlatformViewFactory(messenger: messenger),
      withId: Self.nativeSliderViewType
    )
    registrar.register(
      NativePullDownButtonPlatformViewFactory(messenger: messenger),
      withId: Self.nativePullDownButtonViewType
    )
    registrar.register(
      NativeGlassButtonPlatformViewFactory(messenger: messenger),
      withId: Self.nativeGlassButtonViewType
    )
  }

  private static var supportsNativeLiquidGlass: Bool {
    #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        return true
      }
    #endif
    return false
  }

  fileprivate func presentImagePicker(
    source: NativeImageSource,
    args: [String: Any],
    result: @escaping FlutterResult
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self else {
        result(nil)
        return
      }
      guard let presenter = Self.topViewController() else {
        result(
          FlutterError(
            code: "NO_VIEW_CONTROLLER",
            message: "未找到可用的视图控制器以打开图片选择器",
            details: nil
          )
        )
        return
      }
      let maxImages = max(1, min(4, (args["maxImages"] as? NSNumber)?.intValue ?? 4))
      let maxDimension = max(512.0, (args["maxDimension"] as? NSNumber)?.doubleValue ?? 1600.0)
      let jpegQuality = max(0.3, min(0.95, (args["jpegQuality"] as? NSNumber)?.doubleValue ?? 0.82))

      let coordinator = NativeImagePickerCoordinator(
        maxImages: maxImages,
        maxDimension: CGFloat(maxDimension),
        jpegQuality: CGFloat(jpegQuality)
      ) { [weak self] payload, error in
        self?.activeImagePickerCoordinator = nil
        if let error {
          result(error)
        } else {
          result(payload)
        }
      }
      self.activeImagePickerCoordinator = coordinator
      coordinator.present(source: source, from: presenter)
    }
  }

  private static func topViewController(base: UIViewController? = nil) -> UIViewController? {
    let root: UIViewController? = base ?? {
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      let keyWindow = scenes
        .flatMap { $0.windows }
        .first(where: { $0.isKeyWindow }) ?? scenes.flatMap { $0.windows }.first
      return keyWindow?.rootViewController
    }()
    if let nav = root as? UINavigationController {
      return topViewController(base: nav.visibleViewController)
    }
    if let tab = root as? UITabBarController, let selected = tab.selectedViewController {
      return topViewController(base: selected)
    }
    if let presented = root?.presentedViewController {
      return topViewController(base: presented)
    }
    return root
  }
}

fileprivate enum NativeImageSource {
  case photos
  case camera
}

private final class NativeImagePickerCoordinator: NSObject,
  PHPickerViewControllerDelegate,
  UIImagePickerControllerDelegate,
  UINavigationControllerDelegate
{
  private let maxImages: Int
  private let maxDimension: CGFloat
  private let jpegQuality: CGFloat
  private var completion: (([[String: Any]]?, FlutterError?) -> Void)?

  init(
    maxImages: Int,
    maxDimension: CGFloat,
    jpegQuality: CGFloat,
    completion: @escaping ([[String: Any]]?, FlutterError?) -> Void
  ) {
    self.maxImages = maxImages
    self.maxDimension = maxDimension
    self.jpegQuality = jpegQuality
    self.completion = completion
    super.init()
  }

  func present(source: NativeImageSource, from presenter: UIViewController) {
    switch source {
    case .photos:
      var config = PHPickerConfiguration(photoLibrary: .shared())
      config.filter = .images
      config.selectionLimit = maxImages
      config.preferredAssetRepresentationMode = .current
      let picker = PHPickerViewController(configuration: config)
      picker.delegate = self
      presenter.present(picker, animated: true)
    case .camera:
      guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
        finish(
          payload: nil,
          error: FlutterError(
            code: "CAMERA_UNAVAILABLE",
            message: "当前设备无可用相机",
            details: nil
          )
        )
        return
      }
      let picker = UIImagePickerController()
      picker.sourceType = .camera
      picker.mediaTypes = ["public.image"]
      picker.delegate = self
      presenter.present(picker, animated: true)
    }
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard !results.isEmpty else {
      finish(payload: [], error: nil)
      return
    }

    let group = DispatchGroup()
    let lock = NSLock()
    var indexedPayloads: [(Int, [String: Any])] = []

    for (idx, item) in results.prefix(maxImages).enumerated() {
      let provider = item.itemProvider
      guard provider.canLoadObject(ofClass: UIImage.self) else { continue }
      let suggested = provider.suggestedName ?? "photo_\(idx + 1)"
      group.enter()
      provider.loadObject(ofClass: UIImage.self) { [maxDimension, jpegQuality] object, _ in
        defer { group.leave() }
        guard let image = object as? UIImage,
              let encoded = Self.encodeImage(
                image,
                suggestedName: suggested,
                maxDimension: maxDimension,
                jpegQuality: jpegQuality
              )
        else { return }
        lock.lock()
        indexedPayloads.append((idx, encoded))
        lock.unlock()
      }
    }

    group.notify(queue: .main) { [weak self] in
      let ordered = indexedPayloads.sorted { $0.0 < $1.0 }.map { $0.1 }
      self?.finish(payload: ordered, error: nil)
    }
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true)
    finish(payload: [], error: nil)
  }

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    picker.dismiss(animated: true)
    let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage
    guard let image,
          let encoded = Self.encodeImage(
            image,
            suggestedName: "camera_photo",
            maxDimension: maxDimension,
            jpegQuality: jpegQuality
          )
    else {
      finish(payload: [], error: nil)
      return
    }
    finish(payload: [encoded], error: nil)
  }

  private func finish(payload: [[String: Any]]?, error: FlutterError?) {
    guard let cb = completion else { return }
    completion = nil
    cb(payload, error)
  }

  private static func encodeImage(
    _ image: UIImage,
    suggestedName: String,
    maxDimension: CGFloat,
    jpegQuality: CGFloat
  ) -> [String: Any]? {
    let pixelW = image.size.width * image.scale
    let pixelH = image.size.height * image.scale
    let maxSide = max(pixelW, pixelH)
    let targetSize: CGSize
    if maxSide > maxDimension && maxSide > 0 {
      let ratio = maxDimension / maxSide
      targetSize = CGSize(
        width: max(1.0, floor(pixelW * ratio)),
        height: max(1.0, floor(pixelH * ratio))
      )
    } else {
      targetSize = CGSize(width: max(1.0, pixelW), height: max(1.0, pixelH))
    }

    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1.0
    let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
    let normalized = renderer.image { _ in
      image.draw(in: CGRect(origin: .zero, size: targetSize))
    }
    guard let jpegData = normalized.jpegData(compressionQuality: jpegQuality) else {
      return nil
    }
    let cleanBase = suggestedName
      .replacingOccurrences(of: "/", with: "_")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let finalName = cleanBase.lowercased().hasSuffix(".jpg") || cleanBase.lowercased().hasSuffix(".jpeg")
      ? cleanBase
      : "\(cleanBase.isEmpty ? "photo" : cleanBase).jpg"
    return [
      "name": finalName,
      "mimeType": "image/jpeg",
      "bytes": FlutterStandardTypedData(bytes: jpegData),
      "width": Int(targetSize.width),
      "height": Int(targetSize.height),
    ]
  }
}

fileprivate enum NativeAppleThemePalette {
  static func colorFromArgb(_ argb: Int) -> UIColor {
    let a = CGFloat((argb >> 24) & 0xFF) / 255.0
    let r = CGFloat((argb >> 16) & 0xFF) / 255.0
    let g = CGFloat((argb >> 8) & 0xFF) / 255.0
    let b = CGFloat(argb & 0xFF) / 255.0
    return UIColor(red: r, green: g, blue: b, alpha: a)
  }

  static func defaultAccent(isDark: Bool) -> UIColor {
    return isDark
      ? UIColor(red: 0.431, green: 0.584, blue: 0.961, alpha: 1.0) // #6E95F5
      : UIColor(red: 0.173, green: 0.322, blue: 0.710, alpha: 1.0) // #2C52B5
  }

  static func defaultGreen(isDark: Bool) -> UIColor {
    return isDark
      ? UIColor(red: 0.306, green: 0.749, blue: 0.573, alpha: 1.0) // #4EBF92
      : UIColor(red: 0.118, green: 0.478, blue: 0.337, alpha: 1.0) // #1E7A56
  }
}

// MARK: - Native Liquid Glass Surface PlatformView (`courselens/native_glass_view`)

private final class NativeGlassPlatformViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativeGlassPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

private final class NativeGlassContainerView: UIView {
  let effectView: UIVisualEffectView
  private var lastAppliedIsCapsule: Bool?
  private var lastAppliedRadius: CGFloat?
  var requestedCornerRadius: CGFloat {
    didSet {
      if abs(oldValue - requestedCornerRadius) > 0.01 {
        applyCornerGeometry()
      }
    }
  }

  init(frame: CGRect, effect: UIVisualEffect, cornerRadius: CGFloat) {
    self.effectView = UIVisualEffectView(effect: effect)
    self.requestedCornerRadius = max(0.0, cornerRadius)
    super.init(frame: frame)

    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    isUserInteractionEnabled = false

    effectView.backgroundColor = .clear
    effectView.isOpaque = false
    effectView.clipsToBounds = false
    effectView.isUserInteractionEnabled = false
    addSubview(effectView)
    applyCornerGeometry()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil {
      setNeedsLayout()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if effectView.frame != bounds {
      effectView.frame = bounds
    }
    applyCornerGeometry()
  }

  private func applyCornerGeometry() {
    let minSide = min(bounds.width, bounds.height)
    let maxRadius = minSide * 0.5
    let isCapsule =
      requestedCornerRadius >= 999.0 ||
      (maxRadius > 0.0 && requestedCornerRadius >= maxRadius - 0.5)

    #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        let targetRadius: CGFloat = isCapsule ? -1.0 : requestedCornerRadius
        if lastAppliedIsCapsule == isCapsule,
           let prev = lastAppliedRadius,
           abs(prev - targetRadius) < 0.01
        {
          return
        }
        lastAppliedIsCapsule = isCapsule
        lastAppliedRadius = targetRadius
        effectView.clipsToBounds = false
        effectView.cornerConfiguration =
          isCapsule
          ? .capsule()
          : .corners(radius: .fixed(Double(requestedCornerRadius)))
        return
      }
    #endif

    let resolvedRadius = maxRadius > 0.0 ? min(requestedCornerRadius, maxRadius) : requestedCornerRadius
    if lastAppliedIsCapsule == isCapsule,
       let prev = lastAppliedRadius,
       abs(prev - resolvedRadius) < 0.01
    {
      return
    }
    lastAppliedIsCapsule = isCapsule
    lastAppliedRadius = resolvedRadius
    effectView.layer.cornerRadius = resolvedRadius
    effectView.layer.cornerCurve = .continuous
    effectView.clipsToBounds = true
  }
}

private final class NativeGlassPlatformView: NSObject, FlutterPlatformView {
  private let containerView: NativeGlassContainerView
  private let channel: FlutterMethodChannel
  private var currentIsDark: Bool
  private var currentInteractive: Bool
  private var currentStyleName: String
  private var currentTintColor: UIColor?

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    let params = args as? [String: Any] ?? [:]
    let cornerRadius = max(0.0, (params["cornerRadius"] as? NSNumber)?.doubleValue ?? 24.0)
    let isDark = params["isDark"] as? Bool ?? false
    let interactive = params["interactive"] as? Bool ?? false
    let styleName = (params["style"] as? String ?? "regular").lowercased()
    let tintColor = (params["tintColorArgb"] as? NSNumber).map {
      NativeAppleThemePalette.colorFromArgb($0.intValue)
    }
    let hidden = params["hidden"] as? Bool ?? false

    self.currentIsDark = isDark
    self.currentInteractive = interactive
    self.currentStyleName = styleName
    self.currentTintColor = tintColor

    let effect = Self.makeEffect(
      isDark: isDark,
      interactive: interactive,
      styleName: styleName,
      tintColor: tintColor
    )
    let container = NativeGlassContainerView(
      frame: frame,
      effect: effect,
      cornerRadius: CGFloat(cornerRadius)
    )
    let uiStyle: UIUserInterfaceStyle = isDark ? .dark : .light
    container.overrideUserInterfaceStyle = uiStyle
    container.effectView.overrideUserInterfaceStyle = uiStyle
    container.isHidden = hidden
    container.alpha = hidden ? 0.0 : 1.0

    self.containerView = container
    self.channel = FlutterMethodChannel(
      name: "courselens/native_glass_view_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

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

  func view() -> UIView {
    return containerView
  }

  private func applyUpdate(_ params: [String: Any]) {
    var needsEffectRefresh = false

    if let isDark = params["isDark"] as? Bool, isDark != currentIsDark {
      currentIsDark = isDark
      let uiStyle: UIUserInterfaceStyle = isDark ? .dark : .light
      containerView.overrideUserInterfaceStyle = uiStyle
      containerView.effectView.overrideUserInterfaceStyle = uiStyle
      needsEffectRefresh = true
    }

    if let interactive = params["interactive"] as? Bool, interactive != currentInteractive {
      currentInteractive = interactive
      needsEffectRefresh = true
    }

    if let style = (params["style"] as? String)?.lowercased(), style != currentStyleName {
      currentStyleName = style
      needsEffectRefresh = true
    }

    if params["clearTint"] as? Bool == true {
      if currentTintColor != nil {
        currentTintColor = nil
        needsEffectRefresh = true
      }
    } else if let argb = (params["tintColorArgb"] as? NSNumber)?.intValue {
      let nextTint = NativeAppleThemePalette.colorFromArgb(argb)
      if currentTintColor != nextTint {
        currentTintColor = nextTint
        needsEffectRefresh = true
      }
    }

    if needsEffectRefresh {
      containerView.effectView.effect = Self.makeEffect(
        isDark: currentIsDark,
        interactive: currentInteractive,
        styleName: currentStyleName,
        tintColor: currentTintColor
      )
    }

    if let cornerRadius = (params["cornerRadius"] as? NSNumber)?.doubleValue {
      containerView.requestedCornerRadius = CGFloat(max(0.0, cornerRadius))
    }

    if let hidden = params["hidden"] as? Bool {
      containerView.isHidden = hidden
      containerView.alpha = hidden ? 0.0 : 1.0
      if !hidden {
        containerView.setNeedsLayout()
      }
    }
  }

  private static func makeEffect(
    isDark: Bool,
    interactive: Bool,
    styleName: String,
    tintColor: UIColor?
  ) -> UIVisualEffect {
    #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        let style: UIGlassEffect.Style = (styleName == "clear") ? .clear : .regular
        let glassEffect = UIGlassEffect(style: style)
        glassEffect.isInteractive = interactive
        glassEffect.tintColor = tintColor
        return glassEffect
      }
    #endif
    let blurStyle: UIBlurEffect.Style =
      isDark ? .systemThinMaterialDark : .systemThinMaterialLight
    return UIBlurEffect(style: blurStyle)
  }
}

// MARK: - Native iOS 26 Liquid Glass UITabBar PlatformView (`courselens/native_tab_bar`)

private final class NativeTabBarPlatformViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativeTabBarPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

private final class NativeTabBarContainerView: UIView {
  /// Headroom above `UITabBar` so iOS 26's Liquid Glass morphing selection lens
  /// (~12–14pt above bar top during touch/scrub) is never clipped.
  static let lensHeadroom: CGFloat = 14.0

  let tabBar = UITabBar(frame: .zero)

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false

    tabBar.translatesAutoresizingMaskIntoConstraints = false
    addSubview(tabBar)

    NSLayoutConstraint.activate([
      tabBar.leadingAnchor.constraint(equalTo: leadingAnchor),
      tabBar.trailingAnchor.constraint(equalTo: trailingAnchor),
      tabBar.topAnchor.constraint(equalTo: topAnchor, constant: Self.lensHeadroom),
      tabBar.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil {
      setNeedsLayout()
    }
  }
}

private final class NativeTabBarPlatformView: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let containerView: NativeTabBarContainerView
  private let channel: FlutterMethodChannel
  private var tabItems: [UITabBarItem] = []
  private var grabTabIndex: Int = 4
  private var currentIsDark: Bool = false
  private var customAccentColor: UIColor?

  private func resolvedAccentColor(isDark: Bool) -> UIColor {
    customAccentColor ?? NativeAppleThemePalette.defaultAccent(isDark: isDark)
  }

  private func resolvedRunningGreen(isDark: Bool) -> UIColor {
    NativeAppleThemePalette.defaultGreen(isDark: isDark)
  }

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.containerView = NativeTabBarContainerView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: "courselens/native_tab_bar_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    let params = args as? [String: Any] ?? [:]
    let tabBar = containerView.tabBar
    tabBar.delegate = self

    let isDark = params["isDark"] as? Bool ?? false
    if let argb = (params["accentColorArgb"] as? NSNumber)?.intValue {
      self.customAccentColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    applyAppearance(isDark: isDark)

    let rawItems = params["items"] as? [[String: Any]] ?? Self.defaultItemsPayload
    configureItems(from: rawItems)

    let selectedIndex = (params["selectedIndex"] as? NSNumber)?.intValue ?? 0
    let grabTaskCount = (params["grabTaskCount"] as? NSNumber)?.intValue ?? 0
    let isGrabRunning = params["isGrabRunning"] as? Bool ?? false
    if let grabIdx = (params["grabTabIndex"] as? NSNumber)?.intValue {
      self.grabTabIndex = grabIdx
    }
    let hidden = params["hidden"] as? Bool ?? false

    UIView.performWithoutAnimation {
      applySelectedIndex(selectedIndex)
      applyGrabBadge(count: grabTaskCount, isRunning: isGrabRunning)
      applyHidden(hidden)
      containerView.layoutIfNeeded()
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "updateState", let update = call.arguments as? [String: Any] {
        DispatchQueue.main.async { [weak self] in
          self?.handleUpdate(update)
          result(nil)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    containerView.tabBar.delegate = nil
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    return containerView
  }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    let idx = item.tag
    channel.invokeMethod("onSelectTab", arguments: ["index": idx])
  }

  private func handleUpdate(_ params: [String: Any]) {
    if let argb = (params["accentColorArgb"] as? NSNumber)?.intValue {
      self.customAccentColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    if let isDark = params["isDark"] as? Bool {
      applyAppearance(isDark: isDark)
    } else if params["accentColorArgb"] != nil {
      applyAppearance(isDark: currentIsDark)
    }
    if let selectedIndex = (params["selectedIndex"] as? NSNumber)?.intValue {
      applySelectedIndex(selectedIndex)
    }
    if let grabIdx = (params["grabTabIndex"] as? NSNumber)?.intValue, grabIdx != grabTabIndex {
      if tabItems.indices.contains(grabTabIndex) {
        tabItems[grabTabIndex].badgeValue = nil
      }
      grabTabIndex = grabIdx
    }
    let hasBadgeUpdate =
      params["grabTaskCount"] != nil || params["isGrabRunning"] != nil || params["grabTabIndex"] != nil || params["accentColorArgb"] != nil
    if hasBadgeUpdate {
      let count = (params["grabTaskCount"] as? NSNumber)?.intValue ?? 0
      let isRunning = params["isGrabRunning"] as? Bool ?? false
      applyGrabBadge(count: count, isRunning: isRunning)
    }
    if let hidden = params["hidden"] as? Bool {
      applyHidden(hidden)
    }
  }

  private func applyAppearance(isDark: Bool) {
    currentIsDark = isDark
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    containerView.tabBar.overrideUserInterfaceStyle = style
    containerView.tabBar.tintColor = resolvedAccentColor(isDark: isDark)
  }

  private func configureItems(from payload: [[String: Any]]) {
    let symbolConfig = UIImage.SymbolConfiguration(weight: .medium)
    let selectedSymbolConfig = UIImage.SymbolConfiguration(weight: .semibold)

    var built: [UITabBarItem] = []
    for (idx, entry) in payload.enumerated() {
      let title = entry["label"] as? String ?? ""
      let symbolName = entry["sfSymbol"] as? String ?? "circle"
      let selectedSymbolName = entry["selectedSfSymbol"] as? String ?? symbolName

      let image = UIImage(systemName: symbolName, withConfiguration: symbolConfig)
      let selectedImage = UIImage(
        systemName: selectedSymbolName,
        withConfiguration: selectedSymbolConfig
      )
      let item = UITabBarItem(title: title, image: image, selectedImage: selectedImage)
      item.tag = idx
      item.accessibilityLabel = title
      built.append(item)
    }

    self.tabItems = built
    containerView.tabBar.items = built
  }

  private func applySelectedIndex(_ index: Int) {
    guard !tabItems.isEmpty else { return }
    let clamped = max(0, min(index, tabItems.count - 1))
    let target = tabItems[clamped]
    if containerView.tabBar.selectedItem !== target {
      containerView.tabBar.selectedItem = target
    }
  }

  private func applyGrabBadge(count: Int, isRunning: Bool) {
    guard tabItems.indices.contains(grabTabIndex) else { return }
    let grabItem = tabItems[grabTabIndex]
    if count > 0 {
      grabItem.badgeValue = "\(count)"
      grabItem.badgeColor = isRunning
        ? resolvedRunningGreen(isDark: currentIsDark)
        : resolvedAccentColor(isDark: currentIsDark)
    } else {
      grabItem.badgeValue = nil
    }
  }

  private func applyHidden(_ hidden: Bool) {
    containerView.isHidden = hidden
    containerView.alpha = hidden ? 0.0 : 1.0
    containerView.isUserInteractionEnabled = !hidden
    if !hidden {
      containerView.setNeedsLayout()
    }
  }

  private static let defaultItemsPayload: [[String: Any]] = [
    ["label": "课程", "sfSymbol": "book.pages", "selectedSfSymbol": "book.pages.fill"],
    ["label": "课表", "sfSymbol": "calendar", "selectedSfSymbol": "calendar"],
    ["label": "AI", "sfSymbol": "camera.aperture", "selectedSfSymbol": "camera.aperture"],
    ["label": "学业", "sfSymbol": "graduationcap", "selectedSfSymbol": "graduationcap.fill"],
    ["label": "抢课", "sfSymbol": "bolt", "selectedSfSymbol": "bolt.fill"],
  ]
}

// MARK: - Native iOS 26 Liquid Glass UISegmentedControl (`courselens/native_segmented_control`)

private final class NativeSegmentedControlPlatformViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativeSegmentedControlPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

private final class NativeSegmentedControlContainerView: UIView {
  /// Breathing room around `UISegmentedControl` so iOS 26's magnifying Liquid Glass
  /// droplet thumb is never clipped at the edges while pressing or scrubbing.
  static let horizontalHeadroom: CGFloat = 4.0
  static let verticalHeadroom: CGFloat = 5.0
  static let minControlHeight: CGFloat = 32.0

  let segmentedControl = UISegmentedControl(frame: .zero)

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    addSubview(segmentedControl)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil {
      setNeedsLayout()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let insetX = min(Self.horizontalHeadroom, bounds.width * 0.08)
    let maxInsetY = max(0.0, (bounds.height - Self.minControlHeight) * 0.5)
    let insetY = min(Self.verticalHeadroom, maxInsetY)
    let w = max(0.0, bounds.width - insetX * 2.0)
    let h = max(0.0, bounds.height - insetY * 2.0)
    segmentedControl.frame = CGRect(
      x: insetX,
      y: insetY,
      width: w,
      height: h
    )
  }
}

private final class NativeSegmentedControlPlatformView: NSObject, FlutterPlatformView {
  private let containerView: NativeSegmentedControlContainerView
  private let channel: FlutterMethodChannel
  private var isApplyingFromDart = false
  private var currentHidden = false
  private var currentInteractionEnabled = true

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.containerView = NativeSegmentedControlContainerView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: "courselens/native_segmented_control_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    let params = args as? [String: Any] ?? [:]
    let seg = containerView.segmentedControl
    let expand = params["expand"] as? Bool ?? true
    seg.apportionsSegmentWidthsByContent = !expand
    seg.addTarget(self, action: #selector(handleValueChanged(_:)), for: .valueChanged)

    let isDark = params["isDark"] as? Bool ?? false
    let enabled = params["enabled"] as? Bool ?? true
    let hidden = params["hidden"] as? Bool ?? false
    let interactionEnabled = params["interactionEnabled"] as? Bool ?? true
    let rawItems = params["items"] as? [[String: Any]] ?? []
    let selectedIndex = (params["selectedIndex"] as? NSNumber)?.intValue ?? 0

    UIView.performWithoutAnimation {
      applyAppearance(isDark: isDark)
      applyItems(rawItems)
      applySelectedIndex(selectedIndex)
      seg.isEnabled = enabled
      applyVisibility(hidden: hidden, interactionEnabled: interactionEnabled)
      containerView.layoutIfNeeded()
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "updateState", let update = call.arguments as? [String: Any] {
        DispatchQueue.main.async { [weak self] in
          self?.handleUpdate(update)
          result(nil)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    containerView.segmentedControl.removeTarget(
      self,
      action: #selector(handleValueChanged(_:)),
      for: .valueChanged
    )
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    return containerView
  }

  @objc private func handleValueChanged(_ sender: UISegmentedControl) {
    guard !isApplyingFromDart, sender.selectedSegmentIndex >= 0 else { return }
    channel.invokeMethod("onChanged", arguments: ["index": sender.selectedSegmentIndex])
  }

  private func handleUpdate(_ params: [String: Any]) {
    let seg = containerView.segmentedControl
    if let isDark = params["isDark"] as? Bool {
      applyAppearance(isDark: isDark)
    }
    if let expand = params["expand"] as? Bool {
      let nextApportion = !expand
      if seg.apportionsSegmentWidthsByContent != nextApportion {
        seg.apportionsSegmentWidthsByContent = nextApportion
        containerView.setNeedsLayout()
      }
    }
    if let rawItems = params["items"] as? [[String: Any]] {
      applyItems(rawItems)
    }
    if let selectedIndex = (params["selectedIndex"] as? NSNumber)?.intValue {
      applySelectedIndex(selectedIndex)
    }
    if let enabled = params["enabled"] as? Bool {
      seg.isEnabled = enabled
    }
    let nextHidden = params["hidden"] as? Bool ?? currentHidden
    let nextInteraction = params["interactionEnabled"] as? Bool ?? currentInteractionEnabled
    if params["hidden"] != nil || params["interactionEnabled"] != nil {
      applyVisibility(hidden: nextHidden, interactionEnabled: nextInteraction)
    }
  }

  private func applyAppearance(isDark: Bool) {
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    containerView.segmentedControl.overrideUserInterfaceStyle = style
  }

  private func applyItems(_ rawItems: [[String: Any]]) {
    let seg = containerView.segmentedControl
    let symbolConfig = UIImage.SymbolConfiguration(pointSize: 13.0, weight: .medium)
    isApplyingFromDart = true
    defer { isApplyingFromDart = false }

    if seg.numberOfSegments != rawItems.count {
      UIView.performWithoutAnimation {
        seg.removeAllSegments()
        for (idx, entry) in rawItems.enumerated() {
          let label = entry["label"] as? String ?? ""
          let symbol = entry["sfSymbol"] as? String
          if !label.isEmpty {
            seg.insertSegment(withTitle: label, at: idx, animated: false)
          } else if let symbol,
                    let image = UIImage(systemName: symbol, withConfiguration: symbolConfig)
          {
            seg.insertSegment(with: image, at: idx, animated: false)
          } else {
            seg.insertSegment(withTitle: "", at: idx, animated: false)
          }
        }
      }
      return
    }

    for (idx, entry) in rawItems.enumerated() {
      let label = entry["label"] as? String ?? ""
      let symbol = entry["sfSymbol"] as? String
      if !label.isEmpty {
        if seg.titleForSegment(at: idx) != label {
          seg.setTitle(label, forSegmentAt: idx)
        }
      } else if let symbol,
                let image = UIImage(systemName: symbol, withConfiguration: symbolConfig)
      {
        seg.setImage(image, forSegmentAt: idx)
      }
    }
  }

  private func applySelectedIndex(_ index: Int) {
    let seg = containerView.segmentedControl
    guard seg.numberOfSegments > 0, !seg.isTracking else { return }
    let clamped = index < 0 ? UISegmentedControl.noSegment : min(index, seg.numberOfSegments - 1)
    guard seg.selectedSegmentIndex != clamped else { return }
    isApplyingFromDart = true
    seg.selectedSegmentIndex = clamped
    isApplyingFromDart = false
  }

  private func applyVisibility(hidden: Bool, interactionEnabled: Bool) {
    currentHidden = hidden
    currentInteractionEnabled = interactionEnabled
    containerView.isHidden = hidden
    containerView.alpha = hidden ? 0.0 : 1.0
    containerView.isUserInteractionEnabled = !hidden && interactionEnabled
    if !hidden {
      containerView.setNeedsLayout()
    }
  }
}

// MARK: - Native iOS 26 Liquid Glass UISwitch (`courselens/native_switch`)

private final class NativeSwitchPlatformViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativeSwitchPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

private final class NativeSwitchContainerView: UIView {
  let uiSwitch = UISwitch(frame: .zero)

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    addSubview(uiSwitch)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil {
      setNeedsLayout()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    uiSwitch.sizeToFit()
    let sw = uiSwitch.bounds.width
    let sh = uiSwitch.bounds.height
    uiSwitch.frame = CGRect(
      x: (bounds.width - sw) * 0.5,
      y: (bounds.height - sh) * 0.5,
      width: sw,
      height: sh
    )
  }
}

private final class NativeSwitchPlatformView: NSObject, FlutterPlatformView {
  private let containerView: NativeSwitchContainerView
  private let channel: FlutterMethodChannel
  private var isApplyingFromDart = false
  private var currentIsDark = false
  private var customActiveColor: UIColor?
  private var currentHidden = false
  private var currentInteractionEnabled = true

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.containerView = NativeSwitchContainerView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: "courselens/native_switch_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    let params = args as? [String: Any] ?? [:]
    let uiSwitch = containerView.uiSwitch
    uiSwitch.addTarget(self, action: #selector(handleValueChanged(_:)), for: .valueChanged)

    let isDark = params["isDark"] as? Bool ?? false
    if let argb = (params["activeColorArgb"] as? NSNumber)?.intValue {
      self.customActiveColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    let value = params["value"] as? Bool ?? false
    let enabled = params["enabled"] as? Bool ?? true
    let hidden = params["hidden"] as? Bool ?? false
    let interactionEnabled = params["interactionEnabled"] as? Bool ?? true

    UIView.performWithoutAnimation {
      applyAppearance(isDark: isDark)
      applyValue(value, animated: false)
      uiSwitch.isEnabled = enabled
      applyVisibility(hidden: hidden, interactionEnabled: interactionEnabled)
      containerView.layoutIfNeeded()
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "updateState", let update = call.arguments as? [String: Any] {
        DispatchQueue.main.async { [weak self] in
          self?.handleUpdate(update)
          result(nil)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    containerView.uiSwitch.removeTarget(
      self,
      action: #selector(handleValueChanged(_:)),
      for: .valueChanged
    )
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    return containerView
  }

  @objc private func handleValueChanged(_ sender: UISwitch) {
    guard !isApplyingFromDart else { return }
    channel.invokeMethod("onChanged", arguments: ["value": sender.isOn])
  }

  private func handleUpdate(_ params: [String: Any]) {
    if let argb = (params["activeColorArgb"] as? NSNumber)?.intValue {
      customActiveColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    if let isDark = params["isDark"] as? Bool {
      applyAppearance(isDark: isDark)
    } else if params["activeColorArgb"] != nil {
      applyAppearance(isDark: currentIsDark)
    }
    if let value = params["value"] as? Bool {
      let animated = params["animated"] as? Bool ?? true
      applyValue(value, animated: animated)
    }
    if let enabled = params["enabled"] as? Bool {
      containerView.uiSwitch.isEnabled = enabled
    }
    let nextHidden = params["hidden"] as? Bool ?? currentHidden
    let nextInteraction = params["interactionEnabled"] as? Bool ?? currentInteractionEnabled
    if params["hidden"] != nil || params["interactionEnabled"] != nil {
      applyVisibility(hidden: nextHidden, interactionEnabled: nextInteraction)
    }
  }

  private func applyAppearance(isDark: Bool) {
    currentIsDark = isDark
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    containerView.uiSwitch.overrideUserInterfaceStyle = style
    containerView.uiSwitch.onTintColor =
      customActiveColor ?? NativeAppleThemePalette.defaultGreen(isDark: isDark)
  }

  private func applyValue(_ value: Bool, animated: Bool) {
    let uiSwitch = containerView.uiSwitch
    guard !uiSwitch.isTracking, uiSwitch.isOn != value else { return }
    isApplyingFromDart = true
    uiSwitch.setOn(value, animated: animated)
    isApplyingFromDart = false
  }

  private func applyVisibility(hidden: Bool, interactionEnabled: Bool) {
    currentHidden = hidden
    currentInteractionEnabled = interactionEnabled
    containerView.isHidden = hidden
    containerView.alpha = hidden ? 0.0 : 1.0
    containerView.isUserInteractionEnabled = !hidden && interactionEnabled
    if !hidden {
      containerView.setNeedsLayout()
    }
  }
}

// MARK: - Native iOS 26 Liquid Glass UISlider (`courselens/native_slider`)

private final class NativeSliderPlatformViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativeSliderPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

private final class NativeSliderContainerView: UIView {
  /// Generous horizontal breathing room so iOS 26's wide Liquid Glass sliding
  /// droplet thumb is never clipped at the 0% or 100% track edges.
  static let horizontalHeadroom: CGFloat = 8.0

  let slider = UISlider(frame: .zero)

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    slider.isContinuous = true
    addSubview(slider)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil {
      setNeedsLayout()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let insetX = min(Self.horizontalHeadroom, bounds.width * 0.1)
    let w = max(0.0, bounds.width - insetX * 2.0)
    slider.frame = CGRect(
      x: insetX,
      y: 0.0,
      width: w,
      height: bounds.height
    )
  }
}

private final class NativeSliderPlatformView: NSObject, FlutterPlatformView {
  private let containerView: NativeSliderContainerView
  private let channel: FlutterMethodChannel
  private let selectionFeedback = UISelectionFeedbackGenerator()
  private var isApplyingFromDart = false
  private var divisions: Int = 0
  private var lastDispatchedStepValue: Double?
  private var currentIsDark = false
  private var customActiveColor: UIColor?
  private var currentHidden = false
  private var currentInteractionEnabled = true

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.containerView = NativeSliderContainerView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: "courselens/native_slider_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    let params = args as? [String: Any] ?? [:]
    let slider = containerView.slider
    slider.addTarget(self, action: #selector(handleValueChanged(_:)), for: .valueChanged)
    slider.addTarget(
      self,
      action: #selector(handleTrackingEnded(_:)),
      for: [.touchUpInside, .touchUpOutside, .touchCancel]
    )

    let minVal = (params["min"] as? NSNumber)?.doubleValue ?? 0.0
    let maxVal = max(minVal, (params["max"] as? NSNumber)?.doubleValue ?? 1.0)
    self.divisions = max(0, (params["divisions"] as? NSNumber)?.intValue ?? 0)
    let rawValue = (params["value"] as? NSNumber)?.doubleValue ?? minVal
    let isDark = params["isDark"] as? Bool ?? false
    if let argb = (params["activeColorArgb"] as? NSNumber)?.intValue {
      self.customActiveColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    let enabled = params["enabled"] as? Bool ?? true
    let hidden = params["hidden"] as? Bool ?? false
    let interactionEnabled = params["interactionEnabled"] as? Bool ?? true

    UIView.performWithoutAnimation {
      slider.minimumValue = Float(minVal)
      slider.maximumValue = Float(maxVal)
      applyAppearance(isDark: isDark)
      applyValue(rawValue, animated: false)
      slider.isEnabled = enabled
      applyVisibility(hidden: hidden, interactionEnabled: interactionEnabled)
      containerView.layoutIfNeeded()
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "updateState", let update = call.arguments as? [String: Any] {
        DispatchQueue.main.async { [weak self] in
          self?.handleUpdate(update)
          result(nil)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    containerView.slider.removeTarget(
      self,
      action: #selector(handleValueChanged(_:)),
      for: .valueChanged
    )
    containerView.slider.removeTarget(
      self,
      action: #selector(handleTrackingEnded(_:)),
      for: [.touchUpInside, .touchUpOutside, .touchCancel]
    )
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    return containerView
  }

  @objc private func handleTrackingEnded(_ sender: UISlider) {
    guard !isApplyingFromDart, divisions > 0 else { return }
    let minVal = Double(sender.minimumValue)
    let maxVal = Double(sender.maximumValue)
    guard maxVal > minVal else { return }
    let step = (maxVal - minVal) / Double(divisions)
    let raw = Double(sender.value)
    let snapped = min(
      maxVal,
      max(minVal, minVal + ((raw - minVal) / step).rounded() * step)
    )
    if abs(raw - snapped) > 1e-4 {
      isApplyingFromDart = true
      sender.setValue(Float(snapped), animated: true)
      isApplyingFromDart = false
    }
  }

  @objc private func handleValueChanged(_ sender: UISlider) {
    guard !isApplyingFromDart else { return }
    let minVal = Double(sender.minimumValue)
    let maxVal = Double(sender.maximumValue)
    let raw = Double(sender.value)

    if divisions > 0, maxVal > minVal {
      let step = (maxVal - minVal) / Double(divisions)
      let snapped = min(
        maxVal,
        max(minVal, minVal + ((raw - minVal) / step).rounded() * step)
      )
      if let prev = lastDispatchedStepValue, abs(prev - snapped) < 1e-6 {
        return
      }
      if lastDispatchedStepValue != nil {
        selectionFeedback.selectionChanged()
      }
      lastDispatchedStepValue = snapped
      channel.invokeMethod("onChanged", arguments: ["value": snapped])
    } else {
      channel.invokeMethod("onChanged", arguments: ["value": raw])
    }
  }

  private func handleUpdate(_ params: [String: Any]) {
    let slider = containerView.slider
    if let minVal = (params["min"] as? NSNumber)?.doubleValue {
      slider.minimumValue = Float(minVal)
    }
    if let maxVal = (params["max"] as? NSNumber)?.doubleValue {
      slider.maximumValue = Float(max(Double(slider.minimumValue), maxVal))
    }
    if let div = (params["divisions"] as? NSNumber)?.intValue {
      divisions = max(0, div)
    }
    if let argb = (params["activeColorArgb"] as? NSNumber)?.intValue {
      customActiveColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    if let isDark = params["isDark"] as? Bool {
      applyAppearance(isDark: isDark)
    } else if params["activeColorArgb"] != nil {
      applyAppearance(isDark: currentIsDark)
    }
    if let val = (params["value"] as? NSNumber)?.doubleValue {
      applyValue(val, animated: false)
    }
    if let enabled = params["enabled"] as? Bool {
      slider.isEnabled = enabled
    }
    let nextHidden = params["hidden"] as? Bool ?? currentHidden
    let nextInteraction = params["interactionEnabled"] as? Bool ?? currentInteractionEnabled
    if params["hidden"] != nil || params["interactionEnabled"] != nil {
      applyVisibility(hidden: nextHidden, interactionEnabled: nextInteraction)
    }
  }

  private func applyAppearance(isDark: Bool) {
    currentIsDark = isDark
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    containerView.slider.overrideUserInterfaceStyle = style
    containerView.slider.minimumTrackTintColor =
      customActiveColor ?? NativeAppleThemePalette.defaultAccent(isDark: isDark)
  }

  private func applyValue(_ value: Double, animated: Bool) {
    let slider = containerView.slider
    guard !slider.isTracking else { return }
    let clamped = min(Double(slider.maximumValue), max(Double(slider.minimumValue), value))
    lastDispatchedStepValue = clamped
    guard abs(Double(slider.value) - clamped) > 1e-5 else { return }
    isApplyingFromDart = true
    slider.setValue(Float(clamped), animated: animated)
    isApplyingFromDart = false
  }

  private func applyVisibility(hidden: Bool, interactionEnabled: Bool) {
    currentHidden = hidden
    currentInteractionEnabled = interactionEnabled
    containerView.isHidden = hidden
    containerView.alpha = hidden ? 0.0 : 1.0
    containerView.isUserInteractionEnabled = !hidden && interactionEnabled
    if !hidden {
      containerView.setNeedsLayout()
    }
  }
}

// MARK: - Native iOS 26 Pull-Down UIMenu Button (`courselens/native_pull_down_button`)

private final class NativePullDownButtonPlatformViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativePullDownButtonPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

private final class NativePullDownButtonContainerView: UIView {
  let button = UIButton(type: .system)

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    button.showsMenuAsPrimaryAction = true
    addSubview(button)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil {
      setNeedsLayout()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    button.frame = bounds
  }
}

private final class NativePullDownButtonPlatformView: NSObject, FlutterPlatformView {
  private let containerView: NativePullDownButtonContainerView
  private let channel: FlutterMethodChannel
  private var currentIsDark = false
  private var customAccentColor: UIColor?
  private var currentSfSymbol: String?
  private var currentLabel: String?
  private var currentForegroundColor: UIColor?
  private var currentSymbolPointSize: CGFloat = 16.5
  private var currentTooltip: String?
  private var currentHidden = false
  private var currentInteractionEnabled = true

  private var hasNativeContent: Bool {
    let hasSym = !(currentSfSymbol?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    let hasLbl = !(currentLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    return hasSym || hasLbl
  }

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.containerView = NativePullDownButtonContainerView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: "courselens/native_pull_down_button_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    let params = args as? [String: Any] ?? [:]
    let isDark = params["isDark"] as? Bool ?? false
    if let argb = (params["accentColorArgb"] as? NSNumber)?.intValue {
      self.customAccentColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    if let argb = (params["foregroundColorArgb"] as? NSNumber)?.intValue {
      self.currentForegroundColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    self.currentSfSymbol = params["sfSymbol"] as? String
    self.currentLabel = params["label"] as? String
    if let pt = (params["symbolPointSize"] as? NSNumber)?.doubleValue, pt > 0 {
      self.currentSymbolPointSize = CGFloat(pt)
    }
    self.currentTooltip = params["tooltip"] as? String
    let enabled = params["enabled"] as? Bool ?? true
    let hidden = params["hidden"] as? Bool ?? false
    let interactionEnabled = params["interactionEnabled"] as? Bool ?? true
    let entries = params["items"] as? [[String: Any]] ?? []

    containerView.button.configurationUpdateHandler = { [weak self] btn in
      guard let self else { return }
      var updated = btn.configuration ?? UIButton.Configuration.plain()
      updated.background.backgroundColor = .clear
      btn.configuration = updated
      if self.hasNativeContent {
        btn.alpha = !btn.isEnabled ? 0.36 : (btn.isHighlighted ? 0.45 : 1.0)
      } else {
        btn.alpha = 1.0
      }
    }

    UIView.performWithoutAnimation {
      applyAppearance(isDark: isDark)
      applyButtonConfiguration()
      rebuildMenu(from: entries)
      containerView.button.isEnabled = enabled
      applyVisibility(hidden: hidden, interactionEnabled: interactionEnabled)
      containerView.layoutIfNeeded()
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "updateState", let update = call.arguments as? [String: Any] {
        DispatchQueue.main.async { [weak self] in
          self?.handleUpdate(update)
          result(nil)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    containerView.button.configurationUpdateHandler = nil
    containerView.button.menu = nil
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    return containerView
  }

  private func applyButtonConfiguration() {
    var config = UIButton.Configuration.plain()
    config.background.backgroundColor = .clear
    config.contentInsets = .zero

    let trimmedLabel = currentLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let trimmedSymbol = currentSfSymbol?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let fgColor = currentForegroundColor ?? (currentIsDark ? .white : .label)

    if !trimmedLabel.isEmpty {
      var attrs = AttributeContainer()
      attrs.uiKit.font = UIFont.systemFont(ofSize: 12.5, weight: .semibold)
      attrs.uiKit.foregroundColor = fgColor
      config.attributedTitle = AttributedString(trimmedLabel, attributes: attrs)
    } else {
      config.title = nil
    }

    if !trimmedSymbol.isEmpty {
      let symCfg = UIImage.SymbolConfiguration(
        pointSize: currentSymbolPointSize,
        weight: .medium
      )
      config.image = UIImage(systemName: trimmedSymbol, withConfiguration: symCfg)
      config.imagePlacement = .leading
      config.imagePadding = trimmedLabel.isEmpty ? 0 : 4
      config.baseForegroundColor = fgColor
    } else {
      config.image = nil
      if !trimmedLabel.isEmpty {
        config.baseForegroundColor = fgColor
      }
    }

    containerView.button.configuration = config
    containerView.button.backgroundColor = .clear
    containerView.button.accessibilityLabel = currentTooltip ?? (trimmedLabel.isEmpty ? nil : trimmedLabel)
    containerView.button.setNeedsUpdateConfiguration()
  }

  private func handleUpdate(_ params: [String: Any]) {
    var needsButtonReconfig = false
    if let argb = (params["accentColorArgb"] as? NSNumber)?.intValue {
      customAccentColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    if params["clearForeground"] as? Bool == true {
      if currentForegroundColor != nil {
        currentForegroundColor = nil
        needsButtonReconfig = true
      }
    } else if let argb = (params["foregroundColorArgb"] as? NSNumber)?.intValue {
      currentForegroundColor = NativeAppleThemePalette.colorFromArgb(argb)
      needsButtonReconfig = true
    }
    if params.keys.contains("sfSymbol") {
      currentSfSymbol = params["sfSymbol"] as? String
      needsButtonReconfig = true
    }
    if params.keys.contains("label") {
      currentLabel = params["label"] as? String
      needsButtonReconfig = true
    }
    if let pt = (params["symbolPointSize"] as? NSNumber)?.doubleValue, pt > 0 {
      let nextPt = CGFloat(pt)
      if abs(nextPt - currentSymbolPointSize) > 0.01 {
        currentSymbolPointSize = nextPt
        needsButtonReconfig = true
      }
    }
    if let isDark = params["isDark"] as? Bool {
      if isDark != currentIsDark {
        needsButtonReconfig = true
      }
      applyAppearance(isDark: isDark)
    } else if params["accentColorArgb"] != nil {
      applyAppearance(isDark: currentIsDark)
    }
    if let tooltip = params["tooltip"] as? String {
      currentTooltip = tooltip
      containerView.button.accessibilityLabel = tooltip
    }
    if needsButtonReconfig {
      applyButtonConfiguration()
    }
    if let entries = params["items"] as? [[String: Any]] {
      rebuildMenu(from: entries)
    }
    if let enabled = params["enabled"] as? Bool {
      containerView.button.isEnabled = enabled
      containerView.button.setNeedsUpdateConfiguration()
    }
    let nextHidden = params["hidden"] as? Bool ?? currentHidden
    let nextInteraction = params["interactionEnabled"] as? Bool ?? currentInteractionEnabled
    if params["hidden"] != nil || params["interactionEnabled"] != nil {
      applyVisibility(hidden: nextHidden, interactionEnabled: nextInteraction)
    }
  }

  private func applyAppearance(isDark: Bool) {
    currentIsDark = isDark
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    containerView.button.overrideUserInterfaceStyle = style
    containerView.button.tintColor =
      customAccentColor ?? NativeAppleThemePalette.defaultAccent(isDark: isDark)
  }

  private func rebuildMenu(from entries: [[String: Any]]) {
    var sections: [[UIMenuElement]] = []
    var currentSection: [UIMenuElement] = []

    for entry in entries {
      let kind = entry["type"] as? String ?? "item"
      if kind == "divider" {
        if !currentSection.isEmpty {
          sections.append(currentSection)
          currentSection = []
        }
        continue
      }

      guard let itemIndex = (entry["index"] as? NSNumber)?.intValue else { continue }
      let title = entry["title"] as? String ?? ""
      let subtitle = entry["subtitle"] as? String
      let sfSymbol = entry["sfSymbol"] as? String
      let checked = entry["checked"] as? Bool ?? false
      let enabled = entry["enabled"] as? Bool ?? true
      let destructive = entry["destructive"] as? Bool ?? false

      var attributes: UIMenuElement.Attributes = []
      if !enabled {
        attributes.insert(.disabled)
      }
      if destructive {
        attributes.insert(.destructive)
      }

      let image: UIImage? = {
        guard let sfSymbol, !sfSymbol.isEmpty else { return nil }
        return UIImage(systemName: sfSymbol)
      }()

      let action = UIAction(
        title: title,
        subtitle: (subtitle?.isEmpty == false) ? subtitle : nil,
        image: image,
        attributes: attributes,
        state: checked ? .on : .off
      ) { [weak self] _ in
        self?.channel.invokeMethod("onSelected", arguments: ["index": itemIndex])
      }
      currentSection.append(action)
    }

    if !currentSection.isEmpty {
      sections.append(currentSection)
    }

    let menuChildren: [UIMenuElement]
    if sections.count <= 1 {
      menuChildren = sections.first ?? []
    } else {
      menuChildren = sections.map {
        UIMenu(title: "", options: .displayInline, children: $0)
      }
    }

    containerView.button.menu = UIMenu(title: "", children: menuChildren)
  }

  private func applyVisibility(hidden: Bool, interactionEnabled: Bool) {
    currentHidden = hidden
    currentInteractionEnabled = interactionEnabled
    if hidden || !interactionEnabled {
      containerView.button.contextMenuInteraction?.dismissMenu()
    }
    containerView.isHidden = hidden
    containerView.alpha = hidden ? 0.0 : 1.0
    containerView.isUserInteractionEnabled = !hidden && interactionEnabled
    if !hidden {
      containerView.setNeedsLayout()
    }
  }
}

// MARK: - Native iOS 26 Liquid Glass UIButton (`courselens/native_glass_button`)

private final class NativeGlassButtonPlatformViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativeGlassButtonPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

private final class NativeGlassButtonContainerView: UIView {
  /// Breathing room around `UIButton.Configuration.glass()` so iOS 26's native
  /// floating glass shadow and touch-down expansion are never clipped.
  static let headroom: CGFloat = 4.0

  let button = UIButton(type: .system)

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    addSubview(button)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil {
      setNeedsLayout()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let insetX = min(Self.headroom, bounds.width * 0.12)
    let insetY = min(Self.headroom, bounds.height * 0.12)
    let w = max(0.0, bounds.width - insetX * 2.0)
    let h = max(0.0, bounds.height - insetY * 2.0)
    button.frame = CGRect(
      x: insetX,
      y: insetY,
      width: w,
      height: h
    )
  }
}

private final class NativeGlassButtonPlatformView: NSObject, FlutterPlatformView {
  private let containerView: NativeGlassButtonContainerView
  private let channel: FlutterMethodChannel
  private var currentLabel: String?
  private var currentSfSymbol: String?
  private var currentStyleName: String = "regular"
  private var currentCompact: Bool = false
  private var currentIsDark: Bool = false
  private var currentTintColor: UIColor?
  private var currentForegroundColor: UIColor?
  private var currentHidden = false
  private var currentInteractionEnabled = true

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.containerView = NativeGlassButtonContainerView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: "courselens/native_glass_button_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    let params = args as? [String: Any] ?? [:]
    containerView.button.addTarget(self, action: #selector(handleTap), for: .touchUpInside)

    self.currentLabel = params["label"] as? String
    self.currentSfSymbol = params["sfSymbol"] as? String
    self.currentStyleName = (params["style"] as? String ?? "regular").lowercased()
    self.currentCompact = params["compact"] as? Bool ?? false
    self.currentIsDark = params["isDark"] as? Bool ?? false
    if let argb = (params["tintColorArgb"] as? NSNumber)?.intValue {
      self.currentTintColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    if let argb = (params["foregroundColorArgb"] as? NSNumber)?.intValue {
      self.currentForegroundColor = NativeAppleThemePalette.colorFromArgb(argb)
    }
    let tooltip = params["tooltip"] as? String
    let enabled = params["enabled"] as? Bool ?? true
    let hidden = params["hidden"] as? Bool ?? false
    let interactionEnabled = params["interactionEnabled"] as? Bool ?? true

    UIView.performWithoutAnimation {
      applyButtonConfiguration()
      containerView.button.accessibilityLabel = tooltip ?? currentLabel
      containerView.button.isEnabled = enabled
      applyVisibility(hidden: hidden, interactionEnabled: interactionEnabled)
      containerView.layoutIfNeeded()
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "updateState", let update = call.arguments as? [String: Any] {
        DispatchQueue.main.async { [weak self] in
          self?.handleUpdate(update)
          result(nil)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    containerView.button.removeTarget(self, action: #selector(handleTap), for: .touchUpInside)
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    return containerView
  }

  @objc private func handleTap() {
    channel.invokeMethod("onPressed", arguments: nil)
  }

  private func handleUpdate(_ params: [String: Any]) {
    var needsReconfig = false
    if params.keys.contains("label") {
      currentLabel = params["label"] as? String
      needsReconfig = true
    }
    if params.keys.contains("sfSymbol") {
      currentSfSymbol = params["sfSymbol"] as? String
      needsReconfig = true
    }
    if let style = (params["style"] as? String)?.lowercased(), style != currentStyleName {
      currentStyleName = style
      needsReconfig = true
    }
    if let compact = params["compact"] as? Bool, compact != currentCompact {
      currentCompact = compact
      needsReconfig = true
    }
    if let isDark = params["isDark"] as? Bool, isDark != currentIsDark {
      currentIsDark = isDark
      needsReconfig = true
    }
    if params["clearTint"] as? Bool == true {
      currentTintColor = nil
      needsReconfig = true
    } else if let argb = (params["tintColorArgb"] as? NSNumber)?.intValue {
      currentTintColor = NativeAppleThemePalette.colorFromArgb(argb)
      needsReconfig = true
    }
    if params["clearForeground"] as? Bool == true {
      currentForegroundColor = nil
      needsReconfig = true
    } else if let argb = (params["foregroundColorArgb"] as? NSNumber)?.intValue {
      currentForegroundColor = NativeAppleThemePalette.colorFromArgb(argb)
      needsReconfig = true
    }
    if needsReconfig {
      applyButtonConfiguration()
    }
    if let tooltip = params["tooltip"] as? String {
      containerView.button.accessibilityLabel = tooltip
    }
    if let enabled = params["enabled"] as? Bool {
      containerView.button.isEnabled = enabled
    }
    let nextHidden = params["hidden"] as? Bool ?? currentHidden
    let nextInteraction = params["interactionEnabled"] as? Bool ?? currentInteractionEnabled
    if params["hidden"] != nil || params["interactionEnabled"] != nil {
      applyVisibility(hidden: nextHidden, interactionEnabled: nextInteraction)
    }
  }

  private func applyButtonConfiguration() {
    let uiStyle: UIUserInterfaceStyle = currentIsDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = uiStyle
    containerView.button.overrideUserInterfaceStyle = uiStyle

    var tintAlpha: CGFloat = 0.0
    if let currentTintColor {
      currentTintColor.getRed(nil, green: nil, blue: nil, alpha: &tintAlpha)
    }

    var config: UIButton.Configuration = {
      #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
          switch currentStyleName {
          case "prominent":
            return .prominentGlass()
          case "destructive":
            return tintAlpha >= 0.85 ? .prominentGlass() : .glass()
          case "clear":
            return .clearGlass()
          default:
            return .glass()
          }
        }
      #endif
      switch currentStyleName {
      case "prominent":
        return .filled()
      case "destructive":
        return tintAlpha >= 0.85 ? .filled() : .gray()
      case "clear":
        return .plain()
      default:
        return .gray()
      }
    }()

    config.cornerStyle = .capsule
    config.buttonSize = currentCompact ? .small : .medium
    config.titleLineBreakMode = .byClipping

    let trimmedLabel = currentLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let trimmedSymbol = currentSfSymbol?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

    if trimmedLabel.isEmpty {
      config.contentInsets = .zero
    } else if currentCompact && trimmedSymbol.isEmpty && trimmedLabel.count <= 2 {
      config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)
    } else if currentCompact {
      config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
    } else {
      config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
    }

    if !trimmedLabel.isEmpty {
      var attrs = AttributeContainer()
      attrs.uiKit.font = UIFont.systemFont(
        ofSize: currentCompact ? 13.0 : 14.5,
        weight: .semibold
      )
      if let currentForegroundColor {
        attrs.uiKit.foregroundColor = currentForegroundColor
      }
      config.attributedTitle = AttributedString(trimmedLabel, attributes: attrs)
    } else {
      config.title = nil
    }

    if !trimmedSymbol.isEmpty {
      let symCfg = UIImage.SymbolConfiguration(
        pointSize: currentCompact ? 13.5 : 15.0,
        weight: .semibold
      )
      config.image = UIImage(systemName: trimmedSymbol, withConfiguration: symCfg)
      config.imagePlacement = .leading
      config.imagePadding = trimmedLabel.isEmpty ? 0 : 4.5
    } else {
      config.image = nil
    }

    if let currentTintColor {
      config.baseBackgroundColor = currentTintColor
    }
    containerView.button.tintColor = currentTintColor
    if let currentForegroundColor {
      config.baseForegroundColor = currentForegroundColor
    }

    containerView.button.configuration = config
  }

  private func applyVisibility(hidden: Bool, interactionEnabled: Bool) {
    currentHidden = hidden
    currentInteractionEnabled = interactionEnabled
    containerView.isHidden = hidden
    containerView.alpha = hidden ? 0.0 : 1.0
    containerView.isUserInteractionEnabled = !hidden && interactionEnabled
    if !hidden {
      containerView.setNeedsLayout()
    }
  }
}

