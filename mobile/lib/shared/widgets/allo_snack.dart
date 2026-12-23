import 'package:flutter/material.dart';

/// Message bref en bas d'écran (style défini par le thème).
void showAlloSnack(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
