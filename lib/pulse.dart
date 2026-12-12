import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'catalog.dart';
import 'data.dart';
import 'ui.dart';

const _mic = MethodChannel('com.prakashelectronics.shop/microphone');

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

class _PulseScreenState extends State<PulseScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<Data> _messages = [];
  final List<(XFile, Uint8List)> _photos = [];
  Timer? _recordLimit;
  bool _restoring = true;
  bool _sending = false;
  bool _picking = false;
  bool _recording = false;
  bool _audioBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  Future<void> _restore() async {
    final history = widget.product == null && widget.service == null
        ? await widget.store.readPulseHistory()
        : <Data>[];
    if (!mounted) return;
    setState(() {
      _restoring = false;
      _messages.addAll(history);
    });
    if (widget.product != null || widget.service != null) {
      _input.text =
          'Tell me about ${str((widget.product ?? widget.service)?['name'])}.';
      await _send();
    } else {
      _latest(force: true);
    }
  }

  void _latest({bool force = false}) {
    if (!force && _scroll.hasClients && _scroll.position.extentAfter > 130)
      return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        if (MediaQuery.disableAnimationsOf(context)) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        } else {
          unawaited(
            _scroll.animateTo(
              _scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      }
    });
  }

  Future<void> _send() async {
    final message = _input.text.trim();
    if (_sending ||
        _restoring ||
        _recording ||
        (message.isEmpty && _photos.isEmpty))
      return;
    final images = [
      for (final (file, bytes) in _photos)
        <String, dynamic>{
          'name': file.name,
          'mimeType': _imageType(bytes),
          'base64': base64Encode(bytes),
        },
    ];
    final recent = _messages.length <= 12
        ? _messages
        : _messages.sublist(_messages.length - 12);
    final history = [
      for (final entry in recent)
        {'role': entry['role'], 'text': entry['text']},
    ];
    final outgoing = <String, dynamic>{
      'role': 'user',
      'text': message,
      if (images.isNotEmpty) 'images': images,
    };
    setState(() {
      _sending = true;
      _error = null;
      _messages.add(outgoing);
    });
    _input.clear();
    _latest(force: true);
    try {
      final data = mapOf(
        await widget.store.api.request(
          '/science-ai/chat',
          method: 'POST',
          timeout: const Duration(seconds: 85),
          body: {
            'message': message.isEmpty ? 'Help me with these images.' : message,
            if (widget.product != null) 'productContext': widget.product,
            if (widget.service != null) 'serviceContext': widget.service,
            'images': images,
            'conversationHistory': history,
            'cart': {'items': widget.store.cart},
          },
        ),
      );
      if (!mounted) return;
      final text = str(data['response']);
      if (text.isEmpty)
        throw const ApiError('Pulse AI is unavailable. Try again.');
      setState(() {
        _photos.clear();
        _messages.add({
          'role': 'ai',
          'text': text,
          'links': [
            ...mapsOf(data['inlineProducts']),
            ...mapsOf(data['linkCards']),
          ],
        });
      });
      unawaited(
        widget.store.savePulseHistory(_messages).catchError((Object _) {}),
      );
      _latest();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _messages.removeLast();
        _input.text = message;
        _error = errorText(error);
      });
    } finally {
      if (mounted) setState(() => _sending = false);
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
    if (_picking || _sending || _photos.length >= 3) return;
    _picking = true;
    try {
      final files = await ImagePicker().pickMultiImage(
        limit: 3,
        maxWidth: 1100,
        maxHeight: 1100,
        imageQuality: 80,
      );
      for (final file in files) {
        if (!mounted || _photos.length >= 3) break;
        final bytes = await file.readAsBytes();
        if (!mounted) break;
        if (bytes.length > 960 * 1024 || _imageType(bytes).isEmpty) {
          notify(context, 'Choose a JPEG, PNG or WebP image under 960 KB.');
          continue;
        }
        setState(() => _photos.add((file, bytes)));
      }
    } catch (error) {
      if (mounted) notify(context, errorText(error));
    } finally {
      _picking = false;
    }
  }

  Future<void> _voice() async {
    if (_audioBusy || _sending) return;
    setState(() {
      _audioBusy = true;
      _error = null;
    });
    try {
      if (!_recording) {
        if (await _mic.invokeMethod<bool>('request') != true)
          throw const ApiError('Allow microphone access to dictate a message.');
        await _mic.invokeMethod<void>('start');
        if (!mounted) {
          await _mic.invokeMethod<Uint8List>('stop');
          return;
        }
        setState(() => _recording = true);
        _recordLimit = Timer(
          const Duration(seconds: 45),
          () => unawaited(_voice()),
        );
        return;
      }
      _recordLimit?.cancel();
      final bytes = await _mic.invokeMethod<Uint8List>('stop');
      if (!mounted) return;
      setState(() => _recording = false);
      if (bytes == null || bytes.isEmpty)
        throw const ApiError('Could not capture audio.');
      final response = mapOf(
        await widget.store.api.request(
          '/science-ai/transcribe',
          method: 'POST',
          timeout: const Duration(seconds: 60),
          body: {'base64': base64Encode(bytes), 'mimeType': 'audio/m4a'},
        ),
      );
      if (!mounted) return;
      final draft = [
        _input.text.trim(),
        str(response['transcript']),
      ].where((text) => text.isNotEmpty).join(' ');
      _input.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      );
    } catch (error) {
      if (mounted)
        setState(() {
          _recording = false;
          _error = error is PlatformException
              ? (error.message ?? 'Microphone unavailable.')
              : errorText(error);
        });
    } finally {
      if (mounted) setState(() => _audioBusy = false);
    }
  }

  void _show(Uint8List bytes) => Navigator.of(context).push(
    nativeRoute<void>(
      Scaffold(
        appBar: AppBar(title: const Text('Image preview')),
        body: Center(child: InteractiveViewer(child: Image.memory(bytes))),
      ),
    ),
  );

  void _product(Data link) {
    final url = Uri.tryParse(str(link['url']));
    final path = url?.pathSegments ?? [];
    final slug = str(
      link['slug'] ??
          (path.length == 2 && path.first == 'product' ? path.last : ''),
    );
    if (slug.isEmpty) return;
    showProduct(
      context,
      widget.store,
      Product({
        ...link,
        'slug': slug,
        'name': str(link['name'] ?? link['title']),
        'sourceId': str(link['productId'] ?? slug),
      }),
    );
  }

  @override
  void dispose() {
    _recordLimit?.cancel();
    if (_recording)
      unawaited(
        _mic
            .invokeMethod<Uint8List>('stop')
            .then<void>((_) {}, onError: (_) {}),
      );
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pulse AI'),
        actions: [
          IconButton(
            tooltip: 'New chat',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: _sending || _restoring
                ? null
                : () {
                    setState(() {
                      _messages.clear();
                      _error = null;
                    });
                    unawaited(
                      widget.store
                          .savePulseHistory([])
                          .catchError((Object _) {}),
                    );
                  },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _restoring
                  ? const Center(child: CircularProgressIndicator())
                  : _messages.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(28),
                        child: Text(
                          'How can I help with products or repairs?',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(16),
                      itemCount: _messages.length + (_sending ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == _messages.length)
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: ButtonProgress(),
                            ),
                          );
                        final row = _messages[index];
                        final sent = row['role'] == 'user';
                        return Align(
                          alignment: sent
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 660),
                            child: Padding(
                              padding: EdgeInsets.only(
                                left: sent ? 30 : 0,
                                right: sent ? 0 : 16,
                                bottom: 18,
                              ),
                              child: Column(
                                crossAxisAlignment: sent
                                    ? CrossAxisAlignment.end
                                    : CrossAxisAlignment.start,
                                children: [
                                  if (mapsOf(row['images']).isNotEmpty)
                                    Wrap(
                                      spacing: 6,
                                      children: [
                                        for (final image in mapsOf(
                                          row['images'],
                                        ))
                                          imageTile(
                                            base64Decode(str(image['base64'])),
                                          ),
                                      ],
                                    ),
                                  if (str(row['text']).isNotEmpty)
                                    Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: sent ? 15 : 0,
                                        vertical: 10,
                                      ),
                                      decoration: sent
                                          ? BoxDecoration(
                                              color: scheme.primaryContainer,
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            )
                                          : null,
                                      child: SelectableText(
                                        str(row['text']).replaceAll('**', ''),
                                        style: const TextStyle(height: 1.48),
                                      ),
                                    ),
                                  if (!sent)
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        for (final link in mapsOf(
                                          row['links'],
                                        ).take(5))
                                          if (str(link['title'] ?? link['name'])
                                                  .isNotEmpty &&
                                              (str(link['slug']).isNotEmpty ||
                                                  str(link['url'])
                                                      .contains('/product/')))
                                            ActionChip(
                                              label: Text(
                                                str(
                                                  link['title'] ?? link['name'],
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              avatar: const Icon(
                                                Icons.shopping_bag_outlined,
                                                size: 17,
                                              ),
                                              onPressed: () => _product(link),
                                            ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: FormNotice(_error!),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Material(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      if (_photos.isNotEmpty)
                        SizedBox(
                          height: 75,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _photos.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (_, i) => Stack(
                              children: [
                                imageTile(_photos[i].$2),
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: IconButton.filled(
                                    tooltip: 'Remove image',
                                    iconSize: 15,
                                    icon: const Icon(Icons.close),
                                    onPressed: _sending
                                        ? null
                                        : () => setState(
                                            () => _photos.removeAt(i),
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton(
                            tooltip: 'Attach images',
                            onPressed: _sending ? null : _attach,
                            icon: const Icon(Icons.attach_file),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _input,
                              minLines: 1,
                              maxLines: 6,
                              enabled: !_sending,
                              decoration: const InputDecoration(
                                hintText: 'Message Pulse AI',
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: _recording
                                ? 'Stop and transcribe'
                                : 'Dictate message',
                            onPressed: _audioBusy || _sending ? null : _voice,
                            icon: _audioBusy
                                ? const ButtonProgress()
                                : Icon(
                                    _recording
                                        ? Icons.stop_circle_outlined
                                        : Icons.mic_none,
                                  ),
                          ),
                          IconButton.filled(
                            tooltip: 'Send message',
                            onPressed: _sending || _recording || _audioBusy
                                ? null
                                : _send,
                            icon: const Icon(Icons.arrow_upward_rounded),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget imageTile(Uint8List bytes) => InkWell(
    onTap: () => _show(bytes),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.memory(bytes, width: 74, height: 66, fit: BoxFit.cover),
    ),
  );
}
