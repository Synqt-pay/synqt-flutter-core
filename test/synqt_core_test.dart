import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:synqt_core/synqt_core.dart';
import 'package:synqt_core/synqt_core_internal.dart' show SynqtAddonPayin, parseErrors, parsePayinStatus;
import 'package:test/test.dart';

Payin payin([String id = 'order-1', http.Client? client]) => Synqt(SynqtEnvironment.sandbox, client: client).payin(
  token: 'a.b+c',
  payinId: id,
  money: Money(amount: '12.30', currencyCode: 'ZAR'),
  returnUrl: 'https://x.io/return',
  callbackUrl: 'https://x.io/cb',
);

Map<String, Object?> json(String text) => jsonDecode(text) as Map<String, Object?>;

void main() {
  test('payment app url encodes params and offers a method', () {
    expect(
      payin().paymentAppUrl(merchantCode: 'MID', extra: {'emailAddress': 'a@b.co'}),
      'https://payment.sandbox.synqt.io/?merchantCode=MID&idPayin=order-1&token=a.b%2Bc&amount=12.3'
      '&currencyCode=ZAR&callbackUrl=https%3A%2F%2Fx.io%2Fcb&returnUrl=https%3A%2F%2Fx.io%2Freturn&emailAddress=a%40b.co',
    );
    expect(
      payin().paymentAppUrl(
        merchantCode: 'MID',
        paymentMethodCode: 'CAPITEC_PAY',
        prefill: {'phoneNumber': '+27821234567'},
      ),
      endsWith(
        '&paymentMethodCode=CAPITEC_PAY&optionsAvailable=true&phoneNumber=%2B27821234567&allowCustomerDataChange=true',
      ),
    );
  });

  test('rejects an unsafe payin ID, a malformed amount and a non-https return URL', () {
    expect(() => payin('../x'), throwsA(isA<SynqtArgumentException>()));
    expect(() => Money(amount: '12,30', currencyCode: 'ZAR'), throwsA(isA<SynqtArgumentException>()));
    expect(
      () => Synqt(SynqtEnvironment.sandbox).payin(
        token: 't',
        payinId: 'order-1',
        money: Money(amount: '1.00', currencyCode: 'ZAR'),
        returnUrl: 'http://x.io/return',
        callbackUrl: 'https://x.io/cb',
      ),
      throwsA(isA<SynqtArgumentException>()),
    );
  });

  test('money keeps its digits and formats rand and other currencies', () {
    expect(Money(amount: '1250.00', currencyCode: 'ZAR').toString(), 'R1,250.00');
    expect(Money(amount: '-7.5', currencyCode: 'USD').toString(), 'USD -7.50');
    expect(Money(amount: '12.30', currencyCode: 'ZAR'), Money(amount: '12.3', currencyCode: 'ZAR'));
    expect(Money(amount: '12.30', currencyCode: 'ZAR').plainAmount, '12.3');
  });

  test('errors keep code and field but never the value the payer typed', () {
    const error = SynqtApiException(406, [SynqtErrorReason(code: 'INVALID_PHONE_NUMBER', field: 'phoneNumber')]);
    expect(error.toString(), 'SYNQT HTTP 406: INVALID_PHONE_NUMBER (phoneNumber)');
    expect(parseErrors('[{"code":"X","attrCode":"f","attrValue":"0821234567"}]').toString(), isNot(contains('0821')));
  });

  test('parses status and an unknown state as not final', () {
    final status = parsePayinStatus({
      'process': {'status': 'SUCCESS', 'isTest': true},
      'paymentRequested': {
        'money': {'amount': '12.30', 'currencyCode': 'ZAR'},
      },
    });
    expect(status.status, PayinState.success);
    expect(status.isTest, isTrue);
    expect(status.requested.toString(), 'R12.30');
    expect(
      parsePayinStatus({
        'process': {'status': 'NEW'},
      }).status.isFinal,
      isFalse,
    );
  });

  group('over HTTP', () {
    test('create sends the method with SYNQT headers and parses the redirect', () async {
      late http.Request sent;
      final client = MockClient((request) async {
        sent = request;
        return http.Response('{"redirectTo":{"method":"POST","url":"https://p.io","data":"{\\"k\\":\\"v\\"}"}}', 200);
      });
      final result = await payin(
        'order-1',
        client,
      ).createWithJson({'paymentMethodCode': 'CAPITEC_PAY', 'phoneNumber': '0821234567'});
      expect(sent.method, 'POST');
      expect(sent.url.toString(), 'https://api.sandbox.synqt.io/payins/order-1');
      expect(sent.headers['X-API-Version'], '2');
      expect(sent.headers['Authorization'], 'Bearer a.b+c');
      expect(json(sent.body)['paymentRequested'], {
        'money': {'amount': 12.3, 'currencyCode': 'ZAR'},
      });
      expect(result, const RedirectResult(httpMethod: 'POST', url: 'https://p.io', formData: {'k': 'v'}));
    });

    test('a 409 retry fetches the existing payin only for the same method', () async {
      final client = MockClient(
        (request) async => request.method == 'POST'
            ? http.Response('[{"code":"PAYIN_ALREADY_EXISTS"}]', 409)
            : http.Response('{"paymentMethodResponse":{"paymentMethodCode":"CAPITEC_PAY"}}', 200),
      );
      final started = payin('order-1', client);
      await expectLater(
        started.createWithJson({'paymentMethodCode': 'CAPITEC_PAY', 'phoneNumber': '0821234567'}),
        completion(isA<InstructionsResult>()),
      );
      await expectLater(
        started.createWithJson({'paymentMethodCode': 'ZAPPER_QR'}),
        throwsA(isA<SynqtApiException>().having((error) => error.errors.single.code, 'code', 'PAYIN_ALREADY_STARTED')),
      );
    });

    test('a refusal keeps its codes and a UTF-8 body reads without a charset', () async {
      final client = MockClient(
        (request) async => request.url.path.endsWith('availablePaymentOptions')
            ? http.Response.bytes(
                utf8.encode(
                  '{"data":[{"paymentMethodCode":"PAYSHAP","paymentOperators":[{"code":"B","name":"Banco Ñ"}]}]}',
                ),
                200,
                headers: {'content-type': 'application/json'},
              )
            : http.Response('{"code":"TOKEN_EXPIRED"}', 401),
      );
      final started = payin('order-1', client);
      expect((await started.availablePaymentOptions()).single.operators.single.name, 'Banco Ñ');
      await expectLater(
        started.status(),
        throwsA(isA<SynqtApiException>().having((error) => error.httpCode, 'httpCode', 401)),
      );
    });

    test('bank list and merchant name are read from SYNQT', () async {
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add('${request.method} ${request.url.path}');
        return request.url.path == '/payment-operators'
            ? http.Response('{"data":[{"code":"ABSA","name":"Absa","externalProviders":{"providers":[]}}]}', 200)
            : http.Response('{"channelInfo":{"name":"Test Merchant"}}', 200);
      });
      final synqt = Synqt(SynqtEnvironment.sandbox, client: client);
      expect((await synqt.paymentOperators(token: 't')).single.name, 'Absa');
      expect(await payin('order-1', client).get('/merchant-info'), {
        'channelInfo': {'name': 'Test Merchant'},
      });
      expect(paths, ['GET /payment-operators', 'GET /merchant-info']);
    });

    test('setExternalReference checks its length before sending', () async {
      var sent = false;
      final started = payin(
        'order-1',
        MockClient((_) async {
          sent = true;
          return http.Response('{}', 200);
        }),
      );
      await expectLater(started.setExternalReference(''), throwsA(isA<SynqtArgumentException>()));
      expect(sent, isFalse);
    });
  });
}
