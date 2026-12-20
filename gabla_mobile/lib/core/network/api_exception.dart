import 'dart:io';

import 'package:dio/dio.dart';

enum ApiFailure { offline, timeout, service, request }

/// Carries machine-readable status and code, with a separate safe message
/// for the user. Never stringify Dio's URL, response body, or socket error.
class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.code,
    this.failure = ApiFailure.request,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final ApiFailure failure;

  bool get isUnauthorized => statusCode == 401;
  bool get isTemporary => failure != ApiFailure.request;

  factory ApiException.fromDio(DioException error) {
    final status = error.response?.statusCode;
    final body = error.response?.data;
    final details = body is Map ? body['error'] : null;
    final rawCode = details is Map ? details['code'] : null;
    final code = rawCode is String ? rawCode : null;
    final method = error.requestOptions.method.toUpperCase();
    final path = error.requestOptions.path.toLowerCase();
    final isPaymentAction =
        method != 'GET' &&
        method != 'HEAD' &&
        (RegExp(
              r'payment|pay(?:/|$)|recharge|top-up|checkout|withdraw',
            ).hasMatch(path) ||
            (method == 'POST' &&
                (path.split('?').first.endsWith('/bus/bookings') ||
                    path.split('?').first.endsWith('/tickets/orders'))));
    ApiException result(
      String message, [
      ApiFailure failure = ApiFailure.request,
    ]) => ApiException(
      message: isPaymentAction && failure != ApiFailure.request
          ? '$message Check your payment status before trying again.'
          : message,
      statusCode: status,
      code: code,
      failure: failure,
    );

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return result(
          'This is taking longer than expected.',
          ApiFailure.timeout,
        );
      case DioExceptionType.connectionError:
        return result('Check your internet connection.', ApiFailure.offline);
      case DioExceptionType.badCertificate:
        return result(
          'We couldn’t connect to Gabla securely.',
          ApiFailure.service,
        );
      case DioExceptionType.cancel:
        return result('This request was cancelled.');
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
        break;
    }

    if (error.error is SocketException) {
      return result('Check your internet connection.', ApiFailure.offline);
    }
    if (status != null && status >= 500) {
      return result('Gabla is having trouble right now.', ApiFailure.service);
    }
    final domain = _domainMessages[code];
    if (domain != null) return result(domain);
    return result(switch (status) {
      400 || 422 => 'Check the information you entered and try again.',
      401 => 'Please sign in to continue.',
      403 => 'You don’t have permission to do that.',
      404 => 'We couldn’t find what you were looking for.',
      409 => 'This item has changed. Refresh and try again.',
      413 => 'This file is too large. Choose a smaller file.',
      429 => 'Too many attempts. Wait a moment and try again.',
      _ => 'Something went wrong. Please try again.',
    });
  }

  @override
  String toString() => message;
}

/// Generic rendering boundary for API errors and app-owned feedback.
/// Avoid exposing platform or Flutter exception text to end users.
String friendlyErrorMessage(
  Object? error, {
  String fallback = 'Something went wrong. Please try again.',
}) {
  if (error is ApiException) return error.message;
  if (error is DioException) return ApiException.fromDio(error).message;
  if (error is SocketException) return 'Check your internet connection.';
  if (error is UserFacingException) return error.message;
  return fallback;
}

/// A message written intentionally by the app, not a platform/server string.
class UserFacingException implements Exception {
  const UserFacingException(this.message);
  final String message;
}

const _domainMessages = <String, String>{
  'ACTIVE_TRIP_EXISTS':
      'You already have an active ride. Open it before requesting another.',
  'INVALID_CREDENTIALS':
      'That email or password doesn’t match. Please try again.',
  'INVALID_PASSWORD': 'That password doesn’t match. Please try again.',
  'INVITE_EXPIRED': 'This invitation has expired. Ask for a new invitation.',
  'INVITE_NOT_FOUND': 'This invitation couldn’t be found.',
  'INVITE_TOKEN_INVALID':
      'This invitation is no longer valid. Ask for a new invitation.',
  'INSUFFICIENT_COINS':
      'You don’t have enough coins for this. Top up your coin balance first.',
  'INSUFFICIENT_FUNDS': 'You don’t have enough money in your wallet for this.',
  'COIN_PRICE_CHANGED':
      'The coin price changed. Review the updated price before continuing.',
  'WALLET_DISABLED': 'This wallet is not available right now.',
  'BOOKING_ALREADY_PAID': 'This booking has already been paid.',
  'BOOKING_NOT_PAYABLE': 'This booking isn’t ready for payment.',
  'ORDER_NOT_PAYABLE': 'This order isn’t ready for payment.',
  'ONLINE_PAYMENTS_UNAVAILABLE':
      'Online payments aren’t available for this item.',
  'PAYMENT_WINDOW_CLOSED':
      'The payment window has closed. Check the current status before paying.',
  'PAYOUT_OUTCOME_UNKNOWN':
      'We couldn’t confirm the payout. Check its status before trying again.',
  'INVALID_PAYMENT_METHOD': 'Choose a supported payment method.',
  'BOOKING_NOT_FOUND': 'We couldn’t find this booking.',
  'TRIP_NOT_FOUND': 'We couldn’t find this ride.',
  'TRIP_NOT_ACCEPTED': 'A driver hasn’t accepted this ride yet.',
  'RIDE_NOT_CONFIRMED_BY_RIDER': 'Confirm the ride to continue.',
  'INVALID_TRIP_STATE':
      'This ride has changed. Refresh to see its latest status.',
  'DRIVER_NOT_FOUND': 'This driver is no longer available.',
  'INVALID_COORDINATES': 'Choose a valid location and try again.',
  'INVALID_LOCATION': 'Choose a valid location and try again.',
  'RENTAL_LOCATION_REQUIRED':
      'Confirm the property’s location before publishing.',
  'RENTAL_PHOTO_REQUIRED': 'Add a cover photo before publishing this rental.',
  'RENTAL_PRICE_REQUIRED': 'Enter a monthly rent greater than zero.',
  'ORDER_PHONE_REQUIRED': 'Add a phone number to continue.',
  'ORDER_ADDRESS_REQUIRED': 'Add a delivery address to continue.',
  'INVALID_DATE_RANGE': 'Check the dates and try again.',
};
