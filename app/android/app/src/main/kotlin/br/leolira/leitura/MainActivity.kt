package br.leolira.leitura

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Mantém a tela acesa enquanto a pessoa lê (ver lib/ui/tela_acesa.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "br.leolira.leitura/tela").setMethodCallHandler { chamada, resposta ->
            when (chamada.method) {
                "manterAcesa" -> {
                    if (chamada.arguments == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    resposta.success(null)
                }
                "traduzir" -> resposta.success(traduzir(chamada.arguments as String))
                else -> resposta.notImplemented()
            }
        }
    }

    /** Abre a janelinha do Google Tradutor por cima do livro; sem o app, abre o site. */
    private fun traduzir(texto: String): Boolean {
        val janela = Intent(Intent.ACTION_PROCESS_TEXT)
            .setType("text/plain")
            .setPackage("com.google.android.apps.translate")
            .putExtra(Intent.EXTRA_PROCESS_TEXT, texto)
            .putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true)
        // O site recebe o texto no endereço, que tem tamanho limitado.
        val site = Uri.parse("https://translate.google.com/").buildUpon()
            .appendQueryParameter("sl", "auto")
            .appendQueryParameter("tl", "pt")
            .appendQueryParameter("op", "translate")
            .appendQueryParameter("text", texto.take(1500))
            .build()
        for (i in listOf(janela, Intent(Intent.ACTION_VIEW, site))) {
            try {
                @Suppress("DEPRECATION")
                startActivityForResult(i, 4711)
                return true
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
        return false
    }
}
