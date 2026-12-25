import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

/// Reading and saving the 1 to 5 star rating of a finished ride.
class RatingService {
  /// True when the signed-in person already rated this ride.
  static Future<bool> alreadyRated(String rideId) async {
    try {
      final row = await supabase
          .from('ratings')
          .select('id')
          .eq('ride_id', rideId)
          .eq('rater_id', supabase.auth.currentUser!.id)
          .maybeSingle();
      return row != null;
    } catch (_) {
      return false; // the database blocks a second rating anyway
    }
  }

  /// Returns an error message, or null when saved.
  static Future<String?> save({
    required String rideId,
    required String rateeId,
    required int score,
    String? comment,
  }) async {
    try {
      await supabase.from('ratings').insert({
        'ride_id': rideId,
        'ratee_id': rateeId,
        'score': score,
        if (comment != null && comment.isNotEmpty) 'comment': comment,
      });
      return null;
    } on PostgrestException catch (e) {
      if (e.code == '23505') return null; // already rated
      return 'Could not save your rating. Try again.';
    } catch (_) {
      return 'Could not save your rating. Try again.';
    }
  }
}
