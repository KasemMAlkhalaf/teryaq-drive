import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';

/// Who is signed in and the API client. Lives above the app.
class Session extends ChangeNotifier {
  Session({Api? api, FlutterSecureStorage? storage}) : api = api ?? Api(), _storage = storage ?? const FlutterSecureStorage() {
    this.api.onUnauthorized = () {
      if (user != null) signOut(remote: false);
    };
  }

  static const _tokenKey = 'drive_token';

  final Api api;
  final FlutterSecureStorage _storage;
  Map<String, dynamic>? user;
  bool ready = false;

  bool get signedIn => user != null;

  Map<String, dynamic> get license => (user?['license'] as Map?)?.cast<String, dynamic>() ?? const {};
  bool get canDrive => license['can_drive'] == true;

  Future<void> load() async {
    try {
      final token = await _storage.read(key: _tokenKey);
      if (token != null) {
        api.token = token;
        user = (await api.get('auth/me')) as Map<String, dynamic>;
      }
    } catch (_) {
      // Offline or the token expired: show the sign-in screen.
      api.token = null;
      user = null;
    }
    ready = true;
    notifyListeners();
  }

  Future<void> refreshMe() async {
    try {
      updateUser((await api.get('auth/me')) as Map<String, dynamic>);
    } catch (_) {}
  }

  Future<void> _start(Map<String, dynamic> data) async {
    api.token = data['token'] as String;
    user = data['user'] as Map<String, dynamic>;
    await _storage.write(key: _tokenKey, value: api.token);
    notifyListeners();
  }

  Future<void> signIn(String phone, String password) async =>
      _start(await api.post('auth/login', {'phone': phone, 'password': password}) as Map<String, dynamic>);

  Future<void> register(String name, String phone, String password) async =>
      _start(await api.post('auth/register', {'name': name, 'phone': phone, 'password': password}) as Map<String, dynamic>);

  Future<void> signOut({bool remote = true}) async {
    if (remote) {
      try {
        await api.post('auth/logout');
      } catch (_) {}
    }
    api.token = null;
    user = null;
    await _storage.delete(key: _tokenKey);
    notifyListeners();
  }

  void updateUser(Map<String, dynamic> u) {
    user = u;
    notifyListeners();
  }
}

/// `SessionScope.of(context)` from anywhere below the app.
class SessionScope extends InheritedNotifier<Session> {
  const SessionScope({super.key, required Session session, required super.child}) : super(notifier: session);

  static Session of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SessionScope>()!.notifier!;

  /// Without listening (in callbacks).
  static Session read(BuildContext context) => context.getInheritedWidgetOfExactType<SessionScope>()!.notifier!;
}
