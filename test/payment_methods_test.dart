import 'dart:convert';

import 'package:synqt_core/src/payment_methods.dart';
import 'package:synqt_core/src/results.dart';
import 'package:test/test.dart';

PaymentMethodResponse decode(String text) => parseMethodResponse(jsonDecode(text) as Map<String, Object?>);

void main() {
  test('request writes code and only set fields', () {
    final json = const CapitecPayMethod(
      phoneNumber: '0821234567',
      customerName: PersonName(firstName: 'Jane', lastName: 'Doe'),
    ).toJson();
    expect(json['paymentMethodCode'], 'CAPITEC_PAY');
    expect(json['phoneNumber'], '0821234567');
    expect((json['customerName'] as Map)['lastName'], 'Doe');
    expect(json.containsKey('said'), isFalse);
    expect((json['customerName'] as Map).containsKey('middleName'), isFalse);
  });

  test('methods with no fields still send their code', () {
    expect(const MomoPayMethod().toJson(), {'paymentMethodCode': 'MOMOPAY'});
  });

  test('shared account is checked against each method\'s own fields', () {
    expect(
      () => validatePaymentMethod(
        const PseMethod(account: Account(), emailAddress: 'a@b.co', phoneNumber: '+27821234567'),
      ),
      throwsA(
        isA<SynqtArgumentException>().having(
          (error) => error.message,
          'message',
          'PseMethod needs account.accountName',
        ),
      ),
    );
    expect(
      () => validatePaymentMethod(
        const PseMethod(
          account: Account(accountName: 'A Payer', accountNumber: '1'),
          emailAddress: 'a@b.co',
          phoneNumber: '+27821234567',
        ),
      ),
      throwsA(
        isA<SynqtArgumentException>().having(
          (error) => error.message,
          'message',
          'PseMethod does not take account.accountNumber',
        ),
      ),
    );
    // The same type serves a method that needs only the number.
    const capitec = CapitecPayMethod(
      account: Account(accountNumber: '123'),
      phoneNumber: '0821234567',
    );
    expect(() => validatePaymentMethod(capitec), returnsNormally);
    expect(capitec.toJson()['account'], {'accountNumber': '123'});
  });

  test('response accounts share one type', () {
    final absa =
        decode('{"paymentMethodCode":"ABSA_PAY","accountCustomer":{"accountName":"A","accountNumber":"1"}}')
            as AbsaPayResponse;
    final pse = decode('{"paymentMethodCode":"PSE","accountCustomer":{"accountName":"B"}}') as PseResponse;
    expect(absa.accountCustomer?.accountNumber, '1');
    expect(pse.accountCustomer?.accountName, 'B');
    expect(pse.accountCustomer?.accountNumber, isNull);
  });

  test('card request has no raw card field', () {
    final json = const CardMethod(
      card: CardData(cardDataVault: CardDataVault(vaultToken: 'vt_1')),
    ).toJson();
    expect(((json['card'] as Map)['cardDataVault'] as Map)['vaultToken'], 'vt_1');
    expect((json['card'] as Map).containsKey('cardDataRaw'), isFalse);
  });

  test('parses a known response with its amounts', () {
    final response =
        decode(
              '{"paymentMethodCode":"CAPITEC_PAY","idPayin":"o-1","reference":"REF1","money":{"amount":100.10,"currencyCode":"ZAR"}}',
            )
            as CapitecPayResponse;
    expect(response.reference, 'REF1');
    expect(response.money?.amount, 100.1);
    expect(response.phoneNumber, isNull);
  });

  test('Zapper instructions carry the next step', () {
    final result =
        parseCreatePayin('''
      {"paymentMethodResponse":{"paymentMethodCode":"ZAPPER_QR","qrCode":"https://example.com/qr.png",
         "qrRawData":"https://example.com/pay?qr=1","zapperQrDeepLink":"https://example.com/pay?qr=1","reference":"",
         "expireAt":"2026-10-27T15:15:49.725253752Z"}}''')
            as InstructionsResult;
    expect(result.paymentMethod, isA<ZapperQrResponse>());
    final next = result.nextStep;
    expect(next.appLink, 'https://example.com/pay?qr=1');
    expect(next.qrCodeImageUrl, 'https://example.com/qr.png');
    expect(next.qrCodeData, 'https://example.com/pay?qr=1');
    expect(next.expiresAt, '2026-10-27T15:15:49.725253752Z');
    expect(next.reference, isNull); // the empty reference is left out
    expect(next.payInto, isNull);
  });

  test('offline instructions carry the account to pay into', () {
    final next =
        (parseCreatePayin('''
      {"paymentMethodResponse":{"paymentMethodCode":"OFFLINE","reference":"REF123",
         "account":{"accountName":"Test Payee","accountNumber":"0000000000","bankName":"Test Bank","bankCode":"000000"},
         "accountCustomer":{"accountName":"Test Payer"}}}''')
                as InstructionsResult)
            .nextStep;
    expect(next.payInto?.accountName, 'Test Payee');
    expect(next.payInto?.bankCode, '000000');
    expect(next.reference, 'REF123');
    // Other methods' `account` is not shown as somewhere to pay.
    final other =
        parseCreatePayin(
              '{"paymentMethodResponse":{"paymentMethodCode":"PAYSHAP","account":{"accountNumber":"0000000000"}}}',
            )
            as InstructionsResult;
    expect(other.nextStep.payInto, isNull);
  });

  test('an unknown or malformed method does not throw', () {
    expect(decode('{"paymentMethodCode":"NEW_METHOD","x":1}'), const UnknownPaymentMethodResponse('NEW_METHOD'));
    // A field of an unexpected type must not turn a created payin into an error.
    final result =
        parseCreatePayin('{"paymentMethodResponse":{"paymentMethodCode":"PAYSHAP","reference":"R9","money":"oops"}}')
            as InstructionsResult;
    expect(result.paymentMethod, const UnknownPaymentMethodResponse('PAYSHAP'));
    expect(result.nextStep.reference, 'R9');
  });

  test('instructions expose the typed method', () {
    final result =
        parseCreatePayin('{"paymentMethodResponse":{"paymentMethodCode":"PAYSHAP","reference":"R9"}}')
            as InstructionsResult;
    expect((result.paymentMethod as PayShapResponse).reference, 'R9');
  });
}
