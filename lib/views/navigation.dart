import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/app_glyphs.dart';
import 'package:fl_clash/views/views.dart';

class Navigation implements NavigationPort {
  static Navigation? _instance;

  @override
  List<NavigationItem> getItems({
    bool openLogs = false,
    bool hasProxies = false,
  }) {
    // 底部三页：首页（代理面板）/ 商店（套餐购买）/ 我的（账号与设置）。
    return [
      NavigationItem(
        glyph: AppGlyphs.dashboard,
        label: PageLabel.dashboard,
        builder: (_) => const SimplePanelView(),
      ),
      NavigationItem(
        glyph: AppGlyphs.star,
        label: PageLabel.store,
        builder: (_) => const StoreView(),
      ),
      NavigationItem(
        glyph: AppGlyphs.account,
        label: PageLabel.tools,
        builder: (_) => const ToolsView(),
      ),
    ];
  }

  Navigation._internal();

  factory Navigation() {
    _instance ??= Navigation._internal();
    return _instance!;
  }
}

final navigation = Navigation();
