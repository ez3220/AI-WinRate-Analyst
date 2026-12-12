import 'package:flutter/material.dart';
import '../services/backend_api.dart';

class NbaDashboard extends StatefulWidget {
  const NbaDashboard({super.key});

  @override
  State<NbaDashboard> createState() => _NbaDashboardState();
}

class _NbaDashboardState extends State<NbaDashboard> {
  final BackendApi _api = BackendApi();
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _schedule = const {};
  Map<String, dynamic> _analysis = const {};

  String get _taipeiDate => DateTime.now()
      .toUtc()
      .add(const Duration(hours: 8))
      .toIso8601String()
      .substring(0, 10);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _api.nbaGames(date: _taipeiDate),
        _api.nbaAnalysisStatus(),
      ]);
      if (!mounted) return;
      setState(() {
        _schedule = results[0];
        _analysis = results[1];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'NBA 資料服務暫時無法連線。請稍後重新整理。';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final games = (_schedule['games'] as List<dynamic>?) ?? const [];
    final sourceOk = _schedule['status'] == 'ok';
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('NBA PRO', style: TextStyle(fontWeight: FontWeight.w900)),
            Text('美國職籃 AI 分析中心',
                style: TextStyle(fontSize: 11, color: Colors.white54)),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: '更新 NBA 資料',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            _heroCard(),
            const SizedBox(height: 12),
            _modelCard(),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('台灣時間今日賽程',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                Chip(label: Text('${games.length} 場')),
              ],
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(28),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null) _notice(_error!, warning: true),
            if (!_loading && _error == null && !sourceOk)
              _notice('NBA 官方賽程來源暫時無法取得。系統不會以猜測賽程替代。', warning: true),
            if (!_loading && sourceOk && games.isEmpty)
              _notice('台灣時間今日沒有已回傳的 NBA 賽事。'),
            for (final raw in games)
              if (raw is Map<String, dynamic>) _gameCard(raw),
            const SizedBox(height: 14),
            const Text('投注風控規則',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            _notice('只有在球隊效率、Pace、傷兵、休息日及可驗證盤口完整後，才會計算勝率與 EV。資料不足時維持 NO BET。'),
            const SizedBox(height: 8),
            Text(
              '資料日期：${_schedule['date'] ?? _taipeiDate}｜來源：${_schedule['source'] ?? 'NBA Stats API'}',
              style: const TextStyle(color: Colors.white38, fontSize: 11),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroCard() => Card(
        color: const Color(0xFF171A23),
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('NBA AI 市場掃描',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900)),
              const SizedBox(height: 5),
              Text('台灣時間 $_taipeiDate',
                  style: const TextStyle(color: Colors.white60)),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(Icons.sports_basketball,
                      color: Color(0xFFD6B35A), size: 28),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('獨立 NBA 數據模組',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  if (_loading)
                    const SizedBox(
                      height: 17,
                      width: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
            ],
          ),
        ),
      );

  Widget _modelCard() {
    final required = (_analysis['required_inputs'] as List<dynamic>?) ?? const [];
    return Card(
      color: const Color(0xFF211D15),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.shield_outlined, color: Color(0xFFD6B35A)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('NBA 預測引擎狀態',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                ),
                const Text('NO BET',
                    style: TextStyle(
                        color: Color(0xFFD6B35A), fontWeight: FontWeight.w900)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _analysis['message']?.toString() ??
                  '等待 NBA 球隊數據、傷兵與盤口資料完成驗證。',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            if (required.isNotEmpty) ...[
              const SizedBox(height: 9),
              Text('待接資料：${required.join('、')}',
                  style: const TextStyle(color: Colors.white54, fontSize: 11)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _gameCard(Map<String, dynamic> game) {
    final away = game['away_team']?.toString() ?? '客隊待確認';
    final home = game['home_team']?.toString() ?? '主隊待確認';
    final awayScore = game['away_score'];
    final homeScore = game['home_score'];
    final score = awayScore == null || homeScore == null
        ? '尚未開賽'
        : '$awayScore : $homeScore';
    final start = game['start_time_taipei']?.toString();
    String timeLabel = '開賽時間待確認';
    if (start != null) {
      final parsed = DateTime.tryParse(start)?.toLocal();
      if (parsed != null) {
        timeLabel = '${parsed.year}/${parsed.month.toString().padLeft(2, '0')}/${parsed.day.toString().padLeft(2, '0')} ${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')} 台灣時間';
      }
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.sports_basketball,
                    color: Color(0xFFD6B35A), size: 18),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(timeLabel,
                      style: const TextStyle(
                          color: Colors.white60, fontSize: 11)),
                ),
                Text(game['status']?.toString() ?? '賽程',
                    style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ],
            ),
            const SizedBox(height: 11),
            Text('$away @ $home',
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text('比分：$score',
                style: const TextStyle(color: Colors.white70)),
            if (game['arena'] != null)
              Text('球場：${game['arena']}',
                  style: const TextStyle(color: Colors.white54, fontSize: 11)),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: const Color(0xFF0D1016),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'NO BET｜NBA 模型尚未通過資料完整性與歷史回測',
                style: TextStyle(color: Color(0xFFD6B35A), fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _notice(String text, {bool warning = false}) => Card(
        color: warning ? const Color(0xFF2A2116) : const Color(0xFF171A23),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Text(text,
              style: TextStyle(
                  color: warning ? Colors.orangeAccent : Colors.white70,
                  height: 1.4)),
        ),
      );
}
