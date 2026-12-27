import Flutter
import UIKit
import WidgetKit

/// Isolated from `PhotosUI` in `AppDelegate.swift` to avoid Swift's
/// `_PhotosUI_WidgetKit` cross-import shadowing `PHPicker*` types on newer iOS SDKs.
enum GlanceWidgetReloader {
  private static let lock = NSLock()
  private static var hasPendingReload = false

  static func markDirtyAndReload() {
    lock.lock()
    hasPendingReload = true
    lock.unlock()
    reloadAllTimelines()
  }

  static func reloadIfDirty() {
    lock.lock()
    let shouldReload = hasPendingReload
    hasPendingReload = false
    lock.unlock()
    if shouldReload {
      reloadAllTimelines()
    }
  }

  static func reloadAllTimelines() {
    let perform = {
      if #available(iOS 14.0, *) {
        WidgetCenter.shared.reloadAllTimelines()
      }
    }
    if Thread.isMainThread {
      perform()
    } else {
      DispatchQueue.main.async(execute: perform)
    }
  }
}

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    // Capture cold-start (or scene-reconnect) URLs before super.scene initializes the Flutter engine.
    if let url = connectionOptions.urlContexts.first(where: {
      $0.url.scheme?.lowercased() == AppDelegate.deepLinkScheme
    })?.url {
      AppDelegate.current?.handleIncomingDeepLink(url)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    if let url = URLContexts.first(where: {
      $0.url.scheme?.lowercased() == AppDelegate.deepLinkScheme
    })?.url {
      AppDelegate.current?.handleIncomingDeepLink(url)
    }
    super.scene(scene, openURLContexts: URLContexts)
  }

  override func sceneWillResignActive(_ scene: UIScene) {
    GlanceWidgetReloader.reloadIfDirty()
    super.sceneWillResignActive(scene)
  }

  override func sceneDidEnterBackground(_ scene: UIScene) {
    GlanceWidgetReloader.reloadIfDirty()
    super.sceneDidEnterBackground(scene)
  }
}
