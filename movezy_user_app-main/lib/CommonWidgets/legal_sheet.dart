import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:movezy_user_app/ApiUrls/api_urls.dart';

// Terms, Privacy, Refund and Cancellation policies, read live from the admin
// panel's Content & Policies page (GET /content/:type). Nothing is bundled:
// whatever the admin publishes is what the customer sees on the next open, the
// same copy the website shows. If the request fails, the last copy fetched in
// this session is reused; failing that, the sheet offers a retry.
//
// The CMS stores a small subset of HTML (headings, paragraphs, lists, bold,
// links, tables). LegalDocumentView turns that into native text.
// Keep this file identical in the user and driver apps except for the ApiUrls
// import.

final Map<String, _LegalDoc> _sessionCache = {};

class _LegalDoc {
  final String title;
  final String content;
  const _LegalDoc(this.title, this.content);
}

class _NotPublished implements Exception {}

Future<_LegalDoc?> _fetchOne(String type) async {
  final res = await http
      .get(Uri.parse('${ApiUrls.baseUrlApi}/content/$type'))
      .timeout(const Duration(seconds: 8));
  if (res.statusCode == 404) return null;
  if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
  final data = jsonDecode(res.body)['data']?['content'];
  final content = data is Map ? data['content'] : null;
  if (content is! String || content.trim().isEmpty) return null;
  final title = data['title'];
  return _LegalDoc(title is String ? title : '', content);
}

/// Fetches [type]; when it is not published (404) tries [fallbackType].
Future<_LegalDoc> _fetchLegal(String type, String? fallbackType) async {
  try {
    final doc = await _fetchOne(type) ??
        (fallbackType != null ? await _fetchOne(fallbackType) : null);
    if (doc != null) {
      _sessionCache[type] = doc;
      return doc;
    }
    _sessionCache.remove(type); // unpublished by the admin
    throw _NotPublished();
  } on _NotPublished {
    rethrow;
  } catch (_) {
    // Offline / timeout — fall through to the session copy.
  }
  final cached = _sessionCache[type];
  if (cached != null) return cached;
  throw Exception('unavailable');
}

/// Opens a bottom sheet showing the live published copy of [type]
/// (TERMS, PRIVACY, REFUND, CANCELLATION, DRIVER_TERMS).
void showServerLegalSheet(BuildContext context, String title, String type,
    {String? fallbackType}) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => _LegalSheet(
        title: title, type: type, fallbackType: fallbackType),
  );
}

class _LegalSheet extends StatefulWidget {
  final String title;
  final String type;
  final String? fallbackType;
  const _LegalSheet(
      {required this.title, required this.type, this.fallbackType});

  @override
  State<_LegalSheet> createState() => _LegalSheetState();
}

class _LegalSheetState extends State<_LegalSheet> {
  late Future<_LegalDoc> _future;

  @override
  void initState() {
    super.initState();
    _future = _fetchLegal(widget.type, widget.fallbackType);
  }

  void _retry() => setState(() {
        _future = _fetchLegal(widget.type, widget.fallbackType);
      });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, 12 + MediaQuery.of(context).viewPadding.bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.only(
            topLeft: Radius.circular(24), topRight: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(widget.title,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
              ),
              InkWell(
                onTap: () => Navigator.pop(context),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                      color: Colors.grey.shade100, shape: BoxShape.circle),
                  child: const Icon(Icons.close, size: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Flexible(
            child: FutureBuilder<_LegalDoc>(
              future: _future,
              builder: (ctx, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snap.error is _NotPublished) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Text(
                      'The ${widget.title} will be available here soon.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 14, color: Color(0xFF616161)),
                    ),
                  );
                }
                if (snap.hasError || snap.data == null) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.wifi_off_rounded,
                            size: 36, color: Color(0xFF9E9E9E)),
                        const SizedBox(height: 10),
                        Text(
                          "Couldn't load the ${widget.title}. Please check your connection and try again.",
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 14, color: Color(0xFF616161)),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                            onPressed: _retry, child: const Text('Retry')),
                      ],
                    ),
                  );
                }
                return LegalDocumentView(content: snap.data!.content);
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// HTML subset → widgets
// ---------------------------------------------------------------------------

const _bodyColor = Color(0xFF444444);
const _headColor = Color(0xFF1F1F1F);
const _linkColor = Color(0xFF0082DF);

/// Renders CMS policy content. HTML (the admin editor's output) becomes
/// headings / paragraphs / bullets / table cards; plain text is shown as is.
class LegalDocumentView extends StatelessWidget {
  final String content;
  const LegalDocumentView({super.key, required this.content});

  @override
  Widget build(BuildContext context) {
    final blocks = _looksLikeHtml(content)
        ? _HtmlBlockParser(content).parse()
        : [_Block.paragraph([_Run(content.trim())])];
    return ListView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: blocks.length,
      itemBuilder: (ctx, i) => blocks[i].build(),
    );
  }
}

bool _looksLikeHtml(String s) =>
    RegExp(r'<\s*(p|h[1-6]|ul|ol|li|table|br|strong|b|em|div)\b',
            caseSensitive: false)
        .hasMatch(s);

class _Run {
  final String text;
  final bool bold;
  final bool italic;
  final bool link;
  const _Run(this.text, {this.bold = false, this.italic = false, this.link = false});
}

enum _Kind { h1, h2, h3, p, bullet, numbered, quote, row }

class _Block {
  final _Kind kind;
  final List<_Run> runs;
  final int depth;
  final String marker; // "1." for numbered items
  final List<List<_Run>> cells; // table row
  final List<String> headers;

  _Block(this.kind, this.runs,
      {this.depth = 0,
      this.marker = '',
      this.cells = const [],
      this.headers = const []});

  factory _Block.paragraph(List<_Run> runs) => _Block(_Kind.p, runs);

  static TextSpan _spans(List<_Run> runs, TextStyle base) => TextSpan(
        style: base,
        children: runs
            .map((r) => TextSpan(
                  text: r.text,
                  style: TextStyle(
                    fontWeight: r.bold ? FontWeight.w700 : null,
                    fontStyle: r.italic ? FontStyle.italic : null,
                    color: r.link ? _linkColor : null,
                  ),
                ))
            .toList(),
      );

  Widget build() {
    const body = TextStyle(fontSize: 14, height: 1.55, color: _bodyColor);
    switch (kind) {
      case _Kind.h1:
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text.rich(_spans(runs,
              const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _headColor, height: 1.3))),
        );
      case _Kind.h2:
        return Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 6),
          child: Text.rich(_spans(runs,
              const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _headColor, height: 1.35))),
        );
      case _Kind.h3:
        return Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Text.rich(_spans(runs,
              const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _headColor, height: 1.4))),
        );
      case _Kind.p:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text.rich(_spans(runs, body)),
        );
      case _Kind.quote:
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.only(left: 10),
          decoration: const BoxDecoration(
              border: Border(left: BorderSide(color: Color(0xFFE0E0E0), width: 3))),
          child: Text.rich(_spans(runs, body.copyWith(color: const Color(0xFF757575)))),
        );
      case _Kind.bullet:
      case _Kind.numbered:
        return Padding(
          padding: EdgeInsets.only(left: 4.0 + depth * 14, bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: kind == _Kind.numbered ? 24 : 16,
                child: Text(kind == _Kind.numbered ? marker : '•', style: body),
              ),
              Expanded(child: Text.rich(_spans(runs, body))),
            ],
          ),
        );
      case _Kind.row:
        // Tables don't fit a phone: each row becomes a card, the first cell as
        // its heading and the others labelled with their column headers.
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF7F8FA),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFEDEEF0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < cells.length; i++)
                if (cells[i].any((r) => r.text.trim().isNotEmpty))
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
                    child: i == 0
                        ? Text.rich(_spans(cells[i],
                            body.copyWith(fontWeight: FontWeight.w700, color: _headColor)))
                        : Text.rich(TextSpan(style: body.copyWith(fontSize: 13.5), children: [
                            if (cells.length > 2 && i < headers.length && headers[i].isNotEmpty)
                              TextSpan(
                                  text: '${headers[i]}: ',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600, color: Color(0xFF757575))),
                            _spans(cells[i], body.copyWith(fontSize: 13.5)),
                          ])),
                  ),
            ],
          ),
        );
    }
  }
}

class _HtmlBlockParser {
  final String html;
  _HtmlBlockParser(this.html);

  final List<_Block> _out = [];
  List<_Run> _runs = [];
  _Kind _kind = _Kind.p;
  int _bold = 0, _italic = 0, _link = 0;
  final List<_ListState> _lists = [];

  // table state
  bool _inTable = false;
  bool _inCell = false;
  bool _rowIsHeader = true;
  List<List<_Run>> _row = [];
  List<String> _headers = [];

  static final _token = RegExp(r'<(/?)([a-zA-Z][a-zA-Z0-9]*)[^>]*?(/?)>|([^<]+)|<');

  List<_Block> parse() {
    final src = html.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
    for (final m in _token.allMatches(src)) {
      final text = m.group(4);
      if (text != null) {
        _addText(_decode(text));
        continue;
      }
      final tag = (m.group(2) ?? '').toLowerCase();
      if (tag.isEmpty) continue;
      final closing = m.group(1) == '/';
      closing ? _close(tag) : _open(tag);
    }
    _flush();
    return _out;
  }

  void _addText(String text) {
    // Whitespace between tags (newlines from the HTML source) is not content.
    final collapsed = text.replaceAll(RegExp(r'\s+'), ' ');
    if (collapsed.trim().isEmpty && _runs.isEmpty) return;
    if (collapsed.isEmpty) return;
    if (_inTable && !_inCell) return;
    _runs.add(_Run(collapsed,
        bold: _bold > 0 || (_inCell && _rowIsHeader && _cellIsTh),
        italic: _italic > 0,
        link: _link > 0));
  }

  bool _cellIsTh = false;

  void _startBlock(_Kind kind) {
    _flush();
    _kind = kind;
  }

  void _flush() {
    if (_inCell) return; // cell content is collected by </td>
    final runs = _trim(_runs);
    _runs = [];
    if (runs.isEmpty) return;
    if (_kind == _Kind.bullet || _kind == _Kind.numbered) {
      final list = _lists.isNotEmpty ? _lists.last : null;
      _out.add(_Block(_kind, runs,
          depth: _lists.isEmpty ? 0 : _lists.length - 1,
          marker: list != null && list.ordered ? '${list.counter}.' : ''));
    } else {
      _out.add(_Block(_kind, runs));
    }
  }

  List<_Run> _trim(List<_Run> runs) {
    if (runs.isEmpty) return runs;
    final out = List<_Run>.from(runs);
    _Run strip(_Run r, {bool left = false, bool right = false}) => _Run(
        left ? r.text.trimLeft() : right ? r.text.trimRight() : r.text,
        bold: r.bold,
        italic: r.italic,
        link: r.link);
    out[0] = strip(out[0], left: true);
    out[out.length - 1] = strip(out.last, right: true);
    // also trim around explicit line breaks
    out.removeWhere((r) => r.text.isEmpty);
    return out.every((r) => r.text.trim().isEmpty) ? [] : out;
  }

  void _open(String tag) {
    switch (tag) {
      case 'h1':
        _startBlock(_Kind.h1);
        break;
      case 'h2':
        _startBlock(_Kind.h2);
        break;
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        _startBlock(_Kind.h3);
        break;
      case 'p':
      case 'div':
        if (_inCell) break;
        // a <p> inside an <li> continues the list item
        if (_kind == _Kind.bullet || _kind == _Kind.numbered) {
          if (_runs.isNotEmpty) _runs.add(const _Run('\n'));
          break;
        }
        _startBlock(_Kind.p);
        break;
      case 'blockquote':
        _startBlock(_Kind.quote);
        break;
      case 'ul':
      case 'ol':
        _flush();
        _lists.add(_ListState(tag == 'ol'));
        break;
      case 'li':
        _flush();
        if (_lists.isNotEmpty) _lists.last.counter++;
        _kind = (_lists.isNotEmpty && _lists.last.ordered) ? _Kind.numbered : _Kind.bullet;
        break;
      case 'br':
        _runs.add(const _Run('\n'));
        break;
      case 'strong':
      case 'b':
        _bold++;
        break;
      case 'em':
      case 'i':
        _italic++;
        break;
      case 'a':
        _link++;
        break;
      case 'table':
        _flush();
        _inTable = true;
        _headers = [];
        break;
      case 'tr':
        _row = [];
        _rowIsHeader = true;
        break;
      case 'th':
      case 'td':
        _inCell = true;
        _cellIsTh = tag == 'th';
        if (tag == 'td') _rowIsHeader = false;
        _runs = [];
        break;
    }
  }

  void _close(String tag) {
    switch (tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
      case 'p':
      case 'div':
      case 'blockquote':
        if (_inCell) break;
        if ((_kind == _Kind.bullet || _kind == _Kind.numbered) && (tag == 'p' || tag == 'div')) break;
        _flush();
        _kind = _lists.isNotEmpty
            ? (_lists.last.ordered ? _Kind.numbered : _Kind.bullet)
            : _Kind.p;
        break;
      case 'li':
        _flush();
        break;
      case 'ul':
      case 'ol':
        _flush();
        if (_lists.isNotEmpty) _lists.removeLast();
        _kind = _lists.isNotEmpty
            ? (_lists.last.ordered ? _Kind.numbered : _Kind.bullet)
            : _Kind.p;
        break;
      case 'strong':
      case 'b':
        if (_bold > 0) _bold--;
        break;
      case 'em':
      case 'i':
        if (_italic > 0) _italic--;
        break;
      case 'a':
        if (_link > 0) _link--;
        break;
      case 'th':
      case 'td':
        _row.add(_trim(_runs));
        _runs = [];
        _inCell = false;
        break;
      case 'tr':
        if (_row.isEmpty) break;
        if (_rowIsHeader && _headers.isEmpty) {
          _headers = _row.map((c) => c.map((r) => r.text).join().trim()).toList();
        } else {
          _out.add(_Block(_Kind.row, const [], cells: _row, headers: _headers));
        }
        _row = [];
        break;
      case 'table':
        _inTable = false;
        _kind = _Kind.p;
        break;
    }
  }

  static String _decode(String s) => s
      .replaceAllMapped(RegExp(r'&#(\d+);'),
          (m) => String.fromCharCode(int.tryParse(m[1]!) ?? 32))
      .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'),
          (m) => String.fromCharCode(int.tryParse(m[1]!, radix: 16) ?? 32))
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&rsquo;', '’')
      .replaceAll('&lsquo;', '‘')
      .replaceAll('&ldquo;', '“')
      .replaceAll('&rdquo;', '”')
      .replaceAll('&ndash;', '–')
      .replaceAll('&mdash;', '—')
      .replaceAll('&hellip;', '…')
      .replaceAll('&bull;', '•')
      .replaceAll('&rupee;', '₹')
      .replaceAll('&amp;', '&');
}

class _ListState {
  final bool ordered;
  int counter = 0;
  _ListState(this.ordered);
}
