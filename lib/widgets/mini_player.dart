import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../design/motion.dart';
import '../player_session.dart';
import '../theme.dart';
import 'common.dart';
import 'primitives/spring_tap.dart';

class MiniPlayerBar extends StatelessWidget {
  final VoidCallback onExpand;
  const MiniPlayerBar({super.key, required this.onExpand});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<PlayerSession>();
    if (!session.minimized || session.item == null)
      return const SizedBox.shrink();
    // Hide while another full page (Watch page, Detail, Player) is on top of
    // the shell, so an inline player never appears together with this bar.
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return const SizedBox.shrink();
    final item = session.item!;
    final calm = MotionScope.calmOf(context);
    // The bar mounts only while minimized, so this tween plays every time it
    // appears: a spring-ish shrink-in from the bottom edge.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: calm ? Duration.zero : MotionTokens.spatialDefault.duration,
      curve: MotionTokens.spatialDefault.curve,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 24 * (1 - t)),
          child: Transform.scale(
            scale: .94 + .06 * t,
            alignment: Alignment.bottomCenter,
            child: child,
          ),
        ),
      ),
      child: Semantics(
        label: 'Now playing: ${item.title}',
        hint: 'Open the player',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
          child: SpringTap(
            onTap: onExpand,
            ringRadius: BorderRadius.circular(18),
            pressedScale: .98,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.surface2,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white.withValues(alpha: .06)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .4),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 84,
                      height: 48,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          NetImage(
                            item.poster,
                            fallback: Icons.play_circle_outline,
                          ),
                          Container(
                            color: Colors.black38,
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 26,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                        Text(
                          item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: session.isPlaying ? 'Pause' : 'Play',
                    icon: Icon(
                      session.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    onPressed: () => session.togglePlay(),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Close player',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => session.close(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
