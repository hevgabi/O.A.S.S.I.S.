import 'dart:convert';
import 'dart:typed_data';

import 'admin_service.dart';

/// Reads the student ID and email columns of a CSV file. Other columns, such as
/// names, are ignored. Throws [FormatException] with a message for the Admin.
List<StudentRow> readStudentList(Uint8List bytes) {
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    text = latin1.decode(bytes);
  }
  if (text.startsWith('﻿')) text = text.substring(1);

  final table = _parseCsv(text);
  // School exports often have a title above the column names.
  final header = table.take(10).toList().indexWhere((row) {
    return row.any(_isEmail) && row.any(_isStudentId);
  });
  if (header < 0) {
    throw const FormatException(
      'The file needs a row with the column names "Student ID" and "Email".',
    );
  }
  final names = table[header];
  if (names.where(_isEmail).length > 1 ||
      names.where(_isStudentId).length > 1) {
    throw const FormatException(
      'The file has more than one Student ID or Email column. Keep only the '
      'ones to use.',
    );
  }
  final emailColumn = names.indexWhere(_isEmail);
  final idColumn = names.indexWhere(_isStudentId);
  String cell(List<String> row, int column) =>
      column < row.length ? row[column].trim() : '';

  final students = [
    for (final row in table.skip(header + 1))
      if (cell(row, idColumn).isNotEmpty || cell(row, emailColumn).isNotEmpty)
        (studentId: cell(row, idColumn), email: cell(row, emailColumn)),
  ];
  if (students.isEmpty) {
    throw const FormatException('The file has no students.');
  }
  if (students.length > 10000) {
    throw const FormatException(
      'The file has more than 10,000 students. Split it into smaller files.',
    );
  }
  return students;
}

/// The codes as a CSV file. The database allows only letters, digits and
/// . _ % + - @ in these values, so none needs quotes.
Uint8List writeCodeList(Iterable<StudentCheck> students) => utf8.encode(
  [
    'Student ID,Email,Activation code,Expires',
    for (final s in students)
      '${s.studentId},${s.email},${s.code},'
          '${s.expiresAt!.toLocal().toIso8601String().substring(0, 10)}',
    '',
  ].join('\r\n'),
);

bool _isEmail(String name) =>
    RegExp(r'\be-?mail\b', caseSensitive: false).hasMatch(_words(name));

bool _isStudentId(String name) => RegExp(
  r'^(student )?(id|no|number|id no|id number)$',
  caseSensitive: false,
).hasMatch(_words(name));

String _words(String name) => name.replaceAll(RegExp(r'[_.#\s]+'), ' ').trim();

/// Comma, semicolon or tab separated, with optional quoted cells.
List<List<String>> _parseCsv(String text) {
  final start = text.split('\n').take(10).join('\n');
  final separator = [',', ';', '\t'].reduce(
    (a, b) => b.allMatches(start).length > a.allMatches(start).length ? b : a,
  );
  final table = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;

  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (quoted) {
      if (char != '"') {
        cell.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (char == '"' && cell.isEmpty) {
      quoted = true;
    } else if (char == separator) {
      endCell();
    } else if (char == '\n' || char == '\r') {
      endCell();
      table.add(row);
      row = [];
    } else {
      cell.write(char);
    }
  }
  if (quoted) {
    throw const FormatException(
      'The file could not be read: a quote (") is not closed.',
    );
  }
  endCell();
  table.add(row);
  return table;
}
