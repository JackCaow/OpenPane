package org.openpane.ffi.openpane_flutter_demo

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        OpenPaneRuntime.prepare(applicationContext)
        super.configureFlutterEngine(flutterEngine)
    }
}
