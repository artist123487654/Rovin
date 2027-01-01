package dev.yourradar.yourradar

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "yourradar/vault").setMethodCallHandler { call, result ->
            when (call.method) {
                "appVersion" -> try {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    val code = if (android.os.Build.VERSION.SDK_INT >= 28) info.longVersionCode else @Suppress("DEPRECATION") info.versionCode.toLong()
                    result.success("${info.versionName ?: ""}+$code")
                } catch (_: Exception) {
                    result.success(null)
                }
                "vpnAddress" -> {
                    val local = runCatching {
                        val cm = getSystemService(android.net.ConnectivityManager::class.java)
                        val vpn = cm.activeNetwork ?: return@runCatching null
                        if (cm.getNetworkCapabilities(vpn)?.hasTransport(
                                android.net.NetworkCapabilities.TRANSPORT_VPN) != true) return@runCatching null
                        cm.getLinkProperties(vpn)?.linkAddresses?.map { it.address }?.firstOrNull {
                            val b = it.address
                            b.size == 4 && b[0].toInt() == 100 && b[1].toInt() in 64..127
                        }?.hostAddress
                    }.getOrNull()
                    result.success(local)
                }
                "scanPair" -> scan(result)
                "sealMobileToken", "unsealMobileToken" -> try {
                    result.success(secret("mobile_token", "yourradar.mobile.token.v1",
                        call.method == "sealMobileToken", call.arguments as String?))
                } catch (_: Exception) {
                    result.error("STORAGE", "无法访问本机加密令牌存储", null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private var pending: MethodChannel.Result? = null
    private val capture get() = java.io.File(cacheDir, "radar-pair/scan.jpg")

    @Suppress("DEPRECATION")
    private fun scan(result: MethodChannel.Result) {
        if (pending != null) { result.error("BUSY","请先完成拍码",null);return }
        try {
            capture.parentFile?.mkdirs()
            capture.delete()
            val target=androidx.core.content.FileProvider.getUriForFile(this, "$packageName.pair", capture)
            val camera=android.content.Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(android.provider.MediaStore.EXTRA_OUTPUT,target)
                addFlags(android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION or android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            pending=result
            startActivityForResult(camera,9831)
        }catch(e:Exception){pending=null;result.error("CAMERA","相机不可用，请粘贴邀请",null)}
    }

    @Deprecated("Legacy camera intent")
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:android.content.Intent?){
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode!=9831)return
        val cb=pending ?:return
        if(resultCode!=RESULT_OK){capture.delete();pending=null;cb.success(null);return}
        Thread {
            val code = runCatching { decodeQrFile(capture.path) }.getOrNull()
            capture.delete()
            runOnUiThread {
                pending = null
                if (code != null) cb.success(code) else cb.error("SCAN", "未能识别二维码，请对准二维码重新拍摄", null)
            }
        }.start()
    }

    private fun decodeQrFile(path: String): String? {
        val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        android.graphics.BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / sample > 2200 || bounds.outHeight / sample > 2200) {
            sample *= 2
        }
        val opts = android.graphics.BitmapFactory.Options().apply { inSampleSize = sample }
        val bitmap = android.graphics.BitmapFactory.decodeFile(path, opts) ?: return null
        try {
            val w = bitmap.width
            val h = bitmap.height
            val pixels = IntArray(w * h)
            bitmap.getPixels(pixels, 0, w, 0, 0, w, h)
            val full = com.google.zxing.RGBLuminanceSource(w, h, pixels)
            val hints = mapOf(
                com.google.zxing.DecodeHintType.TRY_HARDER to true,
                com.google.zxing.DecodeHintType.POSSIBLE_FORMATS to listOf(com.google.zxing.BarcodeFormat.QR_CODE),
                com.google.zxing.DecodeHintType.ALSO_INVERTED to true,
            )
            val reader = com.google.zxing.MultiFormatReader().apply { setHints(hints) }

            fun trySource(src: com.google.zxing.LuminanceSource): String? {
                for (binarizer in listOf(
                    com.google.zxing.common.HybridBinarizer(src),
                    com.google.zxing.common.GlobalHistogramBinarizer(src),
                )) {
                    try {
                        reader.reset()
                        val text = reader.decodeWithState(com.google.zxing.BinaryBitmap(binarizer)).text
                        if (!text.isNullOrEmpty()) return text
                    } catch (_: Exception) {
                    }
                }
                return null
            }

            // 1. Try full image first.
            trySource(full)?.let { return it }

            // 2. Try center 65% crop (handles screen glare / distant shots).
            val cw = (w * 0.65f).toInt().coerceAtLeast(1)
            val ch = (h * 0.65f).toInt().coerceAtLeast(1)
            val cx = (w - cw) / 2
            val cy = (h - ch) / 2
            trySource(full.crop(cx, cy, cw, ch))?.let { return it }

            // 3. Try tighter center 45% crop.
            val cw2 = (w * 0.45f).toInt().coerceAtLeast(1)
            val ch2 = (h * 0.45f).toInt().coerceAtLeast(1)
            trySource(full.crop((w - cw2) / 2, (h - ch2) / 2, cw2, ch2))?.let { return it }

            return null
        } finally {
            bitmap.recycle()
        }
    }

    private fun secret(
        prefsName: String,
        alias: String,
        write: Boolean,
        value: String?,
    ): String? {
        val prefs = getSharedPreferences(prefsName, MODE_PRIVATE)
        if (write && value == null) {
            check(prefs.edit().clear().commit())
            return null
        }
        val saved = prefs.getString("device", null)
        if (!write && saved == null) return null
        val store = java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val key = store.getKey(alias, null) ?: javax.crypto.KeyGenerator.getInstance("AES", "AndroidKeyStore").run {
            init(android.security.keystore.KeyGenParameterSpec.Builder(alias, 3)
                .setBlockModes("GCM").setEncryptionPaddings("NoPadding").build())
            generateKey()
        }
        val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
        if (write) {
            cipher.init(javax.crypto.Cipher.ENCRYPT_MODE, key)
            check(cipher.iv.size == 12)
            val blob = cipher.iv + cipher.doFinal(value!!.toByteArray())
            check(prefs.edit().putString("device", android.util.Base64.encodeToString(blob, 2)).commit())
            return null
        }
        val blob = android.util.Base64.decode(saved, 2)
        cipher.init(javax.crypto.Cipher.DECRYPT_MODE, key, javax.crypto.spec.GCMParameterSpec(128, blob, 0, 12))
        return String(cipher.doFinal(blob, 12, blob.size - 12), Charsets.UTF_8)
    }
}
