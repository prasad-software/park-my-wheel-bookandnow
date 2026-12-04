package com.park.mywheels

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.Result
import java.io.IOException
import java.io.OutputStream
import java.util.HashMap
import java.util.UUID
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val CHANNEL = "PLUTUS-API"
    private val RELAY_CHANNEL = "com.park.mywheels/bluetooth_relay"
    private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    // Command to open relay 1: A0 01 01 A2
    private val RELAY_OPEN_COMMAND = byteArrayOf(0xA0.toByte(), 0x01.toByte(), 0x01.toByte(), 0xA2.toByte())
    // Command to close relay 1: A0 01 00 A1
    private val RELAY_CLOSE_COMMAND = byteArrayOf(0xA0.toByte(), 0x01.toByte(), 0x00.toByte(), 0xA1.toByte())
    // Command to open relay 2: A0 02 01 A3 (supports 2-channel LCUS boards)
    private val RELAY_OPEN_COMMAND_CH2 = byteArrayOf(0xA0.toByte(), 0x02.toByte(), 0x01.toByte(), 0xA3.toByte())
    // Command to close relay 2: A0 02 00 A2
    private val RELAY_CLOSE_COMMAND_CH2 = byteArrayOf(0xA0.toByte(), 0x02.toByte(), 0x00.toByte(), 0xA2.toByte())

    // Persistent Relay Connection State (keeps Bluetooth controller connected and blue LED ON)
    @Volatile private var persistentSocket: BluetoothSocket? = null
    @Volatile private var persistentOutputStream: OutputStream? = null
    @Volatile private var persistentMacAddress: String? = null
    @Volatile private var isConnected = false
    @Volatile private var isConnecting = false
    @Volatile private var isRelayOperationInProgress = false
    @Volatile private var autoReconnectEnabled = true
    private val relayOperationLock = Any()
    private var relayChannel: MethodChannel? = null
    private var autoReconnectThread: Thread? = null
    private var isDisconnectReceiverRegistered = false

    private val bluetoothDisconnectReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == BluetoothDevice.ACTION_ACL_DISCONNECTED) {
                val device: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                }

                val currentMac = persistentMacAddress
                if (device != null && currentMac != null && device.address.equals(currentMac, ignoreCase = true)) {
                    Log.w("MainActivity", "Relay ACL disconnected broadcast received for ${device.address}")
                    synchronized(relayOperationLock) {
                        closePersistentSocketInternal(cleanReset = false)
                    }
                    notifyRelayStatus("DISCONNECTED", device.address, "Controller disconnected")
                    triggerAutoReconnect()
                }
            }
        }
    }

    private val PLUTUS_SMART_ACTION = "com.pinelabs.masterapp.SERVER"
    private val PLUTUS_SMART_PACKAGE = "com.pinelabs.masterapp"
    private var isServiceBound = false
    private var mService: IBinder? = null
    private var pendingResult: Result? = null

    private val serviceConnection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            Log.d("MainActivity", "Service connected: $name")
            mService = service
            isServiceBound = true
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            Log.d("MainActivity", "Service disconnected: $name")
            mService = null
            isServiceBound = false
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Pine Labs PLUTUS-API Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "bindToService" -> bindToService(result)
                "isPineLabsDevice" -> checkPineLabsDevice(result)
                "startTransaction" -> {
                    val transactionData = call.argument<String>("transactionData")
                    if (transactionData != null) {
                        startTransaction(transactionData, result)
                    } else {
                        result.error("INVALID_DATA", "Missing transaction data", null)
                    }
                }
                "startPrintJob" -> {
                    val printData = call.argument<String>("printData")
                    if (printData != null) {
                        startPrintJob(printData, result)
                    } else {
                        result.error("INVALID_DATA", "Missing print data", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Bluetooth Relay Barrier Channel
        relayChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, RELAY_CHANNEL)
        relayChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPairedDevices" -> getPairedDevices(result)
                "connectRelay" -> {
                    val macAddress = call.argument<String>("macAddress")
                    if (!macAddress.isNullOrBlank()) {
                        connectRelay(macAddress, result)
                    } else {
                        result.error("INVALID_DATA", "Missing macAddress", null)
                    }
                }
                "disconnectRelay" -> {
                    disconnectRelay(result)
                }
                "getRelayStatus" -> {
                    val status = hashMapOf(
                        "isConnected" to (isConnected && persistentSocket?.isConnected == true),
                        "isConnecting" to isConnecting,
                        "macAddress" to (persistentMacAddress ?: "")
                    )
                    result.success(status)
                }
                "openRelay" -> {
                    val macAddress = call.argument<String>("macAddress")
                    val pulseDelayMs = (call.argument<Number>("pulseDelayMs")?.toLong()) ?: 2000L
                    if (!macAddress.isNullOrBlank()) {
                        openRelay(macAddress, pulseDelayMs, result)
                    } else {
                        result.error("INVALID_DATA", "Missing macAddress", null)
                    }
                }
                "closeRelay" -> {
                    val macAddress = call.argument<String>("macAddress")
                    if (!macAddress.isNullOrBlank()) {
                        closeRelay(macAddress, result)
                    } else {
                        result.error("INVALID_DATA", "Missing macAddress", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        if (!isDisconnectReceiverRegistered) {
            try {
                val disconnectFilter = IntentFilter(BluetoothDevice.ACTION_ACL_DISCONNECTED)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    registerReceiver(bluetoothDisconnectReceiver, disconnectFilter, Context.RECEIVER_EXPORTED)
                } else {
                    registerReceiver(bluetoothDisconnectReceiver, disconnectFilter)
                }
                isDisconnectReceiverRegistered = true
            } catch (e: Exception) {
                Log.w("MainActivity", "Failed to register Bluetooth disconnect receiver: ${e.message}")
            }
        }
    }

    private fun getPairedDevices(result: Result) {
        try {
            val bluetoothAdapter = BluetoothAdapter.getDefaultAdapter()
            if (bluetoothAdapter == null) {
                result.error("NO_BLUETOOTH", "Device does not support Bluetooth", null)
                return
            }
            if (!bluetoothAdapter.isEnabled) {
                result.error("BLUETOOTH_DISABLED", "Bluetooth is turned off", null)
                return
            }
            val bondedDevices: Set<BluetoothDevice>? = bluetoothAdapter.bondedDevices
            val deviceList = mutableListOf<Map<String, String>>()
            bondedDevices?.forEach { device ->
                val map = HashMap<String, String>()
                map["name"] = device.name ?: "Unknown Device"
                map["address"] = device.address
                deviceList.add(map)
            }
            result.success(deviceList)
        } catch (e: SecurityException) {
            Log.e("MainActivity", "Bluetooth security error: ${e.message}", e)
            result.error("PERMISSION_DENIED", "Bluetooth permission not granted: ${e.localizedMessage}", null)
        } catch (e: Exception) {
            Log.e("MainActivity", "Error getting paired devices: ${e.message}", e)
            result.error("ERROR", e.localizedMessage ?: "Failed to get paired devices", null)
        }
    }

    /**
     * Connects to a Bluetooth device with robust fallback across insecure and secure RFCOMM channels.
     * Prioritizes the standard Serial Port Profile (SPP_UUID) so data is routed directly to the UART serial pins.
     */
    private fun connectWithFallback(device: BluetoothDevice): BluetoothSocket {
        try {
            val bluetoothAdapter = BluetoothAdapter.getDefaultAdapter()
            if (bluetoothAdapter?.isDiscovering == true) {
                bluetoothAdapter.cancelDiscovery()
                try { Thread.sleep(100) } catch (_: Exception) {}
            }
        } catch (_: Exception) {}

        var socket: BluetoothSocket? = null
        var lastException: Exception? = null

        // Attempt 1: Standard Insecure SPP UUID (Official Android SPP API - binds to UART serial stream)
        try {
            Log.d("MainActivity", "Relay Connect [1/4]: Insecure SPP UUID ($SPP_UUID)...")
            socket = device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
            socket.connect()
            Log.d("MainActivity", "Connected to relay via Insecure SPP UUID")
            return socket
        } catch (e: Exception) {
            Log.w("MainActivity", "Insecure SPP UUID connect failed: ${e.message}")
            lastException = e
            try { socket?.close() } catch (_: Exception) {}
            socket = null
        }

        try { Thread.sleep(150) } catch (_: Exception) {}

        // Attempt 2: Standard Secure SPP UUID (Official Android SPP API)
        try {
            Log.d("MainActivity", "Relay Connect [2/4]: Secure SPP UUID ($SPP_UUID)...")
            socket = device.createRfcommSocketToServiceRecord(SPP_UUID)
            socket.connect()
            Log.d("MainActivity", "Connected to relay via Secure SPP UUID")
            return socket
        } catch (e: Exception) {
            Log.w("MainActivity", "Secure SPP UUID connect failed: ${e.message}")
            lastException = e
            try { socket?.close() } catch (_: Exception) {}
            socket = null
        }

        try { Thread.sleep(150) } catch (_: Exception) {}

        // Attempt 3: Insecure RFCOMM Channel 1 via reflection (Fallback if SDP fails)
        try {
            Log.d("MainActivity", "Relay Connect [3/4]: Insecure RFCOMM Channel 1 (reflection)...")
            val method = device.javaClass.getMethod("createInsecureRfcommSocket", Int::class.javaPrimitiveType)
            socket = method.invoke(device, 1) as BluetoothSocket
            socket.connect()
            Log.d("MainActivity", "Connected to relay via Insecure RFCOMM Channel 1 (reflection)")
            return socket
        } catch (e: Exception) {
            Log.w("MainActivity", "Insecure reflection channel 1 connect failed: ${e.message}")
            lastException = e
            try { socket?.close() } catch (_: Exception) {}
            socket = null
        }

        try { Thread.sleep(150) } catch (_: Exception) {}

        // Attempt 4: Secure RFCOMM Channel 1 via reflection
        try {
            Log.d("MainActivity", "Relay Connect [4/4]: Secure RFCOMM Channel 1 (reflection)...")
            val method = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
            socket = method.invoke(device, 1) as BluetoothSocket
            socket.connect()
            Log.d("MainActivity", "Connected to relay via Secure RFCOMM Channel 1 (reflection)")
            return socket
        } catch (e: Exception) {
            Log.e("MainActivity", "All 4 Bluetooth connection attempts failed", e)
            try { socket?.close() } catch (_: Exception) {}
            throw lastException ?: e
        }
    }

    private fun notifyRelayStatus(status: String, mac: String?, error: String? = null) {
        runOnUiThread {
            val payload = hashMapOf<String, Any?>(
                "status" to status,
                "isConnected" to (status == "CONNECTED"),
                "isConnecting" to (status == "CONNECTING"),
                "macAddress" to (mac ?: persistentMacAddress ?: ""),
                "error" to error
            )
            relayChannel?.invokeMethod("onRelayStatusChanged", payload)
        }
    }

    private fun closePersistentSocketInternal(cleanReset: Boolean = false) {
        try { persistentOutputStream?.close() } catch (_: Exception) {}
        try { persistentSocket?.close() } catch (_: Exception) {}
        persistentOutputStream = null
        persistentSocket = null
        isConnected = false
        if (cleanReset) {
            persistentMacAddress = null
        }
    }

    private fun connectRelay(macAddress: String, result: Result?) {
        autoReconnectEnabled = true
        thread {
            synchronized(relayOperationLock) {
                if (isConnected && persistentSocket?.isConnected == true && persistentMacAddress == macAddress) {
                    Log.d("MainActivity", "Already persistently connected to relay at $macAddress")
                    notifyRelayStatus("CONNECTED", macAddress)
                    runOnUiThread { result?.success(true) }
                    return@synchronized
                }

                if (persistentSocket != null) {
                    closePersistentSocketInternal(cleanReset = false)
                }

                val success = connectRelayInternal(macAddress)
                runOnUiThread {
                    if (success) {
                        result?.success(true)
                    } else {
                        result?.error("CONNECT_FAILED", "Failed to connect to relay $macAddress", null)
                    }
                }
            }
        }
    }

    private fun connectRelayInternal(macAddress: String): Boolean {
        isConnecting = true
        persistentMacAddress = macAddress
        notifyRelayStatus("CONNECTING", macAddress)

        try {
            val bluetoothAdapter = BluetoothAdapter.getDefaultAdapter()
            if (bluetoothAdapter == null || !bluetoothAdapter.isEnabled) {
                Log.e("MainActivity", "Bluetooth is unavailable or disabled")
                isConnecting = false
                isConnected = false
                notifyRelayStatus("DISCONNECTED", macAddress, "Bluetooth disabled")
                return false
            }

            val device = bluetoothAdapter.getRemoteDevice(macAddress)
            if (device == null) {
                Log.e("MainActivity", "Device not found for MAC: $macAddress")
                isConnecting = false
                isConnected = false
                notifyRelayStatus("DISCONNECTED", macAddress, "Device not found")
                return false
            }

            if (bluetoothAdapter.isDiscovering) {
                bluetoothAdapter.cancelDiscovery()
                try { Thread.sleep(100) } catch (_: Exception) {}
            }

            Log.d("MainActivity", "Connecting persistent SPP to relay at $macAddress...")
            val socket = connectWithFallback(device)
            persistentSocket = socket
            persistentOutputStream = socket.outputStream
            isConnected = true
            isConnecting = false
            Log.d("MainActivity", "Persistent SPP connection established to relay at $macAddress. Blue LED stays ON.")
            notifyRelayStatus("CONNECTED", macAddress)

            return true
        } catch (e: Exception) {
            Log.e("MainActivity", "Failed to connect to relay at $macAddress: ${e.message}", e)
            closePersistentSocketInternal(cleanReset = false)
            isConnecting = false
            isConnected = false
            notifyRelayStatus("DISCONNECTED", macAddress, e.localizedMessage)
            return false
        }
    }

    private fun triggerAutoReconnect() {
        if (!autoReconnectEnabled || persistentMacAddress.isNullOrBlank()) return
        if (autoReconnectThread != null && autoReconnectThread!!.isAlive) return

        autoReconnectThread = thread(isDaemon = true) {
            val targetMac = persistentMacAddress ?: return@thread
            Log.d("MainActivity", "Starting auto-reconnect loop for $targetMac")
            while (autoReconnectEnabled && !isConnected && persistentMacAddress == targetMac) {
                try {
                    Thread.sleep(5000)
                } catch (_: InterruptedException) {
                    break
                }
                if (!autoReconnectEnabled || isConnected || persistentMacAddress != targetMac) break

                Log.d("MainActivity", "Auto-reconnecting to relay at $targetMac...")
                synchronized(relayOperationLock) {
                    if (!isConnected && autoReconnectEnabled && persistentMacAddress == targetMac) {
                        connectRelayInternal(targetMac)
                    }
                }
            }
        }
    }

    private fun disconnectRelay(result: Result?) {
        autoReconnectEnabled = false
        thread {
            synchronized(relayOperationLock) {
                autoReconnectThread?.interrupt()
                closePersistentSocketInternal(cleanReset = true)
                notifyRelayStatus("DISCONNECTED", null)
                runOnUiThread { result?.success(true) }
            }
        }
    }

    private fun openRelay(macAddress: String, pulseDelayMs: Long, result: Result) {
        if (isRelayOperationInProgress) {
            Log.w("MainActivity", "openRelay requested while another operation is in progress")
            runOnUiThread {
                result.error("IN_PROGRESS", "A relay operation is already in progress. Please wait.", null)
            }
            return
        }

        thread {
            synchronized(relayOperationLock) {
                isRelayOperationInProgress = true
                try {
                    // 1. Ensure persistent connection is active to this device
                    if (!isConnected || persistentSocket?.isConnected != true || persistentMacAddress != macAddress || persistentOutputStream == null) {
                        Log.d("MainActivity", "Relay not connected or MAC changed. Establishing connection to $macAddress...")
                        val connected = connectRelayInternal(macAddress)
                        if (!connected || persistentOutputStream == null) {
                            runOnUiThread {
                                result.error("CONNECT_FAILED", "Failed to connect to barrier relay ($macAddress)", null)
                            }
                            return@synchronized
                        }
                    }

                    var stream = persistentOutputStream!!
                    Log.d("MainActivity", "Sending open commands: Relay 1 [A0 01 01 A2] & Relay 2 [A0 02 01 A3]")
                    try {
                        stream.write(RELAY_OPEN_COMMAND)
                        stream.flush()
                        Thread.sleep(50)
                        stream.write(RELAY_OPEN_COMMAND_CH2)
                        stream.flush()
                    } catch (e: IOException) {
                        Log.w("MainActivity", "Write failed on existing socket, reconnecting and retrying: ${e.message}")
                        closePersistentSocketInternal(cleanReset = false)
                        val reconnected = connectRelayInternal(macAddress)
                        if (!reconnected || persistentOutputStream == null) {
                            throw e
                        }
                        stream = persistentOutputStream!!
                        stream.write(RELAY_OPEN_COMMAND)
                        stream.flush()
                        Thread.sleep(50)
                        stream.write(RELAY_OPEN_COMMAND_CH2)
                        stream.flush()
                    }

                    // Hold open for pulse duration (default 2 seconds), then send close command
                    Log.d("MainActivity", "Relay open. Waiting ${pulseDelayMs}ms before sending close command...")
                    Thread.sleep(pulseDelayMs)

                    Log.d("MainActivity", "Sending close commands: Relay 1 [A0 01 00 A1] & Relay 2 [A0 02 00 A2]")
                    val activeStream = persistentOutputStream ?: stream
                    activeStream.write(RELAY_CLOSE_COMMAND)
                    activeStream.flush()
                    Thread.sleep(50)
                    activeStream.write(RELAY_CLOSE_COMMAND_CH2)
                    activeStream.flush()

                    Log.d("MainActivity", "Relay open & auto-close sequence completed. Keeping connection open (Blue LED stays ON).")
                    runOnUiThread { result.success(true) }
                } catch (e: SecurityException) {
                    Log.e("MainActivity", "Bluetooth security exception: ${e.message}", e)
                    runOnUiThread { result.error("PERMISSION_DENIED", "Bluetooth permission denied: ${e.localizedMessage}", null) }
                } catch (e: Exception) {
                    Log.e("MainActivity", "Error triggering relay: ${e.message}", e)
                    runOnUiThread { result.error("RELAY_ERROR", e.localizedMessage ?: "Failed to trigger relay", null) }
                } finally {
                    isRelayOperationInProgress = false
                }
            }
        }
    }

    private fun closeRelay(macAddress: String, result: Result) {
        if (isRelayOperationInProgress) {
            Log.w("MainActivity", "closeRelay requested while another operation is in progress")
            runOnUiThread {
                result.error("IN_PROGRESS", "A relay operation is already in progress. Please wait.", null)
            }
            return
        }

        thread {
            synchronized(relayOperationLock) {
                isRelayOperationInProgress = true
                try {
                    if (!isConnected || persistentSocket?.isConnected != true || persistentMacAddress != macAddress || persistentOutputStream == null) {
                        val connected = connectRelayInternal(macAddress)
                        if (!connected || persistentOutputStream == null) {
                            runOnUiThread {
                                result.error("CONNECT_FAILED", "Failed to connect to barrier relay ($macAddress)", null)
                            }
                            return@synchronized
                        }
                    }

                    val stream = persistentOutputStream!!
                    Log.d("MainActivity", "Sending close commands to relay: Relay 1 [A0 01 00 A1] & Relay 2 [A0 02 00 A2]")
                    stream.write(RELAY_CLOSE_COMMAND)
                    stream.flush()
                    Thread.sleep(50)
                    stream.write(RELAY_CLOSE_COMMAND_CH2)
                    stream.flush()

                    Log.d("MainActivity", "Relay close command sent successfully. Keeping connection open.")
                    runOnUiThread { result.success(true) }
                } catch (e: Exception) {
                    Log.e("MainActivity", "Error closing relay: ${e.message}", e)
                    runOnUiThread { result.error("RELAY_ERROR", e.localizedMessage ?: "Failed to close relay", null) }
                } finally {
                    isRelayOperationInProgress = false
                }
            }
        }
    }

    private fun checkPineLabsDevice(result: Result) {
        try {
            val pm = packageManager
            val intent = Intent("com.pinelabs.masterapp.HYBRID_REQUEST")
            val resolveInfo = pm.resolveActivity(intent, 0)
            if (resolveInfo != null) {
                result.success(true)
            } else {
                // Fallback check by package name
                try {
                    pm.getPackageInfo(PLUTUS_SMART_PACKAGE, 0)
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
        } catch (e: Exception) {
            result.success(false)
        }
    }

    private fun bindToService(result: Result) {
        try {
            val intent = Intent().apply {
                action = PLUTUS_SMART_ACTION
                setPackage(PLUTUS_SMART_PACKAGE)
            }
            val success = bindService(intent, serviceConnection, Context.BIND_AUTO_CREATE)
            if (success) {
                Log.d("MainActivity", "Service Binding Success")
                result.success("SUCCESS")
            } else {
                Log.e("MainActivity", "Failed to bind to service")
                result.error("FAILED", "Failed to initiate service binding", null)
            }
        } catch (e: Exception) {
            Log.e("MainActivity", "Exception binding to service", e)
            result.error("BINDING_ERROR", e.localizedMessage, null)
        }
    }

    private fun startTransaction(transactionData: String, result: Result) {
        try {
            Log.d("MainActivity", "Starting transaction: $transactionData")
            pendingResult = result

            val intent = Intent("com.pinelabs.masterapp.HYBRID_REQUEST").apply {
                setPackage(PLUTUS_SMART_PACKAGE)
                putExtra("REQUEST_DATA", transactionData)
                putExtra("packageName", "com.pl.plutusapp_new")
            }
            startActivityForResult(intent, 1001)
        } catch (e: Exception) {
            Log.e("MainActivity", "Error starting transaction", e)
            result.error("TRANSACTION_ERROR", e.localizedMessage, null)
        }
    }

    private fun startPrintJob(printData: String, result: Result) {
        try {
            Log.d("MainActivity", "Starting print job: $printData")
            pendingResult = result

            val intent = Intent("com.pinelabs.masterapp.HYBRID_REQUEST").apply {
                setPackage(PLUTUS_SMART_PACKAGE)
                putExtra("REQUEST_DATA", printData)
                putExtra("packageName", "com.pl.plutusapp_new")
            }
            startActivityForResult(intent, 1002)
        } catch (e: Exception) {
            Log.e("MainActivity", "Error starting print job", e)
            result.error("PRINT_JOB_ERROR", e.localizedMessage, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            1001, 1002 -> handleResult(requestCode, resultCode, data)
        }
    }

    private fun handleResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (pendingResult == null) {
            Log.e("MainActivity", "No pending result to return data")
            return
        }

        try {
            if (resultCode == RESULT_OK && data != null) {
                val responseData = data.getStringExtra("RESPONSE_DATA")
                Log.d("MainActivity", "Response data: $responseData")
                pendingResult?.success(responseData)
            } else {
                val errorMsg = if (requestCode == 1001) "Transaction failed" else "Print job failed"
                pendingResult?.error("FAILED", errorMsg, null)
            }
        } catch (e: Exception) {
            Log.e("MainActivity", "Error handling result", e)
            pendingResult?.error("ERROR", e.localizedMessage, null)
        } finally {
            pendingResult = null
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        autoReconnectEnabled = false
        autoReconnectThread?.interrupt()
        closePersistentSocketInternal(cleanReset = true)
        if (isDisconnectReceiverRegistered) {
            try {
                unregisterReceiver(bluetoothDisconnectReceiver)
            } catch (_: Exception) {}
            isDisconnectReceiverRegistered = false
        }
        if (isServiceBound) {
            unbindService(serviceConnection)
            isServiceBound = false
        }
    }
}
