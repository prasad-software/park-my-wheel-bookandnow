package com.park.mywheels

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.hoho.android.usbserial.driver.Ch34xSerialDriver
import com.hoho.android.usbserial.driver.ProbeTable
import com.hoho.android.usbserial.driver.UsbSerialDriver
import com.hoho.android.usbserial.driver.UsbSerialPort
import com.hoho.android.usbserial.driver.UsbSerialProber
import java.util.concurrent.Executors

class UsbSerialRelayHelper(private val context: Context) {
    companion object {
        private const val TAG = "UsbSerialRelay"
        const val ACTION_USB_PERMISSION = "com.park.mywheels.USB_PERMISSION"

        // LCUS USB Relay Protocol Instructions:
        // Open first relay: A0 01 01 A2
        val CMD_OPEN_RELAY_1 = byteArrayOf(0xA0.toByte(), 0x01.toByte(), 0x01.toByte(), 0xA2.toByte())
        // Close first relay: A0 01 00 A1
        val CMD_CLOSE_RELAY_1 = byteArrayOf(0xA0.toByte(), 0x01.toByte(), 0x00.toByte(), 0xA1.toByte())
        // Second relay instructions (for 2-channel relay boards)
        val CMD_OPEN_RELAY_2 = byteArrayOf(0xA0.toByte(), 0x02.toByte(), 0x01.toByte(), 0xA3.toByte())
        val CMD_CLOSE_RELAY_2 = byteArrayOf(0xA0.toByte(), 0x02.toByte(), 0x00.toByte(), 0xA2.toByte())
    }

    private val usbManager: UsbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingCallback: ((Boolean, String) -> Unit)? = null
    private var isReceiverRegistered = false

    private val usbPermissionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == ACTION_USB_PERMISSION) {
                synchronized(this) {
                    val device: UsbDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
                    }

                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    Log.d(TAG, "USB permission result: granted=$granted for device=${device?.deviceName}")

                    val cb = pendingCallback
                    pendingCallback = null
                    if (cb != null) {
                        if (granted) {
                            cb(true, "Permission granted")
                        } else {
                            cb(false, "USB permission denied by user")
                        }
                    }
                }
            }
        }
    }

    init {
        registerPermissionReceiver()
    }

    private fun registerPermissionReceiver() {
        if (!isReceiverRegistered) {
            val filter = IntentFilter(ACTION_USB_PERMISSION)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(usbPermissionReceiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                context.registerReceiver(usbPermissionReceiver, filter)
            }
            isReceiverRegistered = true
        }
    }

    fun unregisterReceiver() {
        if (isReceiverRegistered) {
            try {
                context.unregisterReceiver(usbPermissionReceiver)
            } catch (e: Exception) {
                Log.w(TAG, "Error unregistering receiver: ${e.message}")
            }
            isReceiverRegistered = false
        }
    }

    private fun findDriver(): UsbSerialDriver? {
        val drivers = UsbSerialProber.getDefaultProber().findAllDrivers(usbManager)
        if (drivers.isNotEmpty()) {
            return drivers[0]
        }
        // Fallback custom probe table for CH340 / CH341 chips commonly used on LCUS modules
        try {
            val customTable = ProbeTable()
            customTable.addProduct(0x1a86, 0x7523, Ch34xSerialDriver::class.java)
            customTable.addProduct(0x1a86, 0x5523, Ch34xSerialDriver::class.java)
            customTable.addProduct(0x1a86, 0x7522, Ch34xSerialDriver::class.java)
            val customDrivers = UsbSerialProber(customTable).findAllDrivers(usbManager)
            if (customDrivers.isNotEmpty()) {
                return customDrivers[0]
            }
        } catch (e: Exception) {
            Log.w(TAG, "Error probing custom table: ${e.message}")
        }
        return null
    }

    fun isDeviceConnected(): Boolean {
        return findDriver() != null
    }

    fun getDeviceStatus(): Map<String, Any?> {
        val driver = findDriver()
        return if (driver != null) {
            val device = driver.device
            val hasPermission = usbManager.hasPermission(device)
            mapOf(
                "connected" to true,
                "hasPermission" to hasPermission,
                "deviceName" to (device.productName ?: device.deviceName),
                "vendorId" to device.vendorId,
                "productId" to device.productId
            )
        } else {
            mapOf(
                "connected" to false,
                "hasPermission" to false,
                "deviceName" to null,
                "vendorId" to null,
                "productId" to null
            )
        }
    }

    fun requestPermission(callback: (Boolean, String) -> Unit) {
        val driver = findDriver()
        if (driver == null) {
            callback(false, "No USB relay detected")
            return
        }

        if (usbManager.hasPermission(driver.device)) {
            callback(true, "Permission already granted")
            return
        }

        pendingCallback = callback
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
        val permissionIntent = PendingIntent.getBroadcast(
            context,
            0,
            Intent(ACTION_USB_PERMISSION).setPackage(context.packageName),
            flags
        )
        usbManager.requestPermission(driver.device, permissionIntent)
    }

    fun openRelay(relayNumber: Int = 1, callback: (Boolean, String) -> Unit) {
        val cmd = if (relayNumber == 2) CMD_OPEN_RELAY_2 else CMD_OPEN_RELAY_1
        sendCommand(cmd, callback)
    }

    fun closeRelay(relayNumber: Int = 1, callback: (Boolean, String) -> Unit) {
        val cmd = if (relayNumber == 2) CMD_CLOSE_RELAY_2 else CMD_CLOSE_RELAY_1
        sendCommand(cmd, callback)
    }

    fun pulseRelay(relayNumber: Int = 1, delayMs: Long = 500, callback: (Boolean, String) -> Unit) {
        val openCmd = if (relayNumber == 2) CMD_OPEN_RELAY_2 else CMD_OPEN_RELAY_1
        val closeCmd = if (relayNumber == 2) CMD_CLOSE_RELAY_2 else CMD_CLOSE_RELAY_1

        executor.execute {
            val driver = findDriver()
            if (driver == null) {
                postResult(callback, false, "No USB relay module connected")
                return@execute
            }

            if (!usbManager.hasPermission(driver.device)) {
                mainHandler.post {
                    requestPermission { granted, msg ->
                        if (granted) {
                            pulseRelay(relayNumber, delayMs, callback)
                        } else {
                            callback(false, msg)
                        }
                    }
                }
                return@execute
            }

            val connection = usbManager.openDevice(driver.device)
            if (connection == null) {
                postResult(callback, false, "Failed to open USB device connection")
                return@execute
            }

            val port = driver.ports.firstOrNull()
            if (port == null) {
                connection.close()
                postResult(callback, false, "No serial port found on USB device")
                return@execute
            }

            try {
                port.open(connection)
                port.setParameters(9600, 8, UsbSerialPort.STOPBITS_1, UsbSerialPort.PARITY_NONE)
                port.write(openCmd, 1000)
                Log.d(TAG, "Sent pulse OPEN: ${bytesToHex(openCmd)}")
                Thread.sleep(delayMs)
                port.write(closeCmd, 1000)
                Log.d(TAG, "Sent pulse CLOSE: ${bytesToHex(closeCmd)}")
                postResult(callback, true, "Barrier pulse command sent successfully")
            } catch (e: Exception) {
                Log.e(TAG, "Error in pulse execution", e)
                postResult(callback, false, e.localizedMessage ?: "Pulse command failed")
            } finally {
                try {
                    port.close()
                } catch (_: Exception) {}
                try {
                    connection.close()
                } catch (_: Exception) {}
            }
        }
    }

    fun sendCommand(command: ByteArray, callback: (Boolean, String) -> Unit) {
        executor.execute {
            val driver = findDriver()
            if (driver == null) {
                postResult(callback, false, "No USB relay module connected")
                return@execute
            }

            if (!usbManager.hasPermission(driver.device)) {
                mainHandler.post {
                    requestPermission { granted, msg ->
                        if (granted) {
                            sendCommand(command, callback)
                        } else {
                            callback(false, msg)
                        }
                    }
                }
                return@execute
            }

            val connection = usbManager.openDevice(driver.device)
            if (connection == null) {
                postResult(callback, false, "Failed to open USB device connection")
                return@execute
            }

            val port = driver.ports.firstOrNull()
            if (port == null) {
                connection.close()
                postResult(callback, false, "No serial port found on USB device")
                return@execute
            }

            try {
                port.open(connection)
                port.setParameters(9600, 8, UsbSerialPort.STOPBITS_1, UsbSerialPort.PARITY_NONE)
                port.write(command, 1000)
                val hexStr = bytesToHex(command)
                Log.d(TAG, "Successfully sent command: $hexStr")
                postResult(callback, true, "Command $hexStr sent successfully")
            } catch (e: Exception) {
                Log.e(TAG, "Error writing command to USB relay", e)
                postResult(callback, false, e.localizedMessage ?: "Failed to write command")
            } finally {
                try {
                    port.close()
                } catch (_: Exception) {}
                try {
                    connection.close()
                } catch (_: Exception) {}
            }
        }
    }

    private fun postResult(callback: (Boolean, String) -> Unit, success: Boolean, message: String) {
        mainHandler.post {
            callback(success, message)
        }
    }

    private fun bytesToHex(bytes: ByteArray): String {
        return bytes.joinToString(" ") { "%02X".format(it) }
    }
}

