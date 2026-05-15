// lib/features/search/presentation/widgets/user_tile.dart

import 'package:flutter/material.dart';
import 'package:tabuapp/features/search/domain/entities/user_search.dart';

/// Widget que exibe um usuário nos resultados de busca.
///
/// Responsabilidade: Renderizar um item de usuário na lista de resultados.
/// Recebe a entidade de domínio e um callback de tap.
/// Não conhece BLoC, Firebase ou lógica de negócio.
class UserTile extends StatelessWidget {
  final UserSearchEntity user;
  final VoidCallback? onTap;

  /// Distância em km para exibir (opcional, apenas no modo proximidade).
  final double? distanceKm;

  const UserTile({
    super.key,
    required this.user,
    this.onTap,
    this.distanceKm,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        radius: 24,
        backgroundImage:
            user.avatar.isNotEmpty ? NetworkImage(user.avatar) : null,
        child: user.avatar.isEmpty
            ? Text(
                user.name.isNotEmpty ? user.name[0].toUpperCase() : '?',
                style: const TextStyle(fontWeight: FontWeight.bold),
              )
            : null,
      ),
      title: Text(
        user.name,
        style: const TextStyle(fontWeight: FontWeight.w600),
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (user.bio.isNotEmpty)
            Text(
              user.bio,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          if (user.hasLocation || distanceKm != null)
            Row(
              children: [
                const Icon(Icons.location_on, size: 12),
                const SizedBox(width: 2),
                Text(
                  distanceKm != null
                      ? '${distanceKm!.toStringAsFixed(1)} km'
                      : user.formattedLocation,
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${user.followersCount}',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const Text('seguidores', style: TextStyle(fontSize: 10)),
        ],
      ),
    );
  }
}