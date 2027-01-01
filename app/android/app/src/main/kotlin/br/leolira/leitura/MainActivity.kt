package br.leolira.leitura

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Mantém a tela acesa enquanto a pessoa lê (ver lib/ui/tela_acesa.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "br.leolira.leitura/tela").setMethodCallHandler { chamada, resposta ->
            if (chamada.method == "manterAcesa") {
                if (chamada.arguments == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                resposta.success(null)
            } else {
                resposta.notImplemented()
            }
        }
    }
}
