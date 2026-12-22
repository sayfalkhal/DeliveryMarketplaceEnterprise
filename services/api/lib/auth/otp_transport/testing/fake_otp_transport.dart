import '../otp_transport.dart';

/// In-memory transport for tests; it does not contact an SMS provider.
final class FakeOtpTransport implements OtpTransport {
  final List<FakeOtpDelivery> _deliveries = [];

  List<FakeOtpDelivery> get deliveries => List.unmodifiable(_deliveries);

  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {
    _deliveries.add(
      FakeOtpDelivery(phoneNumber: phoneNumber, code: code),
    );
  }

  void clear() => _deliveries.clear();
}

/// Captured synthetic delivery, available only through the test transport.
final class FakeOtpDelivery {
  const FakeOtpDelivery({
    required this.phoneNumber,
    required this.code,
  });

  final String phoneNumber;
  final String code;
}
