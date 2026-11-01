import 'package:flutter_riverpod/flutter_riverpod.dart';

final gateIdProvider = StateProvider<String>((ref) => 'Gate 1');

final gateModeProvider = StateProvider<GateMode>((ref) => GateMode.entry);

enum GateMode { entry, exit }
