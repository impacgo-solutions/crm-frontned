import '../models/module.dart';
import 'insights.dart';

/// Plain business rules with no UI, shared by screens and covered by unit tests.

/// The last 10 digits of a phone number, so "+91 98765 43210" and "098765-43210" match. Empty when too short to compare.
String phoneKey(Object? v) {
  final digits = '${v ?? ''}'.replaceAll(RegExp(r'\D'), '');
  return digits.length < 7 ? '' : (digits.length > 10 ? digits.substring(digits.length - 10) : digits);
}

/// A company name without case, punctuation or legal endings, so "Acme Pvt. Ltd." matches "acme".
String companyKey(Object? v) {
  var s = '${v ?? ''}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
  s = s.replaceAll(RegExp(r'\b(private|pvt|limited|ltd|llp|llc|inc|incorporated|corp|corporation|co|company|the)\b'), ' ');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String emailKey(Object? v) => '${v ?? ''}'.trim().toLowerCase();

/// Why [candidate] looks like [existing]: the same email, the same phone number, or (for companies) the same name.
/// Null when they look different.
String? sameAs(Rec candidate, Rec existing, {bool company = false}) {
  if (company) {
    final a = companyKey(candidate['name']);
    return a.isNotEmpty && a == companyKey(existing['name']) ? 'name' : null;
  }
  final e = emailKey(candidate['email']);
  if (e.isNotEmpty && e == emailKey(existing['email'])) return 'email';
  final p = phoneKey(candidate['phone']);
  if (p.isNotEmpty && p == phoneKey(existing['phone'])) return 'phone';
  return null;
}

/// What a merge copies from the duplicate [other] into the record kept, [keep]: only fields [keep] has no value for, so
/// the kept record's own data always wins.
Rec mergeFields(Rec keep, Rec other) => {
      for (final e in other.entries)
        if (!const {'id', 'createdAt'}.contains(e.key) && _blank(keep[e.key]) && !_blank(e.value)) e.key: e.value,
    };

bool _blank(Object? v) => v == null || (v is String && v.trim().isEmpty);

/// Active assignment rules in the order they are tried: rules with a condition first (in list order), catch-all rules
/// (no source and no industry) last, so "Everything else" never shadows "Web leads".
List<Rec> orderedRules(List<Rec> rules) {
  final active = rules.where((r) => r['active'] == true);
  bool catchAll(Rec r) => r['source'] == null && r['industry'] == null;
  return [...active.where((r) => !catchAll(r)), ...active.where(catchAll)];
}

bool ruleMatches(Rec rule, Rec lead) =>
    (rule['source'] == null || rule['source'] == lead['source']) && (rule['industry'] == null || rule['industry'] == lead['industry']);

/// Call outcomes, as a rep picks them right after a call. Only "Connected" counts as a held call.
const callOutcomes = ['Connected', 'No answer', 'Left voicemail', 'Busy', 'Wrong number'];

/// A lead or contact needs one way to reach them: a phone number or an email.
bool missingContactRoute(Rec r) => '${r['phone'] ?? ''}'.trim().isEmpty && '${r['email'] ?? ''}'.trim().isEmpty;

/// Hot, Warm or Cold from the lead score, with the score's reasons.
(String, int) leadHeat(Rec lead) {
  final s = leadScore(lead);
  return (s >= 60 ? 'Hot' : (s >= 35 ? 'Warm' : 'Cold'), s);
}

/// Statuses a person may pick by hand. "Converted" happens only through Convert, so it is offered only to a lead that
/// already has it.
List<String> pickableStatuses(String module, List<String> options, Object? current) => [
      for (final o in options)
        if (!(module == 'leads' && o == 'Converted' && current != 'Converted')) o,
    ];

/// True when this stage change must go through a guided step instead of being set directly.
bool needsGuidedStep(String module, Object? to) => (module == 'leads' && to == 'Converted') || (module == 'opportunities' && to == 'Won');

/// `tel:` and WhatsApp links for a phone number (null when it has too few digits).
String? telLink(Object? phone) {
  final d = '${phone ?? ''}'.replaceAll(RegExp(r'[^\d+]'), '');
  return d.replaceAll('+', '').length < 7 ? null : 'tel:$d';
}

String? whatsAppLink(Object? phone) {
  var d = '${phone ?? ''}'.replaceAll(RegExp(r'\D'), '');
  if (d.length < 7) return null;
  if (d.length == 10) d = '91$d';
  return 'https://wa.me/$d';
}

/// Webmail domains: they say nothing about where a person works.
const _webmail = {
  'gmail.com', 'googlemail.com', 'yahoo.com', 'yahoo.co.in', 'yahoo.in', 'outlook.com', 'hotmail.com', 'live.com', 'msn.com',
  'icloud.com', 'me.com', 'rediffmail.com', 'proton.me', 'protonmail.com', 'aol.com', 'zoho.com', 'zohomail.in', 'ymail.com',
};

String _titleCase(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// A company name and website guessed from a work email: "asha@acme-labs.in" gives ("Acme Labs", "https://acme-labs.in").
/// Null for webmail addresses and anything that is not an email yet.
(String, String)? companyFromEmail(Object? email) {
  final m = RegExp(r'^[^@\s]+@([a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,})$').firstMatch(emailKey(email));
  if (m == null) return null;
  final domain = m.group(1)!.replaceFirst(RegExp(r'^(mail|email|www)\.'), '');
  if (_webmail.contains(domain)) return null;
  final name = domain.split('.').first.split(RegExp(r'[-_]')).where((w) => w.isNotEmpty).map(_titleCase).join(' ');
  return name.isEmpty ? null : (name, 'https://$domain');
}

/// A phone number written one way: an Indian mobile however it was typed ("09876543210", "98765-43210",
/// "+91 9876543210") becomes "+91 98765 43210". Other numbers only lose extra spaces.
String tidyPhone(String v) {
  final d = v.replaceAll(RegExp(r'\D'), '');
  final local = switch (d.length) {
    10 when !v.trim().startsWith('+') => d,
    // "0" + a mobile number, but not a landline written with its area code ("080 2345 6789").
    11 when d.startsWith('0') && !RegExp(r'^0\d{2,4}[\s-]').hasMatch(v.trim()) => d.substring(1),
    12 when d.startsWith('91') => d.substring(2),
    _ => null,
  };
  if (local != null && RegExp(r'^[6-9]').hasMatch(local)) return '+91 ${local.substring(0, 5)} ${local.substring(5)}';
  return v.trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// A person's name typed all in lower or upper case gets capitals ("asha RAO" stays, "asha rao" becomes "Asha Rao");
/// names with their own mixed case ("McKenzie") are left alone.
String tidyName(String v) {
  final s = v.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s != s.toLowerCase() && s != s.toUpperCase()) return s;
  return s.split(' ').map((w) => _titleCase(w.toLowerCase())).join(' ');
}

const _titleWords = r'\b(ceo|cto|cfo|coo|cio|founder|co-founder|director|manager|head|lead|owner|partner|president|vp|vice president|officer|executive|engineer|consultant|analyst|architect|specialist|associate|proprietor|md|gm)\b';
const _companyWords = r'\b(pvt|private|ltd|limited|llp|llc|inc|corp|corporation|technologies|technology|tech|solutions|labs|systems|industries|enterprises|group|traders|software|services|consulting|ventures|global|international|co)\b';

/// Reads a pasted email signature, business card or WhatsApp contact into lead or contact fields: name, email, phone,
/// job title, company (accountName) and website. Labelled lines ("Mobile: …", "Company: …") are understood; otherwise
/// the first plain line is the name, a line with a job word is the title, and a line with a company word is the
/// company. Only what was found is returned.
Rec parseContactBlock(String text) {
  final out = <String, Object?>{};
  final email = RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+').firstMatch(text)?.group(0);
  if (email != null) out['email'] = email.toLowerCase();
  for (final m in RegExp(r'\+?\d[\d ().-]{6,}\d').allMatches(text)) {
    if (m.group(0)!.replaceAll(RegExp(r'\D'), '').length >= 10) {
      out['phone'] = tidyPhone(m.group(0)!);
      break;
    }
  }
  final site = RegExp(r'(https?://|www\.)[^\s,|;]+', caseSensitive: false).firstMatch(text)?.group(0);
  if (site != null) out['website'] = site.startsWith('http') ? site : 'https://$site';

  var lines = text.split(RegExp(r'[\r\n]+')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  if (lines.length < 2) lines = text.split(RegExp(r'[,|;]')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  final plain = <String>[];
  for (var line in lines) {
    final label = RegExp(r'^(name|company|organi[sz]ation|firm|title|designation|role|position)\s*[:\-–]\s*(.+)$', caseSensitive: false).firstMatch(line);
    if (label != null) {
      final key = label.group(1)!.toLowerCase();
      final value = label.group(2)!.trim();
      if (key == 'name') {
        out['name'] = tidyName(value);
      } else if (const ['title', 'designation', 'role', 'position'].contains(key)) {
        out['title'] = value;
      } else {
        out['accountName'] = value;
      }
      continue;
    }
    // Sign-offs are not part of the contact.
    if (RegExp(r'^(thanks|thank you|regards|best regards|warm regards|kind regards|best|cheers|sincerely|sent from)\b', caseSensitive: false).hasMatch(line)) continue;
    // Lines that only carry the email, phone or website (with or without a label) are already read.
    line = line.replaceFirst(RegExp(r'^(e-?mail|mail|phone|mobile|mob|cell|tel|telephone|whatsapp|ph|m|t|w|web|website)\b\.?\s*[:\-–]?\s*', caseSensitive: false), '');
    if (email != null) line = line.replaceAll(RegExp(RegExp.escape(email), caseSensitive: false), '');
    if (site != null) line = line.replaceAll(site, '');
    line = line.replaceAll(RegExp(r'\+?\d[\d ().-]{6,}\d'), '').replaceAll(RegExp(r'^[\s,|;:\-–]+|[\s,|;:\-–]+$'), '').trim();
    if (line.isNotEmpty) plain.add(line);
  }
  for (final line in plain) {
    final lower = line.toLowerCase();
    if (out['title'] == null && RegExp(_titleWords).hasMatch(lower) && !RegExp(_companyWords).hasMatch(lower)) {
      out['title'] = line;
    } else if (out['accountName'] == null && RegExp(_companyWords).hasMatch(lower)) {
      out['accountName'] = line;
    } else if (out['name'] == null && RegExp(r"^[A-Za-z][A-Za-z .'’-]{1,40}$").hasMatch(line) && line.split(' ').length <= 4) {
      out['name'] = tidyName(line.replaceFirst(RegExp(r'^(mr|mrs|ms|dr|shri|smt)\.?\s+', caseSensitive: false), ''));
    } else if (out['accountName'] == null && out['name'] != null) {
      out['accountName'] = line;
    }
  }
  if (companyFromEmail(email) case (final name, final web) when out['accountName'] == null) {
    out['accountName'] = name;
    out['website'] ??= web;
  }
  return out;
}
