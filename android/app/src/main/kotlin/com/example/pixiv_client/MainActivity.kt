package com.example.pixiv_client

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private val vpnPlugin = VpnPlugin()
    private val clashPlugin = ClashCorePlugin()
    private val trafficPlugin = TrafficPlugin()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        vpnPlugin.configure(flutterEngine, this)
        clashPlugin.configure(flutterEngine, applicationContext)
        trafficPlugin.configure(flutterEngine)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        vpnPlugin.onActivityResult(requestCode, resultCode)
    }
}
