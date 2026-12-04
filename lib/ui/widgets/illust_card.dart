import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/client.dart';
import '../../state/app_state.dart';
import '../../models/illust.dart';
import '../theme.dart';

class IllustCard extends StatelessWidget {
  final Illust illust;
  final VoidCallback? onTap;
  final bool showUser;

  const IllustCard({
    super.key,
    required this.illust,
    this.onTap,
    this.showUser = true,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final client = context.read<PixivClient>();
    final saved = state.isBookmarked(illust);
    return GestureDetector(
      onTap: onTap,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                AspectRatio(
                  aspectRatio: 0.8,
                  child: CachedNetworkImage(
                    imageUrl: illust.image.bestThumb,
                    httpHeaders: client.imageHeaders(),
                    fit: BoxFit.cover,
                    placeholder: (_, __) => Container(color: AppTheme.divider),
                    errorWidget: (_, __, ___) => Container(
                      color: AppTheme.divider,
                      child: const Icon(Icons.broken_image, color: AppTheme.subtext),
                    ),
                  ),
                ),
                if (illust.pageCount > 1)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text('${illust.pageCount}',
                          style: const TextStyle(color: Colors.white, fontSize: 11)),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    illust.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.text),
                  ),
                  if (showUser && illust.user != null) ...[
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 9,
                          backgroundImage: illust.user!.profileImage != null
                              ? CachedNetworkImageProvider(
                                  illust.user!.profileImage!,
                                  headers: client.imageHeaders(),
                                )
                              : null,
                          backgroundColor: AppTheme.divider,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            illust.user!.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 10, color: AppTheme.subtext),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => state.toggleBookmark(illust),
                          child: Icon(
                            saved ? Icons.favorite : Icons.favorite_border,
                            size: 14,
                            color: saved ? Colors.pink : AppTheme.subtext,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
