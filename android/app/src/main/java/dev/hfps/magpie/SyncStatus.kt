package dev.hfps.magpie

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

sealed class ConnectionStatus {
    data object Idle : ConnectionStatus()
    data object Connecting : ConnectionStatus()
    data class Connected(val deviceName: String) : ConnectionStatus()
    data object Disconnected : ConnectionStatus()
    data class Rejected(val reason: String) : ConnectionStatus()
}

/**
 * In-process source of truth for the connection state. `ClipboardSyncService`
 * is the only writer; the Compose UI reads it via `collectAsState()`. No
 * binding or broadcast plumbing needed since the service and activity run
 * in the same process.
 */
object SyncStatus {
    private val _state = MutableStateFlow<ConnectionStatus>(ConnectionStatus.Idle)
    val state: StateFlow<ConnectionStatus> = _state.asStateFlow()

    fun update(status: ConnectionStatus) {
        _state.value = status
    }
}
