package org.openpane.ffi.openpane_flutter_demo

import android.content.Context
import android.content.res.AssetManager
import android.util.Log
import java.io.File
import java.io.IOException

internal object OpenPaneRuntime {
    private var ready = false

    @Synchronized
    fun prepare(context: Context) {
        if (ready) return
        try {
            // Loading through the JVM runs LibreOfficeKit's JNI_OnLoad.
            System.loadLibrary("lo-native-code")
            System.loadLibrary("openpane_ffi")

            val directory = context.getDir("openpane-ffi", Context.MODE_PRIVATE)
            val apk = context.packageResourcePath
            val stamp = File(directory, ".bundled-apk")
            if (!stamp.isFile || stamp.readText() != apk) {
                unpack(context.assets, "unpack", directory)
                stamp.writeText(apk)
            }

            ready = configureNative(directory.absolutePath, context.cacheDir.absolutePath, apk, context.assets)
            if (!ready) Log.e("OpenPaneFFI", "LibreOfficeKit configuration failed")
        } catch (error: IOException) {
            Log.e("OpenPaneFFI", "Could not prepare LibreOfficeKit assets", error)
        } catch (error: LinkageError) {
            Log.e("OpenPaneFFI", "Could not load LibreOfficeKit libraries", error)
        }
    }

    private fun unpack(assets: AssetManager, path: String, destination: File) {
        val entries = assets.list(path).orEmpty()
        if (entries.isEmpty()) {
            assets.open(path).use { input -> destination.outputStream().use { input.copyTo(it) } }
        } else {
            destination.mkdirs()
            entries.forEach { unpack(assets, "$path/$it", File(destination, it)) }
        }
    }

    private external fun configureNative(
        dataDirectory: String,
        cacheDirectory: String,
        apk: String,
        assets: AssetManager,
    ): Boolean
}
