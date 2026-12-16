import 'package:fl_clash/account/account.dart';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/pages/login.dart';
import 'package:fl_clash/views/account_center.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/test_app.dart';

class _Account extends AccountController {
  @override
  AccountState build() => const AccountState(status: AccountStatus.loggedIn);
  @override
  Future<List<PanelBought>> orders(int page) async => [
    PanelBought(
      id: 7,
      shopName: 'Example plan with a long name',
      price: 1.2,
      datetime: DateTime(2026),
      status: 'using',
    ),
  ];
}

void main() {
  for (final width in [360.0, 1200.0]) {
    testWidgets('account screens fit width $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final view in const <Widget>[
        LoginPage(),
        PasswordView(),
        OrdersView(),
      ]) {
        await tester.pumpWidget(
          TestApp(
            includeNavigatorKey: false,
            wrapInProviderScope: true,
            overrides: [accountProvider.overrideWith(_Account.new)],
            child: view,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Example plan with a long name'), findsOneWidget);
    });
  }
}
