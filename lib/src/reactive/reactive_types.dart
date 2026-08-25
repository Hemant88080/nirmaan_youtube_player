// lib/src/reactive/reactive_types.dart
//
// Lightweight reactive collections — pure Dart, zero dependencies.
// These replaced GetX's RxList/RxMap in v2.0.0 and keep the same surface
// the package always exposed: `.stream` for listening, `refresh()` to
// force-notify, plus the full List/Map API.
//
// Notifications are coalesced per microtask: any number of synchronous
// mutations produce a single stream event, which keeps UI rebuilds cheap.

import 'dart:async';
import 'dart:collection';

/// A [List] that emits an event on [stream] whenever its contents change.
class ReactiveList<E> extends ListBase<E> {
  final List<E> _inner = [];
  final StreamController<List<E>> _controller = StreamController.broadcast();
  bool _notifyScheduled = false;

  /// Broadcast stream that emits an unmodifiable snapshot after each change.
  Stream<List<E>> get stream => _controller.stream;

  void _notify() {
    if (_notifyScheduled || _controller.isClosed) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_controller.isClosed) {
        _controller.add(List<E>.unmodifiable(_inner));
      }
    });
  }

  /// Replaces the entire contents with [items] and notifies listeners.
  void assignAll(Iterable<E> items) {
    _inner
      ..clear()
      ..addAll(items);
    _notify();
  }

  /// Forces a notification to listeners without changing the contents.
  void refresh() => _notify();

  /// Closes the underlying stream. The list itself remains usable.
  void close() => _controller.close();

  @override
  int get length => _inner.length;

  @override
  set length(int newLength) {
    _inner.length = newLength;
    _notify();
  }

  @override
  E operator [](int index) => _inner[index];

  @override
  void operator []=(int index, E value) {
    _inner[index] = value;
    _notify();
  }

  @override
  void add(E element) {
    _inner.add(element);
    _notify();
  }

  @override
  void addAll(Iterable<E> iterable) {
    _inner.addAll(iterable);
    _notify();
  }

  @override
  bool remove(Object? element) {
    final removed = _inner.remove(element);
    if (removed) _notify();
    return removed;
  }

  @override
  void clear() {
    _inner.clear();
    _notify();
  }
}

/// A [Map] that emits an event on [stream] whenever its contents change.
class ReactiveMap<K, V> extends MapBase<K, V> {
  final Map<K, V> _inner = {};
  final StreamController<Map<K, V>> _controller = StreamController.broadcast();
  bool _notifyScheduled = false;

  /// Broadcast stream that emits an unmodifiable snapshot after each change.
  Stream<Map<K, V>> get stream => _controller.stream;

  void _notify() {
    if (_notifyScheduled || _controller.isClosed) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_controller.isClosed) {
        _controller.add(Map<K, V>.unmodifiable(_inner));
      }
    });
  }

  /// Forces a notification to listeners without changing the contents.
  void refresh() => _notify();

  /// Closes the underlying stream. The map itself remains usable.
  void close() => _controller.close();

  @override
  V? operator [](Object? key) => _inner[key];

  @override
  void operator []=(K key, V value) {
    _inner[key] = value;
    _notify();
  }

  @override
  V? remove(Object? key) {
    final hadKey = _inner.containsKey(key);
    final value = _inner.remove(key);
    if (hadKey) _notify();
    return value;
  }

  @override
  void clear() {
    _inner.clear();
    _notify();
  }

  @override
  Iterable<K> get keys => _inner.keys;
}
