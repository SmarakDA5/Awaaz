import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/awaaz_config.dart';
import '../models/awaaz_models.dart';

class AwaazService extends ChangeNotifier {
  AwaazService({
    required this.supabaseEnabled,
    required String accessCode,
    String? initialSectionName,
    String? edgeFunctionName,
  })  : accessCode = normalizeAccessCode(accessCode),
        _sectionName = initialSectionName,
        edgeFunctionName = edgeFunctionName ?? AwaazConfig.edgeFunctionName {
    if (supabaseEnabled) {
      _loadFromSupabase(showSpinner: true);
      _startPolling();
    }
  }

  static final RegExp _accessCodeRegex = RegExp(r'^[A-Z0-9]{6}$');

  static String normalizeAccessCode(String raw) => raw.trim().toUpperCase();

  static bool isValidAccessCodeFormat(String raw) =>
      _accessCodeRegex.hasMatch(normalizeAccessCode(raw));

  /// Verifies a 6-character section key against Supabase before entering the workspace.
  static Future<SectionInfo> verifyAccessCode(String rawCode) async {
    final code = normalizeAccessCode(rawCode);
    if (!isValidAccessCodeFormat(code)) {
      throw ArgumentError('Enter a valid 6-character key (letters and numbers).');
    }
    final data = await Supabase.instance.client
        .rpc('get_section_tickets', params: {'p_access_code': code})
        .timeout(const Duration(seconds: 12));

    if (data is! Map) {
      throw StateError('Unexpected response while verifying access key.');
    }
    final sectionMap = data['section'];
    if (sectionMap is! Map) {
      throw StateError('Section details missing from server response.');
    }
    final id = sectionMap['id']?.toString().trim() ?? '';
    final name = sectionMap['name']?.toString().trim() ?? 'Section';
    return SectionInfo(
      id: id.isEmpty ? code : id,
      name: name.isEmpty ? 'Section' : name,
      accessCode: code,
    );
  }

  static final RegExp _wordContentRegex = RegExp(r'[\p{L}\p{N}]', unicode: true);

  static final RegExp _upperUnitRegex = RegExp(
    r'\b(?:(?:Block|Tower|Wing|Phase|BLOCK|TOWER|WING|PHASE)[\s-]+[A-Z]|[A-Z]-(?:Block|Tower|Wing|BLOCK|TOWER|WING))\b',
  );

  static final RegExp _primaryLocationRegex = RegExp(
    r'\b(?:block(?:(?:\s+(?:no\.?|number)\s*#?\s*|[\s-]+)(?:\d{1,3}-?[a-z]?|[a-z]\d{1,3}|ii|iii|iv)|-[a-z]|\s+[b-hj-z]|\s+a(?=\s+(?:ki|ke|ka|me|mein|par|er|flat|\d+|floor|ground|meter)\b|\s*[,.;:!?-]|$))|(?:tower|wing|phase)(?:(?:\s+(?:no\.?|number)\s*#?\s*|[\s-]+)(?:\d{1,3}-?[a-z]?|[a-z]\d{1,3}|ii|iii|iv)|-[a-z]|\s+[b-hj-z]|\s+a(?=\s+(?:lift|elevator|floor|ground|\d+|flat|meter|lobby|corridor|tank|pipe|gate|stair|parking|ki|ke|ka|me|mein|par|er)\b|\s*[,.;:!?-]|$))|(?:gate|ward|sector)(?:\s+(?:no\.?|number)\s*#?\s*|[\s#-]+)\d{1,3}[a-z]?|flat(?:\s+(?:no\.?|number)\s*#?\s*|[\s#-]+)(?:[a-z]{0,2}-?\d{1,4}[a-z]?|\d{1,4}-?[a-z]{1,2}))\b',
    caseSensitive: false,
  );

  static final RegExp _floorLocationRegex = RegExp(
    r'\b(?:floor(?:\s+(?:no\.?|number)\s*#?\s*|[\s#-]+)\d{1,3}|(?:\d{1,2}(?:st|nd|rd|th)|ground)\s+floor)\b',
    caseSensitive: false,
  );

  static final RegExp _marathiRegex = RegExp(r'(?:^|[^\p{L}\p{M}\p{N}])(?:आहे(?:त)?|नाही(?:त)?|पाणी|पाण्यात|येत|झाला|झाली|झाले|वीज|खड्डे|गटार(?:ा|े)?|अडक(?:ला|ली|ले)?)(?=$|[^\p{L}\p{M}\p{N}])', unicode: true);
  static final RegExp _assameseRegex = RegExp(r'(?:[ৰৱ]|(?:^|[^\p{L}\p{M}\p{N}])(?:পানী|বিজুলী|ডাঙৰ|আছে|নাই|হৈছে|অহা\s+নাই)(?=$|[^\p{L}\p{M}\p{N}]))', unicode: true);
  static final RegExp _elecCritRegex = RegExp(r'(?:\b(?:spark|sparks|shock|short\s+circuit|fire|live\s+wire|electrocution)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:तार(?:ें|ों)?|आग|शॉर्ट\s*सर्किट|झटका|करंट\s+(?:लग(?:ा|ी|े|ता|ती|ते|ना)?|मार(?:ा|ी|ता|ती|ते)?|फैल(?:ा|ी|े|ता|ती)?|आ\s+रह(?:ा|ी|े))|আগুন|শর্ট\s*সার্কিট|শক|জুই)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:மின்சார\s*கசிவு|தீப்பொறி|షార్ట్\s*సర్క్యూట్|మంట|కరెంట్\s*షాక్|ಶಾರ್ಟ್\s*ಸರ್ಕ್ಯೂಟ್|ಬೆಂಕಿ|ഷോർട്ട്\s*സർക്യൂട്ട്|തീപിടി|શોર્ટ\s*સર્કિટ|આગ|ਸ਼ਾਰਟ\s*ਸਰਕਟ|ਅੱਗ|ସର୍ଟ\s*ସର୍କିଟ|ନିଆଁ|شارٹ\s*سرکٹ|آگ|کرنٹ\s*لگ))', caseSensitive: false, unicode: true);
  static final RegExp _drainRegex = RegExp(r'(?:\b(?:drain|drainage|sewage|sewer|clog|clogged|manhole)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:नाली|नालियां|नालियाँ|गटार(?:ा|े)?|নর্দমা(?:র|য়)?|নলা)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:கழிவுநீர்|சாக்கடை|డ్రైనేజీ|మురుగు|ಚರಂಡಿ|ഓട|ഡ്രെയിനേജ്|ગટર|ਨਾਲੀ|ਸੀਵਰੇਜ|ଡ୍ରେନ|ନାଳ|نالی|سیوریج))', caseSensitive: false, unicode: true);
  static final RegExp _drainSevRegex = RegExp(r'(?:\b(?:overflow|overflowing|flood|flooded|flooding|jam|jammed|blocked)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:ओवरफ्लो|उफन(?:ता|ती|ते)?|जाम|भरा(?:व)?|भर\s+(?:गया|गई|गए|रहा|रही|रहे)|तुंब(?:ले|ली|ला)?|উপচে|জমে|বন্ধ)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:நிரம்பி|அடைப்பு|పొంగి|బ్లాక్|ತುಂಬಿ|നിറഞ്ഞ|ઉભરાય|ਜਾਮ|ଜାମ|بند|اوور\s*فلو))', caseSensitive: false, unicode: true);
  static final RegExp _waterRegex = RegExp(r'(?:\b(?:water|paani|pani|pipe|pipeline|leak|leakage|leaking|tank|tap|borewell)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:जल|पानी|पाणी|पाण्यात|पाइप(?:लाइन)?|नल|नळ|জল(?:ের|ে)?|পাইপ(?:লাইন)?|পানী)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:தண்ணீர்|குழாய்|నీరు|నీళ్లు|పైపు|ನೀರು|ಪೈಪ್|വെള്ളം|പൈപ്പ്|પાણી|પાઇપ|ਪਾਣੀ|ਪਾਈਪ|ପାଣି|ପାଇପ|پانی|پائپ))', caseSensitive: false, unicode: true);
  static final RegExp _waterSevRegex = RegExp(r'(?:\b(?:burst|flood|flooded|flooding|major|no\s+water|bandh|band\s+(?:hai|ho))\b|(?:^|[^\p{L}\p{M}\p{N}])(?:फट(?:ा|ी|े|ना)?|फूट(?:ा|ी|े|ना)?|फुट(?:ला|ली|ले)?|बह(?:ता|ती|ते|ने)?|(?:पानी|जल)\s+(?:बिल्कुल\s+)?नहीं|पाणी\s+येत\s+नाही|बंद\s+(?:आहे|है|हो)|फाट(?:ल|ला|ली)?|ফাট(?:া|ে|ল)?|ফেটে|জল\s+(?:নেই|বন্ধ|আসছে\s+না)|পানী\s+(?:নাই|অহা\s+নাই))(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:உடைந்து|வரவில்லை|పగిలి|రావడం\s*లేదు|ಒಡೆದು|ಬರುತ್ತಿಲ್ಲ|പൊട്ടി|വരുന്നില്ല|ફાટી|આવતું\s*નથી|ਫਟ|ਨਹੀਂ\s*ਆ|ଫାଟି|ଆସୁନାହିଁ|پھٹ|نہیں\s*آ\s*رہا))', caseSensitive: false, unicode: true);
  static final RegExp _elecRegex = RegExp(r'(?:\b(?:light|lights|streetlight|streetlights|power|bijli|blackout|voltage|transformer)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:बिजली|वीज|लाईट|लाइट|स्ट्रीटलाइट|करंट|আলো(?:টা|গুলো|র)?|স্ট্রিটলাইট|কারেন্ট|বিজুলী)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:மின்சாரம்|விளக்கு|కరెంట్|లైట్|విద్యుత్|ವಿದ್ಯುತ್|ಲೈಟ್|വൈദ്യുതി|ലൈറ്റ്|વીજળી|લાઇટ|ਬਿਜਲੀ|ਲਾਈਟ|ବିଜୁଳି|ଲାଇଟ|بجلی|لائٹ))', caseSensitive: false, unicode: true);
  static final RegExp _liftRegex = RegExp(r'(?:\b(?:lift|elevator|staircase|stairs|lobby|corridor|intercom)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:लिफ्ट|লিফট(?:টা|ের)?)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:லிப்ட்|மின்தூக்கி|లిఫ్ట్|ಲಿಫ್ಟ್|ലിഫ്റ്റ്|લિફ્ટ|ਲਿਫਟ|ଲିଫ୍ଟ|لفٹ))', caseSensitive: false, unicode: true);
  static final RegExp _liftStuckRegex = RegExp(r'(?:\b(?:stuck|trapped|fasa|fas|phas|atak|ataki|jammed)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:फंस(?:ा|ी|े)?|अडक(?:ला|ली|ले)?|আটকে)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:சிக்கி|ఇరుక్కు|ಸಿಕ್ಕಿ|കുടുങ്ങി|ફસાઈ|ਫਸ|ଫସି|پھنس))', caseSensitive: false, unicode: true);
  static final RegExp _sanitationRegex = RegExp(r'(?:\b(?:garbage|trash|kachra|waste|smell|stink|dustbin|sweeping)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:कचरा|गंदगी|दुर्गंधी|আবর্জনা|ময়লা|জাবৰ)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:குப்பை|చెత్త|ಕಸ|മാലിന്യം|કચરો|ਕੂੜਾ|ଅଳିଆ|کوڑا|کچرا))', caseSensitive: false, unicode: true);
  static final RegExp _securityRegex = RegExp(r'(?:\b(?:guard|security|cctv|stranger|theft|stolen|intruder|trespass|gate\s+(?:broken|open|lock|unmanned))\b|(?:^|[^\p{L}\p{M}\p{N}])(?:चोरी|सुरक्षा|নিরাপত্তা|চুরি|সুৰক্ষা)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:பாதுகாப்பு|திருட்டு|సెక్యూరిటీ|దొంగతనం|ಭದ್ರತೆ|ಕಳ್ಳತನ|സുരക്ഷ|മോഷണം|સુરક્ષા|ચોરી|ਸੁਰੱਖਿਆ|ਚੋਰੀ|ସୁରକ୍ଷା|ଚୋରି|سکیورٹی|چوری))', caseSensitive: false, unicode: true);
  static final RegExp _roadRegex = RegExp(r'(?:\b(?:pothole|potholes|road|pavement|footpath|speed\s+breaker)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:गड्ढा|गड्ढे|खड्डे|रस्ता|सड़क|রাস্তা(?:র|য়)?|পথ)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:சாலை|குழி|రోడ్డు|గుంత|ರಸ್ತೆ|ಗುಂಡಿ|റോഡ്|കുഴി|રસ્તો|ખાડા|ਸੜਕ|ਟੋਏ|ରାସ୍ତା|ଖାଲ|سڑک|گڑھا))', caseSensitive: false, unicode: true);

  static const Set<String> _dedupStopwords = {
    'the', 'and', 'for', 'with', 'from', 'this', 'that', 'there', 'here',
    'near', 'since', 'have', 'has', 'had', 'not', 'are', 'was', 'were', 'very',
    'please', 'issue', 'problem', 'reported', 'report', 'via', 'general',
    'premises', 'working', 'morning', 'evening', 'night', 'today', 'yesterday',
    'days', 'day', 'hai', 'nahi', 'raha', 'rahi', 'bahut', 'ho', 'kar', 'par',
    'mein', 'baje',
  };

  final bool supabaseEnabled;
  final String accessCode;
  final String edgeFunctionName;
  final List<IssueCluster> _clusters = [];
  Timer? _pollTimer;
  int _localSeq = 101;
  int _loadGen = 0;
  bool _isLoading = false;
  bool _disposed = false;
  bool _accessRevoked = false;
  String? _sectionName;
  String? _lastError;

  List<IssueCluster> get clusters => List.unmodifiable(_clusters);
  bool get isLoading => _isLoading;
  bool get accessRevoked => _accessRevoked;
  String get sectionName =>
      (_sectionName != null && _sectionName!.trim().isNotEmpty)
          ? _sectionName!
          : (supabaseEnabled ? 'Section $accessCode' : 'Local · $accessCode');
  String? get lastError => _lastError;

  SupabaseClient get _db => Supabase.instance.client;

  static String formatError(Object error) {
    if (error is PostgrestException) {
      return error.message.trim().isNotEmpty
          ? error.message.trim()
          : error.toString();
    }
    if (error is TimeoutException) {
      return 'Request timed out — check your internet connection and try again.';
    }
    if (error is StateError) {
      return error.message;
    }
    if (error is ArgumentError) {
      return error.message?.toString() ?? 'Invalid input.';
    }
    return error.toString();
  }

  static bool _looksLikeRevokedKey(Object error) {
    final msg = formatError(error).toLowerCase();
    return msg.contains('access key not found') ||
        msg.contains('inactive') ||
        msg.contains('invalid 6-character access key');
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!_disposed && !_accessRevoked) {
        unawaited(_loadFromSupabase(showSpinner: false, reportErrors: false));
      }
    });
  }

  void _upsertLocalCluster(IssueCluster cluster) {
    if (_disposed) return;
    _loadGen++;
    _isLoading = false;
    final idx = _clusters.indexWhere((c) => c.id == cluster.id);
    if (idx != -1) {
      _clusters.removeAt(idx);
    }
    _clusters.insert(0, cluster);
    _safeNotify();
  }

  void _upsertFromRpcResponse(dynamic rpcData) {
    if (_disposed) return;
    final dynamic item =
        (rpcData is List && rpcData.isNotEmpty) ? rpcData.first : rpcData;
    if (item is Map) {
      _upsertLocalCluster(
        IssueCluster.fromJson(Map<String, dynamic>.from(item)),
      );
    }
  }

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    _safeNotify();
  }

  Future<void> refresh() async {
    if (!supabaseEnabled || _disposed) return;
    await _loadFromSupabase(showSpinner: _clusters.isEmpty);
  }

  Future<void> _loadFromSupabase({
    bool showSpinner = false,
    bool reportErrors = true,
  }) async {
    if (_disposed) return;
    final gen = ++_loadGen;
    if (showSpinner) {
      _isLoading = true;
      _safeNotify();
    }
    if (reportErrors) _lastError = null;
    try {
      final data = await _db
          .rpc('get_section_tickets', params: {'p_access_code': accessCode})
          .timeout(const Duration(seconds: 12));

      if (_disposed || gen != _loadGen) return;
      if (data is! Map) {
        throw StateError('Unexpected response from get_section_tickets');
      }

      final sectionMap = data['section'];
      if (sectionMap is Map) {
        final name = sectionMap['name']?.toString().trim();
        if (name != null && name.isNotEmpty) {
          _sectionName = name;
        }
      }

      final rawTickets = data['tickets'];
      final parsed = (rawTickets is List ? rawTickets : const <dynamic>[])
          .whereType<Map>()
          .map((e) => IssueCluster.fromJson(Map<String, dynamic>.from(e)))
          .toList();

      _accessRevoked = false;
      _lastError = null;
      _clusters
        ..clear()
        ..addAll(parsed);
    } catch (e) {
      if (gen == _loadGen) {
        if (_looksLikeRevokedKey(e)) {
          _accessRevoked = true;
          _lastError = formatError(e);
        } else if (reportErrors) {
          _lastError = 'Sync error: ${formatError(e)}';
        }
      }
    } finally {
      if (gen == _loadGen) {
        _isLoading = false;
        _safeNotify();
      }
    }
  }

  Future<List<IssueCluster>> _fetchFreshOpenClusters() async {
    if (!supabaseEnabled) return _clusters.where((c) => c.isOpen).toList();
    try {
      final data = await _db
          .rpc('get_section_tickets', params: {'p_access_code': accessCode})
          .timeout(const Duration(seconds: 6));

      if (data is Map && data['tickets'] is List) {
        return (data['tickets'] as List<dynamic>)
            .whereType<Map>()
            .map((e) => IssueCluster.fromJson(Map<String, dynamic>.from(e)))
            .where((c) => c.isOpen)
            .take(25)
            .toList();
      }
    } catch (_) {
      // Fall back to cached open tickets for this section
    }
    return _clusters.where((c) => c.isOpen).take(25).toList();
  }

  /// Sends recorded WAV audio to the Edge Function (Groq Whisper / Gemini)
  /// and returns the transcribed text.
  Future<String> transcribeAudio({
    required Uint8List wavBytes,
    String mimeType = 'audio/wav',
  }) async {
    if (!supabaseEnabled) {
      throw StateError(
        'Paste your sb_publishable_ key into lib/config/awaaz_config.dart for built-in voice transcription.',
      );
    }
    if (wavBytes.length <= 44) {
      throw ArgumentError('Recording was empty. Please speak a little longer.');
    }

    final response = await _db.functions
        .invoke(
          edgeFunctionName,
          body: {
            'action': 'transcribe',
            'audio_base64': base64Encode(wavBytes),
            'mime_type': mimeType,
          },
        )
        .timeout(const Duration(seconds: 25));

    final dynamic decoded = response.data is String
        ? jsonDecode(response.data as String)
        : response.data is List<int>
            ? jsonDecode(utf8.decode(response.data as List<int>))
            : response.data;

    if (response.status != 200) {
      final errMsg = (decoded is Map && decoded['error'] != null)
          ? decoded['error'].toString()
          : 'Transcription failed (HTTP ${response.status})';
      throw StateError(errMsg);
    }

    final text =
        (decoded is Map ? decoded['text'] : null)?.toString().trim() ?? '';
    if (text.isEmpty) {
      throw StateError('No speech detected. Try speaking closer to the mic.');
    }
    return text;
  }

  Future<SubmissionOutcome> submitComplaint({
    required String rawDictatedText,
    required String residentUnit,
    bool deskMode = false,
  }) async {
    final trimmedText = rawDictatedText.trim();
    if (trimmedText.isEmpty || !_wordContentRegex.hasMatch(trimmedText)) {
      throw ArgumentError('Complaint must include actual words');
    }
    final cleanText = _safeSlice(trimmedText, 4000);
    final collapsedUnit = _collapseWhitespace(residentUnit);
    final cleanUnit =
        collapsedUnit.isEmpty ? 'General' : _safeSlice(collapsedUnit, 80);

    final openClusters = await _fetchFreshOpenClusters();
    final triage = await _runTriage(
      rawDictatedText: cleanText,
      residentUnit: cleanUnit,
      openClusters: openClusters,
    );

    if (!supabaseEnabled) {
      return _persistLocally(triage: triage);
    }

    final validClusterIds = openClusters.map((c) => c.id).toSet();
    final matchedId = (triage.matchedClusterId != null &&
            triage.matchConfidence >= 0.65 &&
            validClusterIds.contains(triage.matchedClusterId))
        ? triage.matchedClusterId
        : null;

    try {
      final rpcData = await _db.rpc('log_triaged_complaint', params: {
        'p_access_code': accessCode,
        'p_raw_dictated_text': cleanText,
        'p_resident_unit': cleanUnit,
        'p_detected_language': triage.detectedLanguage,
        'p_english_translation': triage.englishTranslation,
        'p_title': triage.title,
        'p_summary': triage.summary,
        'p_category': triage.category,
        'p_location_tag': triage.locationTag,
        'p_urgency': triage.urgency,
        'p_urgency_reason': triage.urgencyReason,
        'p_matched_cluster_id': matchedId,
        'p_match_confidence': matchedId == null ? 0.0 : triage.matchConfidence,
        'p_logged_via_desk_mode': deskMode,
      }).timeout(const Duration(seconds: 15));

      final rowList = rpcData is List ? rpcData : [rpcData];
      if (rowList.isEmpty || rowList.first is! Map) {
        throw StateError('Unexpected empty response from log_triaged_complaint');
      }
      final first = Map<String, dynamic>.from(rowList.first as Map);
      final rawCluster = first['cluster_row'];
      if (rawCluster is! Map) {
        throw StateError(
          'Missing cluster_row in log_triaged_complaint response',
        );
      }
      final cluster =
          IssueCluster.fromJson(Map<String, dynamic>.from(rawCluster));
      final wasDeduped = first['was_deduplicated'] == true;

      _upsertLocalCluster(cluster);
      return SubmissionOutcome(
        cluster: cluster,
        triage: triage,
        wasDeduplicated: wasDeduped,
      );
    } catch (e) {
      if (_looksLikeRevokedKey(e)) {
        _accessRevoked = true;
        _lastError = formatError(e);
        _safeNotify();
      }
      rethrow;
    }
  }

  Future<void> updateStatus({
    required String clusterId,
    required String newStatus,
    String? resolutionNote,
  }) async {
    final allowedPrevious = switch (newStatus) {
      'In Progress' => const ['Open'],
      'Resolved' => const ['Open', 'In Progress'],
      _ => throw ArgumentError('Unsupported caretaker status: $newStatus'),
    };

    if (!supabaseEnabled) {
      final idx = _clusters.indexWhere((c) => c.id == clusterId);
      if (idx == -1 || !allowedPrevious.contains(_clusters[idx].status)) {
        throw StateError('Ticket state changed — please refresh.');
      }
      _upsertLocalCluster(
        _clusters[idx].copyWith(
          status: newStatus,
          resolutionNote: resolutionNote,
          updatedAt: DateTime.now(),
        ),
      );
      return;
    }

    try {
      final rpcData = await _db.rpc('update_cluster_status', params: {
        'p_access_code': accessCode,
        'p_cluster_id': clusterId,
        'p_new_status': newStatus,
        'p_resolution_note': resolutionNote,
      }).timeout(const Duration(seconds: 15));

      _upsertFromRpcResponse(rpcData);
    } catch (e) {
      if (_looksLikeRevokedKey(e)) {
        _accessRevoked = true;
        _lastError = formatError(e);
        _safeNotify();
      } else {
        unawaited(_loadFromSupabase(showSpinner: false, reportErrors: false));
      }
      rethrow;
    }
  }

  Future<void> submitResidentFeedback({
    required String clusterId,
    required bool isFixed,
    String? note,
  }) async {
    if (!supabaseEnabled) {
      final idx = _clusters.indexWhere((c) => c.id == clusterId);
      if (idx == -1) {
        throw StateError('Ticket not found.');
      }
      final current = _clusters[idx];
      if (current.status != 'Resolved' && current.status != 'Verified Fixed') {
        throw StateError('Only resolved tickets can be verified or reopened.');
      }
      _upsertLocalCluster(
        current.copyWith(
          status: isFixed ? 'Verified Fixed' : 'Open',
          residentConfirmations: isFixed ? current.residentConfirmations + 1 : 0,
          resolutionNote:
              note ?? (isFixed ? current.resolutionNote : 'Reopened by resident'),
          updatedAt: DateTime.now(),
        ),
      );
      return;
    }

    try {
      final rpcData = await _db.rpc('submit_resident_feedback', params: {
        'p_access_code': accessCode,
        'p_cluster_id': clusterId,
        'p_is_fixed': isFixed,
        'p_note': note,
      }).timeout(const Duration(seconds: 15));

      _upsertFromRpcResponse(rpcData);
    } catch (e) {
      if (_looksLikeRevokedKey(e)) {
        _accessRevoked = true;
        _lastError = formatError(e);
        _safeNotify();
      } else {
        unawaited(_loadFromSupabase(showSpinner: false, reportErrors: false));
      }
      rethrow;
    }
  }

  Future<TriageResult> _runTriage({
    required String rawDictatedText,
    required String residentUnit,
    required List<IssueCluster> openClusters,
  }) async {
    if (supabaseEnabled) {
      try {
        final response = await _db.functions
            .invoke(
              edgeFunctionName,
              body: {
                'raw_dictated_text': rawDictatedText,
                'resident_unit': residentUnit,
                'open_clusters':
                    openClusters.map((c) => c.toTriageSummaryJson()).toList(),
              },
            )
            .timeout(const Duration(seconds: 12));
        if (response.status == 200 && response.data != null) {
          final dynamic decoded = response.data is String
              ? jsonDecode(response.data as String)
              : response.data is List<int>
                  ? jsonDecode(utf8.decode(response.data as List<int>))
                  : response.data;
          if (decoded is Map) {
            return TriageResult.fromJson(Map<String, dynamic>.from(decoded));
          }
        }
      } catch (e) {
        debugPrint('Edge Function fallback triggered: $e');
      }
    }
    return _localDeterministicTriage(
      rawDictatedText,
      residentUnit,
      openClusters,
    );
  }

  int _urgencyRank(String u) => switch (u) {
        'Critical' => 4,
        'High' => 3,
        'Medium' => 2,
        _ => 1,
      };

  String _collapseWhitespace(String input) =>
      input.replaceAll(RegExp(r'\s+'), ' ').trim();

  String _safeSlice(String input, int maxCodePoints) {
    final runes = input.runes;
    if (runes.length <= maxCodePoints) return input;
    return String.fromCharCodes(runes.take(maxCodePoints));
  }

  String _safeTruncate(String input, int maxCodePoints) {
    final runes = input.runes;
    if (runes.length <= maxCodePoints) return input;
    return '${String.fromCharCodes(runes.take(maxCodePoints))}…';
  }

  SubmissionOutcome _persistLocally({required TriageResult triage}) {
    final idx = (triage.matchedClusterId == null || triage.matchConfidence < 0.65)
        ? -1
        : _clusters
            .indexWhere((c) => c.id == triage.matchedClusterId && c.isOpen);

    if (idx != -1) {
      final existing = _clusters[idx];
      final newCount = existing.reportCount + 1;

      final incomingMoreUrgent =
          _urgencyRank(triage.urgency) > _urgencyRank(existing.urgency);
      final baseUrgency =
          incomingMoreUrgent ? triage.urgency : existing.urgency;
      final baseReason = (incomingMoreUrgent && triage.urgencyReason.isNotEmpty)
          ? triage.urgencyReason
          : existing.urgencyReason;

      final escalatedUrgency = (newCount >= 3 && baseUrgency == 'Low')
          ? 'Medium'
          : (newCount >= 4 && baseUrgency == 'Medium')
              ? 'High'
              : (newCount >= 6 && baseUrgency == 'High')
                  ? 'Critical'
                  : baseUrgency;

      final updated = existing.copyWith(
        reportCount: newCount,
        urgency: escalatedUrgency,
        urgencyReason: baseReason,
        updatedAt: DateTime.now(),
      );
      _upsertLocalCluster(updated);
      return SubmissionOutcome(
        cluster: updated,
        triage: triage,
        wasDeduplicated: true,
      );
    }

    final code = 'AWZ-${_localSeq++}';
    final now = DateTime.now();
    final created = IssueCluster(
      id: 'local-$code',
      ticketCode: code,
      title: triage.title,
      summary: triage.summary,
      category: triage.category,
      locationTag: triage.locationTag,
      urgency: triage.urgency,
      urgencyReason: triage.urgencyReason,
      status: 'Open',
      reportCount: 1,
      residentConfirmations: 0,
      createdAt: now,
      updatedAt: now,
    );
    _upsertLocalCluster(created);
    return SubmissionOutcome(
      cluster: created,
      triage: triage,
      wasDeduplicated: false,
    );
  }

  String _extractLocationTag(String rawText, String fallbackUnit) {
    final upperMatch = _upperUnitRegex.firstMatch(rawText);
    if (upperMatch != null) return _collapseWhitespace(upperMatch.group(0)!);

    final primaryMatch = _primaryLocationRegex.firstMatch(rawText);
    if (primaryMatch != null) return _collapseWhitespace(primaryMatch.group(0)!);

    final floorMatch = _floorLocationRegex.firstMatch(rawText);
    if (floorMatch != null) return _collapseWhitespace(floorMatch.group(0)!);

    final cleanFallback = _collapseWhitespace(fallbackUnit);
    return cleanFallback.isEmpty ? 'General Premises' : cleanFallback;
  }

  String _normalizeLocation(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\b(?:no\.?|number)\b'), ' ')
      .replaceAll(RegExp(r'[/,.\s#-]+'), ' ')
      .trim()
      .replaceFirstMapped(
        RegExp(r'^([a-z])\s+(block|tower|wing)\b'),
        (m) => '${m.group(2)} ${m.group(1)}',
      );

  bool _isConcreteLocation(String value) {
    final norm = _normalizeLocation(value);
    const generic = {'general', 'general premises', 'unknown'};
    return norm.isNotEmpty && !generic.contains(norm);
  }

  bool _isLocationMatch(String a, String b) {
    final x = _normalizeLocation(a);
    final y = _normalizeLocation(b);
    const generic = {'general', 'general premises', 'unknown'};
    if (x.isEmpty || y.isEmpty || generic.contains(x) || generic.contains(y)) {
      return false;
    }
    if (x == y) return true;

    final shorter = x.length <= y.length ? x : y;
    if (!shorter.contains(' ') && shorter.length < 4) {
      return false;
    }

    final rx = RegExp('(^|[^a-z0-9])${RegExp.escape(x)}(\$|[^a-z0-9])');
    final ry = RegExp('(^|[^a-z0-9])${RegExp.escape(y)}(\$|[^a-z0-9])');
    return rx.hasMatch(y) || ry.hasMatch(x);
  }

  List<String> _tokenizeForDedup(String text) {
    return text
        .toLowerCase()
        .split(RegExp(r'[\s,.;:!?()\-_/।॥\x22\x27“”]+'))
        .where(
          (t) =>
              (t.length > 2 || RegExp(r'^\d+$').hasMatch(t)) &&
              !_dedupStopwords.contains(t),
        )
        .toList();
  }

  String _detectLanguage(String rawText, String lower) {
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(rawText)) {
      return _assameseRegex.hasMatch(rawText) ? 'Assamese' : 'Bengali';
    }
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(rawText)) return 'Tamil';
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(rawText)) return 'Telugu';
    if (RegExp(r'[\u0C80-\u0CFF]').hasMatch(rawText)) return 'Kannada';
    if (RegExp(r'[\u0D00-\u0D7F]').hasMatch(rawText)) return 'Malayalam';
    if (RegExp(r'[\u0A80-\u0AFF]').hasMatch(rawText)) return 'Gujarati';
    if (RegExp(r'[\u0A00-\u0A7F]').hasMatch(rawText)) return 'Punjabi';
    if (RegExp(r'[\u0B00-\u0B7F]').hasMatch(rawText)) return 'Odia';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(rawText)) return 'Urdu';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(rawText)) {
      return _marathiRegex.hasMatch(rawText) ? 'Marathi' : 'Hindi';
    }
    if (RegExp(
      r'\b(?:hai|nahi|paani|pani|bijli|kharaab|kharab|toot|bandh|bhai|kaam|karta|baje|raha|rahi|atak|gayi|gaya|band\s+(?:hai|ho|kar|padi|pada))\b',
    ).hasMatch(lower)) {
      return 'Hinglish';
    }
    return 'English';
  }

  TriageResult _localDeterministicTriage(
    String rawText,
    String residentUnit,
    List<IssueCluster> openClusters,
  ) {
    final lower = rawText.toLowerCase();
    final lang = _detectLanguage(rawText, lower);

    String category = 'Other';
    String urgency = 'Medium';
    String urgencyReason = 'Standard resident maintenance report';
    String title = 'Community maintenance issue reported';

    if (_elecCritRegex.hasMatch(lower)) {
      category = 'Electricity';
      urgency = 'Critical';
      urgencyReason = 'Immediate electrical safety hazard reported';
      title = 'Electrical wire hazard needs urgent check';
    } else if (_drainRegex.hasMatch(lower)) {
      category = 'Roads & Drainage';
      urgency = _drainSevRegex.hasMatch(lower) ? 'High' : 'Medium';
      urgencyReason = 'Drainage blockage or sewage hazard';
      title = 'Drainage cleanup and repair required';
    } else if (_waterRegex.hasMatch(lower)) {
      category = 'Water';
      final isSevere = _waterSevRegex.hasMatch(lower);
      urgency = isSevere ? 'Critical' : 'High';
      urgencyReason = isSevere
          ? 'Active water leak or supply outage affecting residents'
          : 'Water supply disruption';
      title = isSevere
          ? 'Major water pipe leak reported'
          : 'Water supply issue reported';
    } else if (_elecRegex.hasMatch(lower)) {
      category = 'Electricity';
      urgency = 'High';
      urgencyReason = 'Lighting or power outage creating safety risk';
      title = 'Streetlight or power outage reported';
    } else if (_liftRegex.hasMatch(lower)) {
      category = 'Lift & Common Area';
      final isStuck = _liftStuckRegex.hasMatch(lower);
      urgency = isStuck ? 'Critical' : 'High';
      urgencyReason = isStuck
          ? 'Potential resident entrapment or lift failure'
          : 'Inoperable lift affecting senior citizens and residents';
      title = 'Common area lift malfunction reported';
    } else if (_sanitationRegex.hasMatch(lower)) {
      category = 'Sanitation';
      urgency = 'Medium';
      urgencyReason = 'Hygiene and public health inconvenience';
      title = 'Sanitation cleanup required';
    } else if (_securityRegex.hasMatch(lower)) {
      category = 'Security';
      urgency = 'High';
      urgencyReason = 'Community security concern';
      title = 'Security attention required at premises';
    } else if (_roadRegex.hasMatch(lower)) {
      category = 'Roads & Drainage';
      urgency = 'Medium';
      urgencyReason = 'Road surface damage affecting commuters';
      title = 'Road surface repair required';
    }

    final locationTag = _extractLocationTag(rawText, residentUnit);
    final compactText = _collapseWhitespace(rawText);

    final rawTokens = _tokenizeForDedup('$rawText $locationTag').toSet();
    final hasConcreteInputLoc = _isConcreteLocation(locationTag);

    String? matchedId;
    double bestConfidence = 0.0;
    for (final c in openClusters) {
      if (c.category != category) continue;

      final hasConcreteClusterLoc = _isConcreteLocation(c.locationTag);
      final sameLocation = _isLocationMatch(locationTag, c.locationTag);

      if (hasConcreteInputLoc && hasConcreteClusterLoc && !sameLocation) {
        continue;
      }

      final clusterTokens =
          _tokenizeForDedup('${c.summary} ${c.locationTag}').toSet();
      final hits = clusterTokens.where(rawTokens.contains).length;
      final overlapRatio =
          hits / (clusterTokens.length < 3 ? 3 : clusterTokens.length);

      final score = sameLocation
          ? (0.72 + overlapRatio * 0.23).clamp(0.0, 0.95)
          : hits >= 2
              ? (overlapRatio * 0.85).clamp(0.0, 0.85)
              : 0.0;

      if (score >= 0.65 && score > bestConfidence) {
        bestConfidence = double.parse(score.toStringAsFixed(2));
        matchedId = c.id;
      }
    }

    return TriageResult(
      detectedLanguage: lang,
      englishTranslation: _safeTruncate(compactText, 1000),
      title: title,
      summary: _safeTruncate(compactText, 200),
      category: category,
      locationTag: locationTag,
      urgency: urgency,
      urgencyReason: urgencyReason,
      matchedClusterId: matchedId,
      matchConfidence: matchedId != null ? bestConfidence : 0.0,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    super.dispose();
  }
}
