package dev.hfps.magpie

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions

class MainActivity : ComponentActivity() {

    private lateinit var prefs: Prefs

    private val notificationPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Without this, Android 15+ (edge-to-edge enforced) draws our
        // light-background content behind a transparent status bar with
        // light (also-white) icons — invisible. Force dark icons on a
        // white bar instead.
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.light(
                android.graphics.Color.WHITE,
                android.graphics.Color.WHITE,
            ),
        )

        prefs = Prefs(this)
        requestNotificationPermissionIfNeeded()

        val sharedFileUri = extractSharedFileUri(intent)

        setContent {
            MaterialTheme {
                PairingScreen(
                    prefs = prefs,
                    initialSharedFileUri = sharedFileUri,
                    onConnect = { startSyncService() },
                    onStop = { stopSyncService() },
                )
            }
        }
    }

    private fun extractSharedFileUri(intent: Intent?): Uri? {
        if (intent?.action != Intent.ACTION_SEND) return null
        return if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted =
                ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
                    PackageManager.PERMISSION_GRANTED
            if (!granted) {
                notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
    }

    private fun startSyncService() {
        SyncStatus.update(ConnectionStatus.Connecting)  // instant feedback; the service confirms right after
        ContextCompat.startForegroundService(this, Intent(this, ClipboardSyncService::class.java))
    }

    private fun stopSyncService() {
        stopService(Intent(this, ClipboardSyncService::class.java))
    }
}

@Composable
private fun StatusRow(status: ConnectionStatus) {
    val (color, text) = when (status) {
        is ConnectionStatus.Idle -> Color.Gray to "Not connected"
        is ConnectionStatus.Connecting -> Color.Gray to "Connecting…"
        is ConnectionStatus.Connected -> Color(0xFF2E7D32) to "Connected to ${status.deviceName}"
        is ConnectionStatus.Disconnected -> Color(0xFFC62828) to "Disconnected — retrying…"
        is ConnectionStatus.Rejected -> Color(0xFFC62828) to "Pairing rejected — ${status.reason}"
    }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(modifier = Modifier.size(10.dp).background(color, CircleShape))
        Text(text, color = color)
    }
}

private fun queryDisplayName(context: android.content.Context, uri: Uri): String {
    context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
        val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
        if (index >= 0 && cursor.moveToFirst()) return cursor.getString(index)
    }
    return uri.lastPathSegment ?: "file"
}

/** Parses a magpie pairing QR (`magpie://<host>:<port>/<code>`). Null if
 * the scanned content isn't one of ours. */
private fun parsePairingUri(content: String): Triple<String, Int, String>? {
    val uri = Uri.parse(content)
    if (uri.scheme != "magpie") return null
    val host = uri.host ?: return null
    val port = if (uri.port != -1) uri.port else 7420
    val code = uri.path?.removePrefix("/")?.takeIf { it.isNotBlank() } ?: return null
    return Triple(host, port, code)
}

@Composable
private fun PairingScreen(
    prefs: Prefs,
    initialSharedFileUri: Uri?,
    onConnect: () -> Unit,
    onStop: () -> Unit,
) {
    var host by remember { mutableStateOf(prefs.host) }
    var port by remember { mutableStateOf(prefs.port.toString()) }
    var token by remember { mutableStateOf(prefs.token) }
    var sharedFileUri by remember { mutableStateOf(initialSharedFileUri) }
    val status by SyncStatus.state.collectAsState()
    val context = LocalContext.current

    val qrScanLauncher = rememberLauncherForActivityResult(ScanContract()) { result ->
        result.contents?.let { content ->
            parsePairingUri(content)?.let { (scannedHost, scannedPort, scannedCode) ->
                host = scannedHost
                port = scannedPort.toString()
                token = scannedCode
            }
        }
    }

    val filePickerLauncher = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        uri?.let { sharedFileUri = it }
    }

    Column(
        modifier = Modifier.fillMaxSize().systemBarsPadding().padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("magpie", style = MaterialTheme.typography.headlineMedium)
        Text("Pair with the Mac running \"magpie pair\" — scan its QR code, or enter IP/port/code manually.")

        StatusRow(status)

        OutlinedButton(
            onClick = {
                val options = ScanOptions()
                    .setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                    .setPrompt("Scan the QR code from magpie on your Mac")
                    .setBeepEnabled(false)
                    .setOrientationLocked(true)
                qrScanLauncher.launch(options)
            },
            modifier = Modifier.fillMaxWidth(),
        ) {
            Text("Scan QR code")
        }

        OutlinedTextField(
            value = host,
            onValueChange = { host = it },
            label = { Text("Mac IP address") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = port,
            onValueChange = { port = it.filter(Char::isDigit) },
            label = { Text("Port") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
            value = token,
            onValueChange = { token = it.uppercase() },
            label = { Text("Pairing code") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
        )

        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Button(onClick = {
                prefs.host = host.trim()
                prefs.port = port.toIntOrNull() ?: 7420
                prefs.token = token.trim()
                onConnect()
            }) {
                Text("Connect")
            }
            OutlinedButton(onClick = onStop) {
                Text("Stop")
            }
        }

        if (status is ConnectionStatus.Connected) {
            HorizontalDivider()

            OutlinedButton(
                onClick = { ClipboardSyncService.syncClipboardNow(context) },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text("Sync clipboard now")
            }

            OutlinedButton(
                onClick = { filePickerLauncher.launch("*/*") },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text("Send file…")
            }

            sharedFileUri?.let { uri ->
                Text("Ready to send: ${queryDisplayName(context, uri)}", style = MaterialTheme.typography.bodyMedium)
                Button(
                    onClick = {
                        ClipboardSyncService.sendFileNow(context, uri)
                        sharedFileUri = null
                    },
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text("Send to Mac")
                }
            }
        } else if (sharedFileUri != null) {
            Text(
                "Connect first, then send \"${queryDisplayName(context, sharedFileUri!!)}\" to the Mac.",
                style = MaterialTheme.typography.bodyMedium,
            )
        }
    }
}
