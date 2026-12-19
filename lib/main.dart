import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:webview_flutter/webview_flutter.dart';

const String defaultCatalogUrl =
    'https://raw.githubusercontent.com/sastamaa/kids-flix/refs/heads/main/catalog.json';

void main() {
  runApp(const KidsFlixApp());
}

class KidsFlixApp extends StatelessWidget {
  const KidsFlixApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KidsFlix',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF141414),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFE50914),
          surface: Color(0xFF1F1F1F),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

enum ContentType { movie, series }

class Episode {
  final String id;
  final String title;
  final int season;
  final String? videoUrl;
  final String? embedUrl;

  const Episode({
    required this.id,
    required this.title,
    this.season = 1,
    this.videoUrl,
    this.embedUrl,
  });

  bool get isEmbed => (embedUrl ?? '').trim().isNotEmpty;
  bool get hasDirectVideo => (videoUrl ?? '').trim().isNotEmpty;

  factory Episode.fromJson(Map<String, dynamic> json) => Episode(
        id: json['id'] as String,
        title: json['title'] as String,
        season: (json['season'] as int?) ?? 1,
        videoUrl: (json['videoUrl'] as String?)?.trim(),
        embedUrl: (json['embedUrl'] as String?)?.trim(),
      );
}

class Show {
  final String id;
  final ContentType type;
  final String title;
  final String description;
  final String posterUrl;
  final List<Episode> episodes;

  const Show({
    required this.id,
    this.type = ContentType.series,
    required this.title,
    required this.description,
    required this.posterUrl,
    required this.episodes,
  });

  factory Show.fromJson(Map<String, dynamic> json) {
    final rawType = (json['type'] ?? 'series').toString().toLowerCase();
    final parsedType =
        rawType == 'movie' ? ContentType.movie : ContentType.series;
    return Show(
      id: json['id'] as String,
      type: parsedType,
      title: json['title'] as String,
      description: (json['description'] ?? '') as String,
      posterUrl: (json['posterUrl'] ?? '') as String,
      episodes: ((json['episodes'] as List?) ?? [])
          .map((e) => Episode.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

const List<Show> fallbackCatalog = [
  Show(
    id: 'series_demo',
    type: ContentType.series,
    title: 'Пригоди Зайчика',
    description: 'Резервний каталог, поки не завантажився catalog.json.',
    posterUrl: 'https://picsum.photos/seed/bunny/400/600',
    episodes: [
      Episode(
        id: 'ep_demo_1',
        season: 1,
        title: 'Серія 1. Весела галявина',
        videoUrl:
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
      ),
    ],
  ),
];

class ProgressStore {
  static Future<int> getPositionSec(String episodeId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('pos_$episodeId') ?? 0;
  }

  static Future<void> setPositionSec(String episodeId, int seconds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('pos_$episodeId', seconds < 0 ? 0 : seconds);
  }

  static Future<bool> isWatched(String episodeId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('watched_$episodeId') ?? false;
  }

  static Future<void> setWatched(String episodeId, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('watched_$episodeId', value);
  }

  static Future<void> setLastWatched(String showId, String episodeId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_show_id', showId);
    await prefs.setString('last_episode_id', episodeId);
  }

  static Future<(String?, String?)> getLastWatched() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      prefs.getString('last_show_id'),
      prefs.getString('last_episode_id'),
    );
  }
}

class FocusableCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const FocusableCard({
    super.key,
    required this.child,
    required this.onTap,
  });

  @override
  State<FocusableCard> createState() => _FocusableCardState();
}

class _FocusableCardState extends State<FocusableCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _focused ? Colors.white : Colors.transparent,
            width: 3,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onTap,
          child: widget.child,
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Show> _catalog = fallbackCatalog;
  Set<String> _hiddenShowIds = {};
  String _parentPin = '1234';
  String _catalogUrl = defaultCatalogUrl;
  bool _loading = false;
  String? _statusMessage;
  (String?, String?) _lastWatched = (null, null);

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    _hiddenShowIds = (prefs.getStringList('hidden_shows') ?? []).toSet();
    _parentPin = prefs.getString('parent_pin') ?? '1234';

    final savedUrl = prefs.getString('catalog_url')?.trim();
    _catalogUrl = (savedUrl != null && savedUrl.isNotEmpty)
        ? savedUrl
        : defaultCatalogUrl;

    final cachedJson = prefs.getString('cached_catalog_json');
    if (cachedJson != null && cachedJson.isNotEmpty) {
      _applyCatalogJson(cachedJson);
    }

    _lastWatched = await ProgressStore.getLastWatched();
    if (mounted) setState(() {});

    if (_catalogUrl.trim().isNotEmpty) {
      await _fetchCatalog(showErrors: false);
    }
  }

  bool _applyCatalogJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final list = (decoded['shows'] as List?) ?? [];
      final parsed = list
          .map((item) => Show.fromJson(Map<String, dynamic>.from(item)))
          .toList();
      if (parsed.isEmpty) return false;
      _catalog = parsed;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _fetchCatalog({bool showErrors = true}) async {
    final url = _catalogUrl.trim().isEmpty ? defaultCatalogUrl : _catalogUrl.trim();

    setState(() {
      _loading = true;
      _statusMessage = null;
    });

    try {
      final res =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final ok = _applyCatalogJson(res.body);
        if (ok) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('cached_catalog_json', res.body);
          _statusMessage = 'Каталог оновлено';
        } else if (showErrors) {
          _statusMessage = 'Помилка у форматі catalog.json';
        }
      } else if (showErrors) {
        _statusMessage = 'Помилка завантаження (${res.statusCode})';
      }
    } catch (_) {
      if (showErrors) {
        _statusMessage = 'Не вдалося оновити каталог, показано кеш';
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveHiddenShows(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('hidden_shows', ids.toList());
    setState(() => _hiddenShowIds = ids);
  }

  Future<void> _saveCatalogUrl(String url) async {
    final trimmed = url.trim();
    final effectiveUrl = trimmed.isEmpty ? defaultCatalogUrl : trimmed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('catalog_url', effectiveUrl);
    setState(() => _catalogUrl = effectiveUrl);
    await _fetchCatalog(showErrors: true);
  }

  void _openParentGate() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Вхід для батьків'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          obscureText: true,
          decoration: const InputDecoration(hintText: 'Введіть PIN-код'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Скасувати'),
          ),
          ElevatedButton(
            onPressed: () {
              if (controller.text == _parentPin) {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ParentPanelScreen(
                      catalog: _catalog,
                      hiddenShowIds: _hiddenShowIds,
                      catalogUrl: _catalogUrl,
                      onChangedHidden: _saveHiddenShows,
                      onSaveCatalogUrl: _saveCatalogUrl,
                    ),
                  ),
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Неправильний PIN')),
                );
              }
            },
            child: const Text('Увійти'),
          ),
        ],
      ),
    );
  }

  (Show, Episode)? _findContinueWatching(List<Show> visibleShows) {
    final (lastShowId, lastEpId) = _lastWatched;
    if (lastShowId == null || lastEpId == null) return null;
    for (final show in visibleShows) {
      if (show.id == lastShowId) {
        for (final ep in show.episodes) {
          if (ep.id == lastEpId) return (show, ep);
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final visibleShows =
        _catalog.where((s) => !_hiddenShowIds.contains(s.id)).toList();
    final movies =
        visibleShows.where((s) => s.type == ContentType.movie).toList();
    final series =
        visibleShows.where((s) => s.type == ContentType.series).toList();
    final featured = visibleShows.isNotEmpty ? visibleShows.first : null;
    final continueItem = _findContinueWatching(visibleShows);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'KIDSFLIX',
          style: TextStyle(
            color: Color(0xFFE50914),
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
          ),
        ),
        actions: [
          IconButton(
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            tooltip: 'Оновити каталог',
            onPressed: () => _fetchCatalog(showErrors: true),
          ),
          IconButton(
            icon: const Icon(Icons.lock_outline),
            tooltip: 'Батьківський контроль',
            onPressed: _openParentGate,
          ),
        ],
      ),
      body: visibleShows.isEmpty
          ? const Center(
              child: Text('Усі мультики тимчасово приховані батьками.'),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (_statusMessage != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      _statusMessage!,
                      style:
                          const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ),
                if (featured != null) _buildHeroBanner(featured),
                if (continueItem != null) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
                    child: Text(
                      'Продовжити перегляд',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  FocusableCard(
                    onTap: () =>
                        _openEpisode(continueItem.$1, continueItem.$2),
                    child: Card(
                      color: const Color(0xFF1F1F1F),
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      child: ListTile(
                        leading: const Icon(Icons.play_circle_fill,
                            color: Color(0xFFE50914), size: 36),
                        title: Text(continueItem.$2.title),
                        subtitle: Text(continueItem.$1.title),
                      ),
                    ),
                  ),
                ],
                if (movies.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 20, 16, 12),
                    child: Text(
                      'Фільми',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ),
                  _buildShelf(movies),
                ],
                if (series.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 20, 16, 12),
                    child: Text(
                      'Серіали',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ),
                  _buildShelf(series),
                ],
              ],
            ),
    );
  }

  Widget _buildShelf(List<Show> shows) {
    return SizedBox(
      height: 220,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: shows.length,
        itemBuilder: (context, index) => _buildPosterCard(shows[index]),
      ),
    );
  }

  Widget _buildHeroBanner(Show show) {
    return FocusableCard(
      onTap: () => _openShow(show),
      child: Container(
        height: 260,
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          image: DecorationImage(
            image: NetworkImage(show.posterUrl),
            fit: BoxFit.cover,
          ),
        ),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [Colors.black87, Colors.transparent],
            ),
          ),
          padding: const EdgeInsets.all(20),
          alignment: Alignment.bottomLeft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                show.title,
                style:
                    const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                ),
                onPressed: () => _openShow(show),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Дивитися'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPosterCard(Show show) {
    return FocusableCard(
      onTap: () => _openShow(show),
      child: Container(
        width: 140,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  show.posterUrl,
                  width: 140,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              show.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openShow(Show show) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ShowDetailScreen(show: show)),
    );
    _lastWatched = await ProgressStore.getLastWatched();
    if (mounted) setState(() {});
  }

  Future<void> _openEpisode(Show show, Episode ep) async {
    await ProgressStore.setLastWatched(show.id, ep.id);
    if (!mounted) return;

    if (ep.isEmbed) {
      await ProgressStore.setWatched(ep.id, true);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EmbedPlayerScreen(
            title: ep.title,
            embedUrl: ep.embedUrl!,
          ),
        ),
      );
    } else if (ep.hasDirectVideo) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => VideoPlayerScreen(
            showId: show.id,
            episode: ep,
          ),
        ),
      );
    }

    _lastWatched = await ProgressStore.getLastWatched();
    if (mounted) setState(() {});
  }
}

class ShowDetailScreen extends StatefulWidget {
  final Show show;

  const ShowDetailScreen({super.key, required this.show});

  @override
  State<ShowDetailScreen> createState() => _ShowDetailScreenState();
}

class _ShowDetailScreenState extends State<ShowDetailScreen> {
  final Map<String, int> _positions = {};
  final Map<String, bool> _watched = {};

  @override
  void initState() {
    super.initState();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    for (final ep in widget.show.episodes) {
      _positions[ep.id] = await ProgressStore.getPositionSec(ep.id);
      _watched[ep.id] = await ProgressStore.isWatched(ep.id);
    }
    if (mounted) setState(() {});
  }

  String _formatSec(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

 Future<void> _playEpisode(Episode ep) async {
    await ProgressStore.setLastWatched(widget.show.id, ep.id);
    if (!mounted) return;
    if (ep.isEmbed) {
      await ProgressStore.setWatched(ep.id, true);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EmbedPlayerScreen(
            title: ep.title,
            embedUrl: ep.embedUrl!,
          ),
        ),
      );
    } else if (ep.hasDirectVideo) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => VideoPlayerScreen(
            showId: widget.show.id,
            episode: ep,
          ),
        ),
      );
    }
    await _loadProgress();
  }

  @override
  Widget build(BuildContext context) {
    final isMovie = widget.show.type == ContentType.movie;
    final groupedBySeason = <int, List<Episode>>{};
    for (final ep in widget.show.episodes) {
      groupedBySeason.putIfAbsent(ep.season, () => []).add(ep);
    }
    final seasons = groupedBySeason.keys.toList()..sort();

    return Scaffold(
      appBar: AppBar(title: Text(widget.show.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.network(
              widget.show.posterUrl,
              height: 220,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 16),
          Text(widget.show.description, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 16),
          if (isMovie && widget.show.episodes.isNotEmpty)
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE50914),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () => _playEpisode(widget.show.episodes.first),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Дивитися фільм'),
            )
          else
            ...seasons.map((seasonNum) {
              final eps = groupedBySeason[seasonNum]!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 16),
                  Text(
                    'Сезон $seasonNum',
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ...eps.map((ep) {
                    final savedSec = _positions[ep.id] ?? 0;
                    final watched = _watched[ep.id] ?? false;

                    String? subtitleText;
                    if (ep.isEmbed) {
                      subtitleText =
                          watched ? 'Відкривалося в плеєрі' : 'Вебплеєр';
                    } else if (savedSec > 5) {
                      subtitleText = 'Зупинилися на ${_formatSec(savedSec)}';
                    }

                    return Card(
                      color: const Color(0xFF1F1F1F),
                      child: ListTile(
                        leading: const Icon(Icons.play_circle_fill,
                            color: Color(0xFFE50914), size: 36),
                        title: Text(ep.title),
                        subtitle:
                            subtitleText != null ? Text(subtitleText) : null,
                        onTap: () => _playEpisode(ep),
                      ),
                    );
                  }),
                ],
              );
            }),
        ],
      ),
    );
  }
}

class EmbedPlayerScreen extends StatefulWidget {
  final String title;
  final String embedUrl;

  const EmbedPlayerScreen({
    super.key,
    required this.title,
    required this.embedUrl,
  });

  @override
  State<EmbedPlayerScreen> createState() => _EmbedPlayerScreenState();
}

class _EmbedPlayerScreenState extends State<EmbedPlayerScreen> {
  late final WebViewController _controller;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (_) async {
            if (mounted) setState(() => _loading = false);
            try {
              await _controller.runJavaScript('''
                (() => {
                  const selectors = [
                    '[class*="ad"]', '[id*="ad"]', '[class*="banner"]',
                    '[class*="popup"]', '[class*="modal"]', '[class*="warp"]'
                  ];
                  for (const s of selectors) {
                    document.querySelectorAll(s).forEach(el => {
                      if (el.tagName !== 'VIDEO' && !el.querySelector('video')) {
                        el.style.display = 'none';
                      }
                    });
                  }
                })();
              ''');
            } catch (_) {}
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri != null && uri.host.endsWith('coverapi.store')) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.embedUrl));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(widget.title)),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading)
            const Center(
              child: CircularProgressIndicator(color: Color(0xFFE50914)),
            ),
        ],
      ),
    );
  }
}

class VideoPlayerScreen extends StatefulWidget {
  final String showId;
  final Episode episode;

  const VideoPlayerScreen({
    super.key,
    required this.showId,
    required this.episode,
  });

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late VideoPlayerController _videoController;
  ChewieController? _chewieController;
  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    final savedSec = await ProgressStore.getPositionSec(widget.episode.id);
    _videoController = VideoPlayerController.networkUrl(
      Uri.parse(widget.episode.videoUrl!),
    );
    await _videoController.initialize();

    final durationSec = _videoController.value.duration.inSeconds;
    if (savedSec > 5 && (durationSec == 0 || savedSec < durationSec - 5)) {
      await _videoController.seekTo(Duration(seconds: savedSec));
    }

    _chewieController = ChewieController(
      videoPlayerController: _videoController,
      autoPlay: true,
      looping: false,
      allowFullScreen: true,
    );

    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _persistProgress();
    });

    if (mounted) setState(() {});
  }

  Future<void> _persistProgress() async {
    if (!_videoController.value.isInitialized) return;
    final pos = _videoController.value.position.inSeconds;
    final total = _videoController.value.duration.inSeconds;
    if (total > 0 && pos >= total - 3) {
      await ProgressStore.setPositionSec(widget.episode.id, 0);
      await ProgressStore.setWatched(widget.episode.id, true);
    } else {
      await ProgressStore.setPositionSec(widget.episode.id, pos);
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _persistProgress();
    _chewieController?.dispose();
    _videoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(widget.episode.title)),
      body: Center(
        child: _chewieController != null &&
                _videoController.value.isInitialized
            ? Chewie(controller: _chewieController!)
            : const CircularProgressIndicator(color: Color(0xFFE50914)),
      ),
    );
  }
}

class ParentPanelScreen extends StatefulWidget {
  final List<Show> catalog;
  final Set<String> hiddenShowIds;
  final String catalogUrl;
  final ValueChanged<Set<String>> onChangedHidden;
  final Future<void> Function(String) onSaveCatalogUrl;

  const ParentPanelScreen({
    super.key,
    required this.catalog,
    required this.hiddenShowIds,
    required this.catalogUrl,
    required this.onChangedHidden,
    required this.onSaveCatalogUrl,
  });

  @override
  State<ParentPanelScreen> createState() => _ParentPanelScreenState();
}

class _ParentPanelScreenState extends State<ParentPanelScreen> {
  late Set<String> _hidden;
  late TextEditingController _urlController;
  bool _savingUrl = false;

  @override
  void initState() {
    super.initState();
    _hidden = Set.from(widget.hiddenShowIds);
    _urlController = TextEditingController(text: widget.catalogUrl);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Батьківська панель')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'URL каталогу (catalog.json)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _urlController,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: defaultCatalogUrl,
            ),
          ),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: _savingUrl
                ? null
                : () async {
                    setState(() => _savingUrl = true);
                    await widget.onSaveCatalogUrl(_urlController.text);
                    if (mounted) setState(() => _savingUrl = false);
                  },
            child: Text(_savingUrl ? 'Збереження...' : 'Зберегти та оновити'),
          ),
          const Divider(height: 32),
          const Text(
            'Видимість фільмів і серіалів',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          ...widget.catalog.map((show) {
            final isVisible = !_hidden.contains(show.id);
            final typeLabel = show.type == ContentType.movie
                ? 'Фільм'
                : 'Серіал • ${show.episodes.length} серій';
            return SwitchListTile(
              title: Text(show.title),
              subtitle: Text(typeLabel),
              value: isVisible,
              onChanged: (val) {
                setState(() {
                  if (val) {
                    _hidden.remove(show.id);
                  } else {
                    _hidden.add(show.id);
                  }
                });
                widget.onChangedHidden(_hidden);
              },
            );
          }),
        ],
      ),
    );
  }
}