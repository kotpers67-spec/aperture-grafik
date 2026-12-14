package app.aperturegrafik.mobile

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.aperturegrafik.mobile/widget",
        ).setMethodCallHandler { call, result ->
            if (call.method == "updateWidget") {
                val enabled = call.argument<Boolean>("enabled") ?: true
                val title = call.argument<String>("title") ?: "Aperture Grafik"
                val shiftLine = call.argument<String>("shiftLine") ?: ""
                val moneyLine = call.argument<String>("moneyLine") ?: ""
                val payoutLine = call.argument<String>("payoutLine") ?: ""
                ApertureWidgetProvider.saveState(
                    context = applicationContext,
                    enabled = enabled,
                    title = title,
                    shiftLine = shiftLine,
                    moneyLine = moneyLine,
                    payoutLine = payoutLine,
                )
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }
}
