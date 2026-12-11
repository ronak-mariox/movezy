import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:movezy_user_app/Services/booking_service.dart';
import 'package:url_launcher/url_launcher.dart';

/// In-app tax invoice for a completed booking, laid out as in the client's
/// invoice document:
///
///   [Movezy logo]                          TAX INVOICE
///                                    MZ-INV-2611-00008
///                                 15 Nov 2026, 1:57 pm
///   Movezy · Goods delivery & logistics
///   Sairaj City, Phursungi, Pune 412308
///   GSTIN 27ACFFM4170N1ZT
///
/// followed by who it is billed to, the trip, the charges, taxes and total.
/// The same numbers are in the PDF (Download PDF at the bottom).
class InvoiceScreen extends StatefulWidget {
  final String bookingId;
  const InvoiceScreen({super.key, required this.bookingId});

  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  static const _bg = Color(0xFFF7F3EF);
  static const _ink = Color(0xFF1F1F1F);
  static const _muted = Color(0xFF7A7A7A);
  static const _rule = Color(0xFFEDE7E1);
  static const _orange = Color(0xFFFF6200);
  static const _green = Color(0xFF1F8B4C);

  Map<String, dynamic>? _inv;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await BookingService.getInvoice(widget.bookingId);
      final data = res['data'] is Map ? res['data'] : res;
      if (!mounted) return;
      setState(() {
        _inv = Map<String, dynamic>.from(data as Map);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  // ── helpers ──
  num _n(dynamic v) => v is num ? v : num.tryParse('${v ?? ''}') ?? 0;
  Map<String, dynamic> _m(dynamic v) =>
      v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  String _s(dynamic v) => (v ?? '').toString().trim();

  String _money(num v) =>
      '₹${NumberFormat('#,##,##0.00', 'en_IN').format(v)}';

  /// "15 Nov 2026, 1:57 pm" in the phone's local time (IST for customers).
  String _date(dynamic iso) {
    final d = DateTime.tryParse(_s(iso))?.toLocal();
    if (d == null) return '';
    return '${DateFormat('d MMM yyyy').format(d)}, '
        '${DateFormat('h:mm').format(d)} ${d.hour < 12 ? 'am' : 'pm'}';
  }

  Future<void> _openPdf() async {
    final url = _s(_inv?['pdfUrl']);
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text("The PDF copy isn't ready yet. Please try again in a minute."),
      ));
      return;
    }
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't open the PDF.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ));

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        toolbarHeight: 72,
        titleSpacing: 16,
        title: Row(
          children: [
            GestureDetector(
              onTap: () => Navigator.of(context).maybePop(),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(Icons.chevron_left, color: _ink, size: 28),
              ),
            ),
            const SizedBox(width: 14),
            const Text(
              'Tax invoice',
              style: TextStyle(
                  color: _ink, fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _orange))
          : _error != null
              ? _errorView()
              : _content(),
      bottomNavigationBar: _inv == null
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: _openPdf,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _orange,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Download PDF',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
    );
  }

  Widget _errorView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.receipt_long_outlined, size: 48, color: _muted),
              const SizedBox(height: 12),
              Text(_error ?? "Couldn't load the invoice.",
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _muted, fontSize: 14)),
              const SizedBox(height: 16),
              OutlinedButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      );

  Widget _content() {
    final inv = _inv!;
    final company = _m(inv['company']);
    final billed = _m(inv['billedTo']);
    final trip = _m(inv['trip']);
    final split = _m(inv['taxBreakdown']);

    final identity = <String>[
      _s(company['tradeLine']).isEmpty
          ? 'Movezy · Goods delivery & logistics'
          : _s(company['tradeLine']),
      if (_s(company['legalName']).isNotEmpty &&
          _s(company['legalName']) != 'Movezy')
        _s(company['legalName']),
      if (_s(company['address']).isNotEmpty) _s(company['address']),
      if (_s(company['gstin'] ?? inv['companyGstin']).isNotEmpty)
        'GSTIN ${_s(company['gstin'] ?? inv['companyGstin'])}',
    ];

    final perKm = _n(inv['perKmRate']);
    final km = _n(inv['distanceKm']);
    final includedKm = _n(inv['includedKm']);
    final priced = perKm > 0 && km > 0;
    final chargeableKm = (km - includedKm) < 0 ? 0 : km - includedKm;

    final charges = <MapEntry<String, num>>[
      MapEntry(
          priced && includedKm > 0
              ? 'Base fare (incl. first ${includedKm.toStringAsFixed(0)} km)'
              : 'Base fare',
          _n(inv['baseFare'])),
      MapEntry(
          priced
              ? 'Distance (${chargeableKm.toStringAsFixed(1)} km × ₹${perKm.toString()}/km)'
              : 'Distance charge',
          _n(inv['distanceCharge'])),
      MapEntry('Time charge', _n(inv['timeCharge'])),
      MapEntry('Surge charge', _n(inv['surgeCharge'])),
      MapEntry('Add-ons', _n(inv['addonCharges'])),
      MapEntry('Extra stops', _n(inv['stopCharges'])),
      MapEntry('Loading / unloading', _n(inv['loadingUnloadingCharge'])),
      MapEntry('Waiting charge', _n(inv['waitingCharge'])),
      MapEntry('Toll charges', _n(inv['tollCharges'])),
      MapEntry('Minimum fare adjustment', _n(inv['minimumFareAdjustment'])),
    ].where((e) => e.value > 0).toList();

    final discounts = <MapEntry<String, num>>[
      MapEntry('Promo discount', _n(inv['promoDiscount'])),
      MapEntry('Coin discount', _n(inv['coinDiscount'])),
      MapEntry('Enterprise discount', _n(inv['enterpriseDiscount'])),
    ].where((e) => e.value > 0).toList();

    final taxes = <MapEntry<String, num>>[];
    if (_s(split['supplyType']) == 'INTRA_STATE') {
      taxes.add(MapEntry('CGST (${split['cgstRate']}%)', _n(split['cgstAmount'])));
      taxes.add(MapEntry('SGST (${split['sgstRate']}%)', _n(split['sgstAmount'])));
    } else if (_s(split['supplyType']) == 'INTER_STATE') {
      taxes.add(MapEntry('IGST (${split['igstRate']}%)', _n(split['igstAmount'])));
    } else if (_n(inv['totalTax']) > 0) {
      taxes.add(MapEntry('GST (${_n(inv['gstPercentage'])}%)', _n(inv['totalTax'])));
    }

    final paid = _s(inv['status']) == 'PAID';
    final pos = _s(split['placeOfSupplyCode']).isEmpty
        ? ''
        : '${_s(split['placeOfSupplyName'])} (${_s(split['placeOfSupplyCode'])})'.trim();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header, as in the document ──
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Image.asset('assets/invoice_logo.png',
                      height: 50, fit: BoxFit.contain),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'TAX INVOICE',
                          style: TextStyle(
                            color: _muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _s(inv['invoiceNumber']),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                              color: _ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _date(inv['generatedAt'] ?? inv['createdAt']),
                          style: const TextStyle(color: _muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              for (final line in identity)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(line,
                      style: const TextStyle(
                          color: _muted, fontSize: 13.5, height: 1.3)),
                ),

              _divider(),

              // ── Billed to ──
              _label('Billed to'),
              Text(_s(billed['name']).isEmpty ? 'Customer' : _s(billed['name']),
                  style: const TextStyle(
                      color: _ink, fontSize: 14.5, fontWeight: FontWeight.w600)),
              if (_s(billed['mobileNumber']).isNotEmpty)
                _sub('+91 ${_s(billed['mobileNumber'])}'),
              if (_s(inv['customerGstin']).isNotEmpty)
                _sub('GSTIN ${_s(inv['customerGstin'])}'),
              if (pos.isNotEmpty) _sub('Place of supply: $pos'),

              // ── Trip ──
              if (trip.isNotEmpty) ...[
                const SizedBox(height: 16),
                _label('Trip'),
                _kv('Booking', '#${_s(trip['bookingNumber'])}'),
                if (_s(trip['vehicle']).isNotEmpty)
                  _kv('Vehicle', _s(trip['vehicle'])),
                if (_s(trip['pickup']).isNotEmpty)
                  _kv('From', _s(trip['pickup'])),
                if (_s(trip['drop']).isNotEmpty) _kv('To', _s(trip['drop'])),
                if (_s(trip['completedAt']).isNotEmpty)
                  _kv('Completed', _date(trip['completedAt'])),
              ],

              _divider(),

              // ── Charges ──
              _label('Charges'),
              for (final c in charges) _amount(c.key, c.value),
              _amount('Subtotal', _n(inv['subtotal']), bold: true),
              for (final d in discounts)
                _amount(d.key, d.value, negative: true),
              for (final t in taxes) _amount(t.key, t.value),

              _divider(),

              Row(
                children: [
                  const Text('Total',
                      style: TextStyle(
                          color: _ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(width: 8),
                  if (paid)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text('PAID',
                          style: TextStyle(
                              color: _green,
                              fontSize: 11,
                              fontWeight: FontWeight.w700)),
                    ),
                  const Spacer(),
                  Text(_money(_n(inv['grandTotal'])),
                      style: const TextStyle(
                          color: _ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w800)),
                ],
              ),
              if (paid && _s(inv['paidAt']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Paid on ${_date(inv['paidAt'])}',
                      style: const TextStyle(color: _muted, fontSize: 12)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'This is a computer-generated invoice and does not require a signature.',
          textAlign: TextAlign.center,
          style: TextStyle(color: _muted, fontSize: 11.5),
        ),
      ],
    );
  }

  Widget _divider() => Container(
        margin: const EdgeInsets.symmetric(vertical: 16),
        height: 1,
        color: _rule,
      );

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t.toUpperCase(),
            style: const TextStyle(
                color: _muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8)),
      );

  Widget _sub(String t) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(t, style: const TextStyle(color: _muted, fontSize: 13)),
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 82,
              child: Text(k,
                  style: const TextStyle(color: _muted, fontSize: 13)),
            ),
            Expanded(
              child: Text(v,
                  style: const TextStyle(color: _ink, fontSize: 13, height: 1.3)),
            ),
          ],
        ),
      );

  Widget _amount(String label, num value,
          {bool bold = false, bool negative = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      color: bold ? _ink : _muted,
                      fontSize: 13.5,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
            ),
            const SizedBox(width: 12),
            Text('${negative ? '− ' : ''}${_money(value)}',
                style: TextStyle(
                    color: negative ? _green : (bold ? _ink : _ink),
                    fontSize: 13.5,
                    fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
          ],
        ),
      );
}
