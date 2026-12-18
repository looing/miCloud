import 'dart:async';

import 'package:fl_clash/account/account.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class NoticeCenterView extends ConsumerStatefulWidget {
  const NoticeCenterView({super.key});
  @override
  ConsumerState<NoticeCenterView> createState() => _NoticeState();
}

class _NoticeState extends ConsumerState<NoticeCenterView> {
  bool busy = false, failed = false, editing = false;
  Map<String, dynamic>? data;
  Map<String, int> draft = {};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({int? readId, bool save = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final next = await ref
          .read(accountProvider.notifier)
          .notices(options: save ? Map.of(draft) : null, readId: readId);
      if (!mounted) return;
      final options = Map<String, int>.from(next['options'] as Map);
      setState(() {
        data = next;
        draft = options;
        if (save) editing = false;
      });
      if (save) {
        dialogs.showBanner(context.appLocalizations.noticeSaved);
      }
    } on Object {
      if (mounted) {
        setState(() => failed = true);
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final loggedIn = ref.watch(
      accountProvider.select((a) => a.status == AccountStatus.loggedIn),
    );
    ref.listen(accountProvider.select((a) => (a.baseUrl, a.email, a.status)), (
      old,
      next,
    ) {
      if (old != next && mounted) {
        setState(() {
          data = null;
          draft = {};
          editing = false;
        });
      }
    });
    String status(Object? value) => switch (value) {
      'sent' => l.noticeSubmitted,
      'sending' || 'pending' => l.noticeWaiting,
      _ => l.noticeNotSent,
    };
    final values = data;
    final items =
        (values?['items'] as List?)?.whereType<Map>() ?? const <Map>[];
    final topics = {
      'expiry': l.noticeExpiry,
      'depletion': l.noticeDepletion,
      if (values?['admin'] == true) 'operations': l.noticeOperations,
    };
    final channels = {
      1: l.noticeInbox,
      2: l.noticeEmail,
      4: values?['smsAvailable'] == true ? l.noticeSms : l.noticeSmsOff,
    };
    return Scaffold(
      title: l.noticeCenter,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          context.sectionsTopPadding,
          16,
          20 + context.bottomInset,
        ),
        children: [
          if (loggedIn) ...[
            if (busy) const Center(child: ActivityIndicator()),
            if (failed)
              OutlinedButton(
                onPressed: () => _load(save: editing),
                child: Text(l.retry),
              ),
            if (values != null) ...[
              if (editing) ...[
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () {
                          setState(() {
                            editing = false;
                            failed = false;
                            draft = Map<String, int>.from(
                              values['options'] as Map,
                            );
                          });
                        },
                  child: Text(l.cancel),
                ),
                Text(l.noticeOptIn),
                for (final topic in topics.entries) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 8),
                    child: Text(topic.value),
                  ),
                  generateSection(
                    items: [
                      for (final channel in channels.entries)
                        if (channel.key != 4 || topic.key != 'operations')
                          ListItem(
                            title: Text(channel.value),
                            trailing: Switch(
                              value:
                                  ((draft[topic.key] ?? 0) & channel.key) != 0,
                              onChanged:
                                  busy ||
                                      (channel.key == 4 &&
                                          values['smsAvailable'] != true)
                                  ? null
                                  : (value) {
                                      setState(() {
                                        final old = draft[topic.key] ?? 0;
                                        draft[topic.key] = value
                                            ? old | channel.key
                                            : old & ~channel.key;
                                      });
                                    },
                            ),
                          ),
                    ],
                  ),
                ],
                OutlinedButton(
                  onPressed: busy ? null : () => _load(save: true),
                  child: Text(l.save),
                ),
              ] else ...[
                generateSection(
                  items: [
                    ListItem(
                      title: Text(l.noticeOptions),
                      onTap: busy ? null : () => setState(() => editing = true),
                    ),
                    ListItem(
                      title: Text(l.noticeReadAll),
                      trailing: Text((values['unread'] ?? 0).toString()),
                      onTap: busy || values['unread'] == 0
                          ? null
                          : () => _load(readId: 0),
                    ),
                  ],
                ),
                OutlinedButton(
                  onPressed: busy ? null : () => _load(),
                  child: Text(l.sync),
                ),
                Text(l.noticeHistory),
                if (items.isEmpty) Center(child: Text(l.noData)),
                for (final item in items)
                  generateSection(
                    items: [
                      ListItem(
                        title: Text(item['title'] as String),
                        subtitle: Text(
                          [
                            item['content'],
                            item['stamp'],
                            if (item['mailState'] != null &&
                                item['mailState'] != 'off')
                              [
                                l.noticeEmail,
                                status(item['mailState']),
                              ].join(' · '),
                            if (item['smsState'] != null &&
                                item['smsState'] != 'off')
                              [
                                l.noticeSms,
                                status(item['smsState']),
                              ].join(' · '),
                          ].join('\n'),
                        ),
                      ),
                      if (item['unread'] == 1)
                        ListItem(
                          title: Text(l.noticeRead),
                          onTap: busy
                              ? null
                              : () => _load(
                                  readId: int.parse(item['id'].toString()),
                                ),
                        ),
                    ],
                  ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}
