import '../../core/network/api_exception.dart';

/// A failed request is not proof that the server did not start the operation.
bool isExplicitCheckoutRejection(Object error) =>
    error is ApiException &&
    !error.isTemporary &&
    const {400, 401, 403, 404, 422}.contains(error.statusCode);

const uncertainPaymentMessage =
    'We couldn’t confirm whether the payment request went through. Check your mobile money history and the relevant order or tickets before paying again.';
