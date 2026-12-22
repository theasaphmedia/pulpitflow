/// One way to give to a church: bank transfer or the church's own online
/// giving page.
enum GivingKind { bank, link }

class GivingOption {
  const GivingOption({
    this.id,
    required this.churchId,
    required this.label,
    required this.kind,
    this.bankName,
    this.accountName,
    this.accountNumber,
    this.url,
    this.note,
    this.sort = 0,
    this.updatedAt,
  });

  final String? id;
  final String churchId;
  final String label;
  final GivingKind kind;
  final String? bankName;
  final String? accountName;
  final String? accountNumber;
  final String? url;
  final String? note;
  final int sort;
  final DateTime? updatedAt;

  /// The site a link opens, shown before members tap it.
  String? get host => url == null ? null : Uri.tryParse(url!)?.host;

  factory GivingOption.fromSupabase(Map<String, dynamic> r) => GivingOption(
    id: r['id'] as String?,
    churchId: r['church_id'] as String,
    label: r['label'] as String,
    kind: r['kind'] == 'link' ? GivingKind.link : GivingKind.bank,
    bankName: r['bank_name'] as String?,
    accountName: r['account_name'] as String?,
    accountNumber: r['account_number'] as String?,
    url: r['url'] as String?,
    note: r['note'] as String?,
    sort: (r['sort'] as num?)?.toInt() ?? 0,
    updatedAt: DateTime.tryParse(r['updated_at'] as String? ?? '')?.toLocal(),
  );

  Map<String, dynamic> toSupabase() => {
    'church_id': churchId,
    'label': label.trim(),
    'kind': kind.name,
    'bank_name': kind == GivingKind.bank ? _t(bankName) : null,
    'account_name': kind == GivingKind.bank ? _t(accountName) : null,
    'account_number': kind == GivingKind.bank ? _t(accountNumber) : null,
    'url': kind == GivingKind.link ? _t(url) : null,
    'note': _t(note),
    'sort': sort,
  };

  GivingOption copyWith({String? id, int? sort, DateTime? updatedAt}) =>
      GivingOption(
        id: id ?? this.id,
        churchId: churchId,
        label: label,
        kind: kind,
        bankName: bankName,
        accountName: accountName,
        accountNumber: accountNumber,
        url: url,
        note: note,
        sort: sort ?? this.sort,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  static String? _t(String? s) {
    final v = s?.trim() ?? '';
    return v.isEmpty ? null : v;
  }
}
