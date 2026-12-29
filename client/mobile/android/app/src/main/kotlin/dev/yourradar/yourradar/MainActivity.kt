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
            val code=runCatching {
                val options=android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds=true }
                android.graphics.BitmapFactory.decodeFile(capture.path,options)
                options.inJustDecodeBounds=false
                options.inSampleSize=maxOf(1,maxOf(options.outWidth,options.outHeight)/1400)
                val bitmap=android.graphics.BitmapFactory.decodeFile(capture.path,options)!!
                val w=bitmap.width
                val h=bitmap.height
                val pixels=IntArray(w*h)
                bitmap.getPixels(pixels,0,w,0,0,w,h)
                bitmap.recycle()
                val source=com.google.zxing.RGBLuminanceSource(w,h,pixels)
                com.google.zxing.qrcode.QRCodeReader().decode(com.google.zxing.BinaryBitmap(com.google.zxing.common.HybridBinarizer(source))).text
            }.getOrNull()
            capture.delete()
            runOnUiThread{
                pending=null
                if(code!=null)cb.success(code) else cb.error("SCAN","请让二维码占据画面中央，再拍一次",null)
            }
        }.start()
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
