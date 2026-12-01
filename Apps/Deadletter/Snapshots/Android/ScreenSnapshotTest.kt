package dev.deadletter.snapshots

import android.app.Activity
import android.graphics.Bitmap
import android.system.Os
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Renders each of the app's snapshot screens (SnapshotScreen in
 * Sources/Deadletter/SnapshotScreens.swift) and saves a screenshot of it to
 * the app's files/snapshots directory, named after the screen. Scripts/
 * android-snapshots.sh runs it on an emulator and pulls the images.
 *
 * The test runs in the app's process, so setting DEADLETTER_SNAPSHOT_SCREEN
 * here is seen by the Swift code when the next activity starts.
 */
@RunWith(AndroidJUnit4::class)
class ScreenSnapshotTest {
    private val screens = listOf("Sign in", "Mailboxes", "Inbox", "Inbox, empty", "Message", "Reply")

    @Test
    fun renderScreens() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val output = File(context.filesDir, "snapshots")
        output.deleteRecursively()
        output.mkdirs()

        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: error("${context.packageName} has no launcher activity")

        for (screen in screens) {
            Os.setenv("DEADLETTER_SNAPSHOT_SCREEN", screen, true)
            ActivityScenario.launch<Activity>(launch).use {
                // Let the first composition, layout and any animations finish.
                instrumentation.waitForIdleSync()
                Thread.sleep(3_000)
                instrumentation.waitForIdleSync()
                val image = instrumentation.uiAutomation.takeScreenshot()
                    ?: error("couldn't take a screenshot of $screen")
                File(output, "$screen.png").outputStream().use { file ->
                    image.compress(Bitmap.CompressFormat.PNG, 100, file)
                }
            }
        }
        Os.unsetenv("DEADLETTER_SNAPSHOT_SCREEN")
    }
}
