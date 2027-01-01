# Leitura

App Android (Flutter) para ler livros em EPUB e PDF e registrar a leitura.

- **Instalar:** [Releases → app-latest](../../releases/tag/app-latest) → `Leitura.apk`. Cada versão nova instala por cima da anterior.
- **Os livros ficam só no aparelho.** Desinstalar o app apaga os livros e o ponto em que você parou.
- **Entrar:** Leo ou Fran, com PIN de 4 números. No primeiro acesso, ou para redefinir um PIN esquecido, peça ao Claude
  (conector Saúde): "gera um convite de leitura para a Fran". O código vale por 24 h e uma vez só.
- Livros com proteção de loja (DRM) não abrem.

## Como funciona

| Pasta | O que é |
|---|---|
| `app/lib/epub` | Converte o EPUB uma vez, ao importar, em blocos de texto e imagem, e divide em páginas do tamanho da tela |
| `app/lib/dados` | Estante, ajustes e posição de leitura (um JSON e uma pasta por livro) |
| `app/lib/ui` | Entrada, estante, leitores de EPUB e PDF e progresso |

A posição no EPUB é contada em caracteres desde o começo do livro. Por isso trocar a letra, o espaçamento ou girar a tela
não muda o lugar. Uma página de EPUB são 1.500 caracteres; no PDF, é a página real.

## Registro de leitura

- `cronometro.dart` mede a sessão: conta com o app na tela e até 3 minutos depois do último toque. Página vista por menos de
  3 segundos é folheada, não lida. À meia-noite (Brasília) começa outra sessão.
- `registro.dart` guarda tudo no aparelho e faz as contas da tela de progresso, com ou sem internet.
- `sincronizador.dart` envia o que falta. Cada sessão tem um id único: reenviar não duplica.
- O servidor fica no Worker do [Saúde](https://github.com/LeoLira1/Saude) (`worker/src/leitura.ts`). Nenhuma senha vai no APK: cada
  aparelho recebe um acesso próprio depois do PIN. Os arquivos dos livros nunca saem do aparelho; só o texto que a pessoa marcar.
- Cada pessoa tem a própria pasta no aparelho (`pessoas/leo`, `pessoas/fran`).

## Marcações

- Selecionar e tocar no marcador salva a palavra (até 3) ou o trecho, com a frase em volta (`marcacao.dart`). O Claude lê pelo conector
  Saúde e explica. Tocar no sublinhado mostra "Remover".
- No EPUB, arrastar a alça além do fim do texto vira a página e a seleção continua.
- O lugar é a posição no texto. No EPUB, caracteres desde o começo do livro; no PDF, página × 100.000 + letra da página.
- Ficam em `registro.json` e vão na mesma sincronização das leituras. Ao contrário do resto do livro, o texto marcado vai para o servidor.

## APK

Cada push em `app/` roda `.github/workflows/app.yml`: testa, gera o APK e, na branch `main`, publica em Releases.

O secret `APK_CHAVE` (Settings → Secrets and variables → Actions) guarda a assinatura, no formato `senha:chave em base64`.
Sem ele o APK não é publicado. Guarde uma cópia: com outra chave, o Android só instala a atualização depois de desinstalar o app.

## Desenvolvimento

```bash
cd app && flutter test && flutter analyze
FOTOS=/tmp/fotos flutter test test/telas_test.dart   # grava imagens das telas
```
