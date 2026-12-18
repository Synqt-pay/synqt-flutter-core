## 0.1.0

- First public release of the Synqt Flutter API client, published on pub.dev as `synqt_core`. Import it with `package:synqt_core/synqt_core.dart`.
- Creates payins (API version 2) and reads their status, lists the payment options and banks Synqt offers, and sets the external reference.
- Builds the URL of Synqt's hosted Payment Web App.
- Models for every direct payment method, with request checks before anything is sent, and the errors Synqt returns.
- Has no widgets and no Flutter dependency, so it runs in Dart apps and on a server as well as in Flutter. The payment sheet is in `synqt_ui`, which depends on this package.
