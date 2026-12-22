package com.gerfautwallet.gerfaut

import android.app.Activity
import android.app.ActivityManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Parcel
import android.os.PersistableBundle
import android.os.PowerManager
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.NotificationManagerCompat
import java.io.ByteArrayOutputStream
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID

// A fragment activity, which is what the biometric prompt attaches to
// (StrongBiometrics).
class MainActivity : FlutterFragmentActivity() {
    // Another app can start this activity through either launcher entry,
    // with whatever extras it likes, and the Flutter embedding reads its
    // own configuration from those extras: a cached engine to attach to,
    // which ends the process when none goes by that name; a background
    // mode, which throws on a name it does not know; an initial route;
    // arguments for the Dart entry point. Gerfaut sets none of them, so
    // the embedding's questions are answered here, whatever the intent
    // says.
    override fun getCachedEngineId(): String? = null

    override fun getCachedEngineGroupId(): String? = null

    override fun getBackgroundMode(): BackgroundMode = BackgroundMode.opaque

    override fun getInitialRoute(): String? = null

    override fun getDartEntrypointArgs(): List<String>? = null

    // The engine flags are read from the intent itself, never asked for,
    // and one Dart flag outside the engine's list aborts the process. So
    // a release build takes the extras off the intent before the
    // embedding or a plugin sees it. One is put back: the wallet a tap
    // on a transaction notice names, which the notifications plugin
    // reads from the extra "payload" of its own action. It goes back
    // as a string of a wallet id's shape, under that action only, and
    // the app opens it only behind the lock, for a wallet the vault
    // lists: an intent made to look like a tap can at most open one of
    // the user's own wallets, once they unlock. A debuggable build
    // keeps every extra: the Flutter tool hands its flags to the app
    // that way, and such a build never leaves a developer's machine.
    //
    // The data, the clip data and the selector go in every build, and
    // the action becomes a plain launch unless it is a tap's. Gerfaut is
    // opened from a launcher entry, the Live notification, a widget or
    // one of its own notifications, and reads nothing but the entry it
    // came through (the component, kept) and a tap's wallet: the intent
    // becomes one of those before the embedding or a plugin reads it,
    // whatever another app put in it. The plugin reads a reply typed in
    // a notice from the clip data, Gerfaut asks for none, and a forged
    // one crashes the plugin's reading. [restored]: the activity is made
    // anew, its tap served already (see NotificationTap.kept).
    //
    // The type, the categories and the identifier go with them: they
    // help Android choose an activity, and it has chosen. Nothing in the
    // app reads them. The embedding asks for the action, the data and
    // the extras, the notifications plugin for the action, the flags and
    // the extras, the disguise for the component. A return through the
    // launcher or the recent apps is matched against the intent the
    // system keeps for the task; this one is a copy.
    private fun dropExtras(intent: Intent, restored: Boolean = false) {
        intent.clipData = null
        intent.selector = null
        intent.setDataAndType(null, null)
        intent.categories?.toList()?.forEach { intent.removeCategory(it) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) intent.identifier = null
        val replayed = restored ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            if (intent.action != NotificationTap.ACTION || replayed) {
                intent.action = Intent.ACTION_MAIN
            }
            return
        }
        val wallet = NotificationTap.kept(
            intent.action,
            replayed = replayed,
            bytes = { parcelledSize(intent) },
            payload = { intent.getStringExtra(NotificationTap.PAYLOAD) },
            // Always the same words: nothing the intent carries is said.
            tooHeavy = { Log.w(LOG_TAG, "Notification tap dropped: its extras are too large") },
        )
        intent.replaceExtras(null as Bundle?)
        if (wallet == null) {
            intent.action = Intent.ACTION_MAIN
        } else {
            intent.action = NotificationTap.ACTION
            intent.putExtra(NotificationTap.PAYLOAD, wallet)
        }
    }

    // The weight of the intent's extras, written out as they came:
    // still parcelled, they are copied as bytes, none of them read.
    private fun parcelledSize(intent: Intent): Int {
        val extras = intent.extras ?: return 0
        val parcel = Parcel.obtain()
        try {
            extras.writeToParcel(parcel, 0)
            return parcel.dataSize()
        } finally {
            parcel.recycle()
        }
    }

    override fun onNewIntent(intent: Intent) {
        dropExtras(intent)
        super.onNewIntent(intent)
    }

    // The save under way: the bytes to write once the picker names a
    // place, and the call waiting for the answer. One at a time.
    private var pendingSave: PendingSave? = null

    // Registered as a field, before the activity starts, the way the
    // result API requires.
    private val saveDialog: ActivityResultLauncher<Intent> =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { outcome ->
            val uri = if (outcome.resultCode == Activity.RESULT_OK) outcome.data?.data else null
            val save = pendingSave
            pendingSave = null
            if (save == null) {
                // The activity was recreated while the dialog was up and
                // the bytes went with it: nobody is waiting for an answer,
                // and the empty document the picker created must not stay
                // under the name the user chose.
                if (uri != null) discardDocument(uri)
                return@registerForActivityResult
            }
            if (uri == null) {
                // Waved away: nothing was written anywhere.
                save.result.success(false)
                return@registerForActivityResult
            }
            // A provider may send the file over the network as it is
            // written, as one may fetch it when it is read: written off
            // the main thread, answered on it, or a slow cloud freezes
            // the screen.
            Thread {
                val failure = try {
                    val stream = contentResolver.openOutputStream(uri, "wt")
                        ?: throw IOException("the document could not be opened for writing")
                    stream.use { it.write(save.bytes) }
                    null
                } catch (error: Exception) {
                    // An empty or half-written file under the chosen name
                    // would pass for the export: it goes before the
                    // failure is told.
                    discardDocument(uri)
                    error
                }
                runOnUiThread {
                    if (failure == null) {
                        save.result.success(true)
                    } else {
                        save.result.error("write_failed", failure.message, null)
                    }
                }
            }.start()
        }

    // The file being picked: the call waiting for its bytes, and how
    // many it may have. One at a time.
    private var pendingOpen: PendingOpen? = null

    private val openDialog: ActivityResultLauncher<Intent> =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { outcome ->
            val uri = if (outcome.resultCode == Activity.RESULT_OK) outcome.data?.data else null
            val open = pendingOpen
            pendingOpen = null
            if (open == null) return@registerForActivityResult
            if (uri == null) {
                // Waved away: nothing was picked.
                open.result.success(null)
                return@registerForActivityResult
            }
            // A provider may fetch the file over the network: read off
            // the main thread, answer on it.
            Thread {
                val answer = try {
                    Result.success(readBounded(uri, open.maxBytes))
                } catch (error: Exception) {
                    Result.failure(error)
                }
                runOnUiThread {
                    answer.fold(
                        { open.result.success(it) },
                        { open.result.error("read_failed", it.message, null) },
                    )
                }
            }.start()
        }

    // The call waiting for the battery question to be answered.
    private var pendingExemption: MethodChannel.Result? = null

    private val main = Handler(Looper.getMainLooper())

    // The phone's prompt for the app lock; a prompt still up when the
    // activity goes is answered then (onDestroy).
    private val biometrics by lazy { StrongBiometrics(this) }
    private val clearSensitive = Runnable { clearSensitiveIfOurs() }

    // Tells the app lock that the screen went off, Gerfaut in front or
    // behind: whoever turns it back on may not be the one who turned it
    // off, so the lock comes up at once, whatever its delay. Registered
    // for as long as the activity lives, which is as long as the Dart
    // side that listens.
    private var screenChannel: MethodChannel? = null
    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_SCREEN_OFF) {
                screenChannel?.invokeMethod("screenOff", null)
            }
        }
    }

    private val exemptionDialog: ActivityResultLauncher<Intent> =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            // The result code says nothing here; the power manager does.
            val waiting = pendingExemption
            pendingExemption = null
            waiting?.success(isBatteryExempt())
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        dropExtras(intent, restored = savedInstanceState != null)
        // Secure from the window's first frame: the Dart side only
        // knows whether a lock exists once the vault is read, and takes
        // the flag off then when nothing calls for it.
        setSecure(true)
        super.onCreate(savedInstanceState)
        // Another app's window drawn over this one could hide what a
        // button does and let the tap through to it. From Android 12 the
        // system hides every such window while this one is in front; its
        // own windows still show.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            window.setHideOverlayWindows(true)
        }
        // The task switcher must show the calculator from the first frame
        // of a disguised app, before the Dart side has asked anything.
        mendFaces()
        val disguised = isDisguised()
        applyTaskDescription(disguised)
        applyRecentsScreenshot(disguised)
        recallSensitive()
        // A broadcast only the system sends: nothing from another app
        // can reach this receiver.
        val filter = IntentFilter(Intent.ACTION_SCREEN_OFF)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(screenOff, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(screenOff, filter)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, WINDOW_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    val secure = call.arguments as? Boolean
                    if (secure == null) {
                        result.error("bad_argument", "setSecure takes a boolean", null)
                    } else {
                        setSecure(secure)
                        result.success(null)
                    }
                }
                "copySensitive" -> {
                    val text = call.arguments as? String
                    if (text == null) {
                        result.error("bad_argument", "copySensitive takes a string", null)
                    } else {
                        copySensitive(text)
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, FILES_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "createDocument" -> {
                    val filename = call.argument<String>("filename")
                    val mimeType = call.argument<String>("mimeType")
                    val bytes = call.argument<ByteArray>("bytes")
                    if (filename == null || mimeType == null || bytes == null) {
                        result.error(
                            "bad_argument",
                            "createDocument takes filename, mimeType and bytes",
                            null,
                        )
                    } else {
                        createDocument(filename, mimeType, bytes, result)
                    }
                }
                "share" -> {
                    val filename = call.argument<String>("filename")
                    val mimeType = call.argument<String>("mimeType")
                    val bytes = call.argument<ByteArray>("bytes")
                    if (filename == null || mimeType == null || bytes == null) {
                        result.error(
                            "bad_argument",
                            "share takes filename, mimeType and bytes",
                            null,
                        )
                    } else {
                        shareFile(bytes, filename, mimeType, result)
                    }
                }
                "openDocument" -> {
                    val mimeTypes = call.argument<List<String>>("mimeTypes")
                    val maxBytes = call.argument<Int>("maxBytes")
                    if (mimeTypes == null || maxBytes == null || maxBytes < 0) {
                        result.error(
                            "bad_argument",
                            "openDocument takes mimeTypes and maxBytes",
                            null,
                        )
                    } else {
                        openDocument(mimeTypes, maxBytes, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
        screenChannel = MethodChannel(messenger, SCREEN_CHANNEL)
        MethodChannel(messenger, BIOMETRICS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "support" -> result.success(biometrics.support())
                "keyPresence" -> result.success(biometrics.keyPresence())
                "prepareKey" -> result.success(biometrics.prepareKey())
                "prompt" -> {
                    val title = call.argument<String>("title")
                    val cancel = call.argument<String>("cancel")
                    if (title == null || cancel == null) {
                        result.error("bad_argument", "prompt takes title and cancel", null)
                    } else {
                        biometrics.prompt(title, cancel, result)
                    }
                }
                "forget" -> {
                    biometrics.forget()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, LIVE_CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    // Called from a visible app, which is what lets a
                    // foreground service start at all.
                    "start" -> {
                        LiveService.setWanted(this, true)
                        result.success(LiveService.start(this))
                    }
                    "stop" -> {
                        LiveService.stop(this)
                        result.success(null)
                    }
                    "hold" -> {
                        LiveService.hold(this)
                        result.success(null)
                    }
                    "isRunning" -> result.success(LiveService.isRunning)
                    "isWanted" -> result.success(LiveService.isWanted(this))
                    "isHeld" -> result.success(LiveService.isHeld(this))
                    "isBatteryExempt" -> result.success(isBatteryExempt())
                    "requestBatteryExemption" -> requestBatteryExemption(result)
                    "manufacturer" -> result.success(Build.MANUFACTURER ?: "")
                    "openAppSettings" -> result.success(openAppSettings())
                    "backgroundLimit" -> result.success(backgroundLimit())
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("failed", error.message, null)
            }
        }
        MethodChannel(messenger, DISGUISE_CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "isDisguised" -> result.success(isDisguised())
                    "setDisguised" -> {
                        val disguised = call.arguments as? Boolean
                        if (disguised == null) {
                            result.error("bad_argument", "setDisguised takes a boolean", null)
                        } else {
                            setDisguised(disguised)
                            result.success(null)
                        }
                    }
                    "reopen" -> {
                        val disguised = call.arguments as? Boolean
                        if (disguised == null) {
                            result.error("bad_argument", "reopen takes a boolean", null)
                        } else {
                            reopen(disguised)
                            result.success(null)
                        }
                    }
                    "setWidgetsEnabled" -> {
                        val enabled = call.arguments as? Boolean
                        if (enabled == null) {
                            result.error("bad_argument", "setWidgetsEnabled takes a boolean", null)
                        } else {
                            setWidgetsEnabled(enabled)
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("failed", error.message, null)
            }
        }
    }

    // --- live watch -----------------------------------------------------

    // How far Android holds this app back in the background, which is
    // what decides how often the periodic check runs (BackgroundHold).
    // Every question is about the app itself and needs no permission;
    // before Android 9 none exists.
    private fun backgroundLimit(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return "none"
        val activities = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val usage = getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        // As far back as Android keeps the events, about ten days.
        val now = System.currentTimeMillis()
        val changes = mutableListOf<Int>()
        try {
            val events = usage.queryEventsForSelf(now - 10 * 24 * 3600 * 1000L, now)
            val event = UsageEvents.Event()
            while (events.getNextEvent(event)) {
                if (event.eventType == UsageEvents.Event.STANDBY_BUCKET_CHANGED) {
                    changes.add(event.appStandbyBucket)
                }
            }
        } catch (_: RuntimeException) {
            // Unread, the last bucket kept stands for it.
        }
        val kept = getSharedPreferences(HOLD_PREFS, Context.MODE_PRIVATE)
        BackgroundHold.lastAway(changes)?.let { kept.edit().putInt(HOLD_AWAY, it).apply() }
        return BackgroundHold.of(
            restricted = activities.isBackgroundRestricted,
            changes = changes,
            remembered = if (kept.contains(HOLD_AWAY)) kept.getInt(HOLD_AWAY, 0) else null,
            current = usage.appStandbyBucket,
            restrictedBucket = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R,
        )
    }

    private fun isBatteryExempt(): Boolean =
        (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .isIgnoringBatteryOptimizations(packageName)

    // Puts Android's own yes-or-no question to the user. Without the
    // exemption Android 12 and later will not let a killed service come
    // back by itself, which is the whole reason for asking. Where the
    // direct question is not to be had, the list it stands for opens
    // instead. Answers whether the app is exempt once the user is back,
    // and null when neither opened: no screen came up, so the app never
    // left.
    private fun requestBatteryExemption(result: MethodChannel.Result) {
        if (isBatteryExempt()) {
            result.success(true)
            return
        }
        if (pendingExemption != null) {
            result.error("busy", "the question is already on screen", null)
            return
        }
        val direct = Intent(
            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
            Uri.parse("package:$packageName"),
        )
        val list = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        for (intent in listOf(direct, list)) {
            pendingExemption = result
            try {
                exemptionDialog.launch(intent)
                return
            } catch (_: Exception) {
                pendingExemption = null
            }
        }
        result.success(null)
    }

    // Opens this app's own page in the system settings. Every maker
    // keeps its per-app battery switches there or one tap away, and no
    // app may flip them itself: the most it can do is open the page.
    // The one intent every Android has for it. Answers false when the
    // page did not open.
    private fun openAppSettings(): Boolean {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", packageName, null),
        )
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    // FLAG_SECURE blanks this window in screenshots, in screen
    // recordings and in the task switcher's thumbnail. Every window
    // starts with it; the Dart side keeps it only while an app lock
    // exists: the thumbnail is taken
    // before the lock screen draws, so the lock alone leaves a balance
    // readable there; without a lock the user keeps the right to
    // capture their own screen.
    private fun setSecure(secure: Boolean) {
        if (secure) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    // Puts text on the clipboard, marked as something not to show.
    //
    // From Android 13 the system flashes a preview of everything copied
    // and keeps a history of it, both readable over the shoulder and
    // outside the app. A clip marked sensitive is shown as hidden there
    // and kept out of the history. Below 13 the extra means nothing and
    // this is an ordinary copy: the flag is all that changes, never
    // whether the copy happens.
    //
    // The label stays empty on purpose. It is what a clipboard manager
    // shows next to the entry, and an app that can wear a calculator's
    // face must not write its own name there.
    private fun copySensitive(text: String) {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = ClipData.newPlainText("", text)
        val mark = UUID.randomUUID().toString()
        clip.description.extras = PersistableBundle().apply {
            putString(COPY_MARK, mark)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
            }
        }
        clipboard.setPrimaryClip(clip)
        sensitiveMark = mark
        sensitiveStamp = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            clipboard.primaryClipDescription?.timestamp ?: 0L
        } else {
            0L
        }
        sensitiveCopiedAt = SystemClock.elapsedRealtime()
        noteSensitive()
        main.removeCallbacks(clearSensitive)
        main.postDelayed(clearSensitive, SENSITIVE_CLEAR_MS)
    }

    // The copy waiting to be cleared, as the process knows it, written
    // down beside the app's data: a process that dies within the minute
    // takes its timer with it, and the copy would otherwise stay on the
    // clipboard for good. Only the mark and two clock readings, never
    // the text. Written at once, not in the background: the process may
    // be about to go. The one write that waits for the disk.
    private fun noteSensitive() {
        clipboardNote().edit()
            .putString(NOTE_MARK, sensitiveMark)
            .putLong(NOTE_STAMP, sensitiveStamp)
            .putLong(NOTE_COPIED_AT, sensitiveCopiedAt)
            .putInt(NOTE_BOOT, bootCount())
            // Synchronous on purpose: a few bytes that must outlive the process.
            .commit()
    }

    // How many times the phone has started, as Android counts it; -1 when
    // it will not say. Tells a note from this run of the phone from one
    // the clipboard did not survive.
    private fun bootCount(): Int = try {
        Settings.Global.getInt(contentResolver, Settings.Global.BOOT_COUNT)
    } catch (_: Exception) {
        -1
    }

    // A note left behind clears nothing: written in the background, the
    // copy it named being gone already.
    private fun forgetSensitive() {
        sensitiveMark = null
        clipboardNote().edit().clear().apply()
    }

    // The first activity of a process reads back a copy an earlier one
    // left: its minute is counted from when it was made, and once over,
    // the next focus clears it if it is still on the clipboard. A copy
    // from before the phone restarted is gone with the clipboard, and its
    // note with it: the start count says so, and the clock it was timed
    // by, which starts again from zero, where the count is not to be had.
    //
    // Read off the main thread, the first screen being drawn meanwhile,
    // and taken up on it, where the copy's state lives.
    private fun recallSensitive() {
        if (recalled) return
        recalled = true
        val app = applicationContext
        Thread {
            val note = app.getSharedPreferences(CLIPBOARD_NOTE, Context.MODE_PRIVATE)
            val mark = note.getString(NOTE_MARK, null)
            val stamp = note.getLong(NOTE_STAMP, 0L)
            val copiedAt = note.getLong(NOTE_COPIED_AT, 0L)
            val boot = note.getInt(NOTE_BOOT, -1)
            val now = bootCount()
            val sameBoot = if (boot >= 0 && now >= 0) {
                boot == now
            } else {
                copiedAt > 0L && copiedAt <= SystemClock.elapsedRealtime()
            }
            main.post { takeUpRecalled(mark, stamp, copiedAt, sameBoot) }
        }.start()
    }

    private fun takeUpRecalled(mark: String?, stamp: Long, copiedAt: Long, sameBoot: Boolean) {
        // Nothing left, or a copy made since in this process: that one
        // is the one to clear.
        if (mark == null || sensitiveMark != null) return
        if (!sameBoot || copiedAt <= 0L) {
            forgetSensitive()
            return
        }
        sensitiveMark = mark
        sensitiveStamp = stamp
        sensitiveCopiedAt = copiedAt
        // Its minute may be over already: cleared now if the app has the
        // focus, and timed for later if not.
        clearSensitiveIfOurs()
    }

    private fun clipboardNote() = getSharedPreferences(CLIPBOARD_NOTE, Context.MODE_PRIVATE)

    // A minute after a secret was copied, it leaves the clipboard: long
    // enough to paste it, and it does not wait there for whatever reads
    // the clipboard next. Only if it is still there: something the user
    // copied since, from any app, is theirs and stays.
    //
    // Android lets only the app in front read the clipboard. A minute
    // that runs out while Gerfaut is behind another app is caught up the
    // moment Gerfaut has the focus again.
    //
    // Only the clip's description is read, never its content. From
    // Android 12, reading the content of a clip another app copied puts
    // up a toast with the reader's name, "Gerfaut pasted from your
    // clipboard", over whatever is on screen: over the calculator, when
    // the app is disguised. The description carries the mark this app
    // put on its own copy, and the time the system stamped it with.
    private fun clearSensitiveIfOurs() {
        val mark = sensitiveMark ?: return
        val waited = SystemClock.elapsedRealtime() - sensitiveCopiedAt
        if (waited < SENSITIVE_CLEAR_MS) {
            // Not yet: due later in this activity, which may not be the
            // one that copied it.
            main.removeCallbacks(clearSensitive)
            main.postDelayed(clearSensitive, SENSITIVE_CLEAR_MS - waited)
            return
        }
        if (!hasWindowFocus()) return
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val description = try {
            clipboard.primaryClipDescription
        } catch (_: Exception) {
            // Unreadable: nothing is cleared on a guess.
            return
        }
        forgetSensitive()
        val marked = description?.extras?.getString(COPY_MARK) == mark
        val stamped = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            sensitiveStamp != 0L && description?.timestamp == sensitiveStamp
        if (!marked && !stamped) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            clipboard.clearPrimaryClip()
        } else {
            clipboard.setPrimaryClip(ClipData.newPlainText("", ""))
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) clearSensitiveIfOurs()
    }

    override fun onDestroy() {
        unregisterReceiver(screenOff)
        screenChannel = null
        main.removeCallbacks(clearSensitive)
        // A prompt still waiting is answered: the call behind it must
        // not wait for an activity that is gone.
        biometrics.onDestroy()
        super.onDestroy()
    }

    // Opens the system's save dialog on a new document and writes the
    // bytes to whatever place it names. Answers true once written,
    // false when the dialog was dismissed, and an error when the dialog
    // could not open at all.
    private fun createDocument(
        filename: String,
        mimeType: String,
        bytes: ByteArray,
        result: MethodChannel.Result,
    ) {
        if (pendingSave != null) {
            result.error("busy", "a save is already under way", null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType
            putExtra(Intent.EXTRA_TITLE, filename)
        }
        pendingSave = PendingSave(bytes, result)
        try {
            saveDialog.launch(intent)
        } catch (error: Exception) {
            // Whatever kept the dialog from opening, no result is coming
            // back for this save. The slot is freed before the caller is
            // told, or every later save would be refused as busy for as
            // long as this activity lives.
            pendingSave = null
            if (error is ActivityNotFoundException) {
                result.error("unavailable", "no app on this device can save a file", null)
            } else {
                result.error(
                    "failed",
                    error.message ?: "the save dialog could not be opened",
                    null,
                )
            }
        }
    }

    // Writes the file off the main thread, then opens the share sheet on
    // it. Answers once the sheet is up, and nothing about what was picked
    // there: the sheet is all the feedback there is. An error when it
    // could not open, or when this activity went away during the writing,
    // in which case nothing is opened over whatever came next.
    private fun shareFile(
        bytes: ByteArray,
        filename: String,
        mimeType: String,
        result: MethodChannel.Result,
    ) {
        val reply = Reply(result)
        Thread {
            val sheet = try {
                Result.success(SharedFiles.prepare(this, bytes, filename, mimeType))
            } catch (error: Exception) {
                Result.failure(error)
            }
            runOnUiThread {
                if (isDestroyed) {
                    reply.error("gone", "the screen that asked has closed")
                    return@runOnUiThread
                }
                val failure = sheet.fold(
                    {
                        try {
                            startActivity(it)
                            null
                        } catch (error: Exception) {
                            error
                        }
                    },
                    { it },
                )
                when (failure) {
                    null -> reply.success(null)
                    is ActivityNotFoundException ->
                        reply.error("unavailable", "no app on this device can take a file")
                    else -> reply.error(
                        "failed",
                        failure.message ?: "the share sheet could not be opened",
                    )
                }
            }
        }.start()
    }

    // Opens the system's open-document dialog and answers with the file
    // it names: its name, its size, and its bytes when there are no more
    // than maxBytes of them. A larger file comes back without its bytes,
    // having been read no further than the limit: the file picker plugin
    // reads every byte into memory before its caller sees the size, and
    // a video picked by mistake is enough to end the app. Answers null
    // when the dialog was dismissed.
    private fun openDocument(
        mimeTypes: List<String>,
        maxBytes: Int,
        result: MethodChannel.Result,
    ) {
        if (pendingOpen != null) {
            result.error("busy", "a file is already being picked", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            when (mimeTypes.size) {
                0 -> type = "*/*"
                1 -> type = mimeTypes.first()
                else -> {
                    type = "*/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
                }
            }
        }
        pendingOpen = PendingOpen(maxBytes, result)
        try {
            openDialog.launch(intent)
        } catch (error: Exception) {
            pendingOpen = null
            if (error is ActivityNotFoundException) {
                result.error("unavailable", "no app on this device can open a file", null)
            } else {
                result.error("failed", error.message ?: "the file dialog could not be opened", null)
            }
        }
    }

    // What openDocument answers for one file. The size the provider
    // states is trusted only to refuse early: the bytes are counted as
    // they come, and the reading stops one past the limit.
    private fun readBounded(uri: Uri, maxBytes: Int): Map<String, Any?> {
        var name: String? = null
        var stated: Long? = null
        contentResolver.query(uri, null, null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (nameIndex >= 0 && !cursor.isNull(nameIndex)) name = cursor.getString(nameIndex)
                val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
                if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) stated = cursor.getLong(sizeIndex)
            }
        }
        val statedSize = stated
        if (statedSize != null && statedSize > maxBytes) {
            return mapOf("name" to name, "size" to statedSize, "bytes" to null)
        }
        val stream = contentResolver.openInputStream(uri)
            ?: throw IOException("the file could not be opened")
        val out = ByteArrayOutputStream()
        stream.use { input ->
            val buffer = ByteArray(64 * 1024)
            while (out.size() <= maxBytes) {
                val read = input.read(buffer)
                if (read < 0) break
                out.write(buffer, 0, read)
            }
        }
        if (out.size() > maxBytes) {
            return mapOf("name" to name, "size" to out.size().toLong(), "bytes" to null)
        }
        val bytes = out.toByteArray()
        return mapOf("name" to name, "size" to bytes.size.toLong(), "bytes" to bytes)
    }

    // Removes a document the picker created for a save that did not
    // happen. Best effort: a provider that will not delete leaves an
    // empty file behind, and the error already reported says the save
    // failed.
    private fun discardDocument(uri: Uri) {
        try {
            DocumentsContract.deleteDocument(contentResolver, uri)
        } catch (_: Exception) {
            // Nothing more can be done about it from here.
        }
    }

    // --- the disguise ---------------------------------------------------
    //
    // Disguised, Gerfaut is a calculator in the launcher and in the task
    // switcher. On Android 10 and later an app that disables its only
    // launcher entry does not disappear from the launcher: the system
    // shows a synthesized entry in its place, named after the app and
    // opening its settings page. Hiding the icon would therefore still
    // say "Gerfaut". So the disguise is a swap between two aliases of
    // this activity, one wearing the app's own name and icon, the other
    // a calculator's, exactly one enabled at a time. The package manager
    // remembers which, across restarts and updates, which makes it the
    // one source of truth: nothing in the vault says whether the app is
    // disguised, so a backup restored elsewhere cannot claim it is.

    private val launcherAlias: ComponentName
        get() = ComponentName(this, "$packageName.Launcher")

    private val calculatorAlias: ComponentName
        get() = ComponentName(this, "$packageName.Calculator")

    // The background isolate has no activity to ask, so the answer is
    // also kept as a marker file beside the app's data, written whenever
    // the aliases flip and brought back in line each time it is read.
    private val disguiseMarker: File
        get() = File(filesDir, DISGUISE_MARKER)

    // The channel-facing read: it also brings the marker in line, so
    // the background isolate reads the same answer. Kept off the hot
    // path — the task-description override reads without writing.
    private fun isDisguised(): Boolean {
        val disguised = readDisguised()
        writeMarker(disguised)
        return disguised
    }

    private fun readDisguised(): Boolean = faceInForce() == Face.CALCULATOR

    private fun faceInForce(): Face = DisguiseFace.inForce(
        isEnabled(launcherAlias),
        isEnabled(calculatorAlias),
        swapTo,
        launchedThrough(),
        marked(),
    )

    // The face the marker names, read without bringing it in line.
    private fun marked(): Face = if (disguiseMarker.exists()) Face.CALCULATOR else Face.WALLET

    private fun alias(face: Face): ComponentName =
        if (face == Face.CALCULATOR) calculatorAlias else launcherAlias

    // The entry this task was started through: each entry starts a task
    // of its own (the activity has no task affinity), so the intent that
    // created this activity names it.
    private fun launchedThrough(): Face? = when (intent?.component) {
        launcherAlias -> Face.WALLET
        calculatorAlias -> Face.CALCULATOR
        else -> null
    }

    // Never set, an entry is what the manifest says.
    private fun isEnabled(alias: ComponentName): Boolean =
        when (packageManager.getComponentEnabledSetting(alias)) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> try {
                packageManager.getActivityInfo(alias, PackageManager.MATCH_DISABLED_COMPONENTS).enabled
            } catch (_: PackageManager.NameNotFoundException) {
                false
            }
            else -> false
        }

    private fun disable(face: Face) {
        packageManager.setComponentEnabledSetting(
            alias(face),
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP,
        )
    }

    // A swap cut short leaves both entries enabled, two icons on the
    // home screen, and nothing would bring them back to one: the process
    // ended between setDisguised() and reopen(), or both of reopen()'s
    // attempts failed. Each start mends it, past a swap under way in
    // this process, whose own second half is still to come.
    private fun mendFaces() {
        val wallet = isEnabled(launcherAlias)
        val calculator = isEnabled(calculatorAlias)
        val drop = DisguiseFace.toDisable(wallet, calculator, swapTo, launchedThrough(), marked()) ?: return
        try {
            disable(drop)
        } catch (_: RuntimeException) {
            // Both entries stay until the next start; the app still
            // wears one face, the one read below.
        }
        wear(drop.other)
    }

    // What the face decides beyond the launcher entry, for a face the
    // Dart side did not set up: the marker the background reads, the
    // widgets, and nothing headed "Gerfaut" left in sight of a
    // calculator. A swap cut short may have stopped before any of it.
    private fun wear(face: Face) {
        val disguised = face == Face.CALCULATOR
        writeMarker(disguised)
        try {
            setWidgetsEnabled(!disguised)
        } catch (_: RuntimeException) {
            // The widgets follow at the next swap.
        }
        if (disguised) {
            LiveService.stop(this)
            NotificationManagerCompat.from(this).cancelAll()
        }
    }

    // The first half of a swap: the new entry is enabled, the old one
    // stays until reopen() below, so the launcher never sees a moment
    // with neither. DONT_KILL_APP, or the swap would end the process.
    private fun setDisguised(disguised: Boolean) {
        val face = if (disguised) Face.CALCULATOR else Face.WALLET
        packageManager.setComponentEnabledSetting(
            alias(face),
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
        swapTo = face
        writeMarker(disguised)
        // A permanent notification headed "Gerfaut" is the opposite of a
        // disguise. The Dart side turns Live off before it asks for the
        // calculator; this says the same thing a second time, on purpose.
        if (disguised) LiveService.stop(this)
        applyTaskDescription(disguised)
        applyRecentsScreenshot(disguised)
    }

    // The second half, asked last. Disabling an entry makes the system
    // remove every task started through it, DONT_KILL_APP or not: the
    // recent tasks drop a task whose base intent names a disabled
    // component. This task was started through the old entry, so the
    // app would close to the home screen. A task keeps the entry it was
    // started through, even when cleared and started again. So this
    // task goes from the recent apps first, then the old entry goes, and
    // the app starts again in a task of its own, through the entry left.
    // This task goes first: while this activity is on top, the
    // single-top launch would hand it the intent instead. The old entry
    // goes before the new start, so that a failure can still be undone:
    // the new entry goes instead, and the app comes back in its old
    // face. The new activity starts a fresh Flutter engine, which opens
    // locked: on the calculator when disguised, on the lock screen
    // otherwise.
    private fun reopen(disguised: Boolean) {
        val asked = if (disguised) Face.CALCULATOR else Face.WALLET
        finishAndRemoveTask()
        val face = try {
            disable(asked.other)
            asked
        } catch (_: RuntimeException) {
            try {
                disable(asked)
                asked.other
            } catch (_: RuntimeException) {
                // Both entries stay; the new start mends them, keeping
                // the entry it comes through.
                asked
            }
        }
        swapTo = null
        if (face != asked) wear(face)
        startActivity(
            Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .setComponent(alias(face))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK),
        )
        // No transition: the app only changes faces.
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }

    // Disguised, the task switcher keeps no picture of the app at all
    // from Android 13: the one it takes as the app leaves could catch a
    // wallet on its way to the calculator, and an older one would stay
    // until replaced. The card shows the calculator's icon over a plain
    // ground instead. Earlier versions have no such switch: the
    // activation sheet says to clear the recent apps.
    private fun applyRecentsScreenshot(disguised: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(!disguised)
        }
    }

    private fun writeMarker(disguised: Boolean) {
        try {
            if (disguised) {
                disguiseMarker.createNewFile()
            } else {
                disguiseMarker.delete()
            }
        } catch (_: IOException) {
            // A marker that cannot be written costs one notification in
            // the background at worst; the activity still knows.
        }
    }

    // Every widget provider of the app, found by the meta-data that
    // makes a receiver one and never by name, so a widget added later is
    // covered without touching this file. Disabled, its widgets leave
    // the home screen; enabled again means back to what the manifest
    // says, which is the only state a widget can be added from.
    private fun setWidgetsEnabled(enabled: Boolean) {
        val flags = PackageManager.GET_RECEIVERS or
            PackageManager.GET_META_DATA or
            PackageManager.MATCH_DISABLED_COMPONENTS
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.PackageInfoFlags.of(flags.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, flags)
        }
        val state = if (enabled) {
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        } else {
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        }
        for (receiver in info.receivers ?: return) {
            val provides = receiver.metaData
                ?.containsKey(AppWidgetManager.META_DATA_APPWIDGET_PROVIDER)
            if (provides != true) continue
            packageManager.setComponentEnabledSetting(
                ComponentName(packageName, receiver.name),
                state,
                PackageManager.DONT_KILL_APP,
            )
        }
    }

    // The primary colour Flutter last asked the task switcher to use.
    private var taskColor: Int = 0

    // Flutter sets the task description itself, from the app's title,
    // every time it builds its Title widget, and clears the icon while
    // at it. Whatever it asks for, the task wears the face in force:
    // only the colour it chose is kept.
    override fun setTaskDescription(taskDescription: ActivityManager.TaskDescription?) {
        taskColor = taskDescription?.primaryColor ?: taskColor
        super.setTaskDescription(describeTask(readDisguised()))
    }

    private fun applyTaskDescription(disguised: Boolean) {
        super.setTaskDescription(describeTask(disguised))
    }

    // What the task switcher calls this task, and the icon it gives it.
    // Both are read from the alias in force, so the manifest stays the
    // one place that names either face.
    private fun describeTask(disguised: Boolean): ActivityManager.TaskDescription? {
        val alias = if (disguised) calculatorAlias else launcherAlias
        val info: ActivityInfo = try {
            packageManager.getActivityInfo(alias, PackageManager.MATCH_DISABLED_COMPONENTS)
        } catch (_: PackageManager.NameNotFoundException) {
            return null
        }
        val label = info.loadLabel(packageManager).toString()
        // The colour Flutter gives is the wallet's accent, and a card
        // named "Calculator" must not wear it: disguised, the switcher
        // gets the calculator's own background instead. The
        // three-argument forms reject a colour that is not opaque, and
        // Flutter often has none to give: the colour is kept only when
        // it is one the switcher would accept.
        val color = if (disguised) calculatorBackground() else taskColor
        val opaque = android.graphics.Color.alpha(color) == 0xFF
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            @Suppress("DEPRECATION")
            if (opaque) {
                ActivityManager.TaskDescription(label, info.iconResource, color)
            } else {
                ActivityManager.TaskDescription(label, info.iconResource)
            }
        } else {
            val icon = info.loadIcon(packageManager)
            val size = resources.getDimensionPixelSize(android.R.dimen.app_icon_size)
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            icon.setBounds(0, 0, size, size)
            icon.draw(Canvas(bitmap))
            @Suppress("DEPRECATION")
            if (opaque) {
                ActivityManager.TaskDescription(label, bitmap, color)
            } else {
                ActivityManager.TaskDescription(label, bitmap)
            }
        }
    }

    // The background of the calculator screen in the theme in force:
    // the grey any stock calculator has. Mirrors the palette in
    // lib/screens/calculator.dart, which is the one place it is chosen.
    private fun calculatorBackground(): Int {
        val night = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        return if (night == Configuration.UI_MODE_NIGHT_YES) CALCULATOR_DARK else CALCULATOR_LIGHT
    }

    private class PendingSave(val bytes: ByteArray, val result: MethodChannel.Result)

    private class PendingOpen(val maxBytes: Int, val result: MethodChannel.Result)

    // A channel call answered once, whatever asks to answer it after:
    // a second answer would end the app.
    private class Reply(private val result: MethodChannel.Result) {
        private var answered = false

        fun success(value: Any?) {
            if (answered) return
            answered = true
            result.success(value)
        }

        fun error(code: String, message: String) {
            if (answered) return
            answered = true
            result.error(code, message, null)
        }
    }

    private companion object {
        const val WINDOW_CHANNEL = "gerfaut/window"
        const val FILES_CHANNEL = "gerfaut/files"
        const val DISGUISE_CHANNEL = "gerfaut/disguise"
        const val LIVE_CHANNEL = "gerfaut/live"
        const val BIOMETRICS_CHANNEL = "gerfaut/biometrics"
        const val SCREEN_CHANNEL = "gerfaut/screen"
        const val DISGUISE_MARKER = "disguised"
        const val LOG_TAG = "Gerfaut"

        // The last bucket Android put the app in while away (BackgroundHold).
        const val HOLD_PREFS = "gerfaut_background_hold"
        const val HOLD_AWAY = "away_bucket"

        // The face a swap under way is heading for, between setDisguised()
        // and reopen(). Kept by the process, not the activity: one rebuilt
        // between the two halves must not take the swap for one cut short.
        private var swapTo: Face? = null

        // As on the desktop app: a minute on the clipboard, then gone.
        const val SENSITIVE_CLEAR_MS = 60_000L

        // The mark of the secret last copied, while it may still be on
        // the clipboard, and when it went there: it is taken off a minute
        // later. The mark, never the text: the secret is not kept here,
        // and the clip is recognised by its description alone (see
        // clearSensitiveIfOurs). Kept by the process, not the activity:
        // an activity that Back finishes or a rotation rebuilds within
        // the minute must not forget a copy it still has to clear, and
        // the next one to gain the focus clears it.
        private var sensitiveMark: String? = null
        private var sensitiveStamp = 0L
        private var sensitiveCopiedAt = 0L

        // Whether this process read back what an earlier one wrote down
        // (see recallSensitive): once, by its first activity.
        private var recalled = false

        // Where the copy waiting to be cleared is written down, and its
        // four entries. Plain names: nothing here says what was copied.
        const val CLIPBOARD_NOTE = "clipboard"
        const val NOTE_MARK = "mark"
        const val NOTE_STAMP = "stamp"
        const val NOTE_COPIED_AT = "copied_at"
        const val NOTE_BOOT = "boot"

        // The key of the mark on a sensitive copy. Plain on purpose: a
        // clipboard manager that lists extras must find no app's name.
        const val COPY_MARK = "mark"
        const val CALCULATOR_LIGHT = 0xFFF5F5F5.toInt()
        const val CALCULATOR_DARK = 0xFF121212.toInt()
    }
}
