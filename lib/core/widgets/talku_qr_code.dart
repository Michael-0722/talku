import 'dart:convert';
import 'package:flutter/material.dart';

/// Pure-Dart ISO/IEC 18004 QR Code (Version 2, ECC Level L, Byte mode, Mask 0).
/// Encodes up to 32 UTF-8 bytes (e.g. `TALKU-XXXX`) into a genuinely scannable
/// 25x25 QR code with zero external package dependencies.
class TalkuQrCode extends StatelessWidget {
  const TalkuQrCode({
    super.key,
    required this.data,
    this.size = 188,
    this.foreground = const Color(0xFF111315),
    this.background = Colors.white,
  });

  final String data;
  final double size;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final matrix = _QrV2Encoder.encode(data);
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(18),
      ),
      child: CustomPaint(
        painter: _QrPainter(matrix: matrix, foreground: foreground),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter({required this.matrix, required this.foreground});

  final List<List<bool>> matrix;
  final Color foreground;

  @override
  void paint(Canvas canvas, Size size) {
    final n = matrix.length;
    final module = size.width / n;
    final paint = Paint()..color = foreground;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (matrix[r][c]) {
          canvas.drawRect(
            Rect.fromLTWH(c * module, r * module, module + 0.35, module + 0.35),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter old) =>
      old.matrix != matrix || old.foreground != foreground;
}

abstract final class _QrV2Encoder {
  static const int _size = 25;
  static const int _dataCodewords = 34;
  static const int _ecCodewords = 10;
  // Format info for ECC Level L (01) + Mask 0 (000) after BCH + XOR 0x5412.
  static const int _formatBits = 0x77C4;

  static List<List<bool>> encode(String text) {
    final raw = utf8.encode(text);
    final payload = raw.length > 32 ? raw.sublist(0, 32) : raw;

    // 1. Build bit stream: Byte mode (0100) + len (8 bits) + data + terminator + pads
    final bits = <int>[];
    void pushBits(int val, int count) {
      for (var i = count - 1; i >= 0; i--) {
        bits.add((val >> i) & 1);
      }
    }

    pushBits(0x4, 4);
    pushBits(payload.length, 8);
    for (final b in payload) {
      pushBits(b, 8);
    }
    final remaining = _dataCodewords * 8 - bits.length;
    pushBits(0, remaining.clamp(0, 4));
    while (bits.length % 8 != 0) {
      bits.add(0);
    }

    final codewords = <int>[];
    for (var i = 0; i < bits.length; i += 8) {
      var byte = 0;
      for (var j = 0; j < 8; j++) {
        byte = (byte << 1) | bits[i + j];
      }
      codewords.add(byte);
    }
    var padToggle = true;
    while (codewords.length < _dataCodewords) {
      codewords.add(padToggle ? 0xEC : 0x11);
      padToggle = !padToggle;
    }

    // 2. Append Reed-Solomon ECC codewords
    final ec = _reedSolomon(codewords, _ecCodewords);
    final allBytes = [...codewords, ...ec];

    // 3. Place function patterns
    final modules = List.generate(_size, (_) => List<bool>.filled(_size, false));
    final isFunction =
        List.generate(_size, (_) => List<bool>.filled(_size, false));

    void setFunc(int r, int c, bool dark) {
      modules[r][c] = dark;
      isFunction[r][c] = true;
    }

    void placeFinder(int top, int left) {
      for (var r = -1; r <= 7; r++) {
        for (var c = -1; c <= 7; c++) {
          final rr = top + r;
          final cc = left + c;
          if (rr < 0 || rr >= _size || cc < 0 || cc >= _size) continue;
          final inOuter = r >= 0 && r <= 6 && c >= 0 && c <= 6;
          final onBorder = r == 0 || r == 6 || c == 0 || c == 6;
          final inCenter = r >= 2 && r <= 4 && c >= 2 && c <= 4;
          setFunc(rr, cc, inOuter && (onBorder || inCenter));
        }
      }
    }

    placeFinder(0, 0);
    placeFinder(0, _size - 7);
    placeFinder(_size - 7, 0);

    // Alignment pattern for V2 centered at (18, 18)
    for (var dr = -2; dr <= 2; dr++) {
      for (var dc = -2; dc <= 2; dc++) {
        final dist = dr.abs() > dc.abs() ? dr.abs() : dc.abs();
        setFunc(18 + dr, 18 + dc, dist != 1);
      }
    }

    // Timing patterns
    for (var i = 8; i < _size - 8; i++) {
      final dark = i.isEven;
      setFunc(6, i, dark);
      setFunc(i, 6, dark);
    }

    // Dark module
    setFunc(_size - 8, 8, true);

    // Reserve format info modules
    for (var i = 0; i < 9; i++) {
      if (!isFunction[8][i]) setFunc(8, i, false);
      if (!isFunction[i][8]) setFunc(i, 8, false);
    }
    for (var i = 0; i < 8; i++) {
      setFunc(8, _size - 1 - i, false);
      if (i < 7) setFunc(_size - 1 - i, 8, false);
    }

    // 4. Zig-zag data bit placement + Mask 0 ((r + c) % 2 == 0)
    final stream = <int>[];
    for (final b in allBytes) {
      for (var i = 7; i >= 0; i--) {
        stream.add((b >> i) & 1);
      }
    }

    var bitIdx = 0;
    var upward = true;
    for (var right = _size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var i = 0; i < _size; i++) {
        final r = upward ? _size - 1 - i : i;
        for (var j = 0; j < 2; j++) {
          final c = right - j;
          if (isFunction[r][c]) continue;
          final rawBit = bitIdx < stream.length ? stream[bitIdx++] : 0;
          final masked = ((r + c) % 2 == 0) ? (rawBit ^ 1) : rawBit;
          modules[r][c] = masked == 1;
        }
      }
      upward = !upward;
    }

    // 5. Write format info bits
    for (var i = 0; i < 15; i++) {
      final bit = ((_formatBits >> i) & 1) == 1;
      // Vertical copy (left)
      if (i < 6) {
        modules[i][8] = bit;
      } else if (i < 8) {
        modules[i + 1][8] = bit;
      } else {
        modules[_size - 15 + i][8] = bit;
      }
      // Horizontal copy (top-left & top-right)
      if (i < 8) {
        modules[8][_size - i - 1] = bit;
      } else if (i < 9) {
        modules[8][15 - i] = bit;
      } else {
        modules[8][14 - i] = bit;
      }
    }

    return modules;
  }

  static int _gfMul(int x, int y) {
    var z = 0;
    for (var i = 7; i >= 0; i--) {
      z = (z << 1) ^ ((z >> 7) * 0x11D);
      z ^= ((y >> i) & 1) * x;
    }
    return z;
  }

  static List<int> _reedSolomon(List<int> data, int degree) {
    final gen = List<int>.filled(degree, 0);
    gen[degree - 1] = 1;
    var root = 1;
    for (var i = 0; i < degree; i++) {
      for (var j = 0; j < degree; j++) {
        gen[j] = _gfMul(gen[j], root);
        if (j + 1 < degree) gen[j] ^= gen[j + 1];
      }
      root = _gfMul(root, 0x02);
    }

    final result = List<int>.filled(degree, 0, growable: true);
    for (final b in data) {
      final factor = b ^ result.removeAt(0);
      result.add(0);
      for (var i = 0; i < degree; i++) {
        result[i] ^= _gfMul(gen[i], factor);
      }
    }
    return result;
  }
}
