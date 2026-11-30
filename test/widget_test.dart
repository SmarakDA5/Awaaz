import 'package:awaaz/config/awaaz_config.dart';
import 'package:awaaz/main.dart';
import 'package:awaaz/models/awaaz_models.dart';
import 'package:awaaz/services/awaaz_service.dart';
import 'package:awaaz/widgets/flow_capture_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Section key gate requires 6 characters, unlocks workspace, and allows switching keys',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const AwaazApp(
          supabaseEnabled: false,
          initialThemeMode: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Enter section key'), findsOneWidget);

      // Too short (< 6 chars) keeps Continue disabled
      await tester.enterText(find.byType(TextField), 'abc');
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Enter section key'), findsOneWidget);

      // Valid 6-char key auto-uppercases and unlocks workspace
      await tester.enterText(find.byType(TextField), 'k7p9m2');
      await tester.pump();
      expect(find.text('K7P9M2'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.text('Report an issue'), findsOneWidget);
      expect(find.text('Local · K7P9M2'), findsOneWidget);
      expect(find.text('Voice'), findsOneWidget);

      // Switch to Tickets panel — clean empty state
      await tester.tap(find.text('Tickets'));
      await tester.pumpAndSettle();
      expect(find.text('Tickets (0)'), findsOneWidget);
      expect(find.text('No issues reported yet.'), findsOneWidget);

      // Toggle Dark Mode cleanly
      await tester.tap(find.byTooltip('Switch to dark mode'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Switch to light mode'), findsOneWidget);

      // Switch Section Key returns to the gate
      await tester.tap(find.byTooltip('Switch section key (K7P9M2)'));
      await tester.pumpAndSettle();
      expect(find.text('Enter section key'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Compact screen switches panels via popup menu without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const AwaazApp(
          supabaseEnabled: false,
          initialAccessCode: 'K7P9M2',
          initialSectionName: 'Block A',
          initialThemeMode: ThemeMode.dark,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Block A'), findsOneWidget);

      await tester.tap(find.byTooltip('Switch panel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tickets').last);
      await tester.pumpAndSettle();

      expect(find.text('Tickets (0)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Failed submission preserves dictated draft and handles voice burst',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FlowCaptureCard(
              isActiveView: true,
              onSubmit: (rawText, unit) async => false,
            ),
          ),
        ),
      ),
    );

    const longDraft =
        'Water leaking heavily near Block C meter room since early morning today';
    await tester.enterText(find.byType(TextField).last, longDraft);
    await tester.pump();
    expect(find.text('Receiving voice input...'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1300));
    const shorterDraft = 'Pipe burst in Block C';
    await tester.enterText(find.byType(TextField).last, shorterDraft);
    await tester.pump();
    expect(find.text('Receiving voice input...'), findsOneWidget);

    await tester.tap(find.textContaining('Submit'));
    await tester.pumpAndSettle();
    expect(find.text(shorterDraft), findsOneWidget);
  });

  testWidgets('Punctuation-only input keeps Submit disabled and counts words safely',
      (tester) async {
    var submitted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FlowCaptureCard(
              isActiveView: true,
              onSubmit: (rawText, unit) async {
                submitted = true;
                return true;
              },
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).last, '. . . .');
    await tester.pump();
    await tester.tap(find.textContaining('Submit'));
    await tester.pump();
    expect(submitted, isFalse);

    await tester.enterText(find.byType(TextField).last, 'Leak');
    await tester.pump();
    expect(find.text('1 word'), findsOneWidget);
  });

  test('AwaazConfig blocks secret keys and validates URL format', () {
    expect(
      AwaazConfig.validateCredentials(
        'https://jfivcffunhvelkoekfrx.supabase.co',
        'sb_secret_blocked',
      ),
      contains('sb_publishable_'),
    );
    expect(
      AwaazConfig.validateCredentials(
        'https://jfivcffunhvelkoekfrx.supabase.co',
        'sb_publishable_valid_test_key',
      ),
      isNull,
    );
  });

  test('TriageResult and IssueCluster sanitize edge-case payloads', () {
    final res = TriageResult.fromJson({
      'detected_language': '',
      'english_translation': 'Pipe burst',
      'title': '  Pipe\n\nburst  ',
      'summary': 'Line 1\n\nLine 2',
      'category': '',
      'location_tag': '',
      'urgency': '',
      'urgency_reason': 'Active\nleak',
      'matched_cluster_id': 'N/A',
      'match_confidence': '.9',
    });
    expect(res.detectedLanguage, 'Other');
    expect(res.title, 'Pipe burst');
    expect(res.summary, 'Line 1 Line 2');
    expect(res.matchedClusterId, isNull);
    expect(res.matchConfidence, 0.9);

    final cluster = IssueCluster.fromJson({
      'id': 'c-1',
      'ticket_code': 'AWZ-101',
      'title': 'Drain clogged',
      'summary': 'Water stagnant',
      'category': 'Roads & Drainage',
      'location_tag': 'Block A',
      'urgency': 'Medium',
      'status': 'Resolved',
      'resolution_note': 'Line 1\n\nLine 2',
      'report_count': '3',
      'resident_confirmations': '-1',
    });
    expect(cluster.resolutionNote, 'Line 1 Line 2');
    expect(cluster.reportCount, 3);
    expect(cluster.residentConfirmations, 0);
  });

  test(
    'Multilingual local triage supports 14 Indian languages, avoids substring traps, and deduplicates cleanly',
    () async {
      final service = AwaazService(
        supabaseEnabled: false,
        accessCode: 'K7P9M2',
      );
      expect(service.clusters, isEmpty);

      await expectLater(
        service.submitComplaint(
          rawDictatedText: '  ...  ',
          residentUnit: 'Block A',
        ),
        throwsArgumentError,
      );

      final hindiPower = await service.submitComplaint(
        rawDictatedText: 'आज सुबह से बिजली बहुत जा रही है',
        residentUnit: 'Block A',
      );
      expect(hindiPower.triage.detectedLanguage, 'Hindi');
      expect(hindiPower.triage.category, 'Electricity');
      expect(hindiPower.triage.urgency, 'High');

      final hindiGarbage = await service.submitComplaint(
        rawDictatedText: 'गेट के आगे कचरा पड़ा है',
        residentUnit: 'Gate 1',
      );
      expect(hindiGarbage.triage.category, 'Sanitation');

      final bengali = await service.submitComplaint(
        rawDictatedText: 'সকাল থেকে ব্লক বি তে জল বন্ধ',
        residentUnit: 'Block B',
      );
      expect(bengali.triage.detectedLanguage, 'Bengali');
      expect(bengali.triage.category, 'Water');
      expect(bengali.triage.urgency, 'Critical');

      final assamese = await service.submitComplaint(
        rawDictatedText: 'আজি ৰাতিপুৱাৰ পৰা পানী অহা নাই',
        residentUnit: 'Block C',
      );
      expect(assamese.triage.detectedLanguage, 'Assamese');
      expect(assamese.triage.category, 'Water');
      expect(assamese.triage.urgency, 'Critical');

      final marathi = await service.submitComplaint(
        rawDictatedText: 'वीज गेली सकाळपासून',
        residentUnit: 'Block D',
      );
      expect(marathi.triage.detectedLanguage, 'Marathi');
      expect(marathi.triage.category, 'Electricity');

      final tamil = await service.submitComplaint(
        rawDictatedText: 'வார்டு 5 தண்ணீர் குழாய் உடைந்துவிட்டது',
        residentUnit: 'Ward 5',
      );
      expect(tamil.triage.detectedLanguage, 'Tamil');
      expect(tamil.triage.category, 'Water');
      expect(tamil.triage.urgency, 'Critical');

      final telugu = await service.submitComplaint(
        rawDictatedText: 'బ్లాక్ E లో ఉదయం నుండి నీరు రావడం లేదు',
        residentUnit: 'Block E',
      );
      expect(telugu.triage.detectedLanguage, 'Telugu');
      expect(telugu.triage.category, 'Water');
      expect(telugu.triage.urgency, 'Critical');

      final kannada = await service.submitComplaint(
        rawDictatedText: 'ಗೇಟ್ ಹತ್ತಿರ ಚರಂಡಿ ತುಂಬಿ ಹರಿಯುತ್ತಿದೆ',
        residentUnit: 'Gate 2',
      );
      expect(kannada.triage.detectedLanguage, 'Kannada');
      expect(kannada.triage.category, 'Roads & Drainage');
      expect(kannada.triage.urgency, 'High');

      final malayalam = await service.submitComplaint(
        rawDictatedText: 'ടവർ A ലിഫ്റ്റ് കുടുങ്ങി കിടക്കുന്നു',
        residentUnit: 'Tower A',
      );
      expect(malayalam.triage.detectedLanguage, 'Malayalam');
      expect(malayalam.triage.category, 'Lift & Common Area');
      expect(malayalam.triage.urgency, 'Critical');

      final gujarati = await service.submitComplaint(
        rawDictatedText: 'સવારથી વીજળી નથી આવી',
        residentUnit: 'Block F',
      );
      expect(gujarati.triage.detectedLanguage, 'Gujarati');
      expect(gujarati.triage.category, 'Electricity');

      final punjabi = await service.submitComplaint(
        rawDictatedText: 'ਸਵੇਰ ਤੋਂ ਪਾਣੀ ਨਹੀਂ ਆ ਰਿਹਾ',
        residentUnit: 'Block G',
      );
      expect(punjabi.triage.detectedLanguage, 'Punjabi');
      expect(punjabi.triage.category, 'Water');
      expect(punjabi.triage.urgency, 'Critical');

      final odia = await service.submitComplaint(
        rawDictatedText: 'ସକାଳୁ ବିଜୁଳି ନାହିଁ',
        residentUnit: 'Block H',
      );
      expect(odia.triage.detectedLanguage, 'Odia');
      expect(odia.triage.category, 'Electricity');

      final urdu = await service.submitComplaint(
        rawDictatedText: 'صبح سے پانی نہیں آ رہا ہے',
        residentUnit: 'Block J',
      );
      expect(urdu.triage.detectedLanguage, 'Urdu');
      expect(urdu.triage.category, 'Water');
      expect(urdu.triage.urgency, 'Critical');

      final bWing = await service.submitComplaint(
        rawDictatedText: 'B-Wing की पानी की पाइप फूट गई है',
        residentUnit: 'General',
      );
      final wingB = await service.submitComplaint(
        rawDictatedText: 'Wing B pipe burst flooding corridor',
        residentUnit: 'General',
      );
      expect(wingB.wasDeduplicated, isTrue);
      expect(wingB.cluster.id, bWing.cluster.id);
      expect(wingB.cluster.reportCount, 2);

      final rep = await service.submitComplaint(
        rawDictatedText: 'Water water water tank pressure drop',
        residentUnit: 'General',
      );
      final other = await service.submitComplaint(
        rawDictatedText: 'Garden sprinkler water valve cracked',
        residentUnit: 'General',
      );
      expect(other.wasDeduplicated, isFalse);
      expect(other.cluster.id, isNot(rep.cluster.id));

      service.dispose();
    },
  );
}
