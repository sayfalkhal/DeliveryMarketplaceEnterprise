import 'package:flutter/widgets.dart';

String featureCopy(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;
