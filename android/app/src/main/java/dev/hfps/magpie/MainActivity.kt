package dev.hfps.magpie

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver

class MainActivity : ComponentActivity() {

    private lateinit var prefs: Prefs

    private val notificationPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = Prefs(this)
        requestNotificationPermissionIfNeeded()

        setContent {
            MaterialTheme {
                PairingScreen(
                    prefs = prefs,
                    onConnect = { startSyncService() },
                    onStop = { stopSyncService() },
                )
            }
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

/** Re-checks whether ClipboardAccessibilityService is enabled whenever the
 * activity resumes — the only reliable moment to catch a change made in
 * System Settings, since Compose has no push signal for that. */
@Composable
private fun rememberAccessibilityEnabled(): Boolean {
    val context = LocalContext.current
    var enabled by remember { mutableStateOf(isAccessibilityServiceEnabled(context)) }
    val lifecycleOwner = LocalLifecycleOwner.current
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                enabled = isAccessibilityServiceEnabled(context)
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }
    return enabled
}

@Composable
private fun PairingScreen(prefs: Prefs, onConnect: () -> Unit, onStop: () -> Unit) {
    var host by remember { mutableStateOf(prefs.host) }
    var port by remember { mutableStateOf(prefs.port.toString()) }
    var token by remember { mutableStateOf(prefs.token) }
    val status by SyncStatus.state.collectAsState()
    val context = LocalContext.current
    val accessibilityEnabled = rememberAccessibilityEnabled()

    Column(
        modifier = Modifier.fillMaxSize().padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("magpie", style = MaterialTheme.typography.headlineMedium)
        Text("Pair with the Mac running \"magpie pair\" — enter its IP, port, and pairing code.")

        StatusRow(status)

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
            OutlinedButton(
                onClick = { ClipboardSyncService.syncClipboardNow(context) },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text("Sync clipboard now")
            }
        }

        HorizontalDivider()

        Text("Background sync", style = MaterialTheme.typography.titleMedium)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            val (color, label) =
                if (accessibilityEnabled) {
                    Color(0xFF2E7D32) to "On — clipboard syncs even while the app isn't open"
                } else {
                    Color.Gray to "Off — copy syncs only while this app is open, or via the notification/sync button"
                }
            Box(modifier = Modifier.size(10.dp).background(color, CircleShape))
            Text(label, color = color)
        }
        if (!accessibilityEnabled) {
            Text(
                "Enabling this grants an Accessibility permission — Android will show a warning that it's a " +
                    "sensitive permission. magpie only uses it to bypass the background clipboard-read " +
                    "restriction; it doesn't read your screen or track anything.",
                style = MaterialTheme.typography.bodySmall,
            )
            OutlinedButton(onClick = {
                context.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            }) {
                Text("Enable in Settings")
            }
        }
    }
}
