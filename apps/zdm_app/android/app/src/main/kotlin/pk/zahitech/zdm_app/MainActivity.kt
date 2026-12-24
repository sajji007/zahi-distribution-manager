package pk.zahitech.zdm_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Bill picture straight to the customer's WhatsApp chat.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zdm/whatsapp").setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (call.method != "send" || path == null) {
                result.notImplemented()
            } else {
                try {
                    result.success(BillProvider.send(this, path, call.argument<String>("phone")))
                } catch (e: Exception) {
                    result.success(false) // the app opens the share sheet
                }
            }
        }
    }
}
