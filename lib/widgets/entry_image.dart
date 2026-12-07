import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// The image of a knowledge entry. Tap to enlarge. The entry-image Edge
/// Function redirects to a short-lived link, so the address never expires.
class EntryImage extends StatelessWidget {
  const EntryImage({super.key, required this.imageId});

  final String imageId;

  static const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  // An HTML image on web: the bucket sends no CORS headers for canvas loading.
  Widget _image(BoxFit fit) => Image.network(
    '$_supabaseUrl/functions/v1/entry-image?id=$imageId',
    fit: fit,
    semanticLabel: 'Image for this answer',
    webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
    errorBuilder: (_, _, _) => const Padding(
      padding: EdgeInsets.all(12),
      child: Text(
        'Image unavailable',
        style: TextStyle(color: AppColors.inkMuted, fontSize: 13),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Enlarge image',
    child: GestureDetector(
      onTap: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          insetPadding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: 'Close image',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(dialogContext),
                ),
              ),
              Flexible(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: _image(BoxFit.contain),
                ),
              ),
            ],
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: _image(BoxFit.contain),
        ),
      ),
    ),
  );
}
