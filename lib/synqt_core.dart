/// SYNQT's API client: payins, the models they send and receive, and their errors. No widgets, so an app that takes
/// payments without the payment sheet needs only this package. Start with [Synqt]; see README.md.
library;

export 'src/payin.dart' show Payin;
export 'src/payment_methods.dart' hide validatePaymentMethod;
export 'src/results.dart'
    show
        CreatePayinResult,
        DirectPaymentMethod,
        ExternalProvider,
        FailureReason,
        InstructionsResult,
        Money,
        NextStep,
        PayinState,
        PayinStatus,
        PaymentOperator,
        PaymentOption,
        RedirectResult,
        SynqtApiException,
        SynqtArgumentException,
        SynqtErrorReason;
export 'src/synqt.dart' show Synqt, SynqtEnvironment;
