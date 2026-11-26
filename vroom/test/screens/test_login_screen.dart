import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vroom/service/auth_api.dart';
import 'package:vroom/viewmodel/auth_viewmodel.dart';
import 'package:mocktail/mocktail.dart';
import 'package:vroom/model/user.dart';
import 'package:vroom/model/auth_exception.dart';
import 'package:vroom/model/login_response.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import 'package:vroom/screens/login_screen.dart';

class MockAuthViewModel extends ChangeNotifier implements AuthViewModel {
  AuthStatus _authStatus = AuthStatus.unauthenticated;
  String? _errorMessage;
  bool _isLoading = false;
  User? _user;

  @override
  AuthStatus get authStatus => _authStatus;

  @override
  String? get errorMessage => _errorMessage;

  @override
  bool get isAuthenticated => _authStatus == AuthStatus.authenticated;

  @override
  bool get isLoading => _isLoading;

  @override
  set isLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  @override
  User? get user => _user;

  @override
  set user(User? value) {
    _user = value;
    notifyListeners();
  }

  bool loginCalled = false;
  bool loginReturnValue = true;

  @override
  set authStatus(AuthStatus value) {
    _authStatus = value;
    notifyListeners();
  }

  @override
  set errorMessage(String? value) {
    _errorMessage = value;
    notifyListeners();
  }

  @override
  Future<bool> login(String username, String password) async {
    loginCalled = true;
    _isLoading = true;
    notifyListeners();

    _authStatus = AuthStatus.authenticated;
    _errorMessage = null;
    _isLoading = false;
    notifyListeners();
    return loginReturnValue;
  }

  @override
  Future<void> autoLogin() async {
    _authStatus = AuthStatus.unauthenticated;
    _errorMessage = null;
    notifyListeners();
  }

  @override
  Future<void> saveTokens(String accessToken, String refreshToken) async {}

  @override
  Future<void> logout() async {
    _authStatus = AuthStatus.unauthenticated;
    _errorMessage = null;
    _user = null;
    notifyListeners();
  }
}

Widget _wrap(MockAuthViewModel viewModel) {
  return MaterialApp(
    home: ChangeNotifierProvider<AuthViewModel>.value(
      value: viewModel,
      child: const LoginScreen(),
    ),
  );
}

void main() {
  late MockAuthViewModel mockVm;

  setUp(() {
    mockVm = MockAuthViewModel();
  });

  testWidgets('show validation errors', (tester) async {
    await tester.pumpWidget(_wrap(mockVm));

    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pump();

    expect(find.text('Please enter your username'), findsOneWidget);
    expect(find.text('Please enter your password'), findsOneWidget);
    expect(mockVm.loginCalled, isFalse);
  });


  testWidgets('invokes login on submit',(tester) async{
    await tester.pumpWidget(_wrap(mockVm));

    await tester.enterText(find.widgetWithText(TextField, 'Username'),
     'myusername',
     );

    await tester.enterText(find.widgetWithText(TextField, 'Password'),
     'mypassword',
     );

     await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
     await tester.pump();

     expect(mockVm.loginCalled, isTrue);

  });

  testWidgets('shows login error', (tester) async{
    mockVm.loginReturnValue = false;
    mockVm.errorMessage = 'Invalid credentials';
    await tester.pumpWidget(_wrap(mockVm));

    await tester.enterText(find.widgetWithText(TextField, 'Username'),
     'myusername',
     );

    await tester.enterText(find.widgetWithText(TextField, 'Password'),
     'mypassword',
     );

    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pump();

    expect(find.text('Login failed'), findsOneWidget);




  });
}
