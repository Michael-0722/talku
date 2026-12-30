package com.example.talku

import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val pipChannelName = "talku/pip"
    private var pipChannel: MethodChannel? = null
    private var isVideoCallActive: Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pipChannelName)
        pipChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> result.success(isPipSupported())
                "setCallActive" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    isVideoCallActive = active && isVideo
                    updateAutoPipParams()
                    result.success(true)
                }
                "enterPip" -> result.success(enterSystemPip())
                else -> result.notImplemented()
            }
        }
    }

    private fun isPipSupported(): Boolean {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    private fun buildPipParams(autoEnter: Boolean): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(9, 16))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun updateAutoPipParams() {
        if (!isPipSupported()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                buildPipParams(autoEnter = isVideoCallActive)?.let {
                    setPictureInPictureParams(it)
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun enterSystemPip(): Boolean {
        if (!isPipSupported()) return false
        return try {
            val params = buildPipParams(autoEnter = isVideoCallActive) ?: return false
            enterPictureInPictureMode(params)
        } catch (_: Exception) {
            false
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // For Android 8-11 (or button navigation), enter PiP when pressing Home
        // during an active video call. Android 12+ also handles gesture Home via setAutoEnterEnabled.
        if (isVideoCallActive && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            enterSystemPip()
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("onPipChanged", isInPictureInPictureMode)
    }
}
