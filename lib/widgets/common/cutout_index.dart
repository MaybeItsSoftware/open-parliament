import 'dart:convert';

import 'package:flutter/services.dart';

/// One cutout photo and its scissor-cut outline, in image pixels.
class CutoutImage {
  final String asset;
  final Size size;
  final List<Offset> outline;
  final String? credit;
  final String? licence;

  const CutoutImage({
    required this.asset,
    required this.size,
    required this.outline,
    this.credit,
    this.licence,
  });

  /// The area to lay out: the photo plus any outline above or beside it.
  /// The bottom stays at the photo's edge so the cutout sits flush.
  Rect get frame {
    var left = 0.0, top = 0.0, right = size.width;
    for (final point in outline) {
      if (point.dx < left) left = point.dx;
      if (point.dx > right) right = point.dx;
      if (point.dy < top) top = point.dy;
    }
    return Rect.fromLTRB(left, top, right, size.height);
  }

  factory CutoutImage._fromJson(String file, Map<String, dynamic> json) {
    return CutoutImage(
      asset: '${CutoutIndex.directory}/$file',
      size: Size((json['w'] as num).toDouble(), (json['h'] as num).toDouble()),
      outline: [
        for (final point in json['outline'] as List)
          Offset(
            ((point as List)[0] as num).toDouble(),
            (point[1] as num).toDouble(),
          ),
      ],
      credit: json['credit'] as String?,
      licence: json['licence'] as String?,
    );
  }
}

/// All the cutouts of one member.
class MemberCutout {
  final CutoutImage portrait;
  final List<CutoutImage> variants;

  const MemberCutout(this.portrait, this.variants);

  /// The main portrait when [variant] is null or there are no extra photos;
  /// otherwise the extra photo at `variant % variants.length`.
  CutoutImage image([int? variant]) =>
      variant == null || variants.isEmpty
          ? portrait
          : variants[variant % variants.length];
}

/// `assets/cutouts/index.json`, read once per asset bundle.
class CutoutIndex {
  static const directory = 'assets/cutouts';

  final Map<int, MemberCutout> members;
  final String portraitCredit;

  const CutoutIndex(this.members, this.portraitCredit);

  static final _loading = Expando<Future<CutoutIndex>>();
  static final _loaded = Expando<CutoutIndex>();

  /// The index if [load] has already finished for [bundle].
  static CutoutIndex? peek(AssetBundle bundle) => _loaded[bundle];

  /// Never fails: a missing or malformed index reads as empty.
  static Future<CutoutIndex> load(AssetBundle bundle) =>
      _loading[bundle] ??= _read(bundle);

  static Future<CutoutIndex> _read(AssetBundle bundle) async {
    CutoutIndex index;
    try {
      index = parse(await bundle.loadString('$directory/index.json'));
    } catch (_) {
      index = const CutoutIndex({}, '');
    }
    return _loaded[bundle] = index;
  }

  static CutoutIndex parse(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final members = <int, MemberCutout>{};
    for (final entry in (json['members'] as Map<String, dynamic>).entries) {
      final id = int.parse(entry.key);
      final data = entry.value as Map<String, dynamic>;
      members[id] = MemberCutout(
        CutoutImage._fromJson('$id.webp', data),
        [
          for (final variant in data['variants'] as List? ?? const [])
            CutoutImage._fromJson(
              (variant as Map<String, dynamic>)['file'] as String,
              variant,
            ),
        ],
      );
    }
    return CutoutIndex(members, json['portraitCredit'] as String? ?? '');
  }
}
