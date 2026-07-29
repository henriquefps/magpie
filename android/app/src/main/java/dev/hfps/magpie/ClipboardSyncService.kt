package dev.hfps.magpie

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.MediaStore
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import okio.ByteString.Companion.toByteString
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Foreground service owning the WebSocket connection to the Mac host and
 * the clipboard bridge in both directions. Runs with a persistent
 * low-priority notification so Android is less likely to kill it and so
 * the ClipboardManager listener has the best realistic chance of firing
 * while the app isn't in the foreground — see the top-level README for
 * why this is "best effort, not guaranteed" on stock Android 10+.
 */
class ClipboardSyncService : Service() {

    private lateinit var prefs: Prefs
    private lateinit var clipboardManager: ClipboardManager
    private var client: OkHttpClient? = null
    private var webSocket: WebSocket? = null
    private var pendingFrame: ControlFrame? = null
    private var connected = false
    private var suppressNextClipChange = false
    private var stopped = false
    private val reconnectHandler = Handler(Looper.getMainLooper())

    private val clipListener = ClipboardManager.OnPrimaryClipChangedListener { onLocalClipChanged() }

    override fun onCreate() {
        super.onCreate()
        instance = this
        prefs = Prefs(this)
        clipboardManager = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager

        createNotificationChannel()
        startForeground(NOTIFICATION_ID, buildNotification("connecting…"))
        clipboardManager.addPrimaryClipChangedListener(clipListener)
        SyncStatus.update(ConnectionStatus.Connecting)
        connect()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onDestroy() {
        stopped = true
        if (instance === this) instance = null
        reconnectHandler.removeCallbacksAndMessages(null)
        clipboardManager.removePrimaryClipChangedListener(clipListener)
        webSocket?.close(1000, "service stopping")
        client?.dispatcher?.executorService?.shutdown()
        SyncStatus.update(ConnectionStatus.Idle)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    // MARK: - Connection

    private fun connect() {
        if (stopped || !prefs.isConfigured) return
        SyncStatus.update(ConnectionStatus.Connecting)

        val okHttpClient = OkHttpClient.Builder()
            .pingInterval(20, TimeUnit.SECONDS)
            .build()
        client = okHttpClient

        val request = Request.Builder()
            .url("ws://${prefs.host}:${prefs.port}")
            .build()

        webSocket = okHttpClient.newWebSocket(
            request,
            object : WebSocketListener() {
                override fun onOpen(webSocket: WebSocket, response: Response) {
                    val frame = ControlFrame(
                        type = MessageType.PAIR_REQUEST,
                        token = prefs.token,
                        deviceName = prefs.deviceName,
                    )
                    webSocket.send(frame.toJson())
                }

                override fun onMessage(webSocket: WebSocket, text: String) {
                    handleControlFrame(text)
                }

                override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                    handleBinaryPayload(bytes)
                }

                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                    connected = false
                    updateNotification("disconnected — retrying")
                    SyncStatus.update(ConnectionStatus.Disconnected)
                    scheduleReconnect()
                }

                override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                    connected = false
                    updateNotification("disconnected — retrying")
                    SyncStatus.update(ConnectionStatus.Disconnected)
                    scheduleReconnect()
                }
            },
        )
    }

    private fun scheduleReconnect() {
        if (stopped) return
        reconnectHandler.postDelayed({ connect() }, RECONNECT_DELAY_MS)
    }

    // MARK: - Incoming (Mac -> phone)

    private fun handleControlFrame(json: String) {
        val frame = ControlFrame.fromJson(json) ?: return
        when (frame.type) {
            MessageType.PAIR_ACCEPTED -> {
                connected = true
                // The Mac returns a new permanent device token here, not
                // an echo of the one-time code we just used — the code is
                // single-use and won't work again even for a reconnect,
                // so this is what future pair-requests must send instead.
                frame.token?.let { prefs.token = it }
                val deviceName = frame.deviceName ?: "Mac"
                updateNotification("connected to $deviceName")
                SyncStatus.update(ConnectionStatus.Connected(deviceName))
            }
            MessageType.PAIR_REJECTED -> {
                connected = false
                val reason = frame.reason ?: "invalid token"
                updateNotification("pairing rejected — check the code in the app")
                SyncStatus.update(ConnectionStatus.Rejected(reason))
            }
            MessageType.CLIPBOARD_TEXT -> frame.text?.let { applyRemoteText(it) }
            MessageType.CLIPBOARD_IMAGE, MessageType.FILE -> pendingFrame = frame
        }
    }

    private fun handleBinaryPayload(bytes: ByteString) {
        val frame = pendingFrame ?: return
        pendingFrame = null
        when (frame.type) {
            MessageType.CLIPBOARD_IMAGE -> applyRemoteImage(bytes.toByteArray(), frame.mime ?: "image/png")
            MessageType.FILE -> saveToDownloads(bytes.toByteArray(), frame.name ?: "file", frame.mime)
        }
    }

    private fun applyRemoteText(text: String) {
        suppressNextClipChange = true
        clipboardManager.setPrimaryClip(ClipData.newPlainText("magpie", text))
    }

    private fun applyRemoteImage(data: ByteArray, mime: String) {
        // ClipData can't carry raw image bytes directly — write to a cache
        // file and put a content:// URI on the clipboard instead. The
        // FileProvider's grantUriPermissions="true" lets whatever app
        // performs the paste read it.
        val ext = if (mime == "image/jpeg") "jpg" else "png"
        val file = File(cacheDir, "magpie-clip.$ext")
        file.writeBytes(data)
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)

        suppressNextClipChange = true
        clipboardManager.setPrimaryClip(ClipData.newUri(contentResolver, "magpie image", uri))
    }

    private fun saveToDownloads(data: ByteArray, name: String, mime: String?) {
        val resolvedMime = mime ?: "application/octet-stream"
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.MIME_TYPE, resolvedMime)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val resolver = contentResolver
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return
        resolver.openOutputStream(uri)?.use { it.write(data) }
        values.clear()
        values.put(MediaStore.Downloads.IS_PENDING, 0)
        resolver.update(uri, values, null, null)
        showFileNotification(name, uri, resolvedMime)
    }

    // MARK: - Outgoing (phone -> Mac)

    private fun onLocalClipChanged() {
        if (suppressNextClipChange) {
            suppressNextClipChange = false
            return
        }
        if (!connected) return
        readAndSendClipboard(clipboardManager, contentResolver)
    }

    /**
     * Reads whatever's on the clipboard right now and sends it, if
     * connected. Shared by the background listener, the in-app manual
     * button, and the notification action — the only difference between
     * them is *when* they're allowed to successfully read the clipboard.
     */
    private fun readAndSendClipboard(clipboardManager: ClipboardManager, resolver: android.content.ContentResolver) {
        val clip = clipboardManager.primaryClip ?: return
        if (clip.itemCount == 0) return
        val item = clip.getItemAt(0)
        val description = clip.description

        when {
            description.hasMimeType(ClipDescription.MIMETYPE_TEXT_PLAIN) -> {
                item.text?.toString()?.let { sendText(it) }
            }
            description.hasMimeType("image/*") -> {
                val uri = item.uri ?: return
                val bytes = resolver.openInputStream(uri)?.use { it.readBytes() } ?: return
                val mime = resolver.getType(uri) ?: "image/png"
                sendImage(bytes, mime)
            }
        }
    }

    fun sendText(text: String) {
        val ws = webSocket?.takeIf { connected } ?: return
        ws.send(ControlFrame(type = MessageType.CLIPBOARD_TEXT, text = text).toJson())
    }

    fun sendImage(bytes: ByteArray, mime: String) {
        val ws = webSocket?.takeIf { connected } ?: return
        ws.send(ControlFrame(type = MessageType.CLIPBOARD_IMAGE, mime = mime, bytes = bytes.size).toJson())
        ws.send(bytes.toByteString())
    }

    fun sendFile(bytes: ByteArray, name: String, mime: String?) {
        val ws = webSocket?.takeIf { connected } ?: return
        ws.send(
            ControlFrame(type = MessageType.FILE, name = name, mime = mime, bytes = bytes.size).toJson()
        )
        ws.send(bytes.toByteString())
    }

    // MARK: - Notification

    private fun createNotificationChannel() {
        val channel = NotificationChannel(CHANNEL_ID, "magpie sync", NotificationManager.IMPORTANCE_LOW)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun buildNotification(status: String): Notification {
        // "Sync clipboard now" as a notification action was removed: even
        // routed through a focused trampoline Activity, it didn't restore
        // a working background read on-device. Use the in-app button
        // instead (a real foreground button tap, confirmed working).
        val openIntent = Intent(this, MainActivity::class.java).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val openPendingIntent = PendingIntent.getActivity(
            this, 1, openIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("magpie")
            .setContentText(status)
            .setSmallIcon(android.R.drawable.ic_menu_share)
            .setOngoing(true)
            .setContentIntent(openPendingIntent)
            .addAction(android.R.drawable.ic_menu_view, "Open magpie", openPendingIntent)
            .build()
    }

    private fun updateNotification(status: String) {
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification(status))
    }

    private fun showFileNotification(name: String, uri: android.net.Uri, mime: String) {
        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooserIntent = Intent.createChooser(viewIntent, "Open $name with")
        val pendingIntent = PendingIntent.getActivity(
            this, uri.hashCode(), chooserIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("magpie")
            .setContentText("received $name — tap to open")
            .setSmallIcon(android.R.drawable.ic_menu_share)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID + 1, notification)
    }

    companion object {
        private const val CHANNEL_ID = "magpie-sync"
        private const val NOTIFICATION_ID = 1
        private const val RECONNECT_DELAY_MS = 5000L

        /** Set while the service is alive — same-process access from the
         * Activity/notification action, no binding needed. */
        var instance: ClipboardSyncService? = null
            private set

        /**
         * Reads the clipboard right now and forwards it to the Mac if
         * connected. Only call this from a context where the app just had
         * a direct user interaction (a button tap in the app, or a
         * notification action tap) — that's what makes the read succeed
         * despite the background restriction the rest of this file works
         * around.
         */
        fun syncClipboardNow(context: Context) {
            val service = instance ?: return
            val clipboardManager = context.getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
            service.readAndSendClipboard(clipboardManager, context.contentResolver)
        }

        /**
         * Reads a file from a content:// URI (from the Share sheet or the
         * in-app file picker) and forwards it to the Mac if connected.
         */
        fun sendFileNow(context: Context, uri: android.net.Uri) {
            val service = instance ?: return
            val resolver = context.contentResolver
            val bytes = resolver.openInputStream(uri)?.use { it.readBytes() } ?: return
            val name = queryDisplayName(resolver, uri) ?: uri.lastPathSegment ?: "file"
            val mime = resolver.getType(uri)
            service.sendFile(bytes, name, mime)
        }

        private fun queryDisplayName(resolver: android.content.ContentResolver, uri: android.net.Uri): String? {
            val projection = arrayOf(android.provider.OpenableColumns.DISPLAY_NAME)
            resolver.query(uri, projection, null, null, null)?.use { cursor ->
                val index = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && cursor.moveToFirst()) return cursor.getString(index)
            }
            return null
        }
    }
}
