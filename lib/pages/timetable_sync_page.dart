import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/theme.dart';
import '../app/notice.dart';
import '../data/timetable.dart';

/// 教务系统同步页：全自动流水线（复刻安科课表 0.5.1 的导航逻辑）。
///
/// 课表：登录后打开 courseTableForStd.action 读取学期参数与 ids，
/// 选学期后带参打开 courseTable!courseTable.action，注入解析脚本重试。
///
/// 考试（与课表完全不同的两个 URL，原版 AcademicActivity.examUrl /
/// stdExamTable!examTable.action 就是这么走的）：
///   1. stdExamTable.action?semester.id=X        → 索引页：批次下拉 + 课程列表
///   2. stdExamTable!examTable.action?examBatch.id=Y → 该批次真正的考试安排表
///   然后按批次队列把所有批次（期中/期末…）依次读一遍、合并入库。
///   注意：考试页不支持课表那个 ignoreHead=1，带上去服务端会忽略参数、又把
///   索引页返回回来 —— 这正是之前「切到期末读不到 / 提示暂无考试安排」的根因。
/// 只从教务系统读取，数据不出本机。
class TimetableSyncPage extends StatefulWidget {
  const TimetableSyncPage({super.key});

  @override
  State<TimetableSyncPage> createState() => _TimetableSyncPageState();
}

enum _Flow { none, schedule, exams }

class _TimetableSyncPageState extends State<TimetableSyncPage> {
  static const kJwxtHome = 'https://jwxt.ahstu.edu.cn/eams/home.action';
  static const kCourseUrl =
      'https://jwxt.ahstu.edu.cn/eams/courseTableForStd.action';
  static const kTableUrl =
      'https://jwxt.ahstu.edu.cn/eams/courseTableForStd!courseTable.action';
  /// 考试索引页（带批次下拉；params: semester.id）
  static const kExamIndexUrl =
      'https://jwxt.ahstu.edu.cn/eams/stdExamTable.action';
  /// 考试安排表（真正出表的地址；params: examBatch.id）
  static const kExamBatchUrl =
      'https://jwxt.ahstu.edu.cn/eams/stdExamTable!examTable.action';
  static const _ssoHost = 'sfzt.ahstu.edu.cn';
  static const _jwxtHost = 'jwxt.ahstu.edu.cn';

  /// 教务系统对「带 X-Requested-With 的请求」会返回精简页面（不带站点头部），
  /// 这也是原版安科课表每次 load 都附加的请求头。
  static const _ajaxHeaders = {
    'Referer': kJwxtHome,
    'X-Requested-With': 'XMLHttpRequest',
  };

  late final WebViewController _ctrl;
  bool _loading = true;
  _Flow _flow = _Flow.none;
  String _status = '';
  int _seq = 0; // 流水线代次：用户重新发起或离开时作废旧回调
  String _lastSsoStatus = '';
  String? _scheduleJs;
  String? _examJs;

  // ---- 考试流水线状态（对齐 AcademicActivity：期望 URL + 批次队列 + 已访问集合）
  String _expectedExamUrl = ''; // 当前期望的主框架 URL（用于过滤中间页）
  final List<Map<String, dynamic>> _pendingExams = [];
  final Set<String> _visitedBatches = {};
  final List<String> _batchQueue = [];
  final Map<String, String> _batchNames = {}; // batchId -> 显示名（期中/期末…）
  String _examTermLabel = '';
  bool _examParsing = false; // 防止同一页被重复解析
  int _examLoads = 0; // 总加载次数护栏
  Timer? _examWatchdog; // 兜底：某个 URL 迟迟没有回调时不至于一直转圈
  int _examRetries = 0;

  @override
  void initState() {
    super.initState();
    _loadScripts();
    _ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('SsoFill', onMessageReceived: (m) {
        _onSsoStatus(m.message);
      })
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (url) {
          if (mounted) setState(() => _loading = true);
        },
        onPageFinished: _onPageFinished,
      ))
      ..loadRequest(Uri.parse(kJwxtHome));
  }

  Future<void> _loadScripts() async {
    final schedule =
        await rootBundle.loadString('assets/timetable/extract_schedule.js');
    var exam = await rootBundle.loadString('assets/timetable/extract_academic.js');
    // 脚本末尾是 `}(__MODE__));`，必须替换成带引号的字符串字面量 `"exams"`；
    // 否则变成 }(exams)) → 引用未定义变量，整个脚本在执行前就抛 ReferenceError。
    exam = exam.replaceAll('__MODE__', jsonEncode('exams'));
    if (mounted) {
      setState(() {
        _scheduleJs = schedule;
        _examJs = exam;
      });
    }
  }

  // ---------------------------------------------------------------- 流水线

  void _startFlow(_Flow flow) {
    if (flow == _Flow.schedule && _scheduleJs == null) return;
    if (flow == _Flow.exams && _examJs == null) return;
    _seq++;
    _resetExamState();
    setState(() {
      _flow = flow;
      _status = '连接教务系统…';
    });
    _ctrl.loadRequest(Uri.parse(kCourseUrl));
  }

  void _resetExamState() {
    _expectedExamUrl = '';
    _pendingExams.clear();
    _visitedBatches.clear();
    _batchQueue.clear();
    _batchNames.clear();
    _examTermLabel = '';
    _examParsing = false;
    _examLoads = 0;
  }

  void _finish(bool ok) {
    if (!mounted) return;
    _examWatchdog?.cancel();
    _expectedExamUrl = '';
    setState(() {
      _flow = _Flow.none;
      _status = '';
    });
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  void dispose() {
    _examWatchdog?.cancel();
    super.dispose();
  }

  Future<void> _onPageFinished(String url) async {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _lastSsoStatus = '';
    });
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final seq = _seq;
    final host = uri.host;
    final path = uri.path;

    if (host == _ssoHost && path.startsWith('/auth/')) {
      final cred = await TimetableStore.i.credentials();
      if (cred == null) {
        Notice.show('可在右上角保存教务账号，之后自动填充登录');
        return;
      }
      await _injectSsoAutofill(cred.$1, cred.$2);
      return;
    }
    if (host != _jwxtHost) return;

    final homeLike = path.endsWith('/home.action') ||
        path.endsWith('/home!welcome.action');

    // 考试读表中却掉回首页 → 登录已失效（原版也是这么判的）
    if (_flow == _Flow.exams && _expectedExamUrl.isNotEmpty && homeLike) {
      _diagLog('考试流程掉回首页，判定登录失效: $url');
      Notice.show('登录已失效，请先在页面里登录后再同步考试');
      _finish(false);
      return;
    }

    // 登录后常被带回首页：无论哪种流程都自动继续
    if (_flow != _Flow.none && homeLike) {
      _ctrl.loadRequest(Uri.parse(kCourseUrl));
      return;
    }

    if (_flow == _Flow.schedule) {
      if (path.endsWith('/courseTableForStd.action')) {
        setState(() => _status = '正在读取学期参数…');
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted && _flow == _Flow.schedule && seq == _seq) {
          await _readParams();
        }
      } else if (path.contains('courseTableForStd!courseTable.action')) {
        setState(() => _status = '正在解析课表…');
        _extractScheduleLoop(seq);
      }
      return;
    }

    if (_flow == _Flow.exams) {
      if (path.endsWith('/courseTableForStd.action')) {
        // 考试流程先借助课表页读学期号
        setState(() => _status = '正在读取学期参数…');
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted && _flow == _Flow.exams && seq == _seq) {
          await _readParams();
        }
        return;
      }
      // 只解析「我们期望的那一页」：中间跳转/资源页一律忽略（原版 matchesExpected）
      if (!_matchesExpectedExamUrl(url)) {
        _diagLog('忽略非期望页: $url（期望 $_expectedExamUrl）');
        return;
      }
      if (_examParsing) return;
      await _diagDumpPage(url);
      if (!mounted || _flow != _Flow.exams || seq != _seq) return;
      await _extractExamPage(seq);
    }
  }

  /// 去掉 `;jsessionid=…` 这类路径参数，避免教务系统用 URL 重写时比对失败
  static String _normPath(String p) {
    final i = p.indexOf(';');
    return i >= 0 ? p.substring(0, i) : p;
  }

  bool _matchesExpectedExamUrl(String url) {
    if (_expectedExamUrl.isEmpty) return false;
    final want = Uri.tryParse(_expectedExamUrl);
    final got = Uri.tryParse(url);
    if (want == null || got == null) return false;
    if (got.host != _jwxtHost) return false;
    if (_normPath(want.path) != _normPath(got.path)) return false;
    return (want.queryParameters['examBatch.id'] ?? '') ==
        (got.queryParameters['examBatch.id'] ?? '');
  }

  Future<void> _loadExamPage(String url) async {
    _examParsing = false;
    _examLoads++;
    _expectedExamUrl = url;
    _diagLog('加载(${_examLoads}) $url');
    if (mounted) setState(() => _loading = true);
    _armExamWatchdog(url);
    await _ctrl.loadRequest(Uri.parse(url), headers: _ajaxHeaders);
  }

  /// 教务系统有时会静默失败（页面加载了却不是期望的那一页），
  /// 这里加一个 35 秒兜底：没等到匹配页面就重载一次，两次都失败就给提示收尾。
  void _armExamWatchdog(String url) {
    _examWatchdog?.cancel();
    final seq = _seq;
    _examWatchdog = Timer(const Duration(seconds: 35), () {
      if (!mounted || _flow != _Flow.exams || seq != _seq) return;
      if (_expectedExamUrl != url) return; // 已经换页了
      _examRetries++;
      _diagLog('兜底触发：$url 35s 内没有匹配页面，第 $_examRetries 次重试');
      if (_examRetries <= 2) {
        _loadExamPage(url);
      } else {
        Notice.show('教务系统长时间没有响应，请稍后重试');
        _finish(false);
      }
    });
  }

  /// 读取 courseTableForStd.action 页面上的学期与 ids 参数
  /// （安科课表 openCurrentSchedule 的 JS 精简移植）
  static const _paramJs = r'''
(function(){
 try{
  var source=Array.prototype.map.call(document.scripts,function(s){return s.textContent||'';}).join('\n');
  var semesterInput=document.querySelector('input[name="semester.id"]');
  var semester=semesterInput&&semesterInput.value?semesterInput.value:'';
  if(!semester){var sm=/semesterCalendar\(\{[\s\S]{0,400}?value\s*:\s*["'](\d+)["']/.exec(source);semester=sm?sm[1]:'';}
  var idInput=document.querySelector('input[name="ids"]');
  var ids=idInput&&idInput.value?idInput.value:'';
  if(!ids){var im=/if\s*\([^{}]*["']std["'][^{}]*\)\s*\{[\s\S]{0,500}?addInput\(\s*form\s*,\s*["']ids["']\s*,\s*["'](\d+)["']/.exec(source);ids=im?im[1]:'';}
  var semesters=[],seen={};
  function addSemester(id,name){id=String(id||'').trim();name=String(name||'').replace(/\s+/g,' ').trim();if(!/^\d+$/.test(id)||seen[id]){return;}seen[id]=true;semesters.push({id:id,name:name||('学期 '+id)});}
  Array.prototype.forEach.call(document.querySelectorAll('select'),function(select){var marker=((select.name||'')+' '+(select.id||'')).toLowerCase();if(marker.indexOf('semester')<0){return;}Array.prototype.forEach.call(select.options||[],function(option){addSemester(option.value,option.textContent||option.innerText);});});
  Array.prototype.forEach.call(document.querySelectorAll('option,a,li,[data-value],[data-id]'),function(node){var name=(node.textContent||node.innerText||'').replace(/\s+/g,' ').trim();if(!/(学年|学期)/.test(name)){return;}var raw=node.value||node.getAttribute('data-value')||node.getAttribute('data-id')||node.getAttribute('onclick')||'';var found=String(raw).match(/\d+/g);if(found&&found.length){addSemester(found[found.length-1],name);}});
  return JSON.stringify({ok:!!(semester&&ids),semester:semester,ids:ids,semesters:semesters});
 }catch(e){return JSON.stringify({ok:false});}
})()''';

  Future<Map<String, dynamic>?> _runJson(String js) async {
    final r = await _ctrl.runJavaScriptReturningResult(js);
    var s = r.toString();
    if (s.startsWith('"')) {
      try {
        final inner = jsonDecode(s);
        if (inner is String) s = inner;
      } catch (_) {}
    }
    if (s.isEmpty || s == 'null' || s == 'undefined') return null;
    try {
      final obj = jsonDecode(s);
      if (obj is Map<String, dynamic>) return obj;
      if (obj is String) {
        final obj2 = jsonDecode(obj);
        if (obj2 is Map<String, dynamic>) return obj2;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _readParams() async {
    if (_paramJs.isEmpty) return;
    Map<String, dynamic>? obj;
    try {
      obj = await _runJson(_paramJs);
    } catch (_) {}
    if (!mounted || _flow == _Flow.none) return;

    final isSchedule = _flow == _Flow.schedule;
    // 课表需要 semester+ids；考试只需要 semester
    String? hardFail() {
      if (obj == null) return '读取参数无响应';
      if (obj['ok'] != true) {
        final sem = (obj['semester'] ?? '').toString();
        if (sem.isEmpty) return '页面未给出学期参数（可能尚未登录或不在课表页）';
      }
      return null;
    }

    final current = (obj?['semester'] ?? '').toString();
    final ids = (obj?['ids'] ?? '').toString();

    // 考试：若拿不到 ids 无所谓；semester 通常能从 courseTable 页读到
    if (!isSchedule) {
      final semId = current;
      if (semId.isEmpty) {
        Notice.show('读不到学期号：请先「同步课表」一次，或确认已登录教务系统');
        _finish(false);
        return;
      }
      _resetExamState();
      _diagLog('考试学期 semester.id=$semId');
      setState(() => _status = '正在读取考试批次…');
      await _loadExamPage('$kExamIndexUrl?semester.id=$semId');
      return;
    }

    // 课表：必须有 semester 与 ids
    final fail = hardFail();
    if (fail != null || current.isEmpty || ids.isEmpty) {
      Notice.show('无法读取课表参数（${fail ?? (ids.isEmpty ? '缺少课表 ids' : '缺少学期')}）');
      _finish(false);
      return;
    }

    final semesters = <(String, String)>[];
    for (final raw in (obj!['semesters'] as List? ?? const [])) {
      if (raw is Map) {
        final id = (raw['id'] ?? '').toString();
        if (id.isNotEmpty) {
          semesters.add((id, (raw['name'] ?? '').toString()));
        }
      }
    }
    var chosen = current;
    if (semesters.length > 1) {
      final picked = await _pickSemester(semesters, current);
      if (!mounted || _flow == _Flow.none) return;
      if (picked == null) {
        _finish(false);
        return;
      }
      chosen = picked;
    }
    setState(() => _status = '正在下载课表…');
    final uri = Uri.parse(kTableUrl).replace(queryParameters: {
      'setting.kind': 'std',
      'semester.id': chosen,
      'ids': ids,
      'startWeek': '',
      'ignoreHead': '1',
    });
    await _ctrl.loadRequest(uri);
  }

  Future<String?> _pickSemester(
      List<(String, String)> semesters, String current) async {
    String? chosen = current;
    await showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('选择学期'),
        children: [
          for (final (id, name) in semesters)
            RadioListTile<String>(
              value: id,
              groupValue: chosen,
              onChanged: (v) {
                chosen = v;
                Navigator.of(ctx).pop();
              },
              title: Text(
                name,
                style: const TextStyle(fontSize: 14),
              ),
              subtitle: id == current ? const Text('当前学期') : null,
            ),
        ],
      ),
    );
    return chosen;
  }

  Future<void> _extractScheduleLoop(int seq) async {
    for (var i = 0; i < 6; i++) {
      await Future.delayed(
          Duration(milliseconds: i == 0 ? 1200 : 1000));
      if (!mounted || _flow != _Flow.schedule || seq != _seq) return;
      Map<String, dynamic>? obj;
      try {
        obj = await _runJson(_scheduleJs!);
      } catch (_) {}
      if (!mounted || _flow != _Flow.schedule || seq != _seq) return;
      final items = obj?['items'] as List?;
      if (obj != null && obj['ok'] == true && items != null && items.isNotEmpty) {
        final n = await TimetableStore.i.saveScheduleJson(jsonEncode(obj));
        Notice.show('课表已导入：$n 条课程安排');
        _finish(true);
        return;
      }
      final reason = obj?['reason']?.toString();
      if (reason == 'login') {
        Notice.show('还没登录，请先在页面里完成登录');
        _finish(false);
        return;
      }
      if (reason == 'rate_limited') {
        Notice.show('教务系统提示访问过快，稍等一会再试');
        _finish(false);
        return;
      }
      if (mounted) {
        setState(() => _status = '解析课表中…(${i + 1}/6)');
      }
    }
    Notice.show('未能解析出课表，请稍后重试');
    _finish(false);
  }

  static String _cleanBatchName(String raw) =>
      raw.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// 解析当前「期望页面」：考试索引页，或某个批次的考试安排表。
  /// 对齐原版 AcademicActivity：解析 → 若还有批次没读，加载下一批；
  /// 全部读完再一次性落库（期中/期末一起入库，之后在考试页按批次分组看）。
  Future<void> _extractExamPage(int seq) async {
    if (_examParsing) return;
    _examWatchdog?.cancel(); // 页面已经回来了，撤掉兜底
    _examParsing = true;
    Map<String, dynamic>? obj;
    String? reason;
    try {
      // 页面可能尚未渲染完表格：原版最多重试 18 次（650ms）
      for (var attempt = 0; attempt < 20; attempt++) {
        if (attempt > 0) {
          await Future.delayed(const Duration(milliseconds: 650));
          if (!mounted || _flow != _Flow.exams || seq != _seq) return;
        }
        try {
          obj = await _runJson(_examJs!);
        } catch (_) {
          obj = null;
        }
        if (!mounted || _flow != _Flow.exams || seq != _seq) return;
        if (obj != null && obj['ok'] == true) break;
        reason = obj?['reason']?.toString();
        if (reason == 'login' || reason == 'rate_limited') break;
      }
    } finally {
      _examParsing = false;
    }

    if (!mounted || _flow != _Flow.exams || seq != _seq) return;

    if (obj == null || obj['ok'] != true) {
      _diagLog('解析失败: ${jsonEncode(obj)}');
      if (reason == 'login') {
        Notice.show('还没登录，请先在页面里完成登录');
      } else if (reason == 'rate_limited') {
        Notice.show('教务系统提示访问过快，稍等一会再试');
      } else if (_pendingExams.isNotEmpty) {
        // 已经读到一部分就落库，别白跑一趟
        await _commitExams();
        return;
      } else {
        Notice.show('当前页面读不到考试安排（${reason ?? '脚本无响应'}）');
      }
      _finish(false);
      return;
    }

    // 记录学期标签（用于和课表学期核对）
    final tl = (obj['termLabel'] ?? '').toString();
    if (tl.isNotEmpty) _examTermLabel = tl;
    _examRetries = 0;

    // 索引页的批次下拉 → 记住 id 与中文名（「26-27-1期末考试」这种）
    for (final raw in (obj['batches'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final id = (raw['id'] ?? '').toString();
      final nm = (raw['name'] ?? '').toString();
      if (RegExp(r'^\d+$').hasMatch(id) && nm.isNotEmpty) {
        _batchNames[id] = _cleanBatchName(nm);
      }
    }

    final indexOnly = obj['indexOnly'] == true;
    final batchId = (obj['batchId'] ?? '').toString();
    final exams = obj['exams'] as List? ?? const [];
    _diagLog('解析 ok: indexOnly=$indexOnly batchId=$batchId '
        'batches=${_batchNames.length} exams=${exams.length} '
        'url=$_expectedExamUrl');
    for (final e in exams) {
      if (e is! Map) continue;
      final m = Map<String, dynamic>.from(e);
      final bid = (m['batchId'] ?? batchId).toString();
      m['batchId'] = bid;
      // 批次表里通常没有下拉框，用索引页记下的中文名补上
      final nm = _batchNames[bid] ?? '';
      if (nm.isNotEmpty) m['batch'] = nm;
      _pendingExams.add(m);
    }
    if (!indexOnly && batchId.isNotEmpty) _visitedBatches.add(batchId);

    // 其余没读过的批次排队
    for (final id in _batchNames.keys) {
      if (!_visitedBatches.contains(id) && !_batchQueue.contains(id)) {
        _batchQueue.add(id);
      }
    }

    while (_batchQueue.isNotEmpty) {
      final next = _batchQueue.removeAt(0);
      if (!_visitedBatches.add(next)) continue; // 读过的跳过
      if (_examLoads >= 30) break; // 护栏：绝不无限翻页
      final total = _visitedBatches.length + _batchQueue.length;
      final label = _batchNames[next] ?? next;
      setState(() =>
          _status = '正在读取考试批次 ${_visitedBatches.length}/$total（$label）…');
      // 教务系统有访问频率限制，批次之间隔一下
      await Future.delayed(const Duration(milliseconds: 1200));
      if (!mounted || _flow != _Flow.exams || seq != _seq) return;
      await _loadExamPage('$kExamBatchUrl?examBatch.id=$next');
      return;
    }

    await _commitExams();
  }

  /// 教务系统对「还没排」的格子会返回「时间未安排 / 地点未安排」这种占位文字，
  /// 直接入库会让考试卡片显示成一堆「未安排」，这里统一清成空。
  static String _cleanPlaceholder(String v) {
    final s = v.trim();
    if (s.isEmpty) return '';
    if (s.contains('未安排')) return '';
    return s;
  }

  Future<void> _commitExams() async {
    if (_pendingExams.isEmpty) {
      Notice.show('当前学期还没有公布考试安排');
      _finish(false);
      return;
    }
    // 去重（同名+同日期+同时间+同批次视为同一条）
    final seen = <String>{};
    final uniq = <Map<String, dynamic>>[];
    for (final e in _pendingExams) {
      final m = Map<String, dynamic>.from(e);
      for (final k in ['date', 'time', 'room', 'seat']) {
        m[k] = _cleanPlaceholder((m[k] ?? '').toString());
      }
      final key =
          '${m['name']}|${m['date']}|${m['time']}|${m['batch'] ?? ''}';
      if (seen.add(key)) uniq.add(m);
    }
    final n = await TimetableStore.i
        .saveExamsJson(jsonEncode({'exams': uniq, 'termLabel': _examTermLabel}));
    final batches = uniq
        .map((e) => (e['batch'] ?? '').toString())
        .where((b) => b.isNotEmpty)
        .toSet()
        .toList();
    _diagLog('落库 $n 场，批次=${batches.join('/')}');
    Notice.show(batches.isEmpty
        ? '考试安排已导入：$n 场'
        : '考试安排已导入：$n 场（${batches.join('、')}）');
    _finish(true);
  }

  // ---------------------------------------------------------------- 诊断
  // 同步考试时把每个教务页面落到 /sdcard/Android/data/<包名>/files/diag/，
  // 纯本机文件，方便排查「教务页面结构变化」。不上传、不联网。

  Directory? _diagDirCache;

  Future<Directory?> _diagDir() async {
    if (_diagDirCache != null) return _diagDirCache;
    try {
      final base = await getExternalStorageDirectory();
      if (base == null) return null;
      final dir = Directory('${base.path}/diag');
      if (!await dir.exists()) await dir.create(recursive: true);
      return _diagDirCache = dir;
    } catch (_) {
      return null;
    }
  }

  Future<void> _diagLog(String line) async {
    try {
      final dir = await _diagDir();
      if (dir == null) return;
      await File('${dir.path}/log.txt').writeAsString(
        '${DateTime.now().toIso8601String()} $line\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  Future<void> _diagDumpPage(String url) async {
    try {
      final dir = await _diagDir();
      if (dir == null) return;
      final r = await _ctrl.runJavaScriptReturningResult(
          '(document.documentElement?document.documentElement.outerHTML:"")');
      var html = r.toString();
      if (html.startsWith('"')) {
        try {
          final inner = jsonDecode(html);
          if (inner is String) html = inner;
        } catch (_) {}
      }
      final name =
          'page-${_examLoads.toString().padLeft(2, '0')}-${DateTime.now().millisecondsSinceEpoch}.html';
      await File('${dir.path}/$name')
          .writeAsString('<!-- $url -->\n$html', flush: true);
    } catch (_) {}
  }

  // ---------------------------------------------------------------- SSO 自动填充

  void _onSsoStatus(String status) {
    if (status == _lastSsoStatus) return;
    _lastSsoStatus = status;
    if (status == 'filled') Notice.show('已自动填入账号，请点击登录');
    if (status == 'occupied') Notice.show('登录框已有内容，未自动填充');
  }

  Future<void> _injectSsoAutofill(String account, String password) async {
    final js = r'''
(function(){
  var AC=__AC__, PW=__PW__;
  function attempt(){
    if(location.protocol!=='https:'||location.hostname!=='sfzt.ahstu.edu.cn'||(location.port&&location.port!=='443')||location.pathname!=='/auth/'||!/^#\/login(?:\?|$)/.test(location.hash))return 'blocked';
    var visible=function(e){return !e.disabled&&e.getClientRects().length>0;};
    var pass=Array.from(document.querySelectorAll('input[type=password]')).filter(visible)[0];
    var users=Array.from(document.querySelectorAll('input')).filter(function(e){return visible(e)&&/^(text|email|tel)$/.test(e.type);});
    var user=users.filter(function(e){return /user|username|account|学号|账号/i.test((e.placeholder||'')+' '+(e.name||'')+' '+(e.autocomplete||''));})[0]||users[0];
    if(!pass||!user)return 'waiting';
    if(pass.value||(user.value&&user.value!==AC))return 'occupied';
    var set=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
    [[user,AC],[pass,PW]].forEach(function(p){set.call(p[0],p[1]);p[0].dispatchEvent(new Event('input',{bubbles:true}));p[0].dispatchEvent(new Event('change',{bubbles:true}));});
    return 'filled';
  }
  var tries=0;
  var t=setInterval(function(){
    var r; try{r=attempt();}catch(e){r='waiting';}
    if(window.SsoFill&&window.SsoFill.postMessage)SsoFill.postMessage(String(r));
    tries++;
    if(r==='filled'||r==='occupied'||tries>30)clearInterval(t);
  },800);
})()'''
        .replaceAll('__AC__', jsonEncode(account))
        .replaceAll('__PW__', jsonEncode(password));
    try {
      await _ctrl.runJavaScript(js);
    } catch (_) {}
  }

  // ---------------------------------------------------------------- 账号

  Future<void> _editCredentials() async {
    final cred = await TimetableStore.i.credentials();
    final aCtrl = TextEditingController(text: cred?.$1 ?? '');
    final pCtrl = TextEditingController(text: cred?.$2 ?? '');
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('教务账号'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: aCtrl,
              decoration: const InputDecoration(labelText: '学号 / 账号'),
              autocorrect: false,
            ),
            const SizedBox(height: Gap.s),
            TextField(
              controller: pCtrl,
              decoration: const InputDecoration(labelText: '密码'),
              obscureText: true,
            ),
            const SizedBox(height: Gap.s),
            Text('只保存在本机，用于统一认证登录页自动填充',
                style: TextStyle(fontSize: 12, color: paletteOf(ctx).muted)),
          ],
        ),
        actions: [
          if (cred != null)
            TextButton(
              onPressed: () async {
                await TimetableStore.i.clearCredentials();
                if (ctx.mounted) Navigator.of(ctx).pop();
                Notice.show('已清除保存的账号');
              },
              child: const Text('清除'),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              await TimetableStore.i.saveCredentials(
                  aCtrl.text.trim(), pCtrl.text);
              if (ctx.mounted) Navigator.of(ctx).pop();
              Notice.show('已保存，下次登录自动填充');
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 页面

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('教务系统'),
          actions: [
            IconButton(
              tooltip: '教务账号',
              icon: const Icon(Icons.account_circle_outlined),
              onPressed: _editCredentials,
            ),
            IconButton(
              tooltip: '刷新',
              icon: const Icon(Icons.refresh),
              onPressed: () => _ctrl.reload(),
            ),
          ],
        ),
        body: Stack(
          children: [
            WebViewWidget(controller: _ctrl),
            if (_loading)
              LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: Colors.transparent,
                color: p.primary,
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l,
                    Gap.s + MediaQuery.of(context).padding.bottom),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(top: BorderSide(color: p.line)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_status.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.s),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                  strokeWidth: 1.6, color: p.primary),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(_status,
                                  style: TextStyle(
                                      fontSize: 12, color: p.muted)),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _loading
                                ? null
                                : () => _startFlow(_Flow.schedule),
                            icon: const Icon(Icons.table_rows_outlined,
                                size: 18),
                            label: const Text('同步课表'),
                          ),
                        ),
                        const SizedBox(width: Gap.m),
                        Expanded(
                          child: FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  p.primary.withValues(alpha: 0.14),
                              foregroundColor: p.primary,
                            ),
                            onPressed: _loading
                                ? null
                                : () => _startFlow(_Flow.exams),
                            child: const Text('同步考试'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
