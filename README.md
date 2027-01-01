# Leitura

App Android (Flutter) para ler livros em EPUB e PDF e registrar a leitura.

- **Instalar:** [Releases → app-latest](../../releases/tag/app-latest) → `Leitura.apk`. Cada versão nova instala por cima da anterior.
- **Os livros ficam só no aparelho.** Desinstalar o app apaga os livros e o ponto em que você parou.
- Livros com proteção de loja (DRM) não abrem.

## Como funciona

| Pasta | O que é |
|---|---|
| `app/lib/epub` | Converte o EPUB uma vez, ao importar, em blocos de texto e imagem, e divide em páginas do tamanho da tela |
| `app/lib/dados` | Estante, ajustes e posição de leitura (um JSON e uma pasta por livro) |
| `app/lib/ui` | Estante, leitor de EPUB e leitor de PDF |

A posição no EPUB é contada em caracteres desde o começo do livro. Por isso trocar a letra, o espaçamento ou girar a tela
não muda o lugar. Uma página de EPUB são 1.500 caracteres; no PDF, é a página real.

## APK

Cada push em `app/` roda `.github/workflows/app.yml`: testa, gera o APK e, na branch `main`, publica em Releases.

O secret `APK_CHAVE` (Settings → Secrets and variables → Actions) guarda a assinatura, no formato `senha:chave em base64`.
Sem ele o APK não é publicado. Guarde uma cópia: com outra chave, o Android só instala a atualização depois de desinstalar o app.

## Desenvolvimento

```bash
cd app && flutter test && flutter analyze
FOTOS=/tmp/fotos flutter test test/telas_test.dart   # grava imagens das telas
```
