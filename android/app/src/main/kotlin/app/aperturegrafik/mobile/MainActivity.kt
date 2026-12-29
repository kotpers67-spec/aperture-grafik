package app.aperturegrafik.mobile

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

class MainActivity : FlutterFragmentActivity() {

    private var quickActionChannel: MethodChannel? = null
    private var pendingQuickAction: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingQuickAction = extractQuickAction(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = extractQuickAction(intent)
        if (!action.isNullOrBlank()) {
            val channel = quickActionChannel
            if (channel != null) {
                channel.invokeMethod(
                    "onQuickAction",
                    action,
                    object : MethodChannel.Result {
                        override fun success(result: Any?) = Unit

                        override fun error(
                            errorCode: String,
                            errorMessage: String?,
                            errorDetails: Any?,
                        ) = Unit

                        override fun notImplemented() {
                            pendingQuickAction = action
                        }
                    },
                )
            } else {
                pendingQuickAction = action
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // 1. Home Widgets Channel
        MethodChannel(messenger, WIDGET_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "updateWidgets", "updateWidget" -> {
                    try {
                        val payload = extractWidgetPayload(call.arguments)
                        WidgetStateStore.saveFromMap(applicationContext, payload)
                        result.success(null)
                    } catch (e: JSONException) {
                        result.error(
                            "INVALID_WIDGET_PAYLOAD",
                            e.message ?: "Malformed widget payload JSON",
                            null,
                        )
                    } catch (e: Exception) {
                        result.error(
                            "WIDGET_UPDATE_ERROR",
                            e.message ?: "Failed to update home widgets",
                            null,
                        )
                    }
                }

                else -> result.notImplemented()
            }
        }

        // 2. Dynamic Launcher Icon Channel (R8-safe static ComponentName map)
        MethodChannel(messenger, LAUNCHER_ICON_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getIcon" -> {
                    result.success(getCurrentLauncherIconKey())
                }

                "setIcon" -> {
                    val key = call.argument<String>("iconKey")
                        ?: call.argument<String>("icon")
                        ?: (call.arguments as? String)
                    if (key.isNullOrBlank() || !aliasMap().containsKey(key)) {
                        result.error(
                            "INVALID_ICON_KEY",
                            "Unsupported launcher icon key: $key",
                            null,
                        )
                    } else {
                        result.success(setLauncherIcon(key))
                    }
                }

                else -> result.notImplemented()
            }
        }

        // 3. In-App Updater Permission Channel
        MethodChannel(messenger, UPDATER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "canRequestPackageInstalls" -> {
                    val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        applicationContext.packageManager.canRequestPackageInstalls()
                    } else {
                        true
                    }
                    result.success(canInstall)
                }

                "openUnknownAppSourcesSettings" -> {
                    result.success(openUnknownAppSourcesSettings())
                }

                else -> result.notImplemented()
            }
        }

        // 4. App Shortcuts Quick Actions Channel
        val qaChannel = MethodChannel(messenger, QUICK_ACTIONS_CHANNEL)
        quickActionChannel = qaChannel
        qaChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialQuickAction" -> {
                    val action = pendingQuickAction
                    pendingQuickAction = null
                    result.success(action)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun extractQuickAction(intent: Intent?): String? {
        if (intent == null) return null
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) {
            return null
        }
        val action = intent.getStringExtra("quick_action")?.takeIf { it.isNotBlank() }
        if (action != null) {
            intent.removeExtra("quick_action")
        }
        return action
    }

    private fun extractWidgetPayload(arguments: Any?): Map<String, Any?> {
        if (arguments is Map<*, *>) {
            val payloadJson = arguments["payloadJson"] as? String
            if (!payloadJson.isNullOrBlank()) {
                return jsonObjectToMap(JSONObject(payloadJson))
            }
            val map = LinkedHashMap<String, Any?>()
            for ((k, v) in arguments) {
                if (k != null) {
                    map[k.toString()] = v
                }
            }
            return map
        }
        if (arguments is String && arguments.isNotBlank()) {
            return jsonObjectToMap(JSONObject(arguments))
        }
        return emptyMap()
    }

    private fun jsonObjectToMap(obj: JSONObject): Map<String, Any?> {
        val result = LinkedHashMap<String, Any?>()
        val keys = obj.keys()
        while (keys.hasNext()) {
            val key = keys.next()
            val value = obj.opt(key)
            result[key] = when (value) {
                JSONObject.NULL -> null
                is JSONObject -> jsonObjectToMap(value)
                is JSONArray -> jsonArrayToList(value)
                else -> value
            }
        }
        return result
    }

    private fun jsonArrayToList(arr: JSONArray): List<Any?> {
        val list = ArrayList<Any?>(arr.length())
        for (i in 0 until arr.length()) {
            val value = arr.opt(i)
            list.add(
                when (value) {
                    JSONObject.NULL -> null
                    is JSONObject -> jsonObjectToMap(value)
                    is JSONArray -> jsonArrayToList(value)
                    else -> value
                },
            )
        }
        return list
    }

    private fun aliasMap(): LinkedHashMap<String, ComponentName> {
        val pkg = applicationContext.packageName
        return linkedMapOf(
            "swiss" to ComponentName(pkg, "$pkg.MainActivityAliasSwiss"),
            "swiss_paper" to ComponentName(pkg, "$pkg.MainActivityAliasSwissPaper"),
            "liquid_glass" to ComponentName(pkg, "$pkg.MainActivityAliasLiquidGlass"),
            "braun" to ComponentName(pkg, "$pkg.MainActivityAliasBraun"),
            "neobrutal" to ComponentName(pkg, "$pkg.MainActivityAliasNeobrutal"),
            "clay" to ComponentName(pkg, "$pkg.MainActivityAliasClay"),
        )
    }

    private fun getCurrentLauncherIconKey(): String {
        val pm = applicationContext.packageManager
        val aliases = aliasMap()
        for ((key, component) in aliases) {
            if (pm.getComponentEnabledSetting(component) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                return key
            }
        }
        val defaultComp = aliases["swiss"]
        if (defaultComp != null &&
            pm.getComponentEnabledSetting(defaultComp) == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        ) {
            return "swiss"
        }
        return "swiss"
    }

    private fun setLauncherIcon(targetKey: String): Boolean {
        val pm = applicationContext.packageManager
        val pkg = applicationContext.packageName
        val aliases = aliasMap()
        val targetComponent = aliases[targetKey] ?: return false

        return try {
            // Keep MainActivity permanently enabled so widget & shortcut PendingIntents never break
            // even while launcher aliases are toggled.
            val mainComponent = ComponentName(pkg, "$pkg.MainActivity")
            if (pm.getComponentEnabledSetting(mainComponent) == PackageManager.COMPONENT_ENABLED_STATE_DISABLED) {
                pm.setComponentEnabledSetting(
                    mainComponent,
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }

            // Enable target alias BEFORE disabling old aliases so the launcher always sees an active entry.
            if (pm.getComponentEnabledSetting(targetComponent) != PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                pm.setComponentEnabledSetting(
                    targetComponent,
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }

            for ((key, component) in aliases) {
                if (key == targetKey) continue
                if (pm.getComponentEnabledSetting(component) != PackageManager.COMPONENT_ENABLED_STATE_DISABLED) {
                    pm.setComponentEnabledSetting(
                        component,
                        PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                        PackageManager.DONT_KILL_APP,
                    )
                }
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openUnknownAppSourcesSettings(): Boolean {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${applicationContext.packageName}"),
            )
        } else {
            Intent(Settings.ACTION_SECURITY_SETTINGS)
        }.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    companion object {
        private const val WIDGET_CHANNEL = "app.aperturegrafik.mobile/widget"
        private const val LAUNCHER_ICON_CHANNEL = "app.aperturegrafik.mobile/launcher_icon"
        private const val UPDATER_CHANNEL = "app.aperturegrafik.mobile/updater"
        private const val QUICK_ACTIONS_CHANNEL = "app.aperturegrafik.mobile/quick_actions"
    }
}
