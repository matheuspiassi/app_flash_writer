package com.radcom.app_flash_writer

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle

/**
 * Porta de entrada do Compartilhar. Repassa o arquivo à [MainActivity] e some.
 *
 * Fica separada porque o Android guarda o Intent que abriu uma tela e o repete
 * ao reabrir o app, o que faria um arquivo antigo "chegar" de novo.
 */
class ReceberActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uri = if (intent.action == Intent.ACTION_VIEW) {
            intent.data
        } else if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
        val abrir = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        MainActivity.compartilhado = uri ?: Uri.EMPTY
        try {
            if (uri?.scheme == "content") {
                // Estende à MainActivity a permissão de leitura recebida.
                startActivity(
                    Intent(abrir)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        .apply { clipData = ClipData.newRawUri(null, uri) }
                )
            } else {
                startActivity(abrir)
            }
        } catch (e: SecurityException) {
            MainActivity.compartilhado = Uri.EMPTY
            startActivity(abrir)
        }
        finish()
    }
}
