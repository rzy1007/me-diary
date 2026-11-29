import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../app/notice.dart';
import '../app/theme.dart';
import '../data/ai.dart';
import '../data/media.dart';
import '../data/store.dart';
import '../util/fmt.dart';
import '../util/ulid.dart';
import '../widgets/rich_body.dart';

/// 超过这个字数，保存后自动交给 AI 整理；不到则由用户自己勾选要不要整理
const int kAutoAiMinWords = 100;

class EditorPage extends StatefulWidget {
  const EditorPage({super.key});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _picker = ImagePicker();
  Timer? _debounce;

  late String _draftId = newId();

  /// 记录正文还没落库，但图片必须先有归属，所以 id 在进入编辑时就定下来
  late String _entryId = newId();

  String _localDate = todayKey();
  List<Attachment> _atts = const [];
  bool _dirty = false;
  bool _saved = false;
  bool _busyImage = false;

  /// 当前正文的字数（实时显示在右下角）
  int _chars = 0;

  /// 要不要交给 AI：null = 按字数规则（> [kAutoAiMinWords] 才整理），
  /// true/false = 用户点顶部图标明确指定过
  bool? _aiChoice;

  /// 这次保存到底整理不整理
  bool get _wantAi => _aiChoice ?? (_chars > kAutoAiMinWords);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_recount);
    _restoreDraft();
  }

  void _recount() {
    final n = countWords(_controller.text);
    if (n == _chars) return;
    setState(() => _chars = n);
  }

  Future<void> _restoreDraft() async {
    final draft = await Repo.i.latestDraft();
    if (draft == null) return;
    final body = (draft['body'] as String?) ?? '';
    final draftEntryId = draft['entry_id'] as String?;
    final atts = (draftEntryId == null || draftEntryId.isEmpty)
        ? <Attachment>[]
        : await Repo.i.attachmentsOfEntry(draftEntryId);
    if (body.trim().isEmpty && atts.isEmpty) return;
    if (!mounted) return;
    setState(() {
      _draftId = (draft['id'] as String?) ?? _draftId;
      _localDate = (draft['local_date'] as String?) ?? _localDate;
      if (draftEntryId != null && draftEntryId.isNotEmpty) _entryId = draftEntryId;
      _controller.text = body;
      _atts = atts;
      _dirty = true;
    });
    await Repo.i.keepOnlyDraft(_draftId);
  }

  void _onChanged(String v) {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), _persistDraft);
  }

  Future<void> _persistDraft() async {
    if (_saved) return;
    await Repo.i.saveDraft(_draftId, _controller.text, _localDate, entryId: _entryId);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: parseDateKey(_localDate),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _localDate = dateKey(picked));
      _dirty = true;
    }
  }

  // ------------------------------------------------------------ 图片

  void _insertAtCursor(String snippet) {
    final text = _controller.text;
    var sel = _controller.selection;
    if (!sel.isValid || sel.start < 0) {
      sel = TextSelection.collapsed(offset: text.length);
    }
    final start = sel.start.clamp(0, text.length);
    final end = sel.end.clamp(0, text.length);
    final next = text.replaceRange(start, end, snippet);
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    _onChanged(next);
  }

  Future<void> _addImage() async {
    if (_busyImage) return;
    if (_atts.length >= kMaxImagesPerEntry) {
      _toast('一条记录最多 $kMaxImagesPerEntry 张图');
      return;
    }
    XFile? picked;
    try {
      picked = await _picker.pickImage(source: ImageSource.gallery);
    } catch (e) {
      _toast('打不开相册：$e');
      return;
    }
    if (picked == null) return;
    setState(() => _busyImage = true);
    final slot = MediaService.i.nextSlot(_atts.map((a) => a.sortKey));
    if (slot < 0) {
      setState(() => _busyImage = false);
      _toast('一条记录最多 $kMaxImagesPerEntry 张图');
      return;
    }
    final a = await MediaService.i.addImage(
      entryId: _entryId,
      sourcePath: picked.path,
      sortKey: slot,
    );
    if (!mounted) return;
    setState(() => _busyImage = false);
    if (a == null) {
      _toast('这张图片读不出来，换一张试试');
      return;
    }
    setState(() {
      _atts = [..._atts, a]..sort((x, y) => x.sortKey - y.sortKey);
      _dirty = true;
    });
    _insertAtCursor('\n[图$slot]\n');
    await _persistDraft();
  }

  Future<void> _removeImage(Attachment a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除这张图片？'),
        content: const Text('正文里的占位会一起去掉。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('删除', style: TextStyle(color: Color(0xFFA5453B))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await Repo.i.deleteAttachment(a.id);
    await MediaService.i.deleteFile(a);
    final marker = '[图${a.sortKey}]';
    final next = _controller.text.replaceAll(marker, '').trim();
    _controller.text = next;
    if (!mounted) return;
    setState(() {
      _atts = _atts.where((x) => x.id != a.id).toList();
      _dirty = true;
    });
    await _persistDraft();
  }

  void _toast(String msg) {
    if (!mounted) return;
    Notice.show(msg);
  }

  // ------------------------------------------------------------ 保存

  Future<void> _save() async {
    final text = markersToInline(_controller.text, _atts).trim();
    if (text.isEmpty) {
      context.pop();
      return;
    }
    _debounce?.cancel();
    final now = nowMs();
    final entry = Entry(
      id: _entryId,
      localDate: _localDate,
      createdAt: now,
      updatedAt: now,
      rawText: text,
      tzOffsetMin: DateTime.now().timeZoneOffset.inMinutes,
      imgCount: _atts.length,
    );
    await Repo.i.insertEntry(entry);
    await Repo.i.recountImages(_entryId);
    await Repo.i.clearDraft(_draftId);
    await Repo.i.keepOnlyDraft(_draftId);
    _saved = true;
    // 100 字以上默认整理；不到 100 字看顶部那个 AI 图标有没有点亮
    final wantAi = _wantAi;
    if (wantAi) unawaited(AiQueue.i.enqueue(_entryId));
    if (!mounted) return;
    // 先跳页再弹提示：换页会把提示条收掉，顺序反了「已保存」会立刻消失
    context.go('/');
    Notice.show(
      wantAi ? '已保存（$_chars 字）· 正在整理成文' : '已保存（$_chars 字）',
      seconds: 2,
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_dirty && !_saved) {
      Repo.i.saveDraft(_draftId, _controller.text, _localDate, entryId: _entryId);
    }
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (_dirty && !_saved) {
              Repo.i.saveDraft(_draftId, _controller.text, _localDate, entryId: _entryId);
            }
            context.pop();
          },
        ),
        titleSpacing: 0,
        title: TextButton.icon(
          onPressed: _pickDate,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(0, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: Icon(Icons.calendar_today_outlined, size: 15, color: p.muted),
          label: Text(
            '${monthDay(parseDateKey(_localDate))} ${weekdayOf(parseDateKey(_localDate))}',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: TextStyle(fontSize: 14, color: p.muted),
          ),
        ),
        actions: [
          IconButton(
            onPressed: _busyImage ? null : _addImage,
            icon: _busyImage
                ? const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 1.6))
                : const Icon(Icons.image_outlined, size: 22),
            color: p.text,
            tooltip: '插入图片',
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
          ),
          IconButton(
            onPressed: () => setState(() => _aiChoice = !_wantAi),
            icon: Icon(_wantAi ? Icons.auto_awesome : Icons.auto_awesome_outlined, size: 21),
            color: _wantAi ? p.primary : p.muted,
            tooltip: _wantAi ? '存后交给 AI 整理（已开）' : '存后交给 AI 整理（已关）',
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
          ),
          TextButton(
            onPressed: _save,
            child: const Text('保存', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: Gap.s),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.l),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: TextField(
                        controller: _controller,
                        focusNode: _focus,
                        autofocus: true,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        keyboardType: TextInputType.multiline,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: _onChanged,
                        style: const TextStyle(fontSize: 17, height: 1.7),
                        decoration: const InputDecoration(
                          hintText: '写点什么，或用键盘上的语音键说话。',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          // 底部留出右下角字数条的位置，最后一行不会被盖住
                          contentPadding: EdgeInsets.fromLTRB(0, Gap.m, 0, Gap.m + 28),
                        ),
                      ),
                    ),
                    Positioned(right: 0, bottom: 4, child: _countPill(p)),
                  ],
                ),
              ),
            ),
            if (_atts.isNotEmpty) _imageStrip(p),
          ],
        ),
      ),
    );
  }

  /// 右下角只显示字数（整理与否看顶部那个星星图标）
  Widget _countPill(Palette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.line, width: 0.6),
      ),
      child: Text('$_chars 字', style: TextStyle(fontSize: 11.5, color: p.muted, height: 1.2)),
    );
  }

  Widget _imageStrip(Palette p) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.m),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.line, width: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_atts.length}/$kMaxImagesPerEntry 张图片 · 详情页按位置显示',
            style: TextStyle(fontSize: 11, color: p.muted),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _atts.length,
              separatorBuilder: (c, i) => const SizedBox(width: 8),
              itemBuilder: (c, i) {
                final a = _atts[i];
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    SizedBox(
                      width: 64,
                      height: 64,
                      child: AttachmentImage(attachment: a),
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: GestureDetector(
                        onTap: () => _removeImage(a),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: p.text,
                            shape: BoxShape.circle,
                            border: Border.all(color: p.bg, width: 1.5),
                          ),
                          child: Icon(Icons.close, size: 12, color: p.bg),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('图${a.sortKey}',
                            style: const TextStyle(fontSize: 10, color: Colors.white)),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
