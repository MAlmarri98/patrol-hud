import '../../../app/app_scope.dart';
import '../../../core/interfaces.dart';
import '../../../core/vehicle/app_settings.dart';
import '../../../core/vehicle/dashboard_page.dart';
import '../../../core/vehicle/widget_catalogue.dart';
import '../../components/hud_list.dart';
import '../../components/hud_page.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import 'widget_source_info.dart';
import 'widget_style_editor.dart';

/// Add: data, then style and size. Edit: style and size, with the data list
/// one step away (DESIGN 14.6).
class WidgetEditorSheet extends StatefulWidget {
  const WidgetEditorSheet.add({super.key, required this.onSave})
      : widget = null,
        startsWithData = true;

  const WidgetEditorSheet.edit(DashboardWidget this.widget,
      {super.key, required this.startsWithData, required this.onSave});

  /// Null when adding.
  final DashboardWidget? widget;
  final bool startsWithData;
  final ValueChanged<DashboardWidget> onSave;

  @override
  State<WidgetEditorSheet> createState() => _WidgetEditorSheetState();
}

class _WidgetEditorSheetState extends State<WidgetEditorSheet> {
  DashboardWidget? _draft;

  /// The second step is on top: the style page when adding, else the data list.
  bool _isPushed = false;

  bool get _isNew => widget.widget == null;

  @override
  void initState() {
    super.initState();
    _draft = widget.widget;
    _isPushed = !_isNew && widget.startsWithData;
  }

  void _picked(WidgetSource source) {
    setState(() {
      if (_isNew) {
        _draft = WidgetCatalogue.suggestedWidget(source);
        _isPushed = true;
      } else {
        // Keeps the chosen look when the new data can be shown that way.
        _draft = _draft?.copyWith(source: source);
        _isPushed = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final draft = _draft;
    final Widget leading = _isPushed
        ? Semantics(
            button: true,
            label: 'Back',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _isPushed = false),
              child: SizedBox.square(
                dimension: HUDTheme.minTouch,
                child: Center(
                    child: HUDIcon(HUDIcons.chevronBack,
                        size: 24, color: p.accent)),
              ),
            ),
          )
        : HUDBarButton('Cancel',
            onPressed: () => Navigator.of(context).pop());
    final showsData = _isNew != _isPushed || draft == null;
    return PopScope<Object?>(
      canPop: !_isPushed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _isPushed = false);
      },
      child: showsData
          ? WidgetDataPicker(
              current: _isNew ? null : draft?.source,
              leading: leading,
              onSelect: _picked,
            )
          : WidgetStyleEditor(
              widget: draft,
              isNew: _isNew,
              leading: leading,
              onChanged: (changed) => setState(() => _draft = changed),
              onChangeData:
                  _isNew ? null : () => setState(() => _isPushed = true),
              onSave: (saved) {
                widget.onSave(saved);
                Navigator.of(context).pop();
              },
            ),
    );
  }
}

/// Searchable list of every value a widget can show.
class WidgetDataPicker extends StatefulWidget {
  const WidgetDataPicker(
      {super.key,
      required this.current,
      required this.leading,
      required this.onSelect});

  /// Source of the widget being changed, null when adding.
  final WidgetSource? current;
  final Widget leading;
  final ValueChanged<WidgetSource> onSelect;

  @override
  State<WidgetDataPicker> createState() => _WidgetDataPickerState();
}

class _WidgetDataPickerState extends State<WidgetDataPicker> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = HUDThemeScope.of(context);
    final settings = app.settings;
    final entries = <CatalogueEntry>[];
    for (final source in WidgetCatalogue.sources(
      profile: settings.layoutProtocol,
      customPIDs: [
        for (final pid in settings.session.customPIDs)
          if (pid.enabled) pid.id,
      ],
    )) {
      final info = SourceInfo.of(source, settings);
      entries.add(CatalogueEntry(
          source: source,
          name: info.name,
          label: info.label,
          unit: info.unit));
    }
    final found = WidgetCatalogue.search(entries, _query);
    final usable = <CatalogueEntry>[];
    final missing = <CatalogueEntry>[];
    for (final entry in found) {
      final gone =
          app.availability(entry.source) == SourceAvailability.unavailable;
      (gone ? missing : usable).add(entry);
    }
    final onPage = {
      for (final item in app.extraPage?.widgets ?? const <DashboardWidget>[])
        item.source,
    };

    return HUDNavPage(
      title: 'Choose data',
      leading: widget.leading,
      body: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: _searchField(p),
            ),
            Expanded(
              child: hudList(children: [
                for (final group in WidgetGroup.values)
                  if (usable.any((entry) =>
                      WidgetCatalogue.group(of: entry.source) == group))
                    HUDListSection(
                      header: HUDListHeader(group.title),
                      children: [
                        for (final entry in usable)
                          if (WidgetCatalogue.group(of: entry.source) == group)
                            _WidgetDataRow(
                              key: ValueKey(entry.source.id),
                              source: entry.source,
                              isOnPage: onPage.contains(entry.source),
                              isCurrent: entry.source == widget.current,
                              onTap: () => widget.onSelect(entry.source),
                            ),
                      ],
                    ),
                if (missing.isNotEmpty)
                  HUDListSection(
                    header: const HUDListHeader('Not available on this vehicle'),
                    children: [
                      for (final entry in missing)
                        MergeSemantics(
                          child: hudRow(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              spacing: 2,
                              children: [
                                Text(entry.name,
                                    style: HUDFonts.bodyText
                                        .copyWith(color: p.stale)),
                                Text('Not available',
                                    style: HUDFonts.caption
                                        .copyWith(color: p.stale)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                if (found.isEmpty)
                  HUDListSection(children: [
                    hudRow(
                      child: Text("No data named '$_query'",
                          style: HUDFonts.bodyText
                              .copyWith(color: p.textSecondary)),
                    ),
                  ])
                else if (app.sessionState is! SessionPolling)
                  const HUDListSection(
                    footer: HUDListFooter(
                        'Available data is checked after connecting.'),
                    children: [],
                  ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchField(HUDPalette p) => TextField(
        controller: _search,
        onChanged: (text) => setState(() => _query = text),
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.search,
        cursorColor: p.accent,
        style: HUDFonts.bodyText.copyWith(color: p.textPrimary),
        decoration: InputDecoration(
          hintText: 'Search data',
          hintStyle: HUDFonts.bodyText.copyWith(color: p.textSecondary),
          filled: true,
          fillColor: p.surface,
          isDense: true,
          prefixIcon: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: HUDIcon(HUDIcons.search, size: 18, color: p.textSecondary)),
          prefixIconConstraints:
              const BoxConstraints(minWidth: 44, minHeight: 44),
          suffixIcon: _query.isEmpty
              ? null
              : Semantics(
                  button: true,
                  label: 'Clear text',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      _search.clear();
                      setState(() => _query = '');
                    },
                    child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: HUDIcon(HUDIcons.xmarkCircle,
                            size: 18, color: p.textSecondary)),
                  ),
                ),
          suffixIconConstraints:
              const BoxConstraints(minWidth: 44, minHeight: 44),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(22),
            borderSide: BorderSide.none,
          ),
        ),
      );
}

/// Shows its own current value.
class _WidgetDataRow extends StatelessWidget {
  const _WidgetDataRow({
    super.key,
    required this.source,
    required this.isOnPage,
    required this.isCurrent,
    required this.onTap,
  });

  final WidgetSource source;
  final bool isOnPage;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final sample = WidgetSample.read(source, AppScope.of(context));
    return Semantics(
      button: true,
      selected: isCurrent,
      child: hudRow(
        onTap: onTap,
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 26,
              child: Center(
                  child: HUDIcon(sample.info.symbol,
                      size: 20, color: p.accent)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Text(sample.info.name,
                      style: HUDFonts.bodyText.copyWith(color: p.textPrimary)),
                  if (isOnPage)
                    Text('On page',
                        style:
                            HUDFonts.caption.copyWith(color: p.textSecondary)),
                ],
              ),
            ),
            Text(
                sample.isFresh
                    ? '${sample.text} ${sample.unit}'.trimRight()
                    : sample.unit,
                maxLines: 1,
                style: HUDFonts.subheadline.copyWith(
                    color: p.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()])),
            if (isCurrent)
              HUDIcon(HUDIcons.checkmark, size: 20, color: p.accent),
          ],
        ),
      ),
    );
  }
}
