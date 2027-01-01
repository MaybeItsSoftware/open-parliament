import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/standing_order.dart';
import 'standing_orders_data.dart';

/// Helper utilities for detecting and presenting Standing Orders in Hansard text.
abstract class StandingOrderHelpers {
  static final RegExp _regex = RegExp(
    r'(?:Standing\s+Orders?\s+(?:Nos?\.\s*)?|S\.O\.\s*(?:Nos?\.\s*)?)\s*(\d+[A-Z]?)',
    caseSensitive: false,
  );

  /// Scans [text] for Standing Order mentions and returns matching [StandingOrder] items.
  static List<StandingOrder> detectStandingOrders(
    String text, {
    String house = 'Commons',
  }) {
    if (text.isEmpty) return const [];
    final matches = _regex.allMatches(text);
    final results = <StandingOrder>[];
    final seenIds = <String>{};

    for (final match in matches) {
      final numberStr = match.group(1);
      if (numberStr == null) continue;
      final order = StandingOrdersData.find(numberStr, house: house);
      if (order != null && !seenIds.contains(order.id)) {
        seenIds.add(order.id);
        results.add(order);
      }
    }
    return results;
  }

  /// Opens Parliament's page for [order] in the system's in-app browser.
  static Future<void> read(StandingOrder order) => launchUrl(
        Uri.parse(order.url),
        mode: LaunchMode.inAppBrowserView,
      );

  /// What a mention of [order] in a debate opens: its name and where to read
  /// it.
  static void showStandingOrderSheet(
    BuildContext context,
    StandingOrder order,
  ) {
    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(order.title, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                '${order.displayLabel}, House of ${order.house}, as at '
                '${StandingOrdersData.asAt[order.house]}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => unawaited(read(order)),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Read it on Parliament\'s site'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
