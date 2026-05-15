// lib/services/services_app/videos_trim_service.dart
//
// Corta vídeos RAPIDAMENTE usando FFmpeg (sem recodificação).
//
// USO:
//   final trimmed = await VideoTrimService.trim(
//     file:       File('/path/to/video.mp4'),
//     maxSeconds: 15,
//   );

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:video_compress/video_compress.dart';

class VideoTrimService {
  VideoTrimService._();

  /// Corta [file] para no máximo [maxSeconds] segundos usando FFmpeg.
  ///
  /// ⚡ MUITO RÁPIDO: usa `-c copy` (remux sem recodificação).
  /// Tempo médio: 1-3 segundos para vídeos de 30s.
  static Future<File> trim({
    required File file,
    required int maxSeconds,
  }) async {
    // ── 1. Verifica duração atual ───────────────────────────────────────────
    final info = await VideoCompress.getMediaInfo(file.path);
    final durationMs = (info.duration ?? 0).toDouble();
    final durationSec = (durationMs / 1000).ceil();

    if (durationSec <= maxSeconds) {
      debugPrint(
          '[VideoTrim] Vídeo já está dentro do limite (${durationSec}s ≤ ${maxSeconds}s). Pulando corte.');
      return file;
    }

    debugPrint(
        '[VideoTrim] Cortando vídeo de ${durationSec}s → ${maxSeconds}s com FFmpeg…');

    // ── 2. Prepara caminho de saída ─────────────────────────────────────────
    final tmp = await getTemporaryDirectory();
    final outputPath =
        '${tmp.path}/trimmed_${DateTime.now().millisecondsSinceEpoch}.mp4';

    // ── 3. Comando FFmpeg otimizado ─────────────────────────────────────────
    // -i: input file
    // -t: duração máxima (em segundos)
    // -c copy: copia streams sem recodificar (EXTREMAMENTE RÁPIDO)
    // -avoid_negative_ts make_zero: corrige timestamps
    final command =
        '-y -i "${file.path}" -t $maxSeconds -c copy -avoid_negative_ts make_zero "$outputPath"';

    debugPrint('[VideoTrim] Comando FFmpeg: $command');

    // ── 4. Executa FFmpeg ───────────────────────────────────────────────────
    try {
      final session = await FFmpegKit.execute(command);
      final returnCode = await session.getReturnCode();

      if (!ReturnCode.isSuccess(returnCode)) {
        final output = await session.getOutput();
        final failStackTrace = await session.getFailStackTrace();
        throw VideoTrimException('FFmpeg falhou ao cortar vídeo.\n'
            'Código: $returnCode\n'
            'Output: ${output ?? "N/A"}\n'
            'Stack: ${failStackTrace ?? "N/A"}');
      }

      // ── 5. Valida arquivo de saída ──────────────────────────────────────────
      final out = File(outputPath);
      if (!out.existsSync()) {
        throw VideoTrimException(
            'Arquivo cortado não foi criado em "$outputPath".');
      }

      final size = await out.length();
      if (size == 0) {
        throw VideoTrimException('Arquivo cortado está vazio (0 bytes).');
      }

      debugPrint(
          '[VideoTrim] ✅ Cortado com sucesso: $outputPath (${(size / 1024 / 1024).toStringAsFixed(2)} MB)');

      return out;
    } catch (e) {
      // Limpa arquivo de saída se algo deu errado
      try {
        final out = File(outputPath);
        if (out.existsSync()) out.deleteSync();
      } catch (_) {}

      throw VideoTrimException('Erro ao cortar vídeo: $e');
    }
  }

  /// Comprime E corta em um único comando FFmpeg (ultrarrápido)
  static Future<File> trimAndCompress({
    required File file,
    required int maxSeconds,
    int crf = 28, // 23=alta qualidade, 28=balanceado, 32=menor arquivo
    String scale = '720', // altura máxima em px (720p)
  }) async {
    final tmp = await getTemporaryDirectory();
    final outputPath =
        '${tmp.path}/ready_${DateTime.now().millisecondsSinceEpoch}.mp4';

    // Um único comando: corta + reduz resolução + comprime
    // -vf scale=-2:720 → mantém aspect ratio, altura máx 720p
    // -crf 28 → qualidade (menor = melhor, mais lento)
    // -preset ultrafast → prioriza velocidade máxima
    // -movflags +faststart → otimiza para streaming
    final command = '-y -i "${file.path}" '
        '-t $maxSeconds '
        '-vf "scale=-2:$scale" '
        '-c:v libx264 -crf $crf -preset ultrafast '
        '-c:a aac -b:a 96k '
        '-movflags +faststart '
        '"$outputPath"';

    final session = await FFmpegKit.execute(command);
    final returnCode = await session.getReturnCode();

    if (!ReturnCode.isSuccess(returnCode)) {
      throw VideoTrimException('FFmpeg falhou: ${await session.getOutput()}');
    }

    final out = File(outputPath);
    if (!out.existsSync() || await out.length() == 0) {
      throw VideoTrimException('Arquivo de saída inválido.');
    }

    return out;
  }

  /// Cancela todas as sessões FFmpeg em andamento
  static Future<void> cancelCompression() async {
    try {
      await FFmpegKit.cancel();
      debugPrint('[VideoTrim] Todas as sessões FFmpeg canceladas.');
    } catch (e) {
      debugPrint('[VideoTrim] Erro ao cancelar FFmpeg: $e');
    }
  }
}

class VideoTrimException implements Exception {
  final String message;
  const VideoTrimException(this.message);

  @override
  String toString() => 'VideoTrimException: $message';
}
