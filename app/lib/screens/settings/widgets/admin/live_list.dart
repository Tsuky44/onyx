import 'package:material_ui/material_ui.dart';

import '../../../../theme/app_colors.dart';
import '../../../../theme/app_motion.dart';

/// Une liste qui suit le direct : une ligne qui arrive se déplie sur un voile
/// vert qui s'efface, une ligne qui part se replie.
///
/// Ce qui est là au premier affichage ne s'anime pas : rien ne vient
/// d'arriver. Sous « réduire les animations », les lignes changent d'un coup.
class LiveList<T> extends StatefulWidget {
  const LiveList({
    super.key,
    required this.items,
    required this.keyOf,
    required this.builder,
    this.isNew,
  });

  final List<T> items;
  final Object Function(T item) keyOf;
  final Widget Function(BuildContext context, T item) builder;

  /// Une ligne absente jusque-là vient vraiment d'arriver. Sans cela, toutes
  /// le sont ; un journal qu'on déplie, lui, ajoute des lignes anciennes.
  final bool Function(T item)? isNew;

  @override
  State<LiveList<T>> createState() => _LiveListState<T>();
}

class _Entry<T> {
  _Entry(this.key, this.item, {required this.arriving});

  final Object key;
  T item;
  final bool arriving;
  bool leaving = false;
}

class _LiveListState<T> extends State<LiveList<T>> {
  late List<_Entry<T>> _entries = [
    for (final item in widget.items)
      _Entry(widget.keyOf(item), item, arriving: false),
  ];

  @override
  void didUpdateWidget(LiveList<T> old) {
    super.didUpdateWidget(old);
    final known = {for (final entry in _entries) entry.key: entry};
    final next = <_Entry<T>>[];
    for (final item in widget.items) {
      final key = widget.keyOf(item);
      final entry = known.remove(key);
      if (entry == null || entry.leaving) {
        next.add(_Entry(key, item,
            arriving: widget.isNew?.call(item) ?? true));
      } else {
        next.add(entry..item = item);
      }
    }
    // Une ligne qui part se replie là où elle était.
    for (final (i, entry) in _entries.indexed) {
      if (!known.containsKey(entry.key)) continue;
      entry.leaving = true;
      next.insert(i.clamp(0, next.length), entry);
    }
    _entries = next;
  }

  void _gone(_Entry<T> entry) {
    if (!mounted) return;
    setState(() => _entries = [
          for (final other in _entries)
            if (!identical(other, entry)) other,
        ]);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in _entries)
            _LiveRow(
              key: ObjectKey(entry),
              arriving: entry.arriving,
              leaving: entry.leaving,
              onGone: () => _gone(entry),
              child: widget.builder(context, entry.item),
            ),
        ],
      );
}

class _LiveRow extends StatefulWidget {
  const _LiveRow({
    super.key,
    required this.arriving,
    required this.leaving,
    required this.onGone,
    required this.child,
  });

  final bool arriving;
  final bool leaving;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_LiveRow> createState() => _LiveRowState();
}

class _LiveRowState extends State<_LiveRow> with TickerProviderStateMixin {
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: AppMotion.emphasis,
    value: widget.arriving ? 0 : 1,
  )..addStatusListener((status) {
      if (status.isDismissed && widget.leaving) widget.onGone();
    });
  late final AnimationController _wash = AnimationController(
    vsync: this,
    duration: AppMotion.ambient,
    value: widget.arriving ? 0 : 1,
  );
  late final CurvedAnimation _size =
      CurvedAnimation(parent: _open, curve: AppMotion.curve);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.arriving) return;
    if (AppMotion.reduced(context)) {
      _open.value = 1;
      _wash.value = 1;
    } else {
      _open.forward();
      _wash.forward();
    }
  }

  @override
  void didUpdateWidget(_LiveRow old) {
    super.didUpdateWidget(old);
    if (!widget.leaving || old.leaving) return;
    if (AppMotion.reduced(context)) {
      // Après cette image : la liste ne peut pas changer pendant qu'elle se
      // construit.
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onGone());
    } else {
      _open.reverse();
    }
  }

  @override
  void dispose() {
    _size.dispose();
    _open.dispose();
    _wash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: _size,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: _size,
        child: AnimatedBuilder(
          animation: _wash,
          builder: (_, child) => DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.success
                  .withValues(alpha: 0.2 * (1 - _wash.value)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: child,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
