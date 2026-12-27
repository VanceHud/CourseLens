package dev.courselens.courselens

import android.content.Intent
import android.os.Bundle
import dev.courselens.courselens.glance.GlanceSnapshotStore
import dev.courselens.courselens.glance.GlanceWidgetScheduler
import dev.courselens.courselens.glance.GlanceWidgetUpdater
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var glanceChannel: MethodChannel? = null
    private var pendingInitialDeepLink: String? = null
    private var hasDartPolledInitialDeepLink: Boolean = false

    // CourseLens handles `courselens://open?tab=...` directly via `courselens/glance`.
    // Disabling Flutter's built-in deep-linking prevents NavigationChannel from pushing
    // unknown named routes onto `MaterialApp(home: ...)`.
    override fun shouldHandleDeeplinking(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // Capture cold-start deep link before super.onCreate attaches the Flutter engine.
        extractCourseLensDeepLink(intent)?.let { deepLink ->
            pendingInitialDeepLink = deepLink
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            GLANCE_CHANNEL_NAME,
        )
        channel.setMethodCallHandler(::handleGlanceMethodCall)
        glanceChannel = channel
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        glanceChannel?.setMethodCallHandler(null)
        glanceChannel = null
        hasDartPolledInitialDeepLink = false
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val deepLink = extractCourseLensDeepLink(intent) ?: return
        val channel = glanceChannel
        if (hasDartPolledInitialDeepLink && channel != null) {
            channel.invokeMethod("onDeepLink", mapOf("url" to deepLink))
        } else {
            pendingInitialDeepLink = deepLink
        }
    }

    private fun handleGlanceMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "updateSnapshot" -> {
                val snapshotJson = call.argument<String>("snapshotJson")
                if (snapshotJson == null) {
                    result.error(
                        "INVALID_ARGUMENTS",
                        "Expected {snapshotJson: String, isDark: Boolean}.",
                        null,
                    )
                    return
                }
                GlanceSnapshotStore.saveSnapshotJson(applicationContext, snapshotJson)
                GlanceWidgetUpdater.refreshAll(applicationContext)
                GlanceWidgetScheduler.scheduleNextBoundary(applicationContext)
                result.success(true)
            }

            "clearSnapshot" -> {
                GlanceSnapshotStore.clearSnapshot(applicationContext)
                GlanceWidgetScheduler.cancel(applicationContext)
                GlanceWidgetUpdater.refreshAll(applicationContext)
                result.success(true)
            }

            "getDiagnostics" -> {
                val hasSnapshot = !GlanceSnapshotStore.loadRawSnapshotJson(applicationContext).isNullOrBlank()
                result.success(
                    mapOf(
                        "storageChannel" to "shared_preferences",
                        "appGroupId" to "",
                        "accessibleAppGroups" to emptyList<String>(),
                        "keychainAccessGroup" to "",
                        "hasSnapshot" to hasSnapshot,
                        "widgetExtensionFound" to true,
                        "hasEmbeddedProvisioningProfile" to false,
                    ),
                )
            }

            "getInitialDeepLink" -> {
                hasDartPolledInitialDeepLink = true
                val url = pendingInitialDeepLink
                pendingInitialDeepLink = null
                result.success(url)
            }

            else -> result.notImplemented()
        }
    }

    private fun extractCourseLensDeepLink(intent: Intent?): String? {
        if (intent == null) return null
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) {
            return null
        }
        val data = intent.data ?: return null
        if (!data.scheme.equals(DEEP_LINK_SCHEME, ignoreCase = true)) {
            return null
        }
        return intent.dataString
    }

    companion object {
        private const val GLANCE_CHANNEL_NAME = "courselens/glance"
        private const val DEEP_LINK_SCHEME = "courselens"
    }
}
