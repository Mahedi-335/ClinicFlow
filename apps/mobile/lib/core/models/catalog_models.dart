/// Service + diagnostic catalog models mirroring the backend shapes
/// (packages/shared/src/billing.ts serviceCatalog* schemas,
/// packages/shared/src/clinical.ts diagnosticCatalog* schemas).
///
/// Money is integer minor units end to end (৳1 = 100), exactly like
/// the backend. A service item is either organization-wide
/// ([ServiceCatalogItem.facilityId] null, usable at every facility)
/// or scoped to one facility. Diagnostic items are organization-wide
/// only. Codes are unique per organization and cannot change after
/// creation (neither update schema carries `code`); retiring an item
/// is `status: inactive`, never a delete.
library;

/// Backend SERVICE_CATEGORIES, in display order.
const serviceCategories = ['consultation', 'procedure', 'diagnostic', 'other'];

class ServiceCatalogItem {
  const ServiceCatalogItem({
    required this.id,
    required this.code,
    required this.name,
    required this.category,
    required this.priceMinor,
    this.facilityId,
    this.currency = 'BDT',
    this.taxRateBps = 0,
    this.diagnosticCatalogItemId,
    this.status = 'active',
    this.version = 1,
  });

  final String id;

  /// Null = all facilities; otherwise only that facility may bill it.
  final String? facilityId;
  final String code;
  final String name;

  /// One of [serviceCategories].
  final String category;
  final int priceMinor;
  final String currency;

  /// Tax rate in basis points: 500 = 5.00%.
  final int taxRateBps;

  /// Optional linked diagnostic catalog item.
  final String? diagnosticCatalogItemId;

  /// `active` | `inactive`.
  final String status;

  /// Optimistic-lock version; required by the update endpoint.
  final int version;

  bool get isActive => status == 'active';

  ServiceCatalogItem copyWith({
    String? name,
    String? category,
    int? priceMinor,
    String? currency,
    int? taxRateBps,
    String? diagnosticCatalogItemId,
    bool clearDiagnosticLink = false,
    String? status,
    int? version,
  }) =>
      ServiceCatalogItem(
        id: id,
        facilityId: facilityId,
        code: code,
        name: name ?? this.name,
        category: category ?? this.category,
        priceMinor: priceMinor ?? this.priceMinor,
        currency: currency ?? this.currency,
        taxRateBps: taxRateBps ?? this.taxRateBps,
        diagnosticCatalogItemId: clearDiagnosticLink
            ? null
            : (diagnosticCatalogItemId ?? this.diagnosticCatalogItemId),
        status: status ?? this.status,
        version: version ?? this.version,
      );

  @override
  bool operator ==(Object other) =>
      other is ServiceCatalogItem &&
      other.id == id &&
      other.facilityId == facilityId &&
      other.code == code &&
      other.name == name &&
      other.category == category &&
      other.priceMinor == priceMinor &&
      other.currency == currency &&
      other.taxRateBps == taxRateBps &&
      other.diagnosticCatalogItemId == diagnosticCatalogItemId &&
      other.status == status &&
      other.version == version;

  @override
  int get hashCode => Object.hash(
        id,
        facilityId,
        code,
        name,
        category,
        priceMinor,
        currency,
        taxRateBps,
        diagnosticCatalogItemId,
        status,
        version,
      );
}

class DiagnosticCatalogItem {
  const DiagnosticCatalogItem({
    required this.id,
    required this.code,
    required this.name,
    required this.priceMinor,
    this.category,
    this.specimenType,
    this.currency = 'BDT',
    this.referenceRange,
    this.turnaroundHours,
    this.status = 'active',
  });

  final String id;
  final String code;
  final String name;

  /// Free text on the backend (e.g. Haematology), unlike services.
  final String? category;
  final String? specimenType;
  final int priceMinor;
  final String currency;
  final String? referenceRange;

  /// 1..720 when set.
  final int? turnaroundHours;

  /// `active` | `inactive`.
  final String status;

  bool get isActive => status == 'active';

  DiagnosticCatalogItem copyWith({
    String? name,
    String? category,
    bool clearCategory = false,
    String? specimenType,
    bool clearSpecimenType = false,
    int? priceMinor,
    String? currency,
    String? referenceRange,
    bool clearReferenceRange = false,
    int? turnaroundHours,
    bool clearTurnaround = false,
    String? status,
  }) =>
      DiagnosticCatalogItem(
        id: id,
        code: code,
        name: name ?? this.name,
        category: clearCategory ? null : (category ?? this.category),
        specimenType:
            clearSpecimenType ? null : (specimenType ?? this.specimenType),
        priceMinor: priceMinor ?? this.priceMinor,
        currency: currency ?? this.currency,
        referenceRange: clearReferenceRange
            ? null
            : (referenceRange ?? this.referenceRange),
        turnaroundHours:
            clearTurnaround ? null : (turnaroundHours ?? this.turnaroundHours),
        status: status ?? this.status,
      );

  @override
  bool operator ==(Object other) =>
      other is DiagnosticCatalogItem &&
      other.id == id &&
      other.code == code &&
      other.name == name &&
      other.category == category &&
      other.specimenType == specimenType &&
      other.priceMinor == priceMinor &&
      other.currency == currency &&
      other.referenceRange == referenceRange &&
      other.turnaroundHours == turnaroundHours &&
      other.status == status;

  @override
  int get hashCode => Object.hash(
        id,
        code,
        name,
        category,
        specimenType,
        priceMinor,
        currency,
        referenceRange,
        turnaroundHours,
        status,
      );
}

/// Parse a taka amount typed by a person ("800", "800.5", "1,250.50",
/// "৳800") into integer minor units. Returns null for anything that
/// is not a non-negative amount with at most 2 decimal places, so
/// money never goes through floating point.
int? parsePriceMinor(String raw) {
  final cleaned = raw.trim().replaceAll('৳', '').replaceAll(',', '').trim();
  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(cleaned);
  if (match == null) return null;
  final whole = int.tryParse(match.group(1)!);
  if (whole == null || whole > 10000000000) return null;
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  return whole * 100 + int.parse(fraction);
}

/// Minor units back to a plain editable amount: 80000 -> "800",
/// 80050 -> "800.50".
String priceInputText(int priceMinor) {
  final whole = priceMinor ~/ 100;
  final fraction = priceMinor % 100;
  if (fraction == 0) return '$whole';
  return '$whole.${fraction.toString().padLeft(2, '0')}';
}

/// Parse a tax percent ("5", "2.5") into basis points (500, 250).
/// Empty means no tax. Null = invalid (negative, >100, >2 decimals).
int? parseTaxRateBps(String raw) {
  final cleaned = raw.trim().replaceAll('%', '').trim();
  if (cleaned.isEmpty) return 0;
  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(cleaned);
  if (match == null) return null;
  final bps = int.parse(match.group(1)!) * 100 +
      int.parse((match.group(2) ?? '').padRight(2, '0'));
  return bps > 10000 ? null : bps;
}

/// Basis points back to a plain percent: 500 -> "5", 250 -> "2.5".
String taxInputText(int taxRateBps) {
  if (taxRateBps == 0) return '';
  final whole = taxRateBps ~/ 100;
  final fraction = taxRateBps % 100;
  if (fraction == 0) return '$whole';
  final text =
      fraction.toString().padLeft(2, '0').replaceAll(RegExp(r'0$'), '');
  return '$whole.$text';
}
