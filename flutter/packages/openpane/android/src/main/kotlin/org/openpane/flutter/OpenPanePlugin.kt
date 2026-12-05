package org.openpane.flutter

import io.flutter.embedding.engine.plugins.FlutterPlugin
import org.openpane.runtime.OpenPaneRuntime

class OpenPanePlugin : FlutterPlugin {
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        OpenPaneRuntime.prepare(binding.applicationContext)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) = Unit
}
