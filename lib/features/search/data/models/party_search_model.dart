// lib/features/search/data/models/party_search_model.dart

import 'package:tabuapp/features/search/domain/entities/party_search.dart';


/// Model que representa uma festa nos resultados de busca.
/// 
/// Responsabilidade: Conversão entre dados externos (Firebase) e entidade de domínio.
class PartySearchModel extends PartySearchEntity {
  const PartySearchModel({
    required super.id,
    required super.nome,
    super.descricao,
    required super.dataInicio,
    required super.dataFim,
    super.local,
    super.bairro,
    super.cidade,
    super.estado,
    super.bannerUrl,
    required super.creatorId,
    required super.creatorName,
    required super.interessados,
    required super.confirmados,
    required super.commentCount,
    super.latitude,
    super.longitude,
  });

  /// Cria um modelo a partir de dados do Firebase.
  /// 
  /// [id]: ID da festa (vem da chave do Map)
  /// [json]: Map com os dados do Firebase
  factory PartySearchModel.fromFirebase(String id, Map<String, dynamic> json) {
    // Parse de timestamps
    final dataInicio = json['data_inicio'] != null
        ? DateTime.fromMillisecondsSinceEpoch(json['data_inicio'] as int)
        : DateTime.now();

    final dataFim = json['data_fim'] != null
        ? DateTime.fromMillisecondsSinceEpoch(json['data_fim'] as int)
        : dataInicio.add(const Duration(hours: 6));

    // Conta interessados e confirmados
    final interessadosMap = json['interessados'];
    final confirmadosMap = json['confirmados'];
    final comentariosMap = json['comentarios'];

    return PartySearchModel(
      id: id,
      nome: json['nome'] as String? ?? '',
      descricao: json['descricao'] as String?,
      dataInicio: dataInicio,
      dataFim: dataFim,
      local: json['local'] as String?,
      bairro: json['bairro'] as String?,
      cidade: json['cidade'] as String?,
      estado: json['estado'] as String?,
      bannerUrl: json['banner_url'] as String?,
      creatorId: json['creator_id'] as String? ?? '',
      creatorName: json['creator_name'] as String? ?? '',
      interessados: interessadosMap is Map ? interessadosMap.length : 0,
      confirmados: confirmadosMap is Map ? confirmadosMap.length : 0,
      commentCount: comentariosMap is Map ? comentariosMap.length : 0,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
    );
  }

  /// Converte o modelo para JSON.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'nome': nome,
      'descricao': descricao,
      'data_inicio': dataInicio.millisecondsSinceEpoch,
      'data_fim': dataFim.millisecondsSinceEpoch,
      'local': local,
      'bairro': bairro,
      'cidade': cidade,
      'estado': estado,
      'banner_url': bannerUrl,
      'creator_id': creatorId,
      'creator_name': creatorName,
      'interessados': interessados,
      'confirmados': confirmados,
      'comment_count': commentCount,
      'latitude': latitude,
      'longitude': longitude,
    };
  }

  /// Cria um modelo a partir de JSON.
  factory PartySearchModel.fromJson(Map<String, dynamic> json) {
    return PartySearchModel(
      id: json['id'] as String,
      nome: json['nome'] as String,
      descricao: json['descricao'] as String?,
      dataInicio: DateTime.fromMillisecondsSinceEpoch(json['data_inicio'] as int),
      dataFim: DateTime.fromMillisecondsSinceEpoch(json['data_fim'] as int),
      local: json['local'] as String?,
      bairro: json['bairro'] as String?,
      cidade: json['cidade'] as String?,
      estado: json['estado'] as String?,
      bannerUrl: json['banner_url'] as String?,
      creatorId: json['creator_id'] as String,
      creatorName: json['creator_name'] as String,
      interessados: json['interessados'] as int,
      confirmados: json['confirmados'] as int,
      commentCount: json['comment_count'] as int,
      latitude: json['latitude'] as double?,
      longitude: json['longitude'] as double?,
    );
  }

  /// Converte para a entidade de domínio.
  PartySearchEntity toEntity() => this;

  /// Cria uma cópia com valores modificados.
  PartySearchModel copyWith({
    String? id,
    String? nome,
    String? descricao,
    DateTime? dataInicio,
    DateTime? dataFim,
    String? local,
    String? bairro,
    String? cidade,
    String? estado,
    String? bannerUrl,
    String? creatorId,
    String? creatorName,
    int? interessados,
    int? confirmados,
    int? commentCount,
    double? latitude,
    double? longitude,
  }) {
    return PartySearchModel(
      id: id ?? this.id,
      nome: nome ?? this.nome,
      descricao: descricao ?? this.descricao,
      dataInicio: dataInicio ?? this.dataInicio,
      dataFim: dataFim ?? this.dataFim,
      local: local ?? this.local,
      bairro: bairro ?? this.bairro,
      cidade: cidade ?? this.cidade,
      estado: estado ?? this.estado,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      creatorId: creatorId ?? this.creatorId,
      creatorName: creatorName ?? this.creatorName,
      interessados: interessados ?? this.interessados,
      confirmados: confirmados ?? this.confirmados,
      commentCount: commentCount ?? this.commentCount,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
    );
  }
}