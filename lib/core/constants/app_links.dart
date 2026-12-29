import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Public URLs for the deployed PulpitFlow web build.
///
/// Used by the "Share" action on the preacher's session-code card (see
/// preaching_screen.dart) to build a clickable join link — e.g.
/// `$kPulpitFlowWebUrl/projection?code=7N2RYT` — instead of making the
/// projectionist type a 6-character code read aloud over a phone call.
///
/// Live Vercel production URL (set 2026-07-23). If a custom domain gets
/// attached later, this is the only place that needs to change.
const String kPulpitFlowWebUrl = 'https://pulpitflow-red.vercel.app';

/// The published privacy policy. Its text comes from privacy_policy.html.
const String kPrivacyPolicyUrl =
    'https://docs.google.com/document/d/e/2PACX-1vRSik8p8uKfwcCaqmzSnTJGOz6Espkklu1_peZG2um3IfcBTGxzDq-r93Dqpy1CIOyQh3-uI8Ftp0sf/pub';

/// Opens the privacy policy in the browser.
Future<void> openPrivacyPolicy(BuildContext context) async {
  var ok = false;
  try {
    ok = await launchUrl(
      Uri.parse(kPrivacyPolicyUrl),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
  if (ok || !context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text(
          'We couldn’t open the Privacy Policy. Check your internet, then try '
          'again.',
        ),
      ),
    );
}

/// Builds the shareable "connect a screen" link for a given session code.
String buildProjectionJoinLink(String code) =>
    '$kPulpitFlowWebUrl/projection?code=$code';
