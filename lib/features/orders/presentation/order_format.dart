import 'package:flutter/material.dart';

import '../../products/domain/product.dart';

String orderAmount(int paise) {
  final whole = formatInrPaise(paise - paise % 100);
  return paise % 100 == 0
      ? whole
      : '$whole.${(paise % 100).toString().padLeft(2, '0')}';
}

String orderTime(BuildContext context, DateTime timestamp) {
  final local = timestamp.toLocal();
  return '${MaterialLocalizations.of(context).formatMediumDate(local)} · ${TimeOfDay.fromDateTime(local).format(context)}';
}
