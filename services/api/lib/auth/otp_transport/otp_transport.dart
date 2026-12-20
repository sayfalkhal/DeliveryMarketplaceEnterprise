/// Sends an OTP code using an injected transport.
///
/// This interface does not generate codes or define expiry, retry, or resend
/// policies.
abstract interface class OtpTransport {
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  });
}
