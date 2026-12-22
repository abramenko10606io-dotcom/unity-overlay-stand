import 'dart:math';

import 'package:dotwave/player/play_queue.dart';
import 'package:flutter_test/flutter_test.dart';

PlayQueue<String> queueOf(String letters, {int start = 0}) =>
    PlayQueue<String>(random: Random(1))..setItems(letters.split(''), start: start);

void main() {
  test('walks forward and back, stops at the ends without repeat', () {
    final q = queueOf('abc');
    expect(q.previous(), isFalse);
    expect(q.next(), isTrue);
    expect(q.next(), isTrue);
    expect(q.current, 'c');
    expect(q.next(), isFalse);
    expect(q.current, 'c');
  });

  test('repeat all wraps, repeat one only replays on completion', () {
    final q = queueOf('ab', start: 1)..repeat = QueueRepeat.all;
    expect(q.next(auto: true), isTrue);
    expect(q.current, 'a');
    expect(q.previous(), isTrue);
    expect(q.current, 'b');
    q.repeat = QueueRepeat.one;
    expect(q.next(auto: true), isTrue);
    expect(q.current, 'b');
    expect(q.next(), isTrue); // a manual skip still moves on
    expect(q.current, 'a');
  });

  test('shuffle keeps the current item and restores the order', () {
    final q = queueOf('abcdefgh', start: 3)..shuffle = true;
    expect(q.current, 'd');
    expect(q.position, 0);
    expect(q.ordered.toSet(), 'abcdefgh'.split('').toSet());
    expect(q.ordered.join(), isNot('abcdefgh'));
    q.next();
    final playing = q.current;
    q.shuffle = false;
    expect(q.current, playing);
    expect(q.ordered.join(), 'abcdefgh');
  });

  test('playNext, add, remove and move keep the current item', () {
    final q = queueOf('abc', start: 1)
      ..playNext('x')
      ..add('y');
    expect(q.ordered.join(), 'abxcy');
    expect(q.removeAt(0), isFalse);
    expect(q.current, 'b');
    q.move(0, 3);
    expect(q.ordered.join(), 'xcyb');
    expect(q.current, 'b');
    expect(q.removeAt(3), isTrue);
    expect(q.current, 'y');
  });

  test('empties cleanly', () {
    final q = queueOf('a');
    expect(q.removeAt(0), isTrue);
    expect(q.current, isNull);
    expect(q.next(), isFalse);
    q.add('z');
    expect(q.current, 'z');
  });
}
