import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:sensors_plus/sensors_plus.dart';
import 'activity_model.dart';
import 'firebase_options.dart';
import 'location_movement_checker.dart';
import 'web_sensor_reader_stub.dart'
    if (dart.library.js_interop) 'web_sensor_reader_web.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'センサー確認',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  void _openPage(BuildContext context, SensorPageMode mode) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => SensorPage(mode: mode)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('センサーアプリ')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                '計測または行動予測を選択してください',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: const Icon(Icons.sensors, size: 36),
                  title: const Text('加速度を計測する'),
                  subtitle: const Text('センサー値を表示し、CSVに記録します'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openPage(context, SensorPageMode.measurement),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: const Icon(Icons.directions_run, size: 36),
                  title: const Text('行動を予測する'),
                  subtitle: const Text('静止・歩行・走行をリアルタイム表示します（試験中）'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openPage(context, SensorPageMode.prediction),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum SensorPageMode { measurement, prediction }

class SensorPage extends StatefulWidget {
  const SensorPage({super.key, required this.mode});

  final SensorPageMode mode;

  @override
  State<SensorPage> createState() => _SensorPageState();
}

class _SensorPageState extends State<SensorPage> {
  bool get _isPredictionMode => widget.mode == SensorPageMode.prediction;

  late final Future<ActivityModel> _activityModelFuture = ActivityModel.load();
  final Stopwatch _classificationClock = Stopwatch();
  StreamSubscription<AccelerometerEvent>? _subscription;
  StreamSubscription<WebSensorData>? _webSubscription;
  WebSensorReader? _webReader;
  double? _x;
  double? _y;
  double? _z;
  double? _alpha;
  double? _beta;
  double? _gamma;
  double? _latitude;
  double? _longitude;
  double? _accuracy;
  ActivityModel? _activityModel;
  ActivityPrediction? _activityPrediction;
  final LocationMovementChecker _gpsMovementChecker = LocationMovementChecker();
  GpsMovementResult _gpsMovementResult = const GpsMovementResult(
    status: GpsMovementStatus.waiting,
  );
  final List<_ActivityHistoryPoint> _activityHistory = [];
  String? _error;
  bool _isListening = false;
  bool _showMap = true;
  bool _showPrediction = true;
  bool _showGpsStatus = true;
  bool _showHistory = true;
  bool _showX = true;
  bool _showY = true;
  bool _showZ = true;
  bool _showGpsSpeed = true;
  bool _showGpsAccuracy = true;
  final List<AccelerationSample> _samples = [];
  DateTime? _recordingStartedAt;
  double? _firstEventElapsedMs;

  Future<void> _showDisplayOptions() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('表示する項目', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  _visibilitySwitch(
                    '現在地マップ',
                    _showMap,
                    (v) => _showMap = v,
                    setSheetState,
                  ),
                  _visibilitySwitch(
                    '行動予測',
                    _showPrediction,
                    (v) => _showPrediction = v,
                    setSheetState,
                  ),
                  _visibilitySwitch(
                    'GPS移動確認',
                    _showGpsStatus,
                    (v) => _showGpsStatus = v,
                    setSheetState,
                  ),
                  _visibilitySwitch(
                    'GPS速度',
                    _showGpsSpeed,
                    (v) => _showGpsSpeed = v,
                    setSheetState,
                  ),
                  _visibilitySwitch(
                    'GPS精度',
                    _showGpsAccuracy,
                    (v) => _showGpsAccuracy = v,
                    setSheetState,
                  ),
                  _visibilitySwitch(
                    '行動履歴グラフ',
                    _showHistory,
                    (v) => _showHistory = v,
                    setSheetState,
                  ),
                  _visibilitySwitch(
                    '加速度 X',
                    _showX,
                    (v) => _showX = v,
                    setSheetState,
                  ),
                  _visibilitySwitch(
                    '加速度 Y',
                    _showY,
                    (v) => _showY = v,
                    setSheetState,
                  ),
                  _visibilitySwitch(
                    '加速度 Z',
                    _showZ,
                    (v) => _showZ = v,
                    setSheetState,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _visibilitySwitch(
    String title,
    bool value,
    void Function(bool) update,
    StateSetter setSheetState,
  ) => SwitchListTile.adaptive(
    title: Text(title),
    value: value,
    contentPadding: EdgeInsets.zero,
    onChanged: (next) {
      setState(() => update(next));
      setSheetState(() {});
    },
  );

  Future<void> _startListening() async {
    if (_isPredictionMode) {
      late final ActivityModel model;
      try {
        model = await _activityModelFuture;
      } catch (error) {
        if (!mounted) return;
        setState(() => _error = '行動判定モデルを読み込めませんでした: $error');
        return;
      }

      _activityModel = model;
      model.reset();
    } else {
      _activityModel = null;
    }

    _classificationClock
      ..reset()
      ..start();
    setState(() {
      _error = null;
      _isListening = true;
      _activityPrediction = null;
      _activityHistory.clear();
      _gpsMovementChecker.reset();
      _gpsMovementResult = const GpsMovementResult(
        status: GpsMovementStatus.waiting,
      );
      _samples.clear();
      _recordingStartedAt = DateTime.now();
      _firstEventElapsedMs = null;
    });

    if (kIsWeb) {
      final reader = WebSensorReader();
      _webReader = reader;
      _webSubscription = reader.values.listen(
        (data) {
          if (!mounted) return;
          setState(() {
            if (data.alpha != null || data.beta != null || data.gamma != null) {
              _alpha = data.alpha;
              _beta = data.beta;
              _gamma = data.gamma;
            }
            if (data.accelerationX != null ||
                data.accelerationY != null ||
                data.accelerationZ != null) {
              _x = data.accelerationX;
              _y = data.accelerationY;
              _z = data.accelerationZ;

              if (data.accelerationX != null &&
                  data.accelerationY != null &&
                  data.accelerationZ != null) {
                final elapsedMs = data.elapsedMs;
                _firstEventElapsedMs ??= elapsedMs;
                if (_isPredictionMode) {
                  final prediction = _activityModel?.addSample(
                    timeMs: _classificationClock.elapsedMicroseconds / 1000.0,
                    x: data.accelerationX!,
                    y: data.accelerationY!,
                    z: data.accelerationZ!,
                  );
                  if (prediction != null) _recordPrediction(prediction);
                } else {
                  _samples.add(
                    AccelerationSample(
                      timestamp: DateTime.now().toIso8601String(),
                      elapsedMs:
                          elapsedMs != null && _firstEventElapsedMs != null
                          ? elapsedMs - _firstEventElapsedMs!
                          : 0,
                      intervalMs: data.interval ?? 0,
                      x: data.accelerationX!,
                      y: data.accelerationY!,
                      z: data.accelerationZ!,
                    ),
                  );
                }
              }
            }
            if (data.latitude != null ||
                data.longitude != null ||
                data.accuracy != null) {
              _latitude = data.latitude;
              _longitude = data.longitude;
              _accuracy = data.accuracy;
              if (_isPredictionMode &&
                  data.latitude != null &&
                  data.longitude != null) {
                _gpsMovementResult = _gpsMovementChecker.update(
                  latitude: data.latitude!,
                  longitude: data.longitude!,
                  accuracyMeters: data.accuracy,
                  speedMetersPerSecond: data.speedMetersPerSecond,
                  timestampMilliseconds:
                      data.positionTimestampMs ??
                      DateTime.now().millisecondsSinceEpoch.toDouble(),
                );
              }
            }
          });
        },
        onError: (Object error) {
          if (!mounted) return;
          setState(() => _error = '位置情報を取得できませんでした: $error');
        },
      );
      try {
        reader.start().catchError((Object error) {
          if (!mounted) return;
          setState(() {
            _error = error.toString();
            _isListening = false;
          });
          _classificationClock.stop();
          _webReader?.stop();
        });
      } catch (error) {
        setState(() {
          _error = 'APIを開始できませんでした: $error';
          _isListening = false;
        });
        _classificationClock.stop();
        reader.stop();
      }
      return;
    }

    _subscription = accelerometerEventStream().listen(
      (event) {
        if (!mounted) return;
        setState(() {
          _x = event.x;
          _y = event.y;
          _z = event.z;
          if (_isPredictionMode) {
            final prediction = _activityModel?.addSample(
              timeMs: _classificationClock.elapsedMicroseconds / 1000.0,
              x: event.x,
              y: event.y,
              z: event.z,
            );
            if (prediction != null) _recordPrediction(prediction);
          }
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _error = 'センサーを読み取れませんでした: $error';
          _isListening = false;
        });
        _classificationClock.stop();
      },
      cancelOnError: true,
    );
  }

  Future<void> _stopListening() async {
    _webReader?.stop();
    _webReader = null;
    await _webSubscription?.cancel();
    _webSubscription = null;
    await _subscription?.cancel();
    _subscription = null;
    _classificationClock.stop();
    if (!mounted) return;
    setState(() => _isListening = false);
  }

  void _recordPrediction(ActivityPrediction prediction) {
    final elapsedSeconds = _classificationClock.elapsedMilliseconds / 1000.0;
    _activityPrediction = prediction;
    _activityHistory.add(
      _ActivityHistoryPoint(
        elapsedSeconds: elapsedSeconds,
        label: prediction.label,
      ),
    );
    final oldestToKeep = elapsedSeconds - 60;
    _activityHistory.removeWhere(
      (point) => point.elapsedSeconds < oldestToKeep,
    );
  }

  Future<void> _resetMeasurement() async {
    await _stopListening();
    if (!mounted) return;
    setState(() {
      _samples.clear();
      _activityHistory.clear();
      _activityModel?.reset();
      _activityPrediction = null;
      _recordingStartedAt = null;
      _firstEventElapsedMs = null;
      _gpsMovementChecker.reset();
      _gpsMovementResult = const GpsMovementResult(
        status: GpsMovementStatus.waiting,
      );
      _x = null;
      _y = null;
      _z = null;
      _alpha = null;
      _beta = null;
      _gamma = null;
      _latitude = null;
      _longitude = null;
      _accuracy = null;
      _error = null;
    });
  }

  Future<void> _downloadCsv() async {
    if (_samples.isEmpty) return;

    final startedAt = _recordingStartedAt ?? DateTime.now();
    final defaultFilename =
        'acceleration_${startedAt.year}'
        '${startedAt.month.toString().padLeft(2, '0')}'
        '${startedAt.day.toString().padLeft(2, '0')}_'
        '${startedAt.hour.toString().padLeft(2, '0')}'
        '${startedAt.minute.toString().padLeft(2, '0')}'
        '${startedAt.second.toString().padLeft(2, '0')}';
    final filenameController = TextEditingController(text: defaultFilename);
    final enteredFilename = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('CSVファイル名'),
        content: TextField(
          controller: filenameController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'ファイル名',
            suffixText: '.csv',
            hintText: '例: walking_01',
          ),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(filenameController.text),
            child: const Text('ダウンロード'),
          ),
        ],
      ),
    );
    filenameController.dispose();
    if (enteredFilename == null) return;

    var filename = enteredFilename.trim();
    if (filename.toLowerCase().endsWith('.csv')) {
      filename = filename.substring(0, filename.length - 4);
    }
    filename = filename
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'[. ]+$'), '')
        .trim();
    if (filename.isEmpty) filename = defaultFilename;

    final lines = <String>[
      'timestamp_local,elapsed_ms,event_interval_ms,x_m_s2,y_m_s2,z_m_s2',
      ..._samples.map(
        (sample) => [
          sample.timestamp,
          sample.elapsedMs.toStringAsFixed(3),
          sample.intervalMs.toStringAsFixed(3),
          sample.x.toStringAsFixed(6),
          sample.y.toStringAsFixed(6),
          sample.z.toStringAsFixed(6),
        ].join(','),
      ),
    ];
    downloadSensorCsv('\uFEFF${lines.join('\r\n')}\r\n', '$filename.csv');
  }

  @override
  void dispose() {
    _classificationClock.stop();
    _webReader?.stop();
    _webSubscription?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  // 計測予測テストページ
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isPredictionMode ? '行動予測（試験中）' : '加速度の計測'),
        actions: [
          if (_isPredictionMode)
            IconButton(
              tooltip: '表示項目',
              onPressed: _showDisplayOptions,
              icon: const Icon(Icons.tune),
            ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isPredictionMode && _showMap) ...[
                _CurrentLocationMap(
                  latitude: _latitude,
                  longitude: _longitude,
                  accuracy: _accuracy,
                  showAccuracy: _showGpsAccuracy,
                ),
                const SizedBox(height: 12),
              ],
              Icon(kIsWeb ? Icons.sensors : Icons.screen_rotation, size: 48),
              const SizedBox(height: 12),
              Text(
                _isListening
                    ? kIsWeb
                          ? _isPredictionMode
                                ? '行動判定中'
                                : 'F12でセンサー値を読み取り中'
                          : 'センサー値を読み取り中'
                    : _isPredictionMode
                    ? '予測を開始してください'
                    : '計測を開始してください',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 24),
              if (_isPredictionMode) ...[
                if (_showPrediction)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(
                            '現在の行動',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _activityPrediction?.label ??
                                (_isListening ? '判定データを収集中…' : '未計測'),
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          if (_activityPrediction != null)
                            Text(
                              'モデルの投票割合 ${(_activityPrediction!.confidence * 100).toStringAsFixed(0)}%',
                            ),
                          const SizedBox(height: 4),
                          /*
                        Text(
                          '1秒窓を0.25秒ごとに更新',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        */
                        ],
                      ),
                    ),
                  ),
                if (_showGpsStatus) ...[
                  const SizedBox(height: 12),
                  _GpsMovementCard(
                    result: _gpsMovementResult,
                    isWeb: kIsWeb,
                    showSpeed: _showGpsSpeed,
                    showAccuracy: _showGpsAccuracy,
                  ),
                ],
                if (_showHistory)
                  _ActivityHistoryChart(
                    points: List.unmodifiable(_activityHistory),
                    currentElapsedSeconds:
                        _classificationClock.elapsedMilliseconds / 1000.0,
                  ),
                if (_showX) _SensorValue(label: 'X', value: _x, unit: 'm/s²'),
                if (_showY) _SensorValue(label: 'Y', value: _y, unit: 'm/s²'),
                if (_showZ) _SensorValue(label: 'Z', value: _z, unit: 'm/s²'),
              ] else if (kIsWeb) ...[
                _SensorValue(label: 'X', value: _x, unit: 'm/s²'),
                _SensorValue(label: 'Y', value: _y, unit: 'm/s²'),
                _SensorValue(label: 'Z', value: _z, unit: 'm/s²'),
                const SizedBox(height: 8),
                _SensorValue(label: 'α', value: _alpha, unit: '°'),
                _SensorValue(label: 'β', value: _beta, unit: '°'),
                _SensorValue(label: 'γ', value: _gamma, unit: '°'),
                const SizedBox(height: 8),
                _SensorValue(
                  label: '緯度',
                  value: _latitude,
                  unit: '°',
                  decimals: 6,
                ),
                _SensorValue(
                  label: '経度',
                  value: _longitude,
                  unit: '°',
                  decimals: 6,
                ),
                _SensorValue(
                  label: '精度',
                  value: _accuracy,
                  unit: 'm',
                  decimals: 1,
                ),
                const SizedBox(height: 12),
                Text(
                  'F12 → Ctrl+Shift+P →「Show Sensors」で Orientation / Location を設定',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  '位置情報はブラウザーの許可が必要です。localhostで開いてください。',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ] else ...[
                _SensorValue(label: 'X', value: _x, unit: 'm/s²'),
                _SensorValue(label: 'Y', value: _y, unit: 'm/s²'),
                _SensorValue(label: 'Z', value: _z, unit: 'm/s²'),
                const SizedBox(height: 12),
                Text(
                  '単位はm/s²です（重力を含む値）',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (!_isPredictionMode && kIsWeb && _samples.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('記録サンプル数: ${_samples.length}'),
                Text(
                  'イベント間隔: ${_samples.last.intervalMs.toStringAsFixed(1)} ms',
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _downloadCsv,
                  icon: const Icon(Icons.download),
                  label: const Text('CSVをダウンロード'),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: _isListening ? _stopListening : _startListening,
                icon: Icon(_isListening ? Icons.stop : Icons.play_arrow),
                label: Text(
                  _isListening
                      ? '停止'
                      : _isPredictionMode
                      ? '行動予測を開始'
                      : '計測を開始',
                ),
              ),
              if (!_isPredictionMode && kIsWeb && _samples.isNotEmpty) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _resetMeasurement,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('計測をリセット'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CurrentLocationMap extends StatefulWidget {
  const _CurrentLocationMap({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.showAccuracy,
  });

  final double? latitude;
  final double? longitude;
  final double? accuracy;
  final bool showAccuracy;

  @override
  State<_CurrentLocationMap> createState() => _CurrentLocationMapState();
}

class _CurrentLocationMapState extends State<_CurrentLocationMap> {
  final MapController _controller = MapController();
  bool _mapReady = false;
  LatLng? _lastPosition;

  LatLng? get _position {
    final lat = widget.latitude;
    final lon = widget.longitude;
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite)
      return null;
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null;
    return LatLng(lat, lon);
  }

  @override
  void didUpdateWidget(covariant _CurrentLocationMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _moveToCurrentPosition();
  }

  void _moveToCurrentPosition() {
    final position = _position;
    if (!_mapReady || position == null || position == _lastPosition) return;
    _lastPosition = position;
    _controller.move(position, 17);
  }

  @override
  Widget build(BuildContext context) {
    final position = _position;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Row(
              children: [
                const Icon(Icons.my_location, size: 18),
                const SizedBox(width: 8),
                Text('現在地マップ', style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                if (widget.showAccuracy && widget.accuracy != null)
                  Text('精度 約${widget.accuracy!.toStringAsFixed(0)} m'),
              ],
            ),
          ),
          SizedBox(
            height: 220,
            child: position == null
                ? const ColoredBox(
                    color: Color(0xFFE8EEF0),
                    child: Center(child: Text('位置情報を待っています')),
                  )
                : FlutterMap(
                    mapController: _controller,
                    options: MapOptions(
                      initialCenter: position,
                      initialZoom: 17,
                      onMapReady: () {
                        _mapReady = true;
                        _moveToCurrentPosition();
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.example.sample_demo_app',
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: position,
                            width: 44,
                            height: 44,
                            child: const Icon(
                              Icons.location_pin,
                              color: Colors.red,
                              size: 42,
                            ),
                          ),
                        ],
                      ),
                      const RichAttributionWidget(
                        attributions: [
                          TextSourceAttribution('© OpenStreetMap contributors'),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class AccelerationSample {
  const AccelerationSample({
    required this.timestamp,
    required this.elapsedMs,
    required this.intervalMs,
    required this.x,
    required this.y,
    required this.z,
  });

  final String timestamp;
  final double elapsedMs;
  final double intervalMs;
  final double x;
  final double y;
  final double z;
}

class _SensorValue extends StatelessWidget {
  const _SensorValue({
    required this.label,
    required this.value,
    required this.unit,
    this.decimals = 3,
  });

  final String label;
  final double? value;
  final String unit;
  final int decimals;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(child: Text(label)),
        title: Text(
          value == null ? '--' : value!.toStringAsFixed(decimals),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        trailing: Text(unit),
      ),
    );
  }
}

class _ActivityHistoryPoint {
  const _ActivityHistoryPoint({
    required this.elapsedSeconds,
    required this.label,
  });

  final double elapsedSeconds;
  final String label;
}

class _GpsMovementCard extends StatelessWidget {
  const _GpsMovementCard({
    required this.result,
    required this.isWeb,
    required this.showSpeed,
    required this.showAccuracy,
  });

  final GpsMovementResult result;
  final bool isWeb;
  final bool showSpeed;
  final bool showAccuracy;

  @override
  Widget build(BuildContext context) {
    final statusText = !isWeb
        ? 'この試作ではWeb版のGPS補助のみ利用できます'
        : switch (result.status) {
            GpsMovementStatus.moving => 'GPSで移動を確認',
            GpsMovementStatus.stationary => 'GPSではほぼ停止',
            GpsMovementStatus.inaccurate => 'GPSの精度不足',
            GpsMovementStatus.waiting => 'GPSで移動を確認中',
          };
    final detail = !isWeb
        ? '行動ラベルは加速度モデルの予測を表示します。'
        : switch (result.status) {
            GpsMovementStatus.moving => '位置の変化が続いています。',
            GpsMovementStatus.stationary => '位置の変化が小さい状態が続いています。',
            GpsMovementStatus.inaccurate => '測位誤差が大きいため、GPSを判定から外しています。',
            GpsMovementStatus.waiting => '十分な移動量または速度が得られるまで確認します。',
          };
    final statusColor = switch (result.status) {
      GpsMovementStatus.moving => Colors.green.shade700,
      GpsMovementStatus.stationary => Colors.blueGrey,
      GpsMovementStatus.inaccurate => Colors.orange.shade800,
      GpsMovementStatus.waiting => Colors.blueGrey,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('GPSによる移動確認', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.location_searching, color: statusColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    statusText,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(detail, style: Theme.of(context).textTheme.bodySmall),
            if (isWeb && showSpeed && result.speedMetersPerSecond != null) ...[
              const SizedBox(height: 8),
              Text(
                'GPS速度の目安: '
                '${(result.speedMetersPerSecond! * 3.6).toStringAsFixed(1)} km/h',
              ),
            ],
            if (isWeb && showAccuracy && result.accuracyMeters != null)
              Text('位置精度: ±${result.accuracyMeters!.toStringAsFixed(0)} m'),
            const SizedBox(height: 4),
            Text(
              'GPSは補助情報です。行動ラベルは加速度モデルで判定します。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityHistoryChart extends StatelessWidget {
  const _ActivityHistoryChart({
    required this.points,
    required this.currentElapsedSeconds,
  });

  final List<_ActivityHistoryPoint> points;
  final double currentElapsedSeconds;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '行動の変化（直近60秒）',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 220,
              width: double.infinity,
              child: CustomPaint(
                painter: _ActivityHistoryPainter(
                  points: points,
                  currentElapsedSeconds: currentElapsedSeconds,
                  lineColor: Theme.of(context).colorScheme.primary,
                  textColor: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              '横軸: 経過時間　縦軸: 予測した行動',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityHistoryPainter extends CustomPainter {
  const _ActivityHistoryPainter({
    required this.points,
    required this.currentElapsedSeconds,
    required this.lineColor,
    required this.textColor,
  });

  final List<_ActivityHistoryPoint> points;
  final double currentElapsedSeconds;
  final Color lineColor;
  final Color textColor;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 52.0;
    const right = 8.0;
    const top = 12.0;
    const bottom = 30.0;
    final plotWidth = size.width - left - right;
    final plotHeight = size.height - top - bottom;
    final plotBottom = top + plotHeight;

    final gridPaint = Paint()
      ..color = textColor.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    final axisPaint = Paint()
      ..color = textColor.withValues(alpha: 0.55)
      ..strokeWidth = 1;

    for (var level = 0; level <= 2; level++) {
      final y = plotBottom - (level / 2) * plotHeight;
      canvas.drawLine(
        Offset(left, y),
        Offset(size.width - right, y),
        gridPaint,
      );
      _drawText(canvas, ['静止', '歩行', '走行'][level], Offset(0, y - 8), textColor);
    }
    canvas.drawLine(Offset(left, top), Offset(left, plotBottom), axisPaint);

    final endSeconds = currentElapsedSeconds > 1 ? currentElapsedSeconds : 1.0;
    final startSeconds = endSeconds > 60 ? endSeconds - 60 : 0.0;
    final visibleSeconds = endSeconds - startSeconds;
    for (var tick = 0; tick <= 2; tick++) {
      final fraction = tick / 2;
      final x = left + fraction * plotWidth;
      canvas.drawLine(
        Offset(x, plotBottom),
        Offset(x, plotBottom + 4),
        axisPaint,
      );
      final seconds = startSeconds + visibleSeconds * fraction;
      _drawText(
        canvas,
        '${seconds.toStringAsFixed(0)}秒',
        Offset(x - 13, plotBottom + 7),
        textColor,
      );
    }

    if (points.isEmpty) {
      _drawText(
        canvas,
        '予測を開始するとここに表示されます',
        Offset(left + 8, top + plotHeight / 2 - 8),
        textColor,
      );
      return;
    }

    double xFor(_ActivityHistoryPoint point) {
      final fraction = ((point.elapsedSeconds - startSeconds) / visibleSeconds)
          .clamp(0.0, 1.0)
          .toDouble();
      return left + fraction * plotWidth;
    }

    double? levelFor(String label) => switch (label) {
      '静止' => 0,
      '歩行' => 1,
      '走行' => 2,
      _ => null,
    };

    double yFor(double level) => plotBottom - (level / 2) * plotHeight;

    final visiblePoints = points
        .where((point) => point.elapsedSeconds >= startSeconds)
        .toList(growable: false);
    if (visiblePoints.isEmpty) return;

    final path = Path();
    var hasPoint = false;
    var previousY = 0.0;
    for (final point in visiblePoints) {
      final level = levelFor(point.label);
      if (level == null) continue;
      final x = xFor(point);
      final y = yFor(level);
      if (!hasPoint) {
        path.moveTo(x, y);
        hasPoint = true;
      } else {
        // A step line shows that each predicted label remains active until
        // the next prediction arrives.
        path.lineTo(x, previousY);
        path.lineTo(x, y);
      }
      previousY = y;
    }

    final linePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    final pointPaint = Paint()..color = lineColor;
    for (final point in visiblePoints) {
      final level = levelFor(point.label);
      if (level == null) continue;
      canvas.drawCircle(Offset(xFor(point), yFor(level)), 3, pointPaint);
    }
  }

  void _drawText(Canvas canvas, String text, Offset offset, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: 11),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _ActivityHistoryPainter oldDelegate) => true;
}
