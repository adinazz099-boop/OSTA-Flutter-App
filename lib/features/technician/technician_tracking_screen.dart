import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class TechnicianTrackingScreen extends StatefulWidget {
  final String requestId;

  const TechnicianTrackingScreen({
    super.key,
    required this.requestId,
  });

  @override
  State<TechnicianTrackingScreen> createState() =>
      _TechnicianTrackingScreenState();
}

class _TechnicianTrackingScreenState
    extends State<TechnicianTrackingScreen> {
  final MapController _mapController = MapController();

  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _error;

  LatLng? _technicianLatLng;
  LatLng? _clientLatLng;

  List<LatLng> _routePoints = [];

  String _status = 'matched';
  String _serviceType = '';
  String _clientName = '';
  String _clientAddress = '';

  double? _distanceKm;
  double? _durationMin;

  StreamSubscription<Position>? _positionStream;
  Timer? _refreshTimer;

  static const String _graphHopperApiKey =
      'YOUR_GRAPHHOPPER_API_KEY';

  @override
  void initState() {
    super.initState();
    _initScreen();
  }

  Future<void> _initScreen() async {
    await _loadRequestAndRoute();
    await _startLiveLocationUpdates();

    _refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) async {
        await _refreshRouteSilently();
      },
    );
  }

  Future<void> _loadRequestAndRoute() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

      final requestDoc = await FirebaseFirestore.instance
          .collection('requests')
          .doc(widget.requestId)
          .get();

      if (!requestDoc.exists) {
        throw Exception('الطلب غير موجود');
      }

      final Map<String, dynamic> data =
          requestDoc.data() ?? {};

      final location =
          data['location'] as Map<String, dynamic>? ?? {};

      final clientLat =
          (location['lat'] as num?)?.toDouble();

      final clientLng =
          (location['lng'] as num?)?.toDouble();

      if (clientLat == null || clientLng == null) {
        throw Exception('موقع العميل غير متوفر');
      }

      _clientLatLng = LatLng(clientLat, clientLng);

      _status = data['status']?.toString() ?? 'matched';
      _serviceType =
          data['serviceType']?.toString() ?? '';
      _clientName =
          data['clientName']?.toString() ?? 'العميل';
      _clientAddress =
          data['clientArea']?.toString() ?? '';

      final position = await _getCurrentPosition();

      _technicianLatLng = LatLng(
        position.latitude,
        position.longitude,
      );

      await _updateTechnicianLiveLocation(
        position.latitude,
        position.longitude,
      );

      await _fetchRoute();

      if (!mounted) return;

      setState(() {
        _isLoading = false;
      });

      WidgetsBinding.instance
          .addPostFrameCallback((_) {
        if (!mounted) return;
        _fitMapBounds();
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<Position> _getCurrentPosition() async {
    bool serviceEnabled =
        await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      throw Exception('خدمة الموقع غير مفعلة');
    }

    LocationPermission permission =
        await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission =
          await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) {
      throw Exception('تم رفض صلاحية الموقع');
    }

    if (permission ==
        LocationPermission.deniedForever) {
      throw Exception(
        'صلاحية الموقع مرفوضة نهائيًا',
      );
    }

    return Geolocator.getCurrentPosition(
      desiredAccuracy:
          LocationAccuracy.high,
    );
  }

  Future<void> _startLiveLocationUpdates() async {
    final permission =
        await Geolocator.checkPermission();

    if (permission ==
            LocationPermission.denied ||
        permission ==
            LocationPermission.deniedForever) {
      return;
    }

    await _positionStream?.cancel();

    _positionStream =
        Geolocator.getPositionStream(
      locationSettings:
          const LocationSettings(
        accuracy:
            LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).listen((position) async {
      _technicianLatLng = LatLng(
        position.latitude,
        position.longitude,
      );

      await _updateTechnicianLiveLocation(
        position.latitude,
        position.longitude,
      );

      await _fetchRoute();

      if (!mounted) return;

      setState(() {});
    });
  }

  Future<void>
      _updateTechnicianLiveLocation(
    double lat,
    double lng,
  ) async {
    await FirebaseFirestore.instance
        .collection('requests')
        .doc(widget.requestId)
        .update({
      'technicianLiveLocation': {
        'lat': lat,
        'lng': lng,
        'updatedAt':
            FieldValue.serverTimestamp(),
      },
    });
  }

  Future<void> _fetchRoute() async {
    if (_technicianLatLng == null ||
        _clientLatLng == null) {
      return;
    }

    try {
      if (_graphHopperApiKey.isEmpty ||
          _graphHopperApiKey ==
              'YOUR_GRAPHHOPPER_API_KEY') {
        _routePoints = [
          _technicianLatLng!,
          _clientLatLng!,
        ];
        _distanceKm = null;
        _durationMin = null;
        return;
      }

      final url = Uri.parse(
        'https://graphhopper.com/api/1/route'
        '?point=${_technicianLatLng!.latitude},${_technicianLatLng!.longitude}'
        '&point=${_clientLatLng!.latitude},${_clientLatLng!.longitude}'
        '&profile=car'
        '&locale=en'
        '&calc_points=true'
        '&points_encoded=false'
        '&key=$_graphHopperApiKey',
      );

      final response =
          await http.get(url);

      if (response.statusCode != 200) {
        throw Exception(
            'فشل تحميل المسار');
      }

      final decoded =
          jsonDecode(response.body);

      final paths =
          decoded['paths'] as List?;

      if (paths == null ||
          paths.isEmpty) {
        throw Exception(
            'لا يوجد مسار');
      }

      final path =
          paths.first as Map<String, dynamic>;

      final distanceMeters =
          (path['distance'] as num?)
              ?.toDouble();

      final timeMs =
          (path['time'] as num?)
              ?.toDouble();

      final points =
          path['points']
              as Map<String, dynamic>;

      final coordinates =
          points['coordinates']
              as List;

      _routePoints = coordinates
          .map((e) {
        final lng =
            (e[0] as num).toDouble();
        final lat =
            (e[1] as num).toDouble();

        return LatLng(lat, lng);
      }).toList();

      _distanceKm =
          distanceMeters == null
              ? null
              : distanceMeters / 1000;

      _durationMin = timeMs == null
          ? null
          : timeMs / 60000;
    } catch (_) {
      _routePoints = [
        _technicianLatLng!,
        _clientLatLng!,
      ];
      _distanceKm = null;
      _durationMin = null;
    }
  }

  Future<void>
      _refreshRouteSilently() async {
    try {
      final requestDoc =
          await FirebaseFirestore
              .instance
              .collection(
                  'requests')
              .doc(widget.requestId)
              .get();

      final Map<String, dynamic>
          data =
          requestDoc.data() ?? {};

      _status =
          data['status']?.toString() ??
              _status;

      final location =
          data['location']
                  as Map<
                      String,
                      dynamic>? ??
              {};

      final lat =
          (location['lat'] as num?)
              ?.toDouble();

      final lng =
          (location['lng'] as num?)
              ?.toDouble();

      if (lat != null &&
          lng != null) {
        _clientLatLng =
            LatLng(lat, lng);
      }

      await _fetchRoute();

      if (!mounted) return;

      setState(() {});
    } catch (_) {}
  }

  Future<void> _manualRefresh() async {
    setState(() {
      _isRefreshing = true;
    });

    try {
      final position =
          await _getCurrentPosition();

      _technicianLatLng = LatLng(
        position.latitude,
        position.longitude,
      );

      await _updateTechnicianLiveLocation(
        position.latitude,
        position.longitude,
      );

      await _refreshRouteSilently();

      WidgetsBinding.instance
          .addPostFrameCallback((_) {
        if (!mounted) return;
        _fitMapBounds();
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            'تعذر التحديث: $e',
          ),
        ),
      );
    }

    if (!mounted) return;

    setState(() {
      _isRefreshing = false;
    });
  }

  void _fitMapBounds() {
    if (!mounted) return;

    if (_technicianLatLng == null ||
        _clientLatLng == null) {
      return;
    }

    try {
      final bounds =
          LatLngBounds.fromPoints([
        _technicianLatLng!,
        _clientLatLng!,
        ..._routePoints,
      ]);

      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding:
              const EdgeInsets.all(
            60,
          ),
        ),
      );
    } catch (_) {}
  }

  String _statusLabel(
      String status) {
    switch (status) {
      case 'matched':
        return 'تم التعيين';
      case 'on_the_way':
        return 'في الطريق';
      case 'arrived':
        return 'وصلت';
      case 'in_progress':
        return 'جاري التنفيذ';
      case 'completed':
        return 'مكتمل';
      default:
        return status;
    }
  }

  Color _statusColor(
      String status) {
    switch (status) {
      case 'matched':
        return Colors.blue;
      case 'on_the_way':
        return Colors.orange;
      case 'arrived':
        return Colors.green;
      case 'in_progress':
        return Colors.deepPurple;
      case 'completed':
        return Colors.teal;
      default:
        return Colors.grey;
    }
  }

  Widget _buildMap() {
    if (_technicianLatLng == null ||
        _clientLatLng == null) {
      return const Center(
        child: Text(
          'تعذر تحميل المواقع',
        ),
      );
    }

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter:
            _technicianLatLng!,
        initialZoom: 15,
      ),
      children: [
        TileLayer(
          urlTemplate:
              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName:
              'com.example.sanay3i_app',
        ),
        PolylineLayer(
          polylines: [
            Polyline(
              points:
                  _routePoints
                          .isEmpty
                      ? [
                          _technicianLatLng!,
                          _clientLatLng!,
                        ]
                      : _routePoints,
              strokeWidth: 5,
              color: Colors.red,
            ),
          ],
        ),
        MarkerLayer(
          markers: [
            Marker(
              point:
                  _clientLatLng!,
              width: 70,
              height: 70,
              child:
                  const Icon(
                Icons.home,
                color:
                    Colors.blue,
                size: 36,
              ),
            ),
            Marker(
              point:
                  _technicianLatLng!,
              width: 70,
              height: 70,
              child:
                  const Icon(
                Icons.person_pin_circle,
                color:
                    Colors.red,
                size: 38,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBottomCard() {
    return Container(
      width: double.infinity,
      padding:
          const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius:
            const BorderRadius.only(
          topLeft:
              Radius.circular(24),
          topRight:
              Radius.circular(24),
        ),
        boxShadow: const [
          BoxShadow(
            blurRadius: 14,
            color: Colors.black12,
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize:
              MainAxisSize.min,
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            Text(
              _serviceType,
              style:
                  const TextStyle(
                fontSize: 18,
                fontWeight:
                    FontWeight.bold,
              ),
            ),
            const SizedBox(
                height: 8),
            Text(
              'العميل: $_clientName',
            ),
            Text(
              'المنطقة: $_clientAddress',
            ),
            const SizedBox(
                height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(
                  label: Text(
                    _statusLabel(
                        _status),
                  ),
                ),
                if (_distanceKm !=
                    null)
                  Chip(
                    label: Text(
                      '${_distanceKm!.toStringAsFixed(1)} كم',
                    ),
                  ),
                if (_durationMin !=
                    null)
                  Chip(
                    label: Text(
                      '${_durationMin!.toStringAsFixed(0)} دقيقة',
                    ),
                  ),
              ],
            ),
            const SizedBox(
                height: 12),
            SizedBox(
              width:
                  double.infinity,
              height: 48,
              child:
                  ElevatedButton.icon(
                onPressed:
                    _isRefreshing
                        ? null
                        : _manualRefresh,
                icon:
                    const Icon(
                  Icons.refresh,
                ),
                label:
                    const Text(
                  'تحديث',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(
      BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
            'متابعة الطريق'),
        centerTitle: true,
      ),
      body: _isLoading
          ? const Center(
              child:
                  CircularProgressIndicator(),
            )
          : _error != null
              ? Center(
                  child:
                      Column(
                    mainAxisAlignment:
                        MainAxisAlignment
                            .center,
                    children: [
                      Text(
                        _error!,
                        textAlign:
                            TextAlign
                                .center,
                      ),
                      const SizedBox(
                          height:
                              14),
                      ElevatedButton(
                        onPressed:
                            _loadRequestAndRoute,
                        child:
                            const Text(
                          'إعادة المحاولة',
                        ),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child:
                          _buildMap(),
                    ),
                    _buildBottomCard(),
                  ],
                ),
    );
  }
}