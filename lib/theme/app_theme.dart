import 'package:flutter/material.dart';

/// App-wide light and dark themes. Colours come from the redesign mockups.
class AppTheme {
  const AppTheme._();

  static const _seed = Color(0xFF006B3C);

  static final ThemeData light = _build(
    ColorScheme.fromSeed(seedColor: _seed).copyWith(
      primary: _seed,
      onPrimary: Colors.white,
      secondaryContainer: const Color(0xFFCFE8D5),
      onSecondaryContainer: const Color(0xFF171D19),
      surface: const Color(0xFFF5FBF4),
      onSurface: const Color(0xFF171D19),
      onSurfaceVariant: const Color(0xFF56605A),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFF0F5EF),
      surfaceContainer: const Color(0xFFEAF0E9),
      outline: const Color(0xFF6F7A72),
      outlineVariant: const Color(0xFFDBE2DA),
      surfaceTint: Colors.transparent,
    ),
    card: Colors.white,
    tabDivider: const Color(0xFFC4CCC4),
  );

  static final ThemeData dark = _build(
    ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF8BD8A6),
      onPrimary: const Color(0xFF00391E),
      secondaryContainer: const Color(0xFF24513A),
      onSecondaryContainer: const Color(0xFFDEE4DE),
      surface: const Color(0xFF0F1511),
      onSurface: const Color(0xFFDEE4DE),
      onSurfaceVariant: const Color(0xFFAAB4AB),
      surfaceContainerLowest: const Color(0xFF0A0F0C),
      surfaceContainerLow: const Color(0xFF171D19),
      surfaceContainer: const Color(0xFF1B211D),
      outline: const Color(0xFF89938B),
      outlineVariant: const Color(0xFF29312B),
      surfaceTint: Colors.transparent,
    ),
    card: const Color(0xFF1B211D),
    tabDivider: const Color(0xFF353D37),
  );

  static ThemeData _build(
    ColorScheme scheme, {
    required Color card,
    required Color tabDivider,
  }) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
    );
    // Height only: a minimum width would change how button rows lay out.
    final button = ButtonStyle(
      shape: WidgetStatePropertyAll(shape),
      minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
    );
    final base = ThemeData(colorScheme: scheme, useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
          fontSize: 20,
          height: 1.2,
          fontWeight: FontWeight.w500,
          color: scheme.onSurface,
        ),
      ),
      // [UnderlineTabs] reads dividerColor from here too.
      tabBarTheme: TabBarThemeData(
        indicatorColor: scheme.primary,
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        dividerColor: tabDivider,
        indicatorSize: TabBarIndicatorSize.tab,
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        elevation: 0,
        indicatorColor: scheme.secondaryContainer,
        indicatorShape: shape,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        modalBackgroundColor: scheme.surfaceContainerLow,
      ),
      chipTheme: base.chipTheme.copyWith(shape: shape),
      filledButtonTheme: FilledButtonThemeData(style: button),
      outlinedButtonTheme: OutlinedButtonThemeData(style: button),
      elevatedButtonTheme: ElevatedButtonThemeData(style: button),
      textButtonTheme: TextButtonThemeData(style: button),
      segmentedButtonTheme: SegmentedButtonThemeData(style: button),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}
