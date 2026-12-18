<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/synqt-logo-negative.svg">
    <img alt="Synqt" src="docs/images/synqt-logo-positive.svg" width="160">
  </picture>
</p>

# Synqt Flutter API client

Take Synqt payins from a Dart or Flutter app: create a payin, read where it stands, list the payment options Synqt offers this merchant, and build the link to Synqt's hosted Payment Web App. This package is the API client, the models and the errors. It has no widgets and no Flutter dependency, so it also runs in a plain Dart program or on a server.

To show the Synqt-branded payment sheet, install `synqt_ui` instead. It depends on this package and re-exports it, so an app that shows the sheet imports only `synqt_ui`.

## How the packages fit together

The Synqt Flutter SDK is three packages, so an app includes only what it uses.

| Package | What it holds | Needs | Use it when |
|---|---|---|---|
| **synqt_core** (this package) | The API models and client, and nothing else. No UI. The only package that talks to Synqt. | Nothing from Synqt but the API. | You build your own checkout screens, or you only call Synqt from code, such as a service or a background job. |
| [synqt_ui](https://pub.dev/packages/synqt_ui) | The payment sheet, its forms, strings, colours and fonts, and the hosted Payment Web App view. | Core | You want Synqt to draw the payment sheet. This covers every payment method except CARD. |
| [synqt_card](https://github.com/synqt-pay/synqt-flutter-card) | The card fields only: they draw, check and encrypt the card details. | UI (and so Core) | You are PCI DSS compliant, Synqt has enabled CARD for your merchant account, and you want the sheet to take card payments. |

**Core** is the only package that makes calls to Synqt, so any app that creates payins or reads their status needs it. It works on its own, with no UI and no card code.

**UI** holds only the payment sheet and requires Core. It re-exports Core, so you add only `synqt_ui` and import `package:synqt_ui/synqt_ui.dart`.

**Card** holds only the card fields and requires UI, and so Core. The UI package keeps the header, order summary, Pay button, errors and next steps; Card draws, checks and encrypts the card details and hands them back encrypted. pub brings UI and Core with it. Use the same release of all three. Card is available on request from Synqt to PCI DSS compliant merchants. An app without it contains no card code, and neither Core nor UI ever sees a card number.

### Which package do I need?

| You want to | Add | You get |
|---|---|---|
| Call Synqt from your own code: your own checkout screens, or a service or job with no screen | `synqt_core` only | The models and the API client. No UI and no card code. |
| Let Synqt draw the payment sheet for your payers | `synqt_ui` (pub brings Core with it) | The payment sheet and the Payment Web App view, for every payment method except CARD. |
| Take card payments in the payment sheet | `synqt_ui` and `synqt_card` (pub brings UI and Core with it) | The sheet, plus the card fields. Card is for PCI DSS compliant merchants, on request from Synqt. |

There are three stacks: Core alone, Core with UI, and Core with UI and Card. Every stack includes Core, because only Core talks to Synqt. UI and Card hold only their own part and always need the package below them, so UI cannot be used without Core, and Card cannot be used without UI. There is no card-only setup, and no card package without the sheet. You can start with Core alone and add UI, then Card, later without changing your Core calls. Always use the same release of every package you add.

## Install

```sh
dart pub add synqt_core
```

or add `synqt_core: ^0.3.1` to your `pubspec.yaml` and run `dart pub get`. The package needs Synqt's API to be reachable from the app or the server making the calls.

## Use it

Your backend mints a Synqt token for each order, locked to the amount (see the Synqt documentation). The merchant's private key and secret key never go in an app. The token is passed to the client.

```dart
import 'package:synqt_core/synqt_core.dart';

Future<void> main() async {
  final synqt = Synqt(SynqtEnvironment.sandbox);
  final payin = synqt.payin(
    token: token, // from your backend, for this order and amount
    payinId: 'order-1001', // your own ID for this attempt: letters, digits, _ and -, at most 250
    money: Money(amount: '1250.00', currencyCode: 'ZAR'),
    returnUrl: 'https://shop.example.com/payment/return', // must be https
    callbackUrl: 'https://shop.example.com/synqt/callback',
  );

  final options = await payin.availablePaymentOptions();
  final created = await payin.create(const CapitecPayMethod(phoneNumber: '0821234567'));
  final status = await payin.status(); // for display; fulfil orders from your backend's own status check
}
```

`create` returns a `CreatePayinResult`: a `RedirectResult` to send the payer to, or an `InstructionsResult` with the next step to show (an app link, a QR code, or the account to pay into for offline payments). A payment is only paid when your backend's own `GET /payins/{id}` says so.

Calls throw `SynqtApiException` when Synqt refuses them, with the codes and the field each refusal names. The message is not kept: Synqt echoes what the payer typed. `SynqtArgumentException` means the app passed something the client cannot send, such as a malformed payin ID, a non-https `returnUrl` or a payment method missing a field it needs. Network failures surface as the `http` package's exceptions and `TimeoutException`.

## Environments

Pass your own `http.Client` to `Synqt` to control timeouts, proxies or certificate pinning.

## Tests

`dart test` runs the client, the models and the payin flow against a fake HTTP client. No network access is needed.

## Licence and security

Apache-2.0; see LICENSE and NOTICE. Report security problems privately, as described in SECURITY.md.
