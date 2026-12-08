import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/models/campus_place.dart';
import 'package:oassis_app/screens/campus_map_screen.dart';
import 'package:oassis_app/theme/app_theme.dart';

Future<void> _openMap(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(theme: AppTheme.light, home: const CampusMapScreen()),
  );
  await tester.pump();
}

void main() {
  group('searchPlaces', () {
    test('an empty search returns every place', () {
      expect(searchPlaces(campusPlaces, '   ').length, campusPlaces.length);
    });

    test('finds a place by name, ignoring capital letters', () {
      final result = searchPlaces(campusPlaces, 'REGISTRAR');
      // The Stairs beside the Registrar also have its name.
      expect(result.first.id, 'registrar');
      expect(result.map((p) => p.id), contains('stairs-registrar'));
    });

    test('finds a place by another name', () {
      final result = searchPlaces(campusPlaces, 'restroom');
      expect(result.map((p) => p.id), ['cr']);
    });

    test('finds a room by its number', () {
      final result = searchPlaces(campusPlaces, '104');
      expect(result.map((p) => p.id), ['comlab-104']);
    });

    test('returns nothing when no place matches', () {
      expect(searchPlaces(campusPlaces, 'zzzz'), isEmpty);
    });

    test('every place has a position on the map and directions', () {
      final ids = <String>{};
      for (final place in campusPlaces) {
        expect(ids.add(place.id), isTrue, reason: 'duplicate ${place.id}');
        expect(place.x, inInclusiveRange(0, 1));
        expect(place.y, inInclusiveRange(0, 1));
        expect(place.steps, isNotEmpty);
      }
    });
  });

  group('CampusMapScreen', () {
    testWidgets('lists the places before any search', (tester) async {
      await _openMap(tester);

      expect(find.text('Campus map'), findsOneWidget);
      expect(find.text('Entrance'), findsOneWidget);
      expect(find.byKey(const Key('selected_pin')), findsNothing);
    });

    testWidgets('selecting a place marks it and shows directions', (
      tester,
    ) async {
      await _openMap(tester);

      await tester.enterText(find.byType(TextField), 'registrar');
      await tester.pump();
      await tester.tap(find.text('Registrar'));
      await tester.pumpAndSettle();

      expect(find.text('Directions to Registrar'), findsOneWidget);
      expect(find.textContaining('1. From the Entrance'), findsOneWidget);
      expect(find.byKey(const Key('selected_pin')), findsOneWidget);
    });

    testWidgets('closing the directions removes the pin', (tester) async {
      await _openMap(tester);

      await tester.enterText(find.byType(TextField), 'cashier');
      await tester.pump();
      await tester.tap(find.text('Cashier'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close directions'));
      await tester.pumpAndSettle();

      expect(find.text('Directions to Cashier'), findsNothing);
      expect(find.byKey(const Key('selected_pin')), findsNothing);
    });

    testWidgets('shows a clear message when no place is found', (tester) async {
      await _openMap(tester);

      await tester.enterText(find.byType(TextField), 'zzzz');
      await tester.pump();

      expect(find.byKey(const Key('no_result')), findsOneWidget);
      expect(find.textContaining('No place found'), findsOneWidget);
      expect(find.text('Registrar'), findsNothing);
    });

    testWidgets('clearing the search brings the places back', (tester) async {
      await _openMap(tester);

      await tester.enterText(find.byType(TextField), 'zzzz');
      await tester.pump();
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();

      expect(find.byKey(const Key('no_result')), findsNothing);
      expect(find.text('Entrance'), findsOneWidget);
    });
  });
}
