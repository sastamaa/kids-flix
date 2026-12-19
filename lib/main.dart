import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';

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

class Episode {
  final String id;
  final String title;
  final String videoUrl;

  const Episode({
    required this.id,
    required this.title,
    required this.videoUrl,
  });
}

class Show {
  final String id;
  final String title;
  final String description;
  final String posterUrl;
  final List<Episode> episodes;

  const Show({
    required this.id,
    required this.title,
    required this.description,
    required this.posterUrl,
    required this.episodes,
  });
}

// Тестовий каталог (потім легко замінити на завантаження з catalog.json через http)
const List<Show> demoCatalog = [
  Show(
    id: 'show_1',
    title: 'Пригоди Зайчика',
    description: 'Добрі короткі історії перед сном.',
    posterUrl: 'https://picsum.photos/seed/bunny/400/600',
    episodes: [
      Episode(
        id: 'ep_1_1',
        title: 'Серія 1. Весела галявина',
        videoUrl:
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
      ),
      Episode(
        id: 'ep_1_2',
        title: 'Серія 2. Чарівний ліс',
        videoUrl:
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
      ),
    ],
  ),
  Show(
    id: 'show_2',
    title: 'Казковий світ',
    description: 'Мультфільм про дружбу та подорожі.',
    posterUrl: 'https://picsum.photos/seed/fairy/400/600',
    episodes: [
      Episode(
        id: 'ep_2_1',
        title: 'Серія 1. Початок подорожі',
        videoUrl:
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4',
      ),
    ],
  ),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Set<String> _hiddenShowIds = {};
  String _parentPin = '1234';

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _hiddenShowIds = (prefs.getStringList('hidden_shows') ?? []).toSet();
      _parentPin = prefs.getString('parent_pin') ?? '1234';
    });
  }

  Future<void> _saveHiddenShows(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('hidden_shows', ids.toList());
    setState(() {
      _hiddenShowIds = ids;
    });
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
          decoration: const InputDecoration(
            hintText: 'Введіть PIN-код (1234)',
          ),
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
                      catalog: demoCatalog,
                      hiddenShowIds: _hiddenShowIds,
                      onChanged: _saveHiddenShows,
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

  @override
  Widget build(BuildContext context) {
    final visibleShows =
        demoCatalog.where((s) => !_hiddenShowIds.contains(s.id)).toList();
    final featured = visibleShows.isNotEmpty ? visibleShows.first : null;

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
                if (featured != null) _buildHeroBanner(featured),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 20, 16, 12),
                  child: Text(
                    'Дозволені мультики',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
                SizedBox(
                  height: 220,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: visibleShows.length,
                    itemBuilder: (context, index) {
                      final show = visibleShows[index];
                      return _buildPosterCard(show);
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildHeroBanner(Show show) {
    return GestureDetector(
      onTap: () => _openShow(show),
      child: Container(
        height: 280,
        margin: const EdgeInsets.symmetric(horizontal: 16),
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
    return GestureDetector(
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

  void _openShow(Show show) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ShowDetailScreen(show: show)),
    );
  }
}

class ShowDetailScreen extends StatelessWidget {
  final Show show;

  const ShowDetailScreen({super.key, required this.show});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(show.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.network(
              show.posterUrl,
              height: 220,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 16),
          Text(show.description, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 24),
          const Text(
            'Серії',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...show.episodes.map(
            (ep) => Card(
              color: const Color(0xFF1F1F1F),
              child: ListTile(
                leading: const Icon(Icons.play_circle_fill,
                    color: Color(0xFFE50914), size: 36),
                title: Text(ep.title),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => VideoPlayerScreen(episode: ep),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class VideoPlayerScreen extends StatefulWidget {
  final Episode episode;

  const VideoPlayerScreen({super.key, required this.episode});

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late VideoPlayerController _videoController;
  ChewieController? _chewieController;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    _videoController =
        VideoPlayerController.networkUrl(Uri.parse(widget.episode.videoUrl));
    await _videoController.initialize();
    _chewieController = ChewieController(
      videoPlayerController: _videoController,
      autoPlay: true,
      looping: false,
      allowFullScreen: true,
    );
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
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
  final ValueChanged<Set<String>> onChanged;

  const ParentPanelScreen({
    super.key,
    required this.catalog,
    required this.hiddenShowIds,
    required this.onChanged,
  });

  @override
  State<ParentPanelScreen> createState() => _ParentPanelScreenState();
}

class _ParentPanelScreenState extends State<ParentPanelScreen> {
  late Set<String> _hidden;

  @override
  void initState() {
    super.initState();
    _hidden = Set.from(widget.hiddenShowIds);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Батьківська панель')),
      body: ListView(
        children: widget.catalog.map((show) {
          final isVisible = !_hidden.contains(show.id);
          return SwitchListTile(
            title: Text(show.title),
            subtitle: Text('${show.episodes.length} серій'),
            value: isVisible,
            onChanged: (val) {
              setState(() {
                if (val) {
                  _hidden.remove(show.id);
                } else {
                  _hidden.add(show.id);
                }
              });
              widget.onChanged(_hidden);
            },
          );
        }).toList(),
      ),
    );
  }
}

