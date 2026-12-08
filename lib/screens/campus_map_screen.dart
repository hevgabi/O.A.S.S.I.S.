import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../models/campus_place.dart';
import '../theme/app_colors.dart';

/// Campus map for Visitors and Students: zoom and move the map, search a
/// place, and read the directions from the Entrance as text.
class CampusMapScreen extends StatefulWidget {
  const CampusMapScreen({super.key, this.places = campusPlaces});

  final List<CampusPlace> places;

  @override
  State<CampusMapScreen> createState() => _CampusMapScreenState();
}

class _CampusMapScreenState extends State<CampusMapScreen>
    with SingleTickerProviderStateMixin {
  static const double _maxZoom = 6;
  static const double _focusZoom = 2.6;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _listController = ScrollController();
  final TransformationController _viewer = TransformationController();
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );

  CampusPlace? _selected;
  List<double> _from = const [];
  List<double> _to = const [];

  // Set while the map is laid out.
  Size _viewport = Size.zero;
  Size _imageSize = Size.zero;
  Offset _imageOffset = Offset.zero;

  @override
  void initState() {
    super.initState();
    _animation.addListener(_tick);
  }

  @override
  void dispose() {
    _animation.dispose();
    _viewer.dispose();
    _listController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Matrix4 _matrix(double scale, double tx, double ty) {
    // Keeps the map inside its frame.
    final x = tx.clamp(_viewport.width * (1 - scale), 0.0).toDouble();
    final y = ty.clamp(_viewport.height * (1 - scale), 0.0).toDouble();
    return Matrix4(scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, x, y, 0, 1);
  }

  void _tick() {
    final t = Curves.easeInOut.transform(_animation.value);
    _viewer.value = Matrix4.fromList([
      for (var i = 0; i < 16; i++) lerpDouble(_from[i], _to[i], t)!,
    ]);
  }

  void _animateTo(Matrix4 target) {
    _from = List.of(_viewer.value.storage);
    _to = List.of(target.storage);
    _animation.forward(from: 0);
  }

  void _zoomBy(double factor) {
    if (_viewport.isEmpty) return;
    final m = _viewer.value.storage;
    final scale = m[0];
    final next = (scale * factor).clamp(1.0, _maxZoom).toDouble();
    final k = next / scale;
    final cx = _viewport.width / 2;
    final cy = _viewport.height / 2;
    _animation.stop();
    _viewer.value = _matrix(next, cx - k * (cx - m[12]), cy - k * (cy - m[13]));
  }

  void _resetMap() => _animateTo(Matrix4.identity());

  void _focusOn(CampusPlace place) {
    if (_viewport.isEmpty) return;
    final px = _imageOffset.dx + place.x * _imageSize.width;
    final py = _imageOffset.dy + place.y * _imageSize.height;
    _animateTo(
      _matrix(
        _focusZoom,
        _viewport.width / 2 - _focusZoom * px,
        _viewport.height / 2 - _focusZoom * py,
      ),
    );
  }

  void _select(CampusPlace place) {
    FocusScope.of(context).unfocus();
    setState(() => _selected = place);
    _focusOn(place);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_listController.hasClients) {
        _listController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _clearSelection() {
    setState(() => _selected = null);
    _resetMap();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final results = searchPlaces(widget.places, _searchController.text);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Campus map')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // The map shrinks when the keyboard takes space.
                final mapHeight = (constraints.maxHeight * 0.4).clamp(
                  120.0,
                  380.0,
                );
                return Column(
                  children: [
                    SizedBox(
                      height: mapHeight,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: _mapPanel(),
                      ),
                    ),
                    _searchField(),
                    Expanded(child: _placeList(results)),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _mapPanel() => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: ColoredBox(
      color: AppColors.white,
      child: LayoutBuilder(
        builder: (context, box) {
          _viewport = Size(box.maxWidth, box.maxHeight);
          final width = box.maxWidth < box.maxHeight * campusMapAspect
              ? box.maxWidth
              : box.maxHeight * campusMapAspect;
          _imageSize = Size(width, width / campusMapAspect);
          _imageOffset = Offset(
            (box.maxWidth - _imageSize.width) / 2,
            (box.maxHeight - _imageSize.height) / 2,
          );
          return Stack(
            children: [
              Semantics(
                label:
                    'Campus map. Pinch or use the zoom buttons to zoom. '
                    'The directions are written below the map.',
                image: true,
                child: InteractiveViewer(
                  transformationController: _viewer,
                  minScale: 1,
                  maxScale: _maxZoom,
                  child: SizedBox(
                    width: box.maxWidth,
                    height: box.maxHeight,
                    child: Center(
                      child: SizedBox(
                        width: _imageSize.width,
                        height: _imageSize.height,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Image.asset(
                                campusMapAsset,
                                fit: BoxFit.fill,
                                excludeFromSemantics: true,
                                errorBuilder: (context, error, stackTrace) =>
                                    const ColoredBox(
                                      color: AppColors.sandSoft,
                                      child: Center(
                                        child: Text('Map image not found'),
                                      ),
                                    ),
                              ),
                            ),
                            Positioned.fill(
                              child: IgnorePointer(
                                child: ListenableBuilder(
                                  listenable: _viewer,
                                  builder: (context, child) => _pins(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(right: 4, bottom: 4, child: _zoomControls()),
            ],
          );
        },
      ),
    ),
  );

  /// The pin keeps the same size on screen while the map is zoomed.
  Widget _pins() {
    final place = _selected;
    if (place == null) return const SizedBox.shrink();
    final zoom = _viewer.value.getMaxScaleOnAxis();
    final pin = 30 / zoom;
    final dot = 9 / zoom;
    final left = place.x * _imageSize.width;
    final top = place.y * _imageSize.height;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: left - dot / 2,
          top: top - dot / 2,
          width: dot,
          height: dot,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.waterDeep,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.white, width: 1.5 / zoom),
            ),
          ),
        ),
        Positioned(
          left: left - pin / 2,
          top: top - pin - dot / 2,
          width: pin,
          height: pin,
          child: Icon(
            Icons.location_on,
            key: const Key('selected_pin'),
            size: pin,
            color: AppColors.water,
          ),
        ),
      ],
    );
  }

  Widget _zoomControls() {
    final style = IconButton.styleFrom(
      backgroundColor: AppColors.white.withValues(alpha: 0.92),
      foregroundColor: AppColors.waterDeep,
      minimumSize: const Size(44, 44),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Zoom out',
          style: style,
          icon: const Icon(Icons.remove_rounded),
          onPressed: () => _zoomBy(1 / 1.6),
        ),
        IconButton(
          tooltip: 'Zoom in',
          style: style,
          icon: const Icon(Icons.add_rounded),
          onPressed: () => _zoomBy(1.6),
        ),
        IconButton(
          tooltip: 'Reset map',
          style: style,
          icon: const Icon(Icons.center_focus_strong_outlined),
          onPressed: _resetMap,
        ),
      ],
    );
  }

  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
    child: Semantics(
      label: 'Search for a place',
      textField: true,
      child: TextField(
        controller: _searchController,
        textInputAction: TextInputAction.search,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: 'Search a place, like Registrar',
          prefixIcon: const Icon(Icons.search_rounded, color: AppColors.earth),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _clearSearch,
                ),
        ),
      ),
    ),
  );

  Widget _placeList(List<CampusPlace> results) {
    final selected = _selected;
    return ListView(
      controller: _listController,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        if (selected != null)
          _DirectionsCard(place: selected, onClose: _clearSelection),
        if (results.isEmpty)
          const _NoResult()
        else
          for (final place in results)
            _PlaceTile(
              place: place,
              selected: place.id == selected?.id,
              onTap: () => _select(place),
            ),
      ],
    );
  }
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({
    required this.place,
    required this.selected,
    required this.onTap,
  });

  final CampusPlace place;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      button: true,
      selected: selected,
      label: '${place.name}, ${place.area}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? AppColors.waterTint : AppColors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          place.name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          place.area,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.place_outlined, color: AppColors.earth),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _DirectionsCard extends StatelessWidget {
  const _DirectionsCard({required this.place, required this.onClose});

  final CampusPlace place;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Directions to ${place.name}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close directions',
                icon: const Icon(Icons.close_rounded),
                onPressed: onClose,
              ),
            ],
          ),
          const Text(
            'Starting from the Entrance',
            style: TextStyle(fontSize: 13, color: AppColors.inkMuted),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < place.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 8),
              child: Text(
                '${i + 1}. ${place.steps[i]}',
                style: const TextStyle(fontSize: 15, height: 1.4),
              ),
            ),
        ],
      ),
    ),
  );
}

class _NoResult extends StatelessWidget {
  const _NoResult();

  @override
  Widget build(BuildContext context) => const Padding(
    key: Key('no_result'),
    padding: EdgeInsets.symmetric(vertical: 24, horizontal: 8),
    child: Text(
      'No place found. Try another name, like Registrar, Cashier, or Room 101.',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 15, height: 1.4, color: AppColors.inkMuted),
    ),
  );
}
