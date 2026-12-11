package io.github.namil27.contacts_lab2

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "io.github.namil27.contacts_lab2/contacts"
    private val permissionRequestCode = 202
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "permissionStatus" -> result.success(permissionStatus())
                    "requestPermission" -> requestContactPermission(result)
                    "readContacts" -> readContacts(result)
                    "openSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.parse("package:$packageName")
                            },
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun permissionStatus(): String {
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) {
            return "granted"
        }
        val asked = getPreferences(MODE_PRIVATE).getBoolean("contacts_permission_asked", false)
        if (!asked) return "notRequested"
        return if (shouldShowRequestPermissionRationale(Manifest.permission.READ_CONTACTS)) {
            "denied"
        } else {
            "permanentlyDenied"
        }
    }

    private fun requestContactPermission(result: MethodChannel.Result) {
        if (permissionStatus() == "granted") {
            result.success("granted")
            return
        }
        if (permissionResult != null) {
            result.error("request_in_progress", "Permission request already active", null)
            return
        }
        permissionResult = result
        getPreferences(MODE_PRIVATE).edit().putBoolean("contacts_permission_asked", true).apply()
        requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), permissionRequestCode)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionRequestCode) {
            permissionResult?.success(permissionStatus())
            permissionResult = null
        }
    }

    private fun readContacts(result: MethodChannel.Result) {
        if (permissionStatus() != "granted") {
            result.error("permission_denied", "Contacts permission is missing", null)
            return
        }
        Thread {
            try {
                val contacts = loadContacts()
                runOnUiThread { result.success(contacts) }
            } catch (_: SecurityException) {
                runOnUiThread {
                    result.error("permission_denied", "Contacts permission was revoked", null)
                }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("read_failed", error.localizedMessage ?: "Contact read failed", null)
                }
            }
        }.start()
    }

    private fun loadContacts(): List<Map<String, Any>> {
        data class ContactRecord(
            val id: String,
            val name: String,
            val phones: MutableList<String> = mutableListOf(),
            val emails: MutableList<String> = mutableListOf(),
            val details: MutableList<Map<String, String>> = mutableListOf(),
        )

        val records = linkedMapOf<String, ContactRecord>()
        contentResolver.query(
            ContactsContract.Contacts.CONTENT_URI,
            arrayOf(ContactsContract.Contacts._ID, ContactsContract.Contacts.DISPLAY_NAME_PRIMARY),
            null,
            null,
            null,
        )?.use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(ContactsContract.Contacts._ID)
            val nameIndex = cursor.getColumnIndexOrThrow(ContactsContract.Contacts.DISPLAY_NAME_PRIMARY)
            while (cursor.moveToNext()) {
                val id = cursor.getString(idIndex)
                records[id] = ContactRecord(id, cursor.getString(nameIndex) ?: "")
            }
        } ?: throw IllegalStateException("Contacts provider returned no cursor")

        if (records.isEmpty()) return emptyList()

        val phone = ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE
        val email = ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE
        val organization = ContactsContract.CommonDataKinds.Organization.CONTENT_ITEM_TYPE
        val postal = ContactsContract.CommonDataKinds.StructuredPostal.CONTENT_ITEM_TYPE
        val event = ContactsContract.CommonDataKinds.Event.CONTENT_ITEM_TYPE
        val note = ContactsContract.CommonDataKinds.Note.CONTENT_ITEM_TYPE
        val website = ContactsContract.CommonDataKinds.Website.CONTENT_ITEM_TYPE
        val types = listOf(phone, email, organization, postal, event, note, website)
        val placeholders = types.joinToString(",") { "?" }

        contentResolver.query(
            ContactsContract.Data.CONTENT_URI,
            arrayOf(
                ContactsContract.Data.CONTACT_ID,
                ContactsContract.Data.MIMETYPE,
                ContactsContract.Data.DATA1,
                ContactsContract.Data.DATA2,
                ContactsContract.Data.DATA3,
                ContactsContract.Data.IS_PRIMARY,
                ContactsContract.Data.IS_SUPER_PRIMARY,
            ),
            "${ContactsContract.Data.MIMETYPE} IN ($placeholders)",
            types.toTypedArray(),
            null,
        )?.use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(ContactsContract.Data.CONTACT_ID)
            val typeIndex = cursor.getColumnIndexOrThrow(ContactsContract.Data.MIMETYPE)
            val valueIndex = cursor.getColumnIndexOrThrow(ContactsContract.Data.DATA1)
            val extraIndex = cursor.getColumnIndexOrThrow(ContactsContract.Data.DATA2)
            val titleIndex = cursor.getColumnIndexOrThrow(ContactsContract.Data.DATA3)
            val primaryIndex = cursor.getColumnIndexOrThrow(ContactsContract.Data.IS_PRIMARY)
            val superPrimaryIndex = cursor.getColumnIndexOrThrow(ContactsContract.Data.IS_SUPER_PRIMARY)
            while (cursor.moveToNext()) {
                val contact = records[cursor.getString(idIndex)] ?: continue
                val value = cursor.getString(valueIndex)?.trim().orEmpty()
                if (value.isEmpty()) continue
                when (cursor.getString(typeIndex)) {
                    phone -> if (!contact.phones.contains(value)) {
                        if (cursor.getInt(primaryIndex) == 1 || cursor.getInt(superPrimaryIndex) == 1) {
                            contact.phones.add(0, value)
                        } else {
                            contact.phones.add(value)
                        }
                    }
                    email -> if (!contact.emails.contains(value)) contact.emails.add(value)
                    organization -> {
                        contact.details.add(mapOf("kind" to "organization", "value" to value))
                        cursor.getString(extraIndex)?.takeIf { it.isNotBlank() }?.let {
                            contact.details.add(mapOf("kind" to "department", "value" to it))
                        }
                        cursor.getString(titleIndex)?.takeIf { it.isNotBlank() }?.let {
                            contact.details.add(mapOf("kind" to "jobTitle", "value" to it))
                        }
                    }
                    postal -> contact.details.add(mapOf("kind" to "address", "value" to value))
                    event -> if (cursor.getString(extraIndex) ==
                        ContactsContract.CommonDataKinds.Event.TYPE_BIRTHDAY.toString()
                    ) {
                        contact.details.add(mapOf("kind" to "birthday", "value" to value))
                    }
                    note -> contact.details.add(mapOf("kind" to "note", "value" to value))
                    website -> contact.details.add(mapOf("kind" to "website", "value" to value))
                }
            }
        } ?: throw IllegalStateException("Contact data provider returned no cursor")

        return records.values.map {
            mapOf(
                "id" to it.id,
                "name" to it.name,
                "phones" to it.phones,
                "emails" to it.emails,
                "details" to it.details,
            )
        }
    }
}
