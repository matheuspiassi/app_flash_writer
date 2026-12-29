package com.radcom.app_flash_writer

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.MacAddress
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val connectivity by lazy {
        applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    }
    private val wifi by lazy {
        applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
    }
    private val principal = Handler(Looper.getMainLooper())
    private var pedidoPermissao: MethodChannel.Result? = null
    private var callbackRede: ConnectivityManager.NetworkCallback? = null
    private var conexaoPendente: MethodChannel.Result? = null

    // Último arquivo recebido, até o Flutter vir buscar.
    private var canalArquivos: MethodChannel? = null
    private var arquivo: Map<String, String>? = null
    private var erroArquivo: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        canalArquivos = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "atualizador/arquivos")
            .also { canal ->
                canal.setMethodCallHandler { call, result ->
                    try {
                        tratarArquivos(call, result)
                    } catch (e: Exception) {
                        result.error("FALHA", e.message, null)
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "atualizador/wifi")
            .setMethodCallHandler { call, result ->
                try {
                    tratar(call, result)
                } catch (e: SecurityException) {
                    result.error("PERMISSAO", e.message, null)
                } catch (e: Exception) {
                    result.error("FALHA", e.message, null)
                }
            }
    }

    // ---------- Arquivo recebido ----------

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        receberCompartilhado()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receberCompartilhado()
    }

    private fun receberCompartilhado() {
        val uri = compartilhado ?: return
        compartilhado = null
        copiar(uri)
    }

    private fun tratarArquivos(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "selecionar" -> {
                val pedido = Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*")
                @Suppress("DEPRECATION")
                startActivityForResult(pedido, CODIGO_ARQUIVO)
                result.success(null)
            }
            "pegar" -> {
                val erro = erroArquivo
                val pronto = arquivo
                erroArquivo = null
                arquivo = null
                if (erro != null) result.error(erro, null, null) else result.success(pronto)
            }
            else -> result.notImplemented()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == CODIGO_ARQUIVO && resultCode == RESULT_OK) {
            data?.data?.let { copiar(it) }
        }
    }

    /** Copia já, porque a permissão de leitura dada pelo WhatsApp é temporária. */
    private fun copiar(uri: Uri) {
        // "file:" permitiria a outro app apontar para arquivos internos deste.
        if (uri.scheme != "content") {
            entregar(null, "FALHA")
            return
        }
        thread {
            val destino = File(cacheDir, "recebido-${System.nanoTime()}.tmp")
            try {
                val nome = contentResolver
                    .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { if (it.moveToFirst()) it.getString(0) else null }
                    ?: "firmware.bin"
                val entrada = contentResolver.openInputStream(uri)
                    ?: throw IOException("Arquivo indisponível")
                var total = 0L
                entrada.use { de ->
                    destino.outputStream().use { para ->
                        val bloco = ByteArray(64 * 1024)
                        while (true) {
                            val n = de.read(bloco)
                            if (n < 0) break
                            total += n
                            if (total > LIMITE_ARQUIVO) break
                            para.write(bloco, 0, n)
                        }
                    }
                }
                if (total > LIMITE_ARQUIVO) {
                    destino.delete()
                    principal.post { entregar(null, "GRANDE") }
                } else {
                    val dados = mapOf("caminho" to destino.path, "nome" to nome)
                    principal.post { entregar(dados, null) }
                }
            } catch (e: Exception) {
                destino.delete()
                principal.post { entregar(null, "FALHA") }
            }
        }
    }

    private fun entregar(dados: Map<String, String>?, erro: String?) {
        arquivo?.get("caminho")?.let { File(it).delete() }
        arquivo = dados
        erroArquivo = erro
        // Se o Flutter ainda não iniciou, ele busca sozinho ao abrir.
        canalArquivos?.invokeMethod("chegou", null)
    }

    private fun tratar(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "permissoes" -> pedirPermissoes(result)
            "listar" -> listar(result)
            "conectar" -> conectar(
                call.argument<String>("ssid")!!,
                call.argument<String>("bssid"),
                call.argument<String>("senha") ?: "",
                call.argument<Int>("limiteMs") ?: 60000,
                result,
            )
            "usarWifiAtual" -> result.success(usarWifiAtual())
            "desconectar" -> {
                liberarRede()
                result.success(null)
            }
            "abrirConfiguracoesWifi" -> {
                startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                result.success(null)
            }
            "abrirLocalizacao" -> {
                startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                result.success(null)
            }
            "manterTelaLigada" -> {
                val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // ---------- Permissões ----------

    private fun permissoes(): Array<String> {
        val lista = mutableListOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        )
        if (Build.VERSION.SDK_INT >= 33) lista.add(Manifest.permission.NEARBY_WIFI_DEVICES)
        return lista.toTypedArray()
    }

    private fun temPermissoes() = permissoes().all {
        checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
    }

    private fun pedirPermissoes(result: MethodChannel.Result) {
        if (temPermissoes()) {
            result.success(true)
            return
        }
        if (pedidoPermissao != null) {
            result.error("OCUPADO", "Já existe um pedido de permissão aberto.", null)
            return
        }
        pedidoPermissao = result
        requestPermissions(permissoes(), CODIGO_PERMISSAO)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == CODIGO_PERMISSAO) {
            pedidoPermissao?.success(temPermissoes())
            pedidoPermissao = null
        }
    }

    // ---------- Busca de redes ----------

    private fun listar(result: MethodChannel.Result) {
        if (!temPermissoes()) {
            result.error("PERMISSAO", null, null)
            return
        }
        if (!wifi.isWifiEnabled) {
            result.error("WIFI_DESLIGADO", null, null)
            return
        }
        val local = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val localLigada = if (Build.VERSION.SDK_INT >= 28) {
            local.isLocationEnabled
        } else {
            local.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                local.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
        if (!localLigada) {
            result.error("LOCALIZACAO_DESLIGADA", null, null)
            return
        }
        // O Android limita as buscas; se recusar, usamos a última lista conhecida.
        @Suppress("DEPRECATION")
        val iniciou = wifi.startScan()
        principal.postDelayed({
            try {
                @Suppress("DEPRECATION")
                val redes = wifi.scanResults
                    .filter { !it.SSID.isNullOrEmpty() }
                    .map { mapOf("ssid" to it.SSID, "bssid" to it.BSSID, "sinal" to it.level) }
                result.success(redes)
            } catch (e: SecurityException) {
                result.error("PERMISSAO", e.message, null)
            }
        }, if (iniciou) 3500L else 0L)
    }

    // ---------- Conexão ----------

    private fun conectar(
        ssid: String,
        bssid: String?,
        senha: String,
        limiteMs: Int,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.error("MANUAL", "Conexão automática exige Android 10.", null)
            return
        }
        liberarRede()
        val rede = WifiNetworkSpecifier.Builder().setSsid(ssid)
        // Com o BSSID, o Android não pergunta de novo ao reconectar.
        if (bssid != null) rede.setBssid(MacAddress.fromString(bssid))
        if (senha.isNotEmpty()) rede.setWpa2Passphrase(senha)
        val pedido = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(rede.build())
            .build()

        conexaoPendente = result
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (callbackRede !== this) return
                // Sem isto o tráfego sairia pelos dados móveis.
                val ok = connectivity.bindProcessToNetwork(network)
                val r = conexaoPendente
                conexaoPendente = null
                if (ok) r?.success(true) else r?.error("FALHA", "Rede não vinculada.", null)
            }

            override fun onUnavailable() {
                if (callbackRede !== this) return
                val r = conexaoPendente
                conexaoPendente = null
                liberarRede()
                r?.error("NAO_CONECTOU", null, null)
            }

            override fun onLost(network: Network) {
                if (callbackRede === this) connectivity.bindProcessToNetwork(null)
            }
        }
        callbackRede = callback
        try {
            connectivity.requestNetwork(pedido, callback, principal, limiteMs)
        } catch (e: Exception) {
            conexaoPendente = null
            callbackRede = null
            throw e
        }
    }

    /** Usa o Wi-Fi ao qual o usuário se conectou pelas configurações. */
    @Suppress("DEPRECATION")
    private fun usarWifiAtual(): Boolean {
        val rede = connectivity.allNetworks.firstOrNull {
            connectivity.getNetworkCapabilities(it)
                ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        } ?: return false
        return connectivity.bindProcessToNetwork(rede)
    }

    private fun liberarRede() {
        val callback = callbackRede
        callbackRede = null
        conexaoPendente?.error("CANCELADO", null, null)
        conexaoPendente = null
        connectivity.bindProcessToNetwork(null)
        if (callback != null) {
            try {
                connectivity.unregisterNetworkCallback(callback)
            } catch (_: IllegalArgumentException) {
                // Já havia sido removido pelo sistema.
            }
        }
    }

    override fun onDestroy() {
        principal.removeCallbacksAndMessages(null)
        liberarRede()
        super.onDestroy()
    }

    companion object {
        /** Deixado pela [ReceberActivity]; Uri.EMPTY quando veio sem arquivo. */
        var compartilhado: Uri? = null

        private const val CODIGO_PERMISSAO = 7001
        private const val CODIGO_ARQUIVO = 7002

        // A maior flash comum da ESP32 tem 4 MB.
        private const val LIMITE_ARQUIVO = 4L * 1024 * 1024
    }
}
