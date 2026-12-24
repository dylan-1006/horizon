import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:horizon/utils/database_utils.dart';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';

class FitbitAuthUtils {
  static const String clientId = "23Q7ZV";
  // shortcut: .env ships inside the app, move the token exchange to the backend before a real release
  static String get clientSecret => dotenv.get('FITBIT_CLIENT_SECRET');
  static const String tokenUrl = "https://api.fitbit.com/oauth2/token";

  static Future<DateTime> getFirebaseTime() async {
    try {
      DocumentReference docRef = await FirebaseFirestore.instance
          .collection('timestamps')
          .add({'timestamp': FieldValue.serverTimestamp()});

      DocumentSnapshot snapshot = await docRef.get();
      Timestamp timestamp = snapshot.get('timestamp');

      await docRef.delete();

      return timestamp.toDate();
    } catch (e) {
      print('Error getting Firebase server time: $e');
      return DateTime.now();
    }
  }

  static Future<String?> refreshAccessToken(String userId) async {
    try {
      Map<String, dynamic> userData = await DatabaseUtils.getUserData(userId);

      String? refreshToken = userData["fitbitRefreshToken"];
      var tokenUpdatedAt = userData["tokenUpdatedAt"];
      DateTime updatedTime = tokenUpdatedAt.toDate().toUtc();

      DateTime expiryTime = userData.containsKey("fitbitTokenExpiry")
          ? (userData["fitbitTokenExpiry"].toDate().toUtc())
          : updatedTime;
      DateTime currentTime = await getFirebaseTime();

      if (currentTime.isBefore(expiryTime)) {
        print("Token is still valid. No need to refresh.");
        print(DateTime.now());
        print(expiryTime);
        return userData["fitbitAccessToken"];
      }

      String basicAuth =
          "Basic ${base64Encode(utf8.encode('$clientId:$clientSecret'))}";

      var response = await http.post(
        Uri.parse(tokenUrl),
        headers: {
          "Authorization": basicAuth,
          "Content-Type": "application/x-www-form-urlencoded",
        },
        body: {
          "grant_type": "refresh_token",
          "refresh_token": refreshToken,
        },
      );

      if (response.statusCode == 200) {
        var data = jsonDecode(response.body);
        String newAccessToken = data["access_token"];
        String newRefreshToken = data["refresh_token"];
        int expiresIn = data["expires_in"];

        DateTime newExpiryTime = currentTime.add(Duration(seconds: expiresIn));

        await DatabaseUtils.updateDocument("users", userId, {
          "fitbitAccessToken": newAccessToken,
          "fitbitRefreshToken": newRefreshToken,
          "tokenUpdatedAt": FieldValue.serverTimestamp(),
          'fitbitTokenExpiry': newExpiryTime,
        });

        print("Access token refreshed successfully!");
        return newAccessToken;
      } else {
        print("Failed to refresh access token: ${response.body}");
        return null;
      }
    } catch (e) {
      print("Error refreshing access token: $e");
      return null;
    }
  }

  static Future<int> calculateLastAnxietyDay(String userId) async {
    try {
      Map<String, dynamic> userData = await DatabaseUtils.getUserData(userId);
      DateTime currentTime = await getFirebaseTime();

      if (!userData.containsKey("anxietyLastTriggerTime")) {
        return 0;
      }

      DateTime lastTriggerTime =
          userData["anxietyLastTriggerTime"].toDate().toUtc();
      int daysSinceLastTrigger = currentTime.difference(lastTriggerTime).inDays;

      return daysSinceLastTrigger;
    } catch (e) {
      print("Error calculating last anxiety day: $e");
      return 0;
    }
  }
}
