import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:invoicevelo/core/constants/app_colors.dart';

/// Dropdown with an optional search bar, keyboard navigation and
/// micro-animations (hover border, rotating chevron, scale/fade popover,
/// staggered options, animated check on the selected option).
class AppSearchableDropdown<T> extends StatefulWidget {
  const AppSearchableDropdown({
    required this.value,
    required this.options,
    required this.labelOf,
    this.onChanged,
    this.subtitleOf,
    this.selectedLabelOf,
    this.hint = 'Select',
    this.searchHint = 'Search…',
    this.searchable = true,
    this.menuMaxHeight = 320,
    this.leadingIcon,
    super.key,
  });

  final T? value;
  final List<T> options;
  final String Function(T option) labelOf;

  /// Secondary text shown on the right of each option (e.g. "TX").
  final String Function(T option)? subtitleOf;

  /// Text shown in the closed field (defaults to [labelOf]).
  final String Function(T option)? selectedLabelOf;

  /// Null disables the field.
  final ValueChanged<T>? onChanged;
  final String hint;
  final String searchHint;
  final bool searchable;
  final double menuMaxHeight;
  final IconData? leadingIcon;

  @override
  State<AppSearchableDropdown<T>> createState() =>
      _AppSearchableDropdownState<T>();
}

class _AppSearchableDropdownState<T> extends State<AppSearchableDropdown<T>>
    with SingleTickerProviderStateMixin {
  static const _itemExtent = 44.0;
  static const _searchExtent = 58.0;

  final _link = LayerLink();
  final _portal = OverlayPortalController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _fieldFocus = FocusNode();
  final _scroll = ScrollController();
  final _tapGroup = Object();
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 150),
  );

  bool _hovered = false;
  bool _openUp = false;
  double _width = 0;
  int _highlight = -1;
  String _query = '';

  bool get _enabled => widget.onChanged != null;
  bool get _open => _portal.isShowing;

  @override
  void dispose() {
    _anim.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _fieldFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<T> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.options;
    final starts = <T>[];
    final contains = <T>[];
    for (final o in widget.options) {
      final label = widget.labelOf(o).toLowerCase();
      final sub = widget.subtitleOf?.call(o).toLowerCase() ?? '';
      if (label.startsWith(q) || sub == q || sub.startsWith(q)) {
        starts.add(o);
      } else if (label.contains(q) || sub.contains(q)) {
        contains.add(o);
      }
    }
    return [...starts, ...contains];
  }

  void _toggle() => _open ? _close() : _show();

  void _show() {
    if (!_enabled) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box != null) {
      final screen = MediaQuery.sizeOf(context);
      final pos = box.localToGlobal(Offset.zero);
      final spaceBelow = screen.height - pos.dy - box.size.height;
      _openUp =
          spaceBelow < _panelHeight(widget.options.length) + 16 &&
          pos.dy > spaceBelow;
      _width = box.size.width;
    }
    _search.clear();
    _query = '';
    _highlight = widget.value == null
        ? -1
        : widget.options.indexOf(widget.value as T);
    _portal.show();
    _anim.forward(from: 0);
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.searchable) _searchFocus.requestFocus();
      _scrollToHighlight(jump: true);
    });
  }

  Future<void> _close() async {
    if (!_open) return;
    await _anim.reverse();
    if (mounted && _portal.isShowing) {
      _portal.hide();
      setState(() {});
      _fieldFocus.requestFocus();
    }
  }

  void _select(T option) {
    widget.onChanged?.call(option);
    _close();
  }

  double _panelHeight(int count) {
    final list = (count.clamp(1, 999) * _itemExtent) + 12;
    final search = widget.searchable ? _searchExtent : 0;
    return (list + search).clamp(0, widget.menuMaxHeight + search).toDouble();
  }

  void _scrollToHighlight({bool jump = false}) {
    if (!_scroll.hasClients || _highlight < 0) return;
    final viewport = _scroll.position.viewportDimension;
    final top = _highlight * _itemExtent;
    var target = _scroll.offset;
    if (top < target) target = top;
    if (top + _itemExtent > target + viewport) {
      target = top + _itemExtent - viewport;
    }
    target = target.clamp(0, _scroll.position.maxScrollExtent);
    if (jump) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
      );
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final items = _filtered;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _close();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown && items.isNotEmpty) {
      setState(() => _highlight = (_highlight + 1).clamp(0, items.length - 1));
      _scrollToHighlight();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp && items.isNotEmpty) {
      setState(() => _highlight = (_highlight - 1).clamp(0, items.length - 1));
      _scrollToHighlight();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (items.isNotEmpty) {
        _select(items[_highlight.clamp(0, items.length - 1)]);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final hasValue = value != null && widget.options.contains(value);
    final text = hasValue
        ? (widget.selectedLabelOf ?? widget.labelOf)(value as T)
        : widget.hint;

    final borderColor = !_enabled
        ? AppColors.border
        : _open
        ? AppColors.ink
        : _hovered
        ? const Color(0xFFB8B8B8)
        : const Color(0xFFDADADA);

    final field = Focus(
      focusNode: _fieldFocus,
      onKeyEvent: (node, event) {
        if (_open || event is! KeyDownEvent) return KeyEventResult.ignored;
        final k = event.logicalKey;
        if (k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.space ||
            k == LogicalKeyboardKey.arrowDown) {
          _show();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: _toggle,
          child: AnimatedScale(
            scale: _open ? 0.995 : 1,
            duration: const Duration(milliseconds: 160),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: _enabled ? Colors.white : AppColors.hover,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor, width: _open ? 1.5 : 1),
              ),
              child: Row(
                children: [
                  if (widget.leadingIcon != null) ...[
                    Icon(
                      widget.leadingIcon,
                      size: 18,
                      color: _open ? AppColors.ink : AppColors.textMuted,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, 0.35),
                            end: Offset.zero,
                          ).animate(a),
                          child: child,
                        ),
                      ),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      child: Text(
                        text,
                        key: ValueKey(text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          color: hasValue
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 22,
                      color: _open ? AppColors.ink : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return TapRegion(
      groupId: _tapGroup,
      onTapOutside: (_) => _close(),
      child: CompositedTransformTarget(
        link: _link,
        child: OverlayPortal(
          controller: _portal,
          overlayChildBuilder: _buildPanel,
          child: field,
        ),
      ),
    );
  }

  Widget _buildPanel(BuildContext context) {
    final items = _filtered;
    final curved = CurvedAnimation(
      parent: _anim,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return CompositedTransformFollower(
      link: _link,
      showWhenUnlinked: false,
      targetAnchor: _openUp ? Alignment.topLeft : Alignment.bottomLeft,
      followerAnchor: _openUp ? Alignment.bottomLeft : Alignment.topLeft,
      offset: Offset(0, _openUp ? -6 : 6),
      child: Align(
        alignment: _openUp ? Alignment.bottomLeft : Alignment.topLeft,
        child: TapRegion(
          groupId: _tapGroup,
          child: FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              alignment: _openUp ? Alignment.bottomCenter : Alignment.topCenter,
              scale: Tween(begin: 0.96, end: 1.0).animate(curved),
              child: SlideTransition(
                position: Tween(
                  begin: Offset(0, _openUp ? 0.02 : -0.02),
                  end: Offset.zero,
                ).animate(curved),
                child: Material(
                  color: Colors.white,
                  elevation: 0,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: _width.clamp(220, 560),
                    constraints: BoxConstraints(
                      maxHeight: _panelHeight(widget.options.length),
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.07),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.searchable) _buildSearch(items.length),
                          Flexible(
                            child: AnimatedSize(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.topCenter,
                              child: items.isEmpty
                                  ? _EmptyResult(query: _query)
                                  : ListView.builder(
                                      key: ValueKey(_query),
                                      controller: _scroll,
                                      shrinkWrap: true,
                                      padding: const EdgeInsets.all(6),
                                      itemExtent: _itemExtent,
                                      itemCount: items.length,
                                      itemBuilder: (context, i) =>
                                          _buildItem(items[i], i),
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
          ),
        ),
      ),
    );
  }

  Widget _buildSearch(int resultCount) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
      child: Focus(
        onKeyEvent: _onKey,
        child: TextField(
          controller: _search,
          focusNode: _searchFocus,
          style: const TextStyle(fontSize: 14.5),
          cursorColor: AppColors.ink,
          onChanged: (v) => setState(() {
            _query = v;
            _highlight = v.trim().isEmpty ? -1 : 0;
            if (_scroll.hasClients) _scroll.jumpTo(0);
          }),
          decoration: InputDecoration(
            isDense: true,
            hintText: widget.searchHint,
            filled: true,
            fillColor: const Color(0xFFF4F4F4),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 19,
              color: AppColors.textSecondary,
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 38),
            suffixIcon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: _query.isEmpty
                  ? const SizedBox.shrink(key: ValueKey('none'))
                  : IconButton(
                      key: const ValueKey('clear'),
                      splashRadius: 16,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 17,
                        color: AppColors.textSecondary,
                      ),
                      onPressed: () => setState(() {
                        _search.clear();
                        _query = '';
                        _highlight = -1;
                        _searchFocus.requestFocus();
                      }),
                    ),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(T option, int index) {
    final selected = option == widget.value;
    final highlighted = index == _highlight;
    final sub = widget.subtitleOf?.call(option);
    final delay = (index.clamp(0, 10)) * 22;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 200 + delay),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - t)),
          child: child,
        ),
      ),
      child: _OptionRow(
        label: widget.labelOf(option),
        subtitle: sub,
        query: _query,
        selected: selected,
        highlighted: highlighted,
        onHover: () {
          if (_highlight != index) setState(() => _highlight = index);
        },
        onTap: () => _select(option),
      ),
    );
  }
}

class _OptionRow extends StatefulWidget {
  const _OptionRow({
    required this.label,
    required this.subtitle,
    required this.query,
    required this.selected,
    required this.highlighted,
    required this.onHover,
    required this.onTap,
  });

  final String label;
  final String? subtitle;
  final String query;
  final bool selected;
  final bool highlighted;
  final VoidCallback onHover;
  final VoidCallback onTap;

  @override
  State<_OptionRow> createState() => _OptionRowState();
}

class _OptionRowState extends State<_OptionRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => widget.onHover(),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.98 : 1,
          duration: const Duration(milliseconds: 110),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: widget.selected
                  ? AppColors.ink
                  : widget.highlighted
                  ? const Color(0xFFF2F2F2)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  width: widget.highlighted && !widget.selected ? 3 : 0,
                  height: 16,
                  margin: EdgeInsets.only(
                    right: widget.highlighted && !widget.selected ? 8 : 0,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.sectionDot,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Expanded(child: _highlightedText()),
                if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      widget.subtitle!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: widget.selected
                            ? Colors.white.withValues(alpha: 0.7)
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  transitionBuilder: (c, a) => ScaleTransition(
                    scale: CurvedAnimation(
                      parent: a,
                      curve: Curves.easeOutBack,
                    ),
                    child: c,
                  ),
                  child: widget.selected
                      ? const Padding(
                          key: ValueKey('check'),
                          padding: EdgeInsets.only(left: 8),
                          child: Icon(
                            Icons.check_rounded,
                            size: 17,
                            color: AppColors.navDot,
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('empty')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Label with the searched text in bold.
  Widget _highlightedText() {
    final base = TextStyle(
      fontSize: 14.5,
      color: widget.selected ? Colors.white : AppColors.textPrimary,
      fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
    );
    final q = widget.query.trim().toLowerCase();
    final label = widget.label;
    final at = q.isEmpty ? -1 : label.toLowerCase().indexOf(q);
    if (at < 0) {
      return Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: base,
      );
    }
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(text: label.substring(0, at)),
          TextSpan(
            text: label.substring(at, at + q.length),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              decoration: widget.selected ? null : TextDecoration.underline,
              decorationColor: AppColors.sectionDot,
              decorationThickness: 2,
            ),
          ),
          TextSpan(text: label.substring(at + q.length)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _EmptyResult extends StatelessWidget {
  const _EmptyResult({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.scale(scale: 0.9 + 0.1 * t, child: child),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off_rounded, size: 26, color: AppColors.primary),
            const SizedBox(height: 8),
            Text(
              'No matches for “$query”',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
            ),
          ],
        ),
      ),
    );
  }
}
