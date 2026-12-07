import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oassis_app/services/student_list.dart';

void main() {
  Uint8List csv(String text) => utf8.encode(text);

  test('reads only the ID and email, below a title, and keeps the zeros', () {
    final rows = readStudentList(
      csv(
        '﻿STI Caloocan,,\r\n'
        'Student No.,Name,School E-mail\r\n'
        '02000111111,"Cruz, ""Jo""\nAnn",jo@sti.test\r\n'
        ',,\r\n'
        '02000222222,Reyes\r\n',
      ),
    );
    expect(rows, [
      (studentId: '02000111111', email: 'jo@sti.test'),
      (studentId: '02000222222', email: ''),
    ]);
  });

  test('reads semicolons and Windows-1252 text', () {
    final rows = readStudentList(
      latin1.encode('Name;email;student_id\nPeña;p@sti.test;0200'),
    );
    expect(rows, [(studentId: '0200', email: 'p@sti.test')]);
  });

  test('explains files it cannot use', () {
    for (final text in [
      'Name,Email\nJo,jo@sti.test',
      'Student ID,Email,Personal Email\n1,a@sti.test,b@x.test',
      'Student ID,Email\n',
      'Student ID,Email\n"0200,jo@sti.test',
    ]) {
      expect(() => readStudentList(csv(text)), throwsFormatException);
    }
  });

  test('writes the codes', () {
    final text = utf8.decode(
      writeCodeList([
        (
          studentId: '0200',
          email: 'jo@sti.test',
          status: 'new',
          note: null,
          code: 'ABCD-2345',
          expiresAt: DateTime(2026, 12, 14, 9),
        ),
      ]),
    );
    expect(
      text,
      'Student ID,Email,Activation code,Expires\r\n'
      '0200,jo@sti.test,ABCD-2345,2026-12-14\r\n',
    );
  });
}
