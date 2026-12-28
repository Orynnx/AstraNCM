import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void showErrorFeedback(BuildContext context, String message, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      action: SnackBarAction(
        label: '复制错误信息',
        onPressed: () =>
            Clipboard.setData(ClipboardData(text: error.toString())),
      ),
    ),
  );
}
