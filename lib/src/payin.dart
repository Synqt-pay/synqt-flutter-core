import 'dart:convert';

import 'payment_methods.dart';
import 'results.dart';
import 'synqt.dart';

/// One order's payin, from `Synqt.payin`. Holds the token, ID, amount and URLs so each call needs only what is new.
/// Calls throw [SynqtApiException] when SYNQT refuses them, and `http.ClientException` or a `TimeoutException` when it
/// cannot be reached.
final class Payin {
  Payin._(
    this._synqt, {
    required String token,
    required this.id,
    required this.money,
    required this.returnUrl,
    required this.callbackUrl,
  }) : _token = token;

  final Synqt _synqt;
  final String _token;
  final String id;
  final Money money;
  final String returnUrl;
  final String callbackUrl;

  /// Creates the payin with a payment method you built yourself. [customerIp] is checked against the merchant's IP
  /// allow and deny lists, so pass the payer's real IP if you have it. A retry after a network failure is safe: if
  /// SYNQT already accepted this payin ID, the existing payin is fetched instead. If that payin was made with a
  /// different method, this throws [SynqtApiException] (409, PAYIN_ALREADY_STARTED): start a new payin to pay another way.
  ///
  /// Throws [SynqtArgumentException] before sending if a shared type such as [Account] lacks a field this method
  /// needs, or has one it does not take.
  Future<CreatePayinResult> create(PaymentMethod paymentMethod, {String? customerIp}) {
    validatePaymentMethod(paymentMethod);
    return _create(paymentMethod.toJson(), paymentMethod.paymentMethodCode, customerIp);
  }

  Future<CreatePayinResult> _create(Map<String, Object?> paymentMethod, String code, String? customerIp) async {
    final body = {
      'paymentRequested': {'money': money.toJson()},
      'paymentMethod': paymentMethod,
      'returnUrl': returnUrl,
      'callbackUrl': callbackUrl,
      'customerIp': ?customerIp,
    };
    String data;
    try {
      data = await synqtCall(_synqt, 'POST', '/payins/$id', _token, body);
    } on SynqtApiException catch (error) {
      if (error.httpCode != 409) rethrow;
      data = await synqtCall(_synqt, 'GET', '/payins/$id', _token);
      requireSameMethod(data, code);
    }
    return parseCreatePayin(data);
  }

  /// Methods, banks and providers SYNQT offers this merchant for [money]. Send the same [segmentCode] when paying.
  Future<List<PaymentOption>> availablePaymentOptions({String? segmentCode}) async {
    final body = {'money': money.toJson(), 'segmentCode': ?segmentCode};
    return parsePaymentOptions(
      jsonMap(jsonDecode(await synqtCall(_synqt, 'POST', '/payins/!availablePaymentOptions', _token, body))) ??
          const {},
    );
  }

  /// For display only. Fulfil orders from your backend's own status check, never from this. Before a payment is sent,
  /// SYNQT answers HTTP 410.
  Future<PayinStatus> status() async =>
      parsePayinStatus(jsonMap(jsonDecode(await synqtCall(_synqt, 'GET', '/payins/$id', _token))) ?? const {});

  /// The payer's bank or UTR reference, for methods that need it. The token must allow
  /// `POST /payins/{id}/!setExternalReference`.
  Future<void> setExternalReference(String reference) async {
    if (reference.isEmpty || reference.length > 512) {
      throw const SynqtArgumentException('reference must be 1 to 512 characters');
    }
    await synqtCall(_synqt, 'POST', '/payins/$id/!setExternalReference', _token, {'reference': reference});
  }

  /// Link to SYNQT's hosted Payment Web App for this payin. [paymentMethodCode] opens it on that method (one
  /// [availablePaymentOptions] returns) while still letting the payer pick another. [prefill] takes the Payment Web
  /// App's own parameter names, such as `phoneNumber` or `emailAddress`, and the payer can still change them. [extra]
  /// adds any other parameter as given, after these.
  String paymentAppUrl({
    required String merchantCode,
    String? paymentMethodCode,
    Map<String, String> prefill = const {},
    Map<String, String> extra = const {},
  }) {
    final params = [
      ('merchantCode', merchantCode),
      ('idPayin', id),
      ('token', _token),
      ('amount', money.plainAmount),
      ('currencyCode', money.currencyCode),
      ('callbackUrl', callbackUrl),
      ('returnUrl', returnUrl),
      if (paymentMethodCode != null) ...[('paymentMethodCode', paymentMethodCode), ('optionsAvailable', 'true')],
      for (final entry in prefill.entries) (entry.key, entry.value),
      if (prefill.isNotEmpty) ('allowCustomerDataChange', 'true'),
      for (final entry in extra.entries) (entry.key, entry.value),
    ];
    return '${_synqt.environment.paymentAppBaseUrl}?${params.map((param) => '${_enc(param.$1)}=${_enc(param.$2)}').join('&')}';
  }
}

/// For SYNQT's payment sheet and add-ons only (`package:synqt_core/synqt_core_internal.dart`): calls for methods this
/// SDK has no type for, and the merchant's details for the sheet.
extension SynqtAddonPayin on Payin {
  /// [Payin.create] with a `paymentMethod` object an add-on built.
  Future<CreatePayinResult> createWithJson(Map<String, Object?> paymentMethod, {String? customerIp}) {
    final code = jsonText(paymentMethod['paymentMethodCode']);
    if (code == null) throw const SynqtArgumentException('paymentMethod needs a paymentMethodCode');
    return _create(paymentMethod, code, customerIp);
  }

  /// [createWithJson] for a method whose code the caller already has.
  Future<CreatePayinResult> createJsonFor(String code, Map<String, Object?> paymentMethod, {String? customerIp}) =>
      _create(paymentMethod, code, customerIp);

  /// GET [path] with this payin's token, for add-ons that need more from SYNQT, such as the card encryption key.
  Future<Map<String, Object?>> get(String path) async =>
      jsonMap(jsonDecode(await synqtCall(_synqt, 'GET', path, _token))) ?? const {};
}

/// As Java's URLEncoder leaves them: letters, digits and `-._*`.
String _enc(String value) => [
  for (final byte in utf8.encode(value))
    RegExp(r'[A-Za-z0-9\-._*]').hasMatch(String.fromCharCode(byte)) && byte < 128
        ? String.fromCharCode(byte)
        : '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
].join();

/// [Payin]'s constructor, for `Synqt.payin`. Not exported, so every payin goes through its ID check.
Payin newPayin(
  Synqt synqt, {
  required String token,
  required String id,
  required Money money,
  required String returnUrl,
  required String callbackUrl,
}) => Payin._(synqt, token: token, id: id, money: money, returnUrl: returnUrl, callbackUrl: callbackUrl);
