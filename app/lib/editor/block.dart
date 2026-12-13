import 'spans.dart';

enum BlockType {
  paragraph,
  heading1,
  heading2,
  heading3,
  bulletedList,
  numberedList,
  todo,
  toggle,
  quote,
  callout,
  code,
  divider,
  image,
  childPage,
  unknown,
}

BlockType blockTypeFrom(String? raw) => switch (raw) {
      'paragraph' || 'p' || 'text' => BlockType.paragraph,
      'heading1' || 'h1' => BlockType.heading1,
      'heading2' || 'h2' => BlockType.heading2,
      'heading3' || 'h3' => BlockType.heading3,
      'bulleted_list' || 'bullet' || 'ul' => BlockType.bulletedList,
      'numbered_list' || 'numbered' || 'number' || 'ol' => BlockType.numberedList,
      'todo' || 'to_do' || 'checkbox' => BlockType.todo,
      'toggle' || 'fold' => BlockType.toggle,
      'quote' || 'blockquote' => BlockType.quote,
      'callout' => BlockType.callout,
      'code' || 'code_block' => BlockType.code,
      'divider' || 'hr' => BlockType.divider,
      'image' || 'img' => BlockType.image,
      'child_page' || 'page' || 'subpage' => BlockType.childPage,
      null || '' => BlockType.paragraph,
      _ => BlockType.unknown,
    };

String blockTypeWire(BlockType t, {String? unknown}) => switch (t) {
      BlockType.paragraph => 'paragraph',
      BlockType.heading1 => 'heading1',
      BlockType.heading2 => 'heading2',
      BlockType.heading3 => 'heading3',
      BlockType.bulletedList => 'bulleted_list',
      BlockType.numberedList => 'numbered_list',
      BlockType.todo => 'todo',
      BlockType.toggle => 'toggle',
      BlockType.quote => 'quote',
      BlockType.callout => 'callout',
      BlockType.code => 'code',
      BlockType.divider => 'divider',
      BlockType.image => 'image',
      BlockType.childPage => 'child_page',
      BlockType.unknown => unknown ?? 'unknown',
    };

bool blockHasText(BlockType t) =>
    t != BlockType.divider && t != BlockType.image && t != BlockType.childPage;

class EditorBlock {
  EditorBlock({
    required this.id,
    required this.type,
    this.wireType,
    this.text = '',
    List<InlineSpanMark>? spans,
    this.order = 0,
    this.indent = 0,
    this.checked = false,
    this.language = 'plain',
    this.collapsed = false,
    this.emoji = '💡',
    this.tone = 'info',
    this.url = '',
    this.childPageId,
    this.parentBlockId,
    this.revision = 0,
    Map<String, dynamic>? extra,
  })  : spans = spans ?? [],
        extra = extra ?? {};

  final String id;
  BlockType type;
  /// Original type string when [type] is unknown, so we never rewrite it.
  String? wireType;
  String text;
  List<InlineSpanMark> spans;
  int order;
  int indent;
  bool checked;
  String language;
  bool collapsed;
  String emoji;
  String tone;
  String url;
  String? childPageId;
  String? parentBlockId;
  int revision;
  Map<String, dynamic> extra;

  String get storedType => blockTypeWire(type, unknown: wireType);

  /// Attachment holding this image block's bytes. Stored at the top level of
  /// the block item payload so server blob GC and backups see it.
  String? get imageBlobId {
    final v = extra['blob_id'];
    return v is String && v.isNotEmpty ? v : null;
  }

  int get imageBlobSize {
    final v = extra['size'];
    return v is num ? v.toInt() : 0;
  }

  void setImageBlob(String? blobId, {int size = 0, String? mime, String? name}) {
    if (blobId == null) {
      extra.remove('blob_id');
      extra.remove('size');
      extra.remove('mime');
      extra.remove('filename');
      return;
    }
    extra['blob_id'] = blobId;
    extra['size'] = size;
    if (mime != null) extra['mime'] = mime;
    if (name != null) extra['filename'] = name;
  }

  EditorBlock copy() => EditorBlock(
        id: id,
        type: type,
        wireType: wireType,
        text: text,
        spans: [for (final s in spans) s.copy()],
        order: order,
        indent: indent,
        checked: checked,
        language: language,
        collapsed: collapsed,
        emoji: emoji,
        tone: tone,
        url: url,
        childPageId: childPageId,
        parentBlockId: parentBlockId,
        revision: revision,
        extra: Map<String, dynamic>.from(extra),
      );

  Map<String, dynamic> toPayload() => {
        ...extra,
        'block_type': storedType,
        'text': text,
        'spans': [for (final s in spans) s.toJson()],
        'order': order,
        'indent': indent,
        'checked': checked,
        'language': language,
        'collapsed': collapsed,
        'emoji': emoji,
        'tone': tone,
        'url': url,
        if (childPageId != null) 'child_page_id': childPageId,
      };

  factory EditorBlock.fromPayload(String id, Map<String, dynamic> payload, {String? parentBlockId, int revision = 0}) {
    final reserved = {
      'block_type',
      'text',
      'spans',
      'order',
      'indent',
      'checked',
      'language',
      'collapsed',
      'emoji',
      'tone',
      'url',
      'child_page_id',
    };
    final extra = <String, dynamic>{
      for (final e in payload.entries)
        if (!reserved.contains(e.key)) e.key: e.value,
    };
    final wire = (payload['block_type'] ?? payload['type'] ?? 'paragraph').toString();
    final type = blockTypeFrom(wire);
    return EditorBlock(
      id: id,
      type: type,
      wireType: type == BlockType.unknown ? wire : null,
      text: (payload['text'] ?? '').toString(),
      spans: [
        for (final raw in (payload['spans'] as List? ?? const []))
          if (raw is Map) InlineSpanMark.fromJson(Map<String, dynamic>.from(raw)),
      ],
      order: (payload['order'] as num?)?.toInt() ?? 0,
      indent: (payload['indent'] as num?)?.toInt() ?? 0,
      checked: payload['checked'] == true,
      language: (payload['language'] ?? 'plain').toString(),
      collapsed: payload['collapsed'] == true,
      emoji: (payload['emoji'] ?? '💡').toString(),
      tone: (payload['tone'] ?? 'info').toString(),
      url: (payload['url'] ?? '').toString(),
      childPageId: payload['child_page_id'] as String?,
      parentBlockId: parentBlockId,
      revision: revision,
      extra: extra,
    );
  }
}

/// Convert a leading markdown token into a block type. Returns the type and leftover text.
(BlockType, String)? markdownShortcut(String raw) {
  final text = raw;
  bool takes(String token) => text == token || text.startsWith('$token ');
  if (takes('###')) return (BlockType.heading3, text.substring(3).trimLeft());
  if (takes('##')) return (BlockType.heading2, text.substring(2).trimLeft());
  if (takes('#')) return (BlockType.heading1, text.substring(1).trimLeft());
  if (takes('-') || takes('*')) {
    final rest = text.substring(1).trimLeft();
    return (BlockType.bulletedList, rest);
  }
  final numbered = RegExp(r'^(\d+)\.\s?(.*)$', dotAll: true).firstMatch(text);
  if (numbered != null && text.startsWith('${numbered.group(1)}.')) {
    // Only when the prefix is at the start and user just typed "1. " etc.
    if (RegExp(r'^\d+\.\s').hasMatch(text) || text == '${numbered.group(1)}.') {
      return (BlockType.numberedList, numbered.group(2) ?? '');
    }
  }
  if (text == '[]' || text.startsWith('[] ') || text == '[ ]' || text.startsWith('[ ] ')) {
    final rest = text.replaceFirst(RegExp(r'^\[ ?\]\s?'), '');
    return (BlockType.todo, rest);
  }
  if (takes('>')) return (BlockType.quote, text.substring(1).trimLeft());
  if (text == '```' || text.startsWith('```')) {
    final rest = text.substring(3).trimLeft();
    return (BlockType.code, rest);
  }
  if (text == '---' || text == '***') return (BlockType.divider, '');
  return null;
}

/// Images larger than this are refused for inline blocks; the whole image is
/// decoded into memory to show it.
const int maxImageBlockBytes = 25 * 1024 * 1024;

String? imageMimeFor(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.bmp')) return 'image/bmp';
  return null;
}

bool isImageName(String name) => imageMimeFor(name) != null;
