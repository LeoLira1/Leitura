import 'package:material_ui/material_ui.dart';

import 'dados/estante.dart';
import 'ui/tela_estante.dart';
import 'ui/tema.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Capas e ilustrações: no máximo 40 MB na memória, para aparelhos simples.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024;
  runApp(AppLeitura(estante: await Estante.abrir()));
}

class AppLeitura extends StatelessWidget {
  const AppLeitura({super.key, required this.estante});
  final Estante estante;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Leitura',
        debugShowCheckedModeBanner: false,
        theme: temaApp(),
        home: TelaEstante(estante: estante),
      );
}
