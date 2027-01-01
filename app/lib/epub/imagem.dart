import 'dart:typed_data';

/// Largura, altura e extensão de PNG, JPEG, GIF, WebP e BMP, lendo só o cabeçalho. Null = formato que o Android não desenha.
({int largura, int altura, String ext})? medirImagem(Uint8List b) {
  if (b.length < 30) return null;
  final d = ByteData.sublistView(b);
  ({int largura, int altura, String ext})? ok(int w, int h, String ext) => w > 0 && h > 0 ? (largura: w, altura: h, ext: ext) : null;
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return ok(d.getUint32(16), d.getUint32(20), 'png');
  if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) return ok(d.getUint16(6, Endian.little), d.getUint16(8, Endian.little), 'gif');
  if (b[0] == 0x42 && b[1] == 0x4D) return ok(d.getInt32(18, Endian.little), d.getInt32(22, Endian.little).abs(), 'bmp');
  if (String.fromCharCodes(b, 0, 4) == 'RIFF' && String.fromCharCodes(b, 8, 12) == 'WEBP') {
    switch (String.fromCharCodes(b, 12, 16)) {
      case 'VP8 ':
        return ok(d.getUint16(26, Endian.little) & 0x3FFF, d.getUint16(28, Endian.little) & 0x3FFF, 'webp');
      case 'VP8L':
        final v = d.getUint32(21, Endian.little);
        return ok((v & 0x3FFF) + 1, ((v >> 14) & 0x3FFF) + 1, 'webp');
      case 'VP8X':
        int u24(int i) => b[i] | b[i + 1] << 8 | b[i + 2] << 16;
        return ok(u24(24) + 1, u24(27) + 1, 'webp');
    }
    return null;
  }
  if (b[0] == 0xFF && b[1] == 0xD8) {
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final m = b[i + 1];
      if (m == 0xFF) {
        i++;
      } else if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
        return ok(d.getUint16(i + 7), d.getUint16(i + 5), 'jpg');
      } else if (m == 0x01 || (m >= 0xD0 && m <= 0xD9)) {
        i += 2;
      } else {
        i += 2 + d.getUint16(i + 2);
      }
    }
  }
  return null;
}
