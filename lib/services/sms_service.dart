import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;

class SmsDispatchResult {
  final bool sentRemotely;
  final String status; // 'Sent' | 'NotConfigured' | 'Failed'
  final String message;

  const SmsDispatchResult({
    required this.sentRemotely,
    required this.status,
    required this.message,
  });
}

/// Environment-variable driven SMS (and optional Email webhook) service.
/// Works without paid subscriptions by logging dispatches and falling back
/// gracefully when SMS gateway credentials are not supplied via --dart-define.
class SmsService {
  static const String _provider = String.fromEnvironment('SMS_PROVIDER', defaultValue: 'none');
  static const String _apiUrl = String.fromEnvironment('SMS_API_URL');
  static const String _apiKey = String.fromEnvironment('SMS_API_KEY');
  static const String _authToken = String.fromEnvironment('SMS_AUTH_TOKEN');
  static const String _senderId = String.fromEnvironment('SMS_SENDER_ID', defaultValue: 'ANJUMN');

  static bool get isConfigured =>
      _provider.toLowerCase() != 'none' && _apiUrl.isNotEmpty && _apiKey.isNotEmpty;

  Future<SmsDispatchResult> sendCredentials({
    required String mobileNumber,
    required String recipientName,
    required String username,
    required String temporaryPassword,
    required String anjumanName,
    String? email,
    String? ngoId,
  }) async {
    final bodyText =
        'Dear $recipientName, your account for $anjumanName is ready. '
        'Username: $username | Temp Password: $temporaryPassword. '
        'Please login and change your password.';

    SmsDispatchResult result;

    if (!isConfigured) {
      result = const SmsDispatchResult(
        sentRemotely: false,
        status: 'NotConfigured',
        message: 'SMS gateway env vars not set; credentials logged & shown on screen.',
      );
    } else {
      try {
        final uri = Uri.parse(_apiUrl);
        final headers = <String, String>{'Content-Type': 'application/json'};
        Map<String, dynamic> payload;

        switch (_provider.toLowerCase()) {
          case 'twilio':
            final basic = base64Encode(utf8.encode('$_apiKey:$_authToken'));
            headers['Authorization'] = 'Basic $basic';
            headers['Content-Type'] = 'application/x-www-form-urlencoded';
            final resp = await http.post(
              uri,
              headers: headers,
              body: {
                'To': mobileNumber,
                'From': _senderId,
                'Body': bodyText,
              },
            );
            result = _fromHttpResponse(resp.statusCode, resp.body);
            await _logDispatch(
              mobileNumber: mobileNumber,
              email: email,
              username: username,
              ngoId: ngoId,
              result: result,
            );
            return result;
          case 'fast2sms':
            headers['authorization'] = _apiKey;
            payload = {
              'route': 'q',
              'message': bodyText,
              'numbers': mobileNumber.replaceAll(RegExp(r'[^0-9]'), ''),
            };
            break;
          default:
            // Generic JSON webhook / MSG91 / custom relay
            headers['Authorization'] = 'Bearer $_apiKey';
            payload = {
              'to': mobileNumber,
              'email': email ?? '',
              'senderId': _senderId,
              'message': bodyText,
              'username': username,
              'anjumanName': anjumanName,
            };
        }

        final resp = await http.post(
          uri,
          headers: headers,
          body: jsonEncode(payload),
        );
        result = _fromHttpResponse(resp.statusCode, resp.body);
      } catch (e) {
        result = SmsDispatchResult(
          sentRemotely: false,
          status: 'Failed',
          message: e.toString(),
        );
      }
    }

    await _logDispatch(
      mobileNumber: mobileNumber,
      email: email,
      username: username,
      ngoId: ngoId,
      result: result,
    );
    return result;
  }

  SmsDispatchResult _fromHttpResponse(int statusCode, String body) {
    if (statusCode >= 200 && statusCode < 300) {
      return const SmsDispatchResult(
        sentRemotely: true,
        status: 'Sent',
        message: 'Credentials sent via SMS gateway.',
      );
    }
    return SmsDispatchResult(
      sentRemotely: false,
      status: 'Failed',
      message: 'SMS gateway returned HTTP $statusCode: $body',
    );
  }

  Future<void> _logDispatch({
    required String mobileNumber,
    required String? email,
    required String username,
    required String? ngoId,
    required SmsDispatchResult result,
  }) async {
    try {
      await FirebaseFirestore.instance.collection('SmsLogs').add({
        'mobileNumber': mobileNumber,
        'email': email ?? '',
        'username': username,
        'ngoId': ngoId ?? '',
        'provider': _provider,
        'status': result.status,
        'message': result.message,
        'createdAt': DateTime.now(),
      });
    } catch (_) {
      // Do not fail account creation if audit log write is blocked for unauthenticated signup.
    }
  }
}
