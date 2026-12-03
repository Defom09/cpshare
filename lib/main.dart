import 'package:flutter/material.dart';

import 'app.dart';
import 'services/share_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = ShareController();
  await controller.bootstrap();
  runApp(CpShareApp(controller: controller));
}
