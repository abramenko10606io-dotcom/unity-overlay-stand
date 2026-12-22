/// Playback order with shuffle and repeat. Pure Dart, unit tested.
library;

import 'dart:math';

enum QueueRepeat { off, all, one }

class PlayQueue<T> {
  PlayQueue({Random? random}) : _random = random ?? Random();

  final Random _random;
  final List<T> _items = [];
  List<int> _order = []; // play order: indices into _items
  int _pos = -1; // position inside _order

  QueueRepeat repeat = QueueRepeat.off;
  bool _shuffle = false;

  bool get shuffle => _shuffle;
  bool get isEmpty => _items.isEmpty;
  int get length => _items.length;
  int get position => _pos;
  T? get current => _pos < 0 ? null : _items[_order[_pos]];

  /// Items in the order they will play.
  List<T> get ordered => [for (final i in _order) _items[i]];

  void setItems(List<T> items, {int start = 0}) {
    _items
      ..clear()
      ..addAll(items);
    _order = List.generate(_items.length, (i) => i);
    _pos = _items.isEmpty ? -1 : start.clamp(0, _items.length - 1);
    if (_shuffle) _reshuffle();
  }

  set shuffle(bool value) {
    if (value == _shuffle) return;
    _shuffle = value;
    if (_items.isEmpty) return;
    if (value) {
      _reshuffle();
    } else {
      final item = _order[_pos];
      _order = List.generate(_items.length, (i) => i);
      _pos = item;
    }
  }

  /// The current item stays first, the rest follow in random order.
  void _reshuffle() {
    final first = _order[_pos];
    final rest = [for (var i = 0; i < _items.length; i++) if (i != first) i]..shuffle(_random);
    _order = [first, ...rest];
    _pos = 0;
  }

  QueueRepeat cycleRepeat() => repeat = QueueRepeat.values[(repeat.index + 1) % 3];

  /// [auto] is true when a track finished by itself: only then repeat-one
  /// replays it. Returns false when playback should stop.
  bool next({bool auto = false}) {
    if (_items.isEmpty) return false;
    if (auto && repeat == QueueRepeat.one) return true;
    if (_pos + 1 < _order.length) {
      _pos++;
      return true;
    }
    if (repeat == QueueRepeat.off) return false;
    _pos = 0;
    return true;
  }

  bool previous() {
    if (_items.isEmpty) return false;
    if (_pos > 0) {
      _pos--;
      return true;
    }
    if (repeat == QueueRepeat.off) return false;
    _pos = _order.length - 1;
    return true;
  }

  /// Jumps to an index of [ordered].
  bool jumpTo(int index) {
    if (index < 0 || index >= _order.length) return false;
    _pos = index;
    return true;
  }

  /// Inserts right after the current item.
  void playNext(T item) {
    _items.add(item);
    _order.insert(_pos + 1, _items.length - 1);
    if (_pos < 0) _pos = 0;
  }

  void add(T item) {
    _items.add(item);
    _order.add(_items.length - 1);
    if (_pos < 0) _pos = 0;
  }

  /// Removes an entry of [ordered]. Returns true if it was the current one.
  bool removeAt(int index) {
    if (index < 0 || index >= _order.length) return false;
    final wasCurrent = index == _pos;
    final item = _order.removeAt(index);
    _items.removeAt(item);
    _order = [for (final i in _order) i > item ? i - 1 : i];
    if (index < _pos || _pos >= _order.length) _pos--;
    if (_items.isNotEmpty && _pos < 0) _pos = 0;
    return wasCurrent;
  }

  /// Reorders [ordered]; [to] is the index after removal of [from].
  void move(int from, int to) {
    if (from < 0 || from >= _order.length || to < 0 || to >= _order.length) return;
    final currentItem = _order[_pos];
    _order.insert(to, _order.removeAt(from));
    _pos = _order.indexOf(currentItem);
  }

  void clear() {
    _items.clear();
    _order = [];
    _pos = -1;
  }
}
