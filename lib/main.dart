import 'dart:async';
import 'dart:math' as math;

import 'package:orbit_dash/achievements.dart';
import 'package:orbit_dash/account_scoped_preferences.dart';
import 'package:orbit_dash/audio/game_audio_manager.dart';
import 'package:orbit_dash/daily_challenges.dart';
import 'package:orbit_dash/cloud_inventory_sync_service.dart';
import 'package:orbit_dash/cosmetics_ownership_store.dart';
import 'package:orbit_dash/player_sync_mappers.dart';
import 'package:orbit_dash/data/player/player_lifecycle_coordinator.dart';
import 'package:orbit_dash/firebase_player_identity.dart';
import 'package:orbit_dash/gem_wallet.dart';
import 'package:orbit_dash/gem_shop.dart';
import 'package:orbit_dash/gem_purchase_service.dart';
import 'package:orbit_dash/local_data_preflight.dart';
import 'package:orbit_dash/local_data_quarantine.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_statistics.dart';
import 'package:orbit_dash/skins.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'orbit_game_logic.dart';
part 'src/app_authentication.dart';
part 'src/game_page.dart';
part 'src/game_painter.dart';
part 'src/cosmetic_ui.dart';
part 'src/gem_shop.dart';

Color _cosmeticRarityColor(CosmeticRarity rarity) => switch (rarity) {
  CosmeticRarity.free => const Color(0xFFD1D5DB),
  CosmeticRarity.common => const Color(0xFF9CA3AF),
  CosmeticRarity.rare => const Color(0xFF3B82F6),
  CosmeticRarity.epic => const Color(0xFFA855F7),
  CosmeticRarity.legendary => const Color(0xFFF59E0B),
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OrbitDashApp());
}
