// Places on the STI Caloocan campus map (ground floor) and the place search.
// No Flutter imports here, so the search can be tested on its own.

/// Asset path of the campus map image. Declare `assets/maps/` in pubspec.yaml.
const String campusMapAsset = 'assets/maps/sti-campus-map.png';

/// Width divided by height of the map image (1774 x 887 pixels).
const double campusMapAspect = 1774 / 887;

/// One place on the map. [x] and [y] are fractions (0 to 1) of the image
/// width and height. [steps] are the directions from the Entrance.
class CampusPlace {
  const CampusPlace({
    required this.id,
    required this.name,
    required this.area,
    required this.x,
    required this.y,
    required this.steps,
    this.aliases = const [],
  });

  final String id;
  final String name;
  final String area;
  final double x;
  final double y;
  final List<String> steps;
  final List<String> aliases;
}

String _normalize(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// Places that match every word of [query] in the name, area, or aliases.
/// An empty query returns every place.
List<CampusPlace> searchPlaces(List<CampusPlace> places, String query) {
  final words = _normalize(
    query,
  ).split(' ').where((word) => word.isNotEmpty).toList();
  if (words.isEmpty) return List.of(places);
  return [
    for (final place in places)
      if (_matches(place, words)) place,
  ];
}

bool _matches(CampusPlace place, List<String> words) {
  final text = _normalize([place.name, place.area, ...place.aliases].join(' '));
  return words.every(text.contains);
}

const List<String> _toMainDoor = [
  'From the Entrance, walk out toward the Gate for Cars.',
  'Keep going right across the open area, with the Parking above you, to the '
      'Main Glass Door at the front of the Main Building.',
];

const List<String> _toBackRight = [
  ..._toMainDoor,
  'Go in through the Main Glass Door and walk straight to the back wall.',
  'Turn right and pass the Registrar, Cashier, and Discipline Office to the '
      'back-right corner.',
];

const List<String> _toRightSide = [
  ..._toMainDoor,
  'Go in through the Main Glass Door and turn right.',
];

const List<CampusPlace> campusPlaces = [
  CampusPlace(
    id: 'entrance',
    name: 'Entrance',
    area: 'Outside',
    x: 0.0648,
    y: 0.8591,
    steps: [
      'This is the campus Entrance, beside the Guard Desk.',
      'All directions in this list start here.',
    ],
  ),
  CampusPlace(
    id: 'guard-desk',
    name: 'Guard Desk',
    area: 'Outside',
    x: 0.1297,
    y: 0.8264,
    steps: ['The Guard Desk is at the Entrance, right beside it.'],
  ),
  CampusPlace(
    id: 'gate-for-cars',
    name: 'Gate for Cars',
    area: 'Outside',
    x: 0.2508,
    y: 0.8692,
    steps: [
      'From the Entrance, walk to the right along the wall.',
      'The Gate for Cars is in the wall, between the Entrance and the Main '
          'Building.',
    ],
  ),
  CampusPlace(
    id: 'parking',
    name: 'Parking',
    area: 'Outside',
    x: 0.2413,
    y: 0.2683,
    steps: [
      'From the Entrance, walk out toward the open area.',
      'The Parking is the open space above the wall, between the Entrance and '
          'the Main Building.',
    ],
  ),
  CampusPlace(
    id: 'main-glass-door',
    name: 'Main Glass Door',
    area: 'Main Building',
    x: 0.5254,
    y: 0.8196,
    aliases: ['main entrance', 'front door'],
    steps: _toMainDoor,
  ),
  CampusPlace(
    id: 'admission',
    name: 'Admission',
    area: 'Main Building',
    x: 0.3878,
    y: 0.5772,
    aliases: ['admissions'],
    steps: [
      ..._toMainDoor,
      'Go in through the Main Glass Door and turn left.',
      'Admission is the office along the left wall.',
    ],
  ),
  CampusPlace(
    id: 'registrar',
    name: 'Registrar',
    area: 'Main Building',
    x: 0.4645,
    y: 0.2976,
    steps: [
      ..._toMainDoor,
      'Go in through the Main Glass Door and walk straight to the back wall.',
      'The Registrar is on the back wall, just right of the Stairs.',
    ],
  ),
  CampusPlace(
    id: 'cashier',
    name: 'Cashier',
    area: 'Main Building',
    x: 0.5462,
    y: 0.2976,
    aliases: ['payment', 'pay'],
    steps: [
      ..._toMainDoor,
      'Go in through the Main Glass Door and walk straight to the back wall.',
      'The Cashier is next to the Registrar, on its right.',
    ],
  ),
  CampusPlace(
    id: 'discipline-office',
    name: 'Discipline Office',
    area: 'Main Building',
    x: 0.6178,
    y: 0.2976,
    steps: [
      ..._toMainDoor,
      'Go in through the Main Glass Door and walk straight to the back wall.',
      'The Discipline Office is the last office on that wall, next to the '
          'Cashier and close to the Back Glass Door.',
    ],
  ),
  CampusPlace(
    id: 'prowear',
    name: 'Prowear',
    area: 'Main Building',
    x: 0.7148,
    y: 0.5006,
    aliases: ['uniform'],
    steps: [
      ..._toRightSide,
      'Prowear is on the right side, above the Stairs and the elevators.',
    ],
  ),
  CampusPlace(
    id: 'stairs-registrar',
    name: 'Stairs (near Registrar)',
    area: 'Main Building',
    x: 0.3878,
    y: 0.3281,
    aliases: ['stairs', 'hagdan'],
    steps: [
      ..._toMainDoor,
      'Go in through the Main Glass Door and turn left.',
      'Walk past Admission to the back-left corner. The Stairs are there, '
          'beside the Registrar.',
    ],
  ),
  CampusPlace(
    id: 'stairs-prowear',
    name: 'Stairs (near Prowear)',
    area: 'Main Building',
    x: 0.6652,
    y: 0.5299,
    aliases: ['stairs', 'hagdan'],
    steps: [
      ..._toRightSide,
      'The Stairs are along the right wall, next to the elevators and below '
          'Prowear.',
    ],
  ),
  CampusPlace(
    id: 'elevator-1',
    name: 'Elevator 1',
    area: 'Main Building',
    x: 0.7165,
    y: 0.5693,
    aliases: ['elevator', 'lift'],
    steps: [
      ..._toRightSide,
      'Elevator 1 is along the right wall, right beside the Stairs.',
    ],
  ),
  CampusPlace(
    id: 'elevator-2',
    name: 'Elevator 2',
    area: 'Main Building',
    x: 0.7542,
    y: 0.5581,
    aliases: ['elevator', 'lift'],
    steps: [
      ..._toRightSide,
      'Elevator 2 is next to Elevator 1, a little farther along the right '
          'wall.',
    ],
  ),
  CampusPlace(
    id: 'room-103',
    name: 'Room 103',
    area: 'Side wing',
    x: 0.7756,
    y: 0.4329,
    aliases: ['103'],
    steps: [
      ..._toRightSide,
      'Go through the Glass Door on the right side of the Main Building.',
      'Room 103 is the first room of the side wing.',
    ],
  ),
  CampusPlace(
    id: 'room-102',
    name: 'Room 102',
    area: 'Side wing',
    x: 0.8269,
    y: 0.4002,
    aliases: ['102'],
    steps: [
      ..._toRightSide,
      'Go through the Glass Door on the right side of the Main Building.',
      'Room 102 is the second room of the side wing, after Room 103.',
    ],
  ),
  CampusPlace(
    id: 'room-101',
    name: 'Room 101',
    area: 'Side wing',
    x: 0.8743,
    y: 0.3698,
    aliases: ['101'],
    steps: [
      ..._toRightSide,
      'Go through the Glass Door on the right side of the Main Building.',
      'Room 101 is the last room of the side wing, after Room 102.',
    ],
  ),
  CampusPlace(
    id: 'comlab-104',
    name: '104 ComLab',
    area: 'Side wing',
    x: 0.7401,
    y: 0.2931,
    aliases: ['room 104', 'computer laboratory', 'computer lab'],
    steps: [
      ..._toBackRight,
      'Go out through the Back Glass Door.',
      '104 ComLab is the first room of the side wing.',
    ],
  ),
  CampusPlace(
    id: 'cr',
    name: 'CR',
    area: 'Side wing',
    x: 0.8174,
    y: 0.2345,
    aliases: ['comfort room', 'restroom', 'bathroom', 'toilet', 'banyo'],
    steps: [
      ..._toBackRight,
      'Go out through the Back Glass Door.',
      'The CR is in the side wing, right beside 104 ComLab.',
    ],
  ),
  CampusPlace(
    id: 'back-glass-door',
    name: 'Back Glass Door',
    area: 'Main Building',
    x: 0.6691,
    y: 0.2108,
    aliases: ['back door'],
    steps: [..._toBackRight, 'The Back Glass Door is in that corner.'],
  ),
  CampusPlace(
    id: 'covered-court',
    name: 'Covered Court',
    area: 'Outside',
    x: 0.5062,
    y: 0.0744,
    steps: [
      ..._toBackRight,
      'Go out through the Back Glass Door and turn left.',
      'The Covered Court is behind the Main Building.',
    ],
  ),
  CampusPlace(
    id: 'activity-area',
    name: 'Activity Area',
    area: 'Outside',
    x: 0.9470,
    y: 0.1127,
    steps: [
      ..._toBackRight,
      'Go out through the Back Glass Door.',
      'Walk toward the top right, past the side wing. The Activity Area is '
          'beyond the rooms.',
    ],
  ),
];
