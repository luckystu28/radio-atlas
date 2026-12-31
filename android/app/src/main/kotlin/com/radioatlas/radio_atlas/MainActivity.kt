package com.radioatlas.radio_atlas

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.radioatlas.radio_atlas/external_links"
        ).setMethodCallHandler { call, result ->
            val url = call.argument<String>("url")
            if (call.method == "openUrl" &&
                url == "https://appversed.com/radio-atlas/privacy.html") {
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.radioatlas.radio_atlas/connectivity"
        ).setMethodCallHandler { call, result ->
            if (call.method == "getNetworkStatus") {
                result.success(readNetworkStatus())
            } else {
                result.notImplemented()
            }
        }
    }

    private fun readNetworkStatus(): Map<String, Any> {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return mapOf("type" to "none", "metered" to false)
        val network = cm.activeNetwork
            ?: return mapOf("type" to "none", "metered" to false)
        val caps = cm.getNetworkCapabilities(network)
            ?: return mapOf("type" to "none", "metered" to false)
        if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
            return mapOf("type" to "none", "metered" to false)
        }
        val type = when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            else -> "other"
        }
        val metered = cm.isActiveNetworkMetered ||
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        return mapOf("type" to type, "metered" to metered)
    }
}
