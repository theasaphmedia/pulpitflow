import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/preview.dart';

/// Why an account couldn't be deleted, in words for its owner.
class AccountError implements Exception {
  const AccountError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Account deletion, through the delete-account Edge Function.
class AccountService {
  /// Deletes the signed-in account for good. A lead pastor passes either
  /// [successorId] to hand the church over or [deleteChurch].
  Future<void> delete({String? successorId, bool deleteChurch = false}) async {
    if (kPulpitPreview) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return;
    }
    try {
      await Supabase.instance.client.functions.invoke(
        'delete-account',
        body: {
          'confirm': 'DELETE',
          'successor': ?successorId,
          'delete_church': deleteChurch,
        },
      );
    } on FunctionException catch (e) {
      throw AccountError(switch (e.status) {
        401 =>
          'You’ve been signed out. Sign in again, then delete your account.',
        409 =>
          'Your church has members. Choose who takes over, or choose to '
              'delete the church, then try again.',
        _ => 'Your account wasn’t deleted. Try again in a moment.',
      });
    } catch (_) {
      throw const AccountError(
        'We couldn’t reach PulpitFlow. Check your connection and try again.',
      );
    }
  }
}

final accountService = AccountService();
