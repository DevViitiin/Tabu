// lib/services/services_app/cloudinary_service.dart
//
// Serviço de upload para Cloudinary.
// Usa Unsigned Upload (sem backend próprio). Configure as variáveis abaixo
// com as credenciais do seu Cloudinary Dashboard.
//
// Dependências necessárias no pubspec.yaml:
//   http: ^1.2.0   (ou a versão mais recente)

import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

// ─── Configuração ────────────────────────────────────────────────────────────
// Substitua pelos valores do seu Cloudinary Dashboard:
//   Settings → Upload → Upload presets  (crie um preset "unsigned")
const _kCloudName   = 'dc09lenom';   // ex: 'myapp123'
const _kUploadPreset = 'ml_default'; // ex: 'ml_default'
// ─────────────────────────────────────────────────────────────────────────────

enum CloudinaryResourceType { image, video, raw }

extension _CloudinaryResourceTypeExt on CloudinaryResourceType {
  String get value {
    switch (this) {
      case CloudinaryResourceType.image: return 'image';
      case CloudinaryResourceType.video: return 'video';
      case CloudinaryResourceType.raw:   return 'raw';
    }
  }
}

class CloudinaryService {
  CloudinaryService._();
  static final CloudinaryService instance = CloudinaryService._();

  // ──────────────────────────────────────────────────────────────────────────
  /// Faz upload de [file] para o Cloudinary.
  ///
  /// Parâmetros:
  /// - [file]         : arquivo local a enviar
  /// - [resourceType] : image | video | raw
  /// - [folder]       : pasta no Cloudinary (ex: 'posts/uid123')
  /// - [publicId]     : nome do arquivo sem extensão (opcional)
  /// - [onProgress]   : callback com progresso de 0.0 a 1.0
  ///
  /// Retorna a URL segura (https) do arquivo enviado, ou null em caso de erro.
  // ──────────────────────────────────────────────────────────────────────────
  Future<String?> uploadFile({
    required File file,
    required CloudinaryResourceType resourceType,
    required String folder,
    String? publicId,
    void Function(double progress)? onProgress,
  }) async {
    try {
      final uri = Uri.parse(
        'https://api.cloudinary.com/v1_1/$_kCloudName/${resourceType.value}/upload',
      );

      final req = http.MultipartRequest('POST', uri);

      // Campos obrigatórios para upload unsigned
      req.fields['upload_preset'] = _kUploadPreset;
      req.fields['folder']        = folder;
      if (publicId != null && publicId.isNotEmpty) {
        req.fields['public_id'] = publicId;
      }

      // Arquivo
      final multipartFile = await http.MultipartFile.fromPath(
        'file',
        file.path,
      );
      req.files.add(multipartFile);

      // Envia com acompanhamento de progresso
      final streamedResponse = await req.send();

      // Acompanha progresso de upload via bytes enviados
      int bytesSent    = 0;
      final totalBytes = streamedResponse.contentLength ?? 0;
      final bodyBytes  = <int>[];

      await for (final chunk in streamedResponse.stream) {
        bodyBytes.addAll(chunk);
        bytesSent += chunk.length;
        if (onProgress != null && totalBytes > 0) {
          onProgress((bytesSent / totalBytes).clamp(0.0, 1.0));
        }
      }

      if (streamedResponse.statusCode != 200) {
        debugPrint('[Cloudinary] Erro HTTP ${streamedResponse.statusCode}: '
            '${utf8.decode(bodyBytes)}');
        return null;
      }

      final json = jsonDecode(utf8.decode(bodyBytes)) as Map<String, dynamic>;
      final url  = json['secure_url'] as String?;

      if (url == null || url.isEmpty) {
        debugPrint('[Cloudinary] secure_url ausente na resposta: $json');
        return null;
      }

      // Garante progresso 100% ao concluir
      onProgress?.call(1.0);
      debugPrint('[Cloudinary] Upload concluído: $url');
      return url;
    } catch (e, st) {
      debugPrint('[Cloudinary] Exceção no upload: $e\n$st');
      return null;
    }
  }

  // ──────────────────────────────────────────────────────────────────────────
  /// Versão de conveniência para upload de bytes (ex: thumbnail watermarkada).
  ///
  /// Salva os bytes em um arquivo temporário e chama [uploadFile].
  // ──────────────────────────────────────────────────────────────────────────
  Future<String?> uploadBytes({
    required Uint8List bytes,
    required String filename,
    required CloudinaryResourceType resourceType,
    required String folder,
    String? publicId,
    void Function(double progress)? onProgress,
  }) async {
    // Grava em temp para reutilizar uploadFile (suporta progresso real)
    final tmpDir  = Directory.systemTemp;
    final tmpFile = File('${tmpDir.path}/$filename');
    try {
      await tmpFile.writeAsBytes(bytes);
      return await uploadFile(
        file: tmpFile,
        resourceType: resourceType,
        folder: folder,
        publicId: publicId,
        onProgress: onProgress,
      );
    } finally {
      try { tmpFile.deleteSync(); } catch (_) {}
    }
  }
}