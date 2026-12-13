import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'catalog.dart';
import 'data.dart';
import 'home.dart';
import 'pulse_message.dart';
import 'pulse_widgets.dart';
import 'shop_screens.dart';
import 'ui.dart';

const _mic = MethodChannel('com.prakashelectronics.shop/microphone');
const _statuses = {
  'thinking': 'Thinking…',
  'searching': 'Searching…',
  'working': 'Working…',
  'products': 'Finding products…',
};

Future<void> openPulse(
  BuildContext context, {
  required StoreState store,
  Data? product,
  Data? service,
}) => Navigator.of(context).push(
  nativeRoute<void>(
    PulseScreen(store: store, product: product, service: service),
  ),
);

class PulseScreen extends StatefulWidget {
  const PulseScreen({
    super.key,
    required this.store,
    this.product,
    this.service,
  });
  final StoreState store;
  final Data? product;
  final Data? service;

  @override
  State<PulseScreen> createState() => _PulseScreenState();
}

class _PulseChat {
  _PulseChat({
    required this.id,
    this.title = 'New Chat',
    this.product,
    this.service,
    List<Data>? messages,
    Data? memory,
  }) : messages = messages ?? [],
       memory = memory ?? {};

  factory _PulseChat.restore(Data data) => _PulseChat(
    id: str(data['id']),
    title: str(data['title']).isEmpty ? 'New Chat' : str(data['title']),
    product: data['product'] is Map ? mapOf(data['product']) : null,
    service: data['service'] is Map ? mapOf(data['service']) : null,
    messages: mapsOf(data['messages']),
    memory: mapOf(data['memory']),
  );

  final String id;
  String title;
  final Data? product;
  final Data? service;
  final List<Data> messages;
  Data memory;
  String draft = '';
  String? pending;
  String? error;
  final photos = <(String, Uint8List)>[];

  int get queries => messages.where((row) => row['role'] == 'user').length;
}

class _PulseScreenState extends State<PulseScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _messagePhotos = Expando<List<(String, Uint8List)>>();
  final _focus = FocusNode();
  final _scaffold = GlobalKey<ScaffoldState>();
  final _composerField = GlobalKey();
  final _pulseId = math.Random.secure();
  final List<_PulseChat> _chats = [];
  late _PulseChat _active;
  late bool _dark = widget.store.dark;
  String _customerId = '';
  bool _restoring = true;
  bool _picking = false;
  bool _recording = false;
  bool _audioBusy = false;
  bool _transcribing = false;
  bool _sampling = false;
  bool _showLatest = false;
  bool _keyboardWasOpen = false;
  List<double> _samples = List.filled(36, 0);
  Timer? _recordLimit;
  Timer? _waveTimer;
  Timer? _scrollIdle;
  Timer? _hideLatest;
  Timer? _revealTimer;
  Data? _revealing;
  int _visible = 0;

  PulsePalette get _colors => PulsePalette(_dark);
  String _id() => List.generate(
    16,
    (_) => _pulseId.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  @override
  void initState() {
    super.initState();
    _active = _PulseChat(id: _id());
    _input.addListener(_draftChanged);
    _focus.addListener(_focusChanged);
    unawaited(_restore());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 80;
    if (_keyboardWasOpen && !keyboardOpen && _input.text.trim().isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.unfocus();
      });
    }
    _keyboardWasOpen = keyboardOpen;
  }

  void _draftChanged() {
    _active.draft = _input.text;
    setState(() {});
  }

  void _focusChanged() => setState(() {});

  Future<void> _restore() async {
    final saved = await widget.store.readPulseWorkspace();
    final old = saved.isEmpty
        ? await widget.store.readPulseHistory()
        : <Data>[];
    if (!mounted) return;
    _chats.addAll(
      mapsOf(saved['chats'])
          .where((row) => str(row['id']).isNotEmpty)
          .map(_PulseChat.restore),
    );
    if (old.isNotEmpty) {
      _chats.add(
        _PulseChat(
          id: _id(),
          title: _shortTitle(
            str(
              old.firstWhere(
                (row) => row['role'] == 'user',
                orElse: () => {},
              )['text'],
            ),
          ),
          messages: old,
        ),
      );
    }
    _customerId = str(saved['customerId']);
    if (_customerId.isEmpty) _customerId = _id();
    final startup = widget.product != null || widget.service != null;
    if (startup) {
      final chat = _PulseChat(
        id: _id(),
        product: widget.product,
        service: widget.service,
      );
      _chats.insert(0, chat);
      _active = chat;
    } else {
      _active =
          _chats.where((chat) => chat.id == saved['activeId']).firstOrNull ??
          _chats.firstOrNull ??
          _active;
      if (_chats.isEmpty) _chats.add(_active);
    }
    setState(() {
      _dark = saved['dark'] is bool ? saved['dark'] == true : widget.store.dark;
      _restoring = false;
    });
    if (startup) {
      _input.text =
          'Tell me about ${str((widget.product ?? widget.service)?['name'])}.';
      await _send();
    } else {
      _latest();
    }
  }

  Future<void> _persist() async {
    if (_restoring) return;
    var imageBudget = 2200000;
    final saved = <Data>[];
    for (final chat in _chats.take(25)) {
      final recent = chat.messages.reversed.take(34).map((row) {
        final stored = {...row};
        final images = <Data>[];
        for (final image in mapsOf(stored.remove('images'))) {
          final length = str(image['base64']).length;
          if (length > imageBudget || length == 0) continue;
          imageBudget -= length;
          images.add(image);
        }
        if (images.isNotEmpty) stored['images'] = images;
        return stored;
      }).toList();
      saved.add({
        'id': chat.id,
        'title': chat.title,
        if (chat.product != null) 'product': chat.product,
        if (chat.service != null) 'service': chat.service,
        'memory': chat.memory,
        'messages': recent.reversed.toList(),
      });
    }
    try {
      await widget.store.savePulseWorkspace({
        'activeId': _active.id,
        'customerId': _customerId,
        'dark': _dark,
        'chats': saved,
      });
    } catch (_) {
      // An unavailable preference store must not interrupt a live chat.
    }
  }

  String _shortTitle(String message) {
    final cleaned = message.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return 'Photo enquiry';
    final characters = cleaned.characters;
    return characters.length > 46 ? '${characters.take(44)}…' : cleaned;
  }

  void _switch(_PulseChat chat) {
    if (_recording || _audioBusy) _cancelVoice();
    _focus.unfocus();
    _finishReveal();
    setState(() {
      _active = chat;
      _showLatest = false;
    });
    _input.text = chat.draft;
    _scaffold.currentState?.closeEndDrawer();
    _latest();
    unawaited(_persist());
  }

  void _newChat() {
    final chat = _PulseChat(id: _id());
    _chats.removeWhere(
      (item) =>
          item.messages.isEmpty && item.pending == null && item != _active,
    );
    _chats.insert(0, chat);
    while (_chats.length > 25) {
      _chats.removeLast();
    }
    _switch(chat);
  }

  Future<void> _deleteChat() async {
    final target = _active;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this chat?'),
        content: const Text(
          'Its messages and attachments will be removed from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    _chats.remove(target);
    if (_chats.isEmpty)
      _newChat();
    else
      _switch(_chats.first);
  }

  bool get _nearLatest =>
      !_scroll.hasClients || _scroll.position.extentAfter < 105;

  void _latest({bool animated = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (!animated || MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      } else {
        unawaited(
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  bool _scrollNotification(ScrollNotification event) {
    if (event.depth != 0) return false;
    if (event is ScrollUpdateNotification || event is ScrollStartNotification) {
      _scrollIdle?.cancel();
      _hideLatest?.cancel();
      if (_showLatest) setState(() => _showLatest = false);
    }
    if (event is ScrollEndNotification && event.metrics.extentAfter > 145) {
      _scrollIdle?.cancel();
      _scrollIdle = Timer(const Duration(milliseconds: 180), () {
        if (!mounted || _nearLatest) return;
        setState(() => _showLatest = true);
        _hideLatest = Timer(const Duration(milliseconds: 2800), () {
          if (mounted) setState(() => _showLatest = false);
        });
      });
    }
    return false;
  }

  void _finishReveal() {
    _revealTimer?.cancel();
    _revealing = null;
  }

  void _reveal(Data row) {
    _finishReveal();
    if (MediaQuery.disableAnimationsOf(context)) return;
    final characters = str(row['text']).characters;
    final boundaries = <int>[];
    var length = 0;
    for (final value in characters) {
      length += value.length;
      boundaries.add(length);
    }
    var cursor = 0;
    final step = math.max(4, boundaries.length ~/ 34);
    setState(() {
      _revealing = row;
      _visible = 0;
    });
    _revealTimer = Timer.periodic(const Duration(milliseconds: 43), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final follow = _nearLatest;
      cursor += step;
      setState(() {
        if (cursor >= boundaries.length) {
          _finishReveal();
        } else {
          _visible = boundaries[cursor];
        }
      });
      if (follow) _latest();
    });
  }

  Future<void> _send() async {
    final chat = _active;
    final message = _input.text.trim();
    if (_restoring ||
        chat.pending != null ||
        _recording ||
        _audioBusy ||
        (message.isEmpty && chat.photos.isEmpty))
      return;
    final photos = [...chat.photos];
    final images = [
      for (final (name, bytes) in photos)
        <String, dynamic>{
          'name': name,
          'mimeType': _imageType(bytes),
          'base64': base64Encode(bytes),
        },
    ];
    final history = chat.messages.reversed
        .take(12)
        .toList()
        .reversed
        .map(
          (row) => {
            'role': row['role'],
            'text': row['text'],
            if (row['role'] == 'user' &&
                mapsOf(row['images']).isNotEmpty &&
                identical(row, chat.messages.lastOrNull))
              'images': row['images'],
          },
        )
        .toList();
    final outgoing = <String, dynamic>{
      'role': 'user',
      'text': message,
      if (images.isNotEmpty) 'images': images,
    };
    final first = chat.queries == 0;
    final payload = <String, dynamic>{
      'message': message.isEmpty ? 'Help me with these images.' : message,
      if (chat.product != null) 'productContext': chat.product,
      if (chat.service != null) 'serviceContext': chat.service,
      'images': images,
      'conversationHistory': history,
      'conversationMemory': chat.memory,
      'customerId': _customerId,
      'sessionId': chat.id,
      'generateTitle': first,
      'cart': {'items': widget.store.cart},
    };
    setState(() {
      _finishReveal();
      chat.pending = _statuses['thinking'];
      chat.error = null;
      if (first) chat.title = _shortTitle(message);
      chat.photos.clear();
      chat.messages.add(outgoing);
    });
    _input.clear();
    _focus.unfocus();
    _latest();
    unawaited(_persist());
    try {
      final data = await widget.store.api.pulseChat(payload, (stage) {
        if (mounted && _chats.contains(chat) && _statuses.containsKey(stage)) {
          setState(() => chat.pending = _statuses[stage]);
        }
      });
      if (!mounted || !_chats.contains(chat)) return;
      final text = str(data['response']);
      if (text.isEmpty)
        throw const ApiError('Pulse AI could not generate a reply.');
      final row = <String, dynamic>{
        'role': 'ai',
        'text': text,
        'suggestions': mapsOf(data['suggestions']),
        'links': mapsOf(data['linkCards']),
        'inlineProducts': mapsOf(data['inlineProducts']),
        if (str(data['warning']).isNotEmpty) 'warning': data['warning'],
      };
      final follow = _nearLatest;
      setState(() {
        chat.messages.add(row);
        chat.pending = null;
        chat.memory = mapOf(data['memory']);
        if (first && str(data['chatTitle']).isNotEmpty)
          chat.title = _shortTitle(str(data['chatTitle']));
      });
      if (_active == chat) {
        _reveal(row);
        if (follow) _latest();
      }
    } catch (error) {
      if (!mounted || !_chats.contains(chat)) return;
      setState(() {
        chat.pending = null;
        chat.error = errorText(error);
        chat.messages.remove(outgoing);
        chat.draft = message;
        chat.photos.addAll(photos);
      });
      if (_active == chat) _input.text = message;
    } finally {
      if (mounted) unawaited(_persist());
    }
  }

  String _imageType(Uint8List bytes) {
    if (bytes.length < 12) return '';
    if (bytes[0] == 0xff && bytes[1] == 0xd8) return 'image/jpeg';
    if (bytes[0] == 0x89 && bytes[1] == 0x50) return 'image/png';
    if (String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP')
      return 'image/webp';
    return '';
  }

  Future<void> _attach() async {
    final target = _active;
    if (_picking ||
        _restoring ||
        target.pending != null ||
        target.photos.length >= 5)
      return;
    _picking = true;
    _focus.unfocus();
    try {
      final source = await showModalBottomSheet<ImageSource>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: _colors.surface,
        builder: (sheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  Icons.photo_library_outlined,
                  color: _colors.text,
                ),
                title: Text(
                  'Photo library',
                  style: TextStyle(color: _colors.text),
                ),
                onTap: () => Navigator.pop(sheet, ImageSource.gallery),
              ),
              ListTile(
                leading: Icon(Icons.photo_camera_outlined, color: _colors.text),
                title: Text(
                  'Take a photo',
                  style: TextStyle(color: _colors.text),
                ),
                onTap: () => Navigator.pop(sheet, ImageSource.camera),
              ),
            ],
          ),
        ),
      );
      if (source == null || !mounted) return;
      final picker = ImagePicker();
      final room = 5 - target.photos.length;
      final List<XFile> files;
      if (source == ImageSource.camera || room == 1) {
        final single = await picker.pickImage(
          source: source,
          maxWidth: 1200,
          maxHeight: 1200,
          imageQuality: 82,
        );
        files = single == null ? [] : [single];
      } else {
        files = await picker.pickMultiImage(
          limit: room,
          maxWidth: 1200,
          maxHeight: 1200,
          imageQuality: 82,
        );
      }
      for (final file in files) {
        if (!mounted || !_chats.contains(target) || target.photos.length >= 5)
          break;
        final bytes = await file.readAsBytes();
        if (!mounted) break;
        if (bytes.length > 900 * 1024 || _imageType(bytes).isEmpty) {
          notify(context, 'Choose a JPEG, PNG or WebP image under 900 KB.');
          continue;
        }
        setState(() => target.photos.add((file.name, bytes)));
      }
    } catch (error) {
      if (mounted) notify(context, errorText(error));
    } finally {
      _picking = false;
    }
  }

  Future<void> _sample() async {
    if (!_recording || _sampling) return;
    _sampling = true;
    try {
      final amplitude = await _mic.invokeMethod<int>('amplitude') ?? 0;
      if (!mounted || !_recording) return;
      final volume = math.sqrt((amplitude / 23000).clamp(0, 1));
      setState(() => _samples = [..._samples.skip(1), volume]);
    } on PlatformException {
      // Continue recording if the meter is unavailable.
    } finally {
      _sampling = false;
    }
  }

  void _stopTimers() {
    _recordLimit?.cancel();
    _waveTimer?.cancel();
  }

  void _cancelVoice() {
    _stopTimers();
    unawaited(_mic.invokeMethod<void>('cancel').catchError((Object _) {}));
    if (mounted)
      setState(() {
        _recording = false;
        _audioBusy = false;
        _transcribing = false;
      });
  }

  Future<void> _voice() async {
    if (_audioBusy || _active.pending != null || _restoring) return;
    final target = _active;
    setState(() {
      _audioBusy = true;
      target.error = null;
    });
    try {
      if (!_recording) {
        _focus.unfocus();
        if (await _mic.invokeMethod<bool>('request') != true)
          throw const ApiError('Allow microphone access to dictate a message.');
        if (!mounted || _active != target) return;
        await _mic.invokeMethod<void>('start');
        if (!mounted || _active != target) {
          await _mic.invokeMethod<void>('cancel');
          return;
        }
        setState(() {
          _recording = true;
          _samples = List.filled(36, 0);
        });
        _waveTimer = Timer.periodic(
          const Duration(milliseconds: 86),
          (_) => unawaited(_sample()),
        );
        _recordLimit = Timer(
          const Duration(seconds: 45),
          () => unawaited(_voice()),
        );
      } else {
        _stopTimers();
        setState(() {
          _recording = false;
          _transcribing = true;
        });
        final bytes = await _mic.invokeMethod<Uint8List>('stop');
        if (bytes == null || bytes.isEmpty)
          throw const ApiError('Could not capture audio.');
        final result = mapOf(
          await widget.store.api.request(
            '/science-ai/transcribe',
            method: 'POST',
            timeout: const Duration(seconds: 60),
            body: {'base64': base64Encode(bytes), 'mimeType': 'audio/m4a'},
          ),
        );
        if (!mounted) return;
        final draft = [
          target.draft.trim(),
          str(result['transcript']),
        ].where((entry) => entry.isNotEmpty).join(' ');
        target.draft = draft;
        if (_active == target) {
          _input.value = TextEditingValue(
            text: draft,
            selection: TextSelection.collapsed(offset: draft.length),
          );
        }
      }
    } catch (error) {
      if (mounted && _chats.contains(target)) {
        setState(
          () => target.error = error is PlatformException
              ? error.message ?? 'Microphone unavailable.'
              : errorText(error),
        );
      }
    } finally {
      if (mounted)
        setState(() {
          _audioBusy = false;
          _transcribing = false;
        });
    }
  }

  Data _productData(Data card, {String slug = ''}) {
    final url = webUri(str(card['url']));
    final resolvedSlug = str(card['slug']).isNotEmpty
        ? str(card['slug'])
        : slug.isNotEmpty
        ? slug
        : url?.pathSegments.lastOrNull ?? '';
    final id = str(card['sourceId'] ?? card['productId'] ?? card['_id']);
    final source = str(card['sourceType']);
    return {
      ...card,
      'slug': resolvedSlug,
      'name': str(card['name'] ?? card['title']),
      'sourceId': id.isNotEmpty ? id : resolvedSlug,
      if (source.isEmpty && card['sourceCollection'] == 'project-parts')
        'sourceType': 'project-part',
    };
  }

  void _openProduct(Data card, {String slug = ''}) {
    final product = Product(_productData(card, slug: slug));
    if (product.slug.isEmpty && product.id.isEmpty) return;
    _focus.unfocus();
    showProduct(context, widget.store, product);
  }

  Future<void> _addProduct(Data card) async {
    try {
      final listing = Product(_productData(card));
      final product = await widget.store.api.detail(listing);
      if (product.data['hasVariants'] == true) {
        if (mounted) _openProduct(product.data);
        return;
      }
      if (widget.store.inCart(product)) {
        if (mounted) showCart(context, widget.store);
        return;
      }
      await widget.store.add(product, qty: 1, keepQuantity: true);
      if (mounted) notify(context, 'Added to your cart.');
    } catch (error) {
      if (mounted) notify(context, errorText(error));
    }
  }

  Future<void> _openLink(String value, {Data? card}) async {
    final uri = webUri(value.startsWith('www.') ? 'https://$value' : value);
    if (uri == null || uri.userInfo.isNotEmpty) return;
    final host = uri.host.replaceFirst(RegExp(r'^www\.'), '');
    final storeHost = siteUri.host.replaceFirst(RegExp(r'^www\.'), '');
    final owned = host == storeHost || host == 'prakashshop.in';
    final segments = uri.pathSegments;
    if (owned &&
        segments.length == 2 &&
        const {'product', 'product-detail'}.contains(segments.first)) {
      _openProduct(card ?? {}, slug: segments.last);
      return;
    }
    if (owned && uri.path == '/cart') {
      showCart(context, widget.store);
      return;
    }
    if (owned && uri.path == '/contact') {
      openSupport(context, widget.store);
      return;
    }
    if (owned && uri.path == '/booking') {
      final slug = uri.queryParameters['service'] ?? '';
      openBooking(context, widget.store, {
        'title': str(card?['title']).isNotEmpty
            ? str(card?['title'])
            : 'Repair booking',
        if (slug.isNotEmpty) 'slug': slug,
      });
      return;
    }
    if (owned && uri.path == '/learn-more') {
      final slug = uri.queryParameters['service'] ?? '';
      if (slug.isNotEmpty) {
        try {
          final data = await widget.store.api.site();
          final service = mapsOf(data['products'])
              .where(
                (item) => item['slug'] == slug && item['isActive'] != false,
              )
              .firstOrNull;
          if (!mounted) return;
          if (service != null) {
            Navigator.of(context)
                .push(nativeRoute<void>(ServiceDetail(service, widget.store)));
            return;
          }
        } catch (_) {
          if (!mounted) return;
        }
      }
    }
    if (owned && const {'/services', '/learn-more'}.contains(uri.path)) {
      Navigator.of(context).push(
        nativeRoute<void>(
          Scaffold(
            appBar: AppBar(title: const Text('Services')),
            body: ServicesPage(widget.store),
          ),
        ),
      );
      return;
    }
    if (owned && uri.path == '/products') {
      Navigator.of(context).push(
        nativeRoute<void>(
          Scaffold(
            appBar: AppBar(title: const Text('Products')),
            body: CatalogFeed(
              store: widget.store,
              home: false,
              category: null,
              onBrowse: (_) {},
            ),
          ),
        ),
      );
      return;
    }
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          mounted) {
        notify(context, 'Could not open this link.');
      }
    } catch (_) {
      if (mounted) notify(context, 'Could not open this link.');
    }
  }

  List<(String, Uint8List)> _photosFrom(Data row) =>
      _messagePhotos[row] ??= mapsOf(row['images'])
          .expand((image) {
            final encoded = str(image['base64']);
            if (encoded.isEmpty) return <(String, Uint8List)>[];
            try {
              return [(str(image['name']), base64Decode(encoded))];
            } on FormatException {
              return <(String, Uint8List)>[];
            }
          })
          .toList(growable: false);

  void _gallery(List<(String, Uint8List)> images, int index) =>
      Navigator.of(context)
          .push(nativeRoute<void>(_PulseGallery(images: images, index: index)));

  @override
  void dispose() {
    _stopTimers();
    _scrollIdle?.cancel();
    _hideLatest?.cancel();
    _finishReveal();
    if (_recording)
      unawaited(_mic.invokeMethod<void>('cancel').catchError((Object _) {}));
    _input.removeListener(_draftChanged);
    _focus.removeListener(_focusChanged);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _colors;
    return Scaffold(
      key: _scaffold,
      backgroundColor: colors.page,
      endDrawerEnableOpenDragGesture: false,
      drawerScrimColor: Colors.black.withValues(alpha: _dark ? .6 : .34),
      endDrawer: _drawer(colors),
      body: PulseBackdrop(
        colors: colors,
        child: SafeArea(
          child: Column(
            children: [
              _header(colors),
              Expanded(
                child: _restoring
                    ? const Align(
                        alignment: Alignment.topCenter,
                        child: ContentSkeleton(rows: 4),
                      )
                    : NotificationListener<ScrollNotification>(
                        onNotification: _scrollNotification,
                        child: _messages(colors),
                      ),
              ),
              _composer(colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(PulsePalette colors) => Container(
    padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
    decoration: BoxDecoration(
      color: colors.top.withValues(alpha: .88),
      border: Border(bottom: BorderSide(color: colors.line)),
    ),
    child: Row(
      children: [
        PulseIcon(
          label: 'Back from Pulse AI',
          colors: colors,
          onTap: () => Navigator.of(context).maybePop(),
          child: const Icon(Icons.arrow_back_rounded, size: 22),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            _active.messages.isEmpty ? 'Pulse AI' : _active.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.text,
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 8),
        AnimatedBuilder(
          animation: widget.store,
          builder: (context, _) => PulseIcon(
            label: 'Open cart',
            colors: colors,
            onTap: () => showCart(context, widget.store),
            child: Badge(
              isLabelVisible: widget.store.cartCount > 0,
              label: Text('${widget.store.cartCount}'),
              child: Image.asset(
                'assets/pulse-cart.webp',
                width: 24,
                height: 24,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        PulseIcon(
          label: _dark ? 'Light theme' : 'Dark theme',
          colors: colors,
          onTap: () {
            setState(() => _dark = !_dark);
            unawaited(_persist());
          },
          child: Icon(
            _dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          ),
        ),
        const SizedBox(width: 6),
        PulseIcon(
          label: 'Show chats',
          colors: colors,
          onTap: () {
            _focus.unfocus();
            _scaffold.currentState?.openEndDrawer();
          },
          child: const Icon(Icons.vertical_split_outlined),
        ),
      ],
    ),
  );

  Widget _drawer(PulsePalette colors) => Drawer(
    width: math.min(320, MediaQuery.sizeOf(context).width * .86),
    backgroundColor: colors.surface,
    shape: const RoundedRectangleBorder(),
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                PulseAvatar(colors: colors, play: true),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Pulse AI',
                    style: TextStyle(
                      fontSize: 17,
                      color: colors.text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                PulseIcon(
                  label: 'Hide chats',
                  onTap: () => _scaffold.currentState?.closeEndDrawer(),
                  colors: colors,
                  child: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _drawerButton(colors, Icons.arrow_back_rounded, 'Back', () {
              _scaffold.currentState?.closeEndDrawer();
              Navigator.of(context).maybePop();
            }),
            const SizedBox(height: 8),
            _drawerButton(colors, Icons.add, 'New Chat', _newChat),
            const SizedBox(height: 8),
            _drawerButton(
              colors,
              Icons.delete_outline,
              'Delete Current Chat',
              _deleteChat,
            ),
            const SizedBox(height: 14),
            Text(
              'Chats are saved on this device.',
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                itemCount: _chats.length,
                padding: EdgeInsets.zero,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final chat = _chats[index];
                  final selected = chat == _active;
                  return Material(
                    color: selected
                        ? colors.accent.withValues(alpha: .13)
                        : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: selected
                            ? colors.accent.withValues(alpha: .45)
                            : colors.line,
                      ),
                    ),
                    child: ListTile(
                      selected: selected,
                      onTap: () => _switch(chat),
                      dense: true,
                      title: Text(
                        chat.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.text,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        selected
                            ? 'Current chat'
                            : '${chat.queries} ${chat.queries == 1 ? 'query' : 'queries'}',
                        style: TextStyle(color: colors.muted, fontSize: 11),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.soft.withValues(alpha: .6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Product help',
                    style: TextStyle(
                      color: colors.accent,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Compare products, find available shop items, or get practical repair guidance.',
                    style: TextStyle(
                      color: colors.text,
                      height: 1.44,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _drawerButton(
    PulsePalette colors,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) => OutlinedButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 17),
    label: Text(label),
    style: OutlinedButton.styleFrom(
      alignment: Alignment.centerLeft,
      foregroundColor: colors.text,
      side: BorderSide(color: colors.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );

  Widget _messages(PulsePalette colors) {
    final rows = _active.messages;
    if (rows.isEmpty && _active.pending == null) {
      return ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
        children: [PulseWelcome(colors: colors)],
      );
    }
    return ListView.builder(
      key: ValueKey(_active.id),
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 20),
      itemCount: rows.length + (_active.pending == null ? 0 : 1),
      itemBuilder: (context, index) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: index == rows.length
                  ? PulseThinking(colors: colors, label: _active.pending!)
                  : rows[index]['role'] == 'user'
                  ? _sent(colors, rows[index])
                  : _reply(colors, rows[index], index == rows.length - 1),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sent(PulsePalette colors, Data row) {
    final photos = _photosFrom(row);
    return LayoutBuilder(
      builder: (_, constraints) => Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.min(620, constraints.maxWidth * .88),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (photos.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    for (var i = 0; i < photos.length; i++)
                      PulsePhoto(
                        bytes: photos[i].$2,
                        name: photos[i].$1,
                        width: photos.length == 1
                            ? math.min(210, constraints.maxWidth * .59)
                            : 100,
                        height: photos.length == 1 ? 155 : 101,
                        radius: 16,
                        onOpen: () => _gallery(photos, i),
                      ),
                  ],
                ),
              if (str(row['text']).isNotEmpty)
                Container(
                  margin: EdgeInsets.only(top: photos.isEmpty ? 0 : 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.bubble,
                    border: Border.all(color: colors.line),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: SelectableText(
                    str(row['text']),
                    style: TextStyle(
                      color: colors.text,
                      height: 1.52,
                      fontSize: 15.7,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _reply(PulsePalette colors, Data row, bool latest) {
    final revealing = identical(_revealing, row);
    final suggestions = mapsOf(row['suggestions'])
        .where((product) => product['available'] != false)
        .toList();
    final links = mapsOf(row['links'])
        .where((entry) => str(entry['url']).isNotEmpty)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PulseAvatar(colors: colors, play: latest),
        const SizedBox(height: 12),
        PulseFormattedMessage(
          text: str(row['text']),
          dark: colors.dark,
          onOpen: (url) => unawaited(_openLink(url)),
          products: [
            ...mapsOf(row['inlineProducts']),
            ...suggestions,
            ...links.where((item) => item['kind'] == 'product'),
          ],
          visibleCharacters: revealing ? _visible : null,
        ),
        if (!revealing && str(row['warning']).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              str(row['warning']),
              style: TextStyle(color: colors.muted, fontSize: 12),
            ),
          ),
        if (!revealing && suggestions.isNotEmpty) ...[
          const SizedBox(height: 12),
          PulseProductShelf(
            products: suggestions,
            colors: colors,
            onOpen: (item) => _openProduct(item),
            onAdd: (item) => unawaited(_addProduct(item)),
          ),
        ],
        if (!revealing && links.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 8,
            children: [for (final link in links) _linkChip(colors, link)],
          ),
        ],
      ],
    );
  }

  Widget _linkChip(PulsePalette colors, Data link) => Material(
    color: colors.surface.withValues(alpha: .9),
    shape: StadiumBorder(side: BorderSide(color: colors.line)),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: () => unawaited(_openLink(str(link['url']), card: link)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 5, 11, 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipOval(
              child: SizedBox.square(
                dimension: 25,
                child: str(link['imageUrl']).isEmpty
                    ? ColoredBox(
                        color: colors.soft,
                        child: Icon(
                          link['kind'] == 'service'
                              ? Icons.handyman_outlined
                              : Icons.link_rounded,
                          size: 15,
                          color: colors.accent,
                        ),
                      )
                    : NetworkPicture(str(link['imageUrl']), small: true),
              ),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                str(link['title'] ?? link['name']),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: colors.text,
                  fontSize: 12.4,
                ),
              ),
            ),
            const SizedBox(width: 7),
            Icon(Icons.north_east_rounded, size: 13, color: colors.muted),
          ],
        ),
      ),
    ),
  );

  Widget _composer(PulsePalette colors) {
    final active = _active;
    final canSend = _input.text.trim().isNotEmpty || active.photos.isNotEmpty;
    final changed = canSend || _focus.hasFocus || _recording || _transcribing;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final field = TextField(
      key: _composerField,
      controller: _input,
      focusNode: _focus,
      minLines: 1,
      maxLines: changed ? 5 : 1,
      enabled: active.pending == null && !_restoring,
      style: TextStyle(color: colors.text, height: 1.4, fontSize: 16),
      cursorColor: colors.accent,
      decoration: InputDecoration(
        hintText: 'Message Pulse AI',
        hintStyle: TextStyle(color: colors.muted, fontSize: 15.5),
        filled: false,
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 11, horizontal: 3),
      ),
      textCapitalization: TextCapitalization.sentences,
    );
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 768),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (active.error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                    child: Text(
                      active.error!,
                      style: TextStyle(
                        fontSize: 12.2,
                        color: colors.dark
                            ? const Color(0xfffca5a5)
                            : const Color(0xffb42318),
                      ),
                    ),
                  ),
                AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(changed ? 25 : 32),
                    border: Border.all(color: colors.line),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: colors.dark ? .20 : .085,
                        ),
                        blurRadius: 22,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 6,
                  ),
                  child: AnimatedSize(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.bottomCenter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (active.photos.isNotEmpty)
                          SizedBox(
                            height: 88,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(5, 4, 5, 6),
                              scrollDirection: Axis.horizontal,
                              itemCount: active.photos.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 7),
                              itemBuilder: (_, i) => PulsePhoto(
                                bytes: active.photos[i].$2,
                                name: active.photos[i].$1,
                                width: 75,
                                height: 78,
                                onOpen: () => _gallery([...active.photos], i),
                                onRemove: () =>
                                    setState(() => active.photos.removeAt(i)),
                              ),
                            ),
                          ),
                        // The same editable field and focus node survive both layouts.
                        if (changed)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            child: field,
                          ),
                        Row(
                          children: [
                            IconButton(
                              tooltip: _recording
                                  ? 'Cancel recording'
                                  : 'Add images',
                              onPressed: _recording
                                  ? _cancelVoice
                                  : (active.pending == null ? _attach : null),
                              icon: Icon(
                                _recording
                                    ? Icons.close
                                    : Icons.attach_file_rounded,
                                color: colors.text,
                                size: 23,
                              ),
                            ),
                            if (!changed)
                              Expanded(child: field)
                            else if (_recording)
                              Expanded(
                                child: PulseWave(
                                  samples: _samples,
                                  color: colors.muted,
                                ),
                              )
                            else if (_transcribing)
                              Expanded(
                                child: Center(
                                  child: Text(
                                    'Transcribing…',
                                    style: TextStyle(
                                      color: colors.muted,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              )
                            else
                              const Spacer(),
                            if (_transcribing)
                              const Padding(
                                padding: EdgeInsets.all(9),
                                child: ButtonProgress(),
                              )
                            else
                              IconButton(
                                tooltip: _recording
                                    ? 'Stop and transcribe'
                                    : 'Dictate message',
                                onPressed: _audioBusy || active.pending != null
                                    ? null
                                    : _voice,
                                icon: Icon(
                                  _recording
                                      ? Icons.stop_rounded
                                      : Icons.mic_none,
                                  color: colors.text,
                                  size: 23,
                                ),
                              ),
                            if ((canSend && !_recording) ||
                                active.pending != null)
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 2,
                                  right: 2,
                                ),
                                child: IconButton.filled(
                                  tooltip: 'Send message',
                                  style: IconButton.styleFrom(
                                    minimumSize: const Size(41, 41),
                                    padding: EdgeInsets.zero,
                                    backgroundColor: colors.dark
                                        ? Colors.white
                                        : const Color(0xff0f172a),
                                    foregroundColor: colors.dark
                                        ? const Color(0xff0f172a)
                                        : Colors.white,
                                  ),
                                  onPressed:
                                      canSend &&
                                          active.pending == null &&
                                          !_audioBusy
                                      ? _send
                                      : null,
                                  icon: const Icon(
                                    Icons.arrow_upward_rounded,
                                    size: 22,
                                  ),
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
        ),
        Positioned(
          top: -52,
          child: IgnorePointer(
            ignoring: !_showLatest,
            child: AnimatedOpacity(
              duration: duration,
              opacity: _showLatest ? 1 : 0,
              child: Material(
                color: colors.surface.withValues(alpha: .93),
                shape: CircleBorder(side: BorderSide(color: colors.line)),
                elevation: 4,
                child: IconButton(
                  tooltip: 'Scroll to latest message',
                  onPressed: () {
                    setState(() => _showLatest = false);
                    _latest(animated: true);
                  },
                  icon: Icon(Icons.arrow_downward_rounded, color: colors.text),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PulseGallery extends StatefulWidget {
  const _PulseGallery({required this.images, required this.index});
  final List<(String, Uint8List)> images;
  final int index;
  @override
  State<_PulseGallery> createState() => _PulseGalleryState();
}

class _PulseGalleryState extends State<_PulseGallery> {
  late final PageController _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;
  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff101828),
    body: SafeArea(
      child: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            itemCount: widget.images.length,
            onPageChanged: (index) => setState(() => _index = index),
            itemBuilder: (_, index) => Center(
              child: InteractiveViewer(
                child: Image.memory(
                  widget.images[index].$2,
                  width: double.infinity,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 12,
            child: IconButton.filledTonal(
              tooltip: 'Close preview',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ),
          if (widget.images.length > 1)
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  '${_index + 1} / ${widget.images.length}',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
