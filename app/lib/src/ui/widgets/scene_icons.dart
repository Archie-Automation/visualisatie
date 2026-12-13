import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'heater_icon.dart';

/// Named icon → Material (of Font Awesome waar Material ontbreekt).
/// Keys worden letterlijk in house.json opgeslagen — toevoegen mag, hernoemen niet.
IconData sceneIconFor(String? name) => switch (name) {
      'door' => Icons.door_front_door_outlined,
      'moon' => Icons.nights_stay_outlined,
      'sun' => Icons.wb_sunny_outlined,
      'bed' => Icons.bed_outlined,
      'home' => Icons.home_outlined,
      'star' => Icons.star_border_outlined,
      'movie' => Icons.movie_outlined,
      'book' => Icons.menu_book_outlined,
      'family' => Icons.people_outline,
      'welcome' => Icons.waving_hand_outlined,
      'travel' => Icons.luggage_outlined,
      'power' => Icons.power_settings_new,
      'volume' => Icons.volume_up_outlined,
      'auto' => Icons.settings_suggest_outlined,
      'snow' => Icons.ac_unit,
      'flame' => Icons.local_fire_department_outlined,
      'fan' => Icons.air,
      'drop' => Icons.water_drop_outlined,
      'lamp' => Icons.lightbulb_outline,
      'blinds' => Icons.blinds_outlined,
      'thermo' => Icons.thermostat_outlined,
      'dinner' => Icons.restaurant_outlined,
      'coffee' => Icons.coffee_outlined,
      'music' => Icons.music_note_outlined,
      // Material heeft geen gitaar; Font Awesome wel (geen CustomPaint).
      'guitar' || 'gitaar' => FontAwesomeIcons.guitar.data,
      'present' || 'aanwezig' => Icons.person_outline,
      'away' || 'afwezig' => Icons.person_off_outlined,
      'garden_light' || 'tuinverlichting' => Icons.light_outlined,
      'billboard' || 'reklamebord' => Icons.signpost_outlined,
      'christmas_tree' || 'kerstboom' => Icons.park_outlined,
      _ => Icons.auto_awesome_outlined,
    };

/// Scene-icoon als widget (custom outlines + Material).
Widget sceneIconWidget(
  String? name, {
  required double size,
  required Color color,
}) {
  final data = sceneIconFor(name);
  return iconWidgetForData(data, size: size, color: color) ??
      Icon(data, size: size, color: color);
}

/// Stable list of icon names exposed in the scene editor picker.
const kSceneIconPalette = <String>[
  'welcome',
  'door',
  'moon',
  'sun',
  'bed',
  'home',
  'present',
  'away',
  'star',
  'movie',
  'book',
  'family',
  'travel',
  'power',
  'volume',
  'auto',
  'snow',
  'flame',
  'fan',
  'drop',
  'lamp',
  'garden_light',
  'billboard',
  'christmas_tree',
  'blinds',
  'thermo',
  'dinner',
  'coffee',
  'music',
  'guitar',
];
