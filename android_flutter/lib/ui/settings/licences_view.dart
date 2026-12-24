// Font licences and the map data credit.
import 'package:flutter/services.dart';

import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

class LicencesView extends StatefulWidget {
  const LicencesView({super.key});

  @override
  State<LicencesView> createState() => _LicencesViewState();
}

class _LicencesViewState extends State<LicencesView> {
  static const List<(String, String)> _fonts = <(String, String)>[
    ('Inter', 'assets/fonts/Inter-OFL.txt'),
    ('Roboto Flex', 'assets/fonts/RobotoFlex-OFL.txt'),
  ];

  final Map<String, Future<String>> _texts = <String, Future<String>>{
    for (final (String, String) font in _fonts) font.$2: _load(font.$2),
  };

  static Future<String> _load(String asset) async {
    try {
      return await rootBundle.loadString(asset);
    } on Object {
      return 'The licence text could not be loaded. This font uses the SIL '
          'Open Font License 1.1: https://openfontlicense.org';
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle style = HUDFonts.footnote
        .copyWith(color: HUDThemeScope.of(context).textSecondary);
    return HUDNavPage(
      title: 'Licences',
      children: <Widget>[
        HUDListSection(
          header: const HUDListHeader('Speed limit data'),
          children: <Widget>[
            hudRow(
              child: Text(
                '\u00A9 OpenStreetMap contributors. Available under the Open '
                'Database License (ODbL): openstreetmap.org/copyright',
                style: style,
              ),
            ),
          ],
        ),
        for (final (String, String) font in _fonts)
          HUDListSection(
            header: HUDListHeader(font.$1),
            children: <Widget>[
              hudRow(
                child: FutureBuilder<String>(
                  future: _texts[font.$2],
                  builder:
                      (BuildContext context, AsyncSnapshot<String> text) =>
                          Text(text.data ?? 'Loading', style: style),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
