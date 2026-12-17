import 'package:fl_clash/account/account.dart';
import 'package:fl_clash/account/panel_api.dart';
import 'package:fl_clash/pages/login.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/simple_panel.dart';
import 'package:fl_clash/views/store.dart';
import 'package:fl_clash/views/account_center.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/test_app.dart';

class _Account extends AccountController {
  @override
  AccountState build() => const AccountState(status: AccountStatus.loggedIn);
  @override
  Future<List<PanelShopCover>> fetchShopCovers() async => const [
    PanelShopCover(
      shopName: 'Test plan',
      price: 9.99,
      bandwidth: 100,
      hot: true,
    ),
    PanelShopCover(shopName: 'Other plan', price: 19, bandwidth: 200),
  ];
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
        StoreView(),
        SimplePanelView(),
        LoginPage(),
        PasswordView(),
        OrdersView(),
      ]) {
        await tester.pumpWidget(
          TestApp(
            includeNavigatorKey: false,
            wrapInProviderScope: true,
            overrides: [
              accountProvider.overrideWith(_Account.new),
              profilesProvider.overrideWithBuild((ref, _) => []),
            ],
            child: view,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        if (view is LoginPage) {
          expect(find.text('通行密钥登录'), findsOneWidget);
          await tester.tap(find.text('验证码登录'));
          await tester.pumpAndSettle();
          expect(find.text('验证码'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('密码登录'));
          await tester.pumpAndSettle();
          expect(find.text('验证码登录'), findsOneWidget);
        }
        if (view is StoreView) expect(find.text('Test plan'), findsOneWidget);
      }
      expect(find.text('Example plan with a long name'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}
