package com.iflotech.iris

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.browser.customtabs.CustomTabsIntent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * `iris/browser_sign_in`: shows the dashboard's sign-in page in a Custom Tab and takes it away again.
 *
 * Only the browser lives here. The code, the PKCE verifier and the tokens never pass through: the page redirects to
 * Iris's own `127.0.0.1` listener in Dart, which then calls `close`.
 *
 * - `open {url}` answers `closed` once Iris closed the tab, or `dismissed` when the user came back to Iris without it
 *   (back button, closing the tab). A tab that cannot open is the error `browser_failed`.
 * - `close` brings [activity] back above the tab (clearing the tab off the task) and answers the pending `open` with
 *   `closed`.
 */
class BrowserSignInChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "iris/browser_sign_in")

    /** The `open` call waiting for the tab to go away; at most one. */
    private var pending: MethodChannel.Result? = null

    /** The activity has been paused since the tab was opened, so its next resume is the user coming back. */
    private var leftForTab = false

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> open(call.argument<String>("url"), result)
            "close" -> {
                close()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun open(url: String?, result: MethodChannel.Result) {
        val uri = url?.let(Uri::parse)
        if (uri == null || (uri.scheme != "https" && uri.scheme != "http")) {
            result.error(FAILED, "Not a web address", null)
            return
        }
        // One sign-in at a time; an older open that never heard back is over.
        finish(DISMISSED)
        try {
            CustomTabsIntent.Builder()
                .setShowTitle(true)
                .build()
                .launchUrl(activity, uri)
        } catch (e: ActivityNotFoundException) {
            result.error(FAILED, "No browser can show the sign-in page", null)
            return
        } catch (e: SecurityException) {
            result.error(FAILED, "The browser refused to open", null)
            return
        }
        pending = result
        leftForTab = false
    }

    /**
     * Answers the pending open first, then starts [MainActivity] over the tab: `CLEAR_TOP | SINGLE_TOP` finishes the
     * tab (it runs in Iris's task) and hands the intent to the existing activity rather than making a new one.
     */
    private fun close() {
        val waiting = pending ?: return
        pending = null
        waiting.success(CLOSED)
        try {
            activity.startActivity(
                Intent(activity, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            )
        } catch (e: RuntimeException) {
            // The system may refuse a start from the background; the page's "Return to Iris" link still works.
        }
    }

    /** From [MainActivity.onPause]. */
    fun onPause() {
        if (pending != null) leftForTab = true
    }

    /** From [MainActivity.onResume]: Iris is in front again and nobody closed the tab, so the user did. */
    fun onResume() {
        if (leftForTab) finish(DISMISSED)
    }

    private fun finish(outcome: String) {
        val waiting = pending ?: return
        pending = null
        leftForTab = false
        waiting.success(outcome)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pending = null
    }

    private companion object {
        const val CLOSED = "closed"
        const val DISMISSED = "dismissed"
        const val FAILED = "browser_failed"
    }
}
