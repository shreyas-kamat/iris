package com.iflotech.iris

import android.app.Activity
import android.app.ActivityManager
import android.content.Intent
import android.os.Bundle

/**
 * `iris://signed-in`, the "Return to Iris" link on the page Iris shows after a browser sign-in. It only brings Iris
 * back: the sign-in itself already reached Iris through its `127.0.0.1` listener, and the link's data is ignored, so
 * any app may open it without effect beyond that.
 *
 * A trampoline rather than an intent filter on [MainActivity]: started by the browser, the filter could make a
 * second [MainActivity] (and a second Flutter engine) on top of the tab. This finds Iris's existing task, starts
 * [MainActivity] in it with `CLEAR_TOP | SINGLE_TOP` (the tab goes, as when Iris closes it), and moves it to the front.
 */
class SignedInActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val toIris = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val task = getSystemService(ActivityManager::class.java)?.appTasks?.firstOrNull { task ->
            task.taskInfo.baseActivity?.className == MainActivity::class.java.name
        }
        try {
            if (task != null) {
                task.startActivity(this, toIris, null)
                task.moveToFront()
            } else {
                // Iris is not running: start it as the launcher would.
                startActivity(toIris.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
        } catch (e: RuntimeException) {
            // Nothing more to do; the user can switch to Iris themselves.
        }
        finish()
    }
}
