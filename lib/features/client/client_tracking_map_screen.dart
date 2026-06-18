import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:sanay3i_app/features/client/client_home_screen.dart';
import 'package:sanay3i_app/features/invoice/invoice_screen.dart';
import 'package:url_launcher/url_launcher.dart';

class ClientTrackingMapScreen extends StatefulWidget {
  final String requestId;

  const ClientTrackingMapScreen({
    super.key,
    required this.requestId,
  });

  @override
  State<ClientTrackingMapScreen> createState() =>
      _ClientTrackingMapScreenState();
}

class _ClientTrackingMapScreenState extends State<ClientTrackingMapScreen> {
  static const String graphHopperApiKey =
      '923e06e6-687f-4eee-a7c0-c0194f8afaa5';

  final MapController _mapController = MapController();

  List<LatLng> routePoints = [];
  bool isLoadingRoute = false;
  String? routeError;
  String? _lastRouteKey;

  int? estimatedMinutes;
  double? routeDistanceKm;

  bool _didInitialFit = false;
  bool _routeRequestInFlight = false;
  LatLng? _lastTechnicianPoint;
  bool _didNavigateToInvoice = false;
  bool _isCancelling = false;

  double _distanceInMeters(LatLng a, LatLng b) {
    const distance = Distance();
    return distance.as(LengthUnit.Meter, a, b);
  }

  Future<void> _makePhoneCall(String phoneNumber) async {
    final Uri phoneUri = Uri(
      scheme: 'tel',
      path: phoneNumber,
    );

    if (await canLaunchUrl(phoneUri)) {
      await launchUrl(phoneUri);
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not launch phone dialer'),
        ),
      );
    }
  }

  Future<void> _cancelRequest() async {
    if (_isCancelling) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('إلغاء الطلب'),
        content: const Text('هل أنت متأكد أنك تريد إلغاء الطلب؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('رجوع'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'إلغاء الطلب',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    if (!mounted) return;
    setState(() {
      _isCancelling = true;
    });

    try {
      final requestRef = FirebaseFirestore.instance
          .collection('requests')
          .doc(widget.requestId);

      final requestSnapshot = await requestRef.get();
      final requestData = requestSnapshot.data() ?? <String, dynamic>{};
      final technicianId = requestData['technicianId']?.toString();

      final batch = FirebaseFirestore.instance.batch();

      batch.update(requestRef, {
        'status': 'cancelled',
        'cancelledAt': FieldValue.serverTimestamp(),
        'technicianId': FieldValue.delete(),
        'technicianName': FieldValue.delete(),
        'technicianPhone': FieldValue.delete(),
        'technicianLiveLocation': FieldValue.delete(),
      });

      if (technicianId != null && technicianId.isNotEmpty) {
        final technicianRef =
            FirebaseFirestore.instance.collection('users').doc(technicianId);

        batch.update(technicianRef, {
          'isAvailable': true,
        });
      }

      final offersSnapshot = await FirebaseFirestore.instance
          .collection('request_offers')
          .where('requestId', isEqualTo: widget.requestId)
          .get();

      for (final doc in offersSnapshot.docs) {
        batch.update(doc.reference, {
          'status': 'cancelled',
        });
      }

      await batch.commit();

      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => const ClientHomeScreen(),
        ),
        (route) => false,
      );

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم إلغاء الطلب بنجاح'),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isCancelling = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('حدث خطأ أثناء إلغاء الطلب: $e'),
        ),
      );
    }
  }

  Future<void> fetchRoute({
    required LatLng clientPoint,
    required LatLng technicianPoint,
  }) async {
    if (graphHopperApiKey.trim().isEmpty) {
      if (!mounted) return;

      setState(() {
        isLoadingRoute = false;
        routeError = 'GraphHopper API key is missing';
        routePoints = [];
        estimatedMinutes = null;
        routeDistanceKm = null;
      });
      return;
    }

    final routeKey =
        '${clientPoint.latitude},${clientPoint.longitude}|${technicianPoint.latitude},${technicianPoint.longitude}';

    if (_lastRouteKey == routeKey || _routeRequestInFlight) return;

    _routeRequestInFlight = true;

    if (mounted) {
      setState(() {
        isLoadingRoute = true;
        routeError = null;
      });
    }

    try {
      final uri = Uri.parse(
        'https://graphhopper.com/api/1/route?key=$graphHopperApiKey',
      );

      final requestBody = jsonEncode({
        "points": [
          [technicianPoint.longitude, technicianPoint.latitude],
          [clientPoint.longitude, clientPoint.latitude]
        ],
        "profile": "car",
        "locale": "en",
        "instructions": false,
        "calc_points": true,
        "points_encoded": false
      });

      final response = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
            },
            body: requestBody,
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        throw Exception(
          'Routing request failed: ${response.statusCode} ${response.body}',
        );
      }

      final Map<String, dynamic> data = jsonDecode(response.body);

      if (data['paths'] == null || (data['paths'] as List).isEmpty) {
        throw Exception('No route found');
      }

      final path = data['paths'][0] as Map<String, dynamic>;
      final timeMs = (path['time'] as num).toInt();
      final routeDistanceMeters = (path['distance'] as num).toDouble();

      final pointsData = path['points'] as Map<String, dynamic>;
      final coordinates = pointsData['coordinates'] as List;

      final points = coordinates.map((coord) {
        return LatLng(
          (coord[1] as num).toDouble(),
          (coord[0] as num).toDouble(),
        );
      }).toList();

      if (!mounted) return;

      setState(() {
        routePoints = points;
        _lastRouteKey = routeKey;
        routeError = null;
        estimatedMinutes = (timeMs / 60000).ceil();
        routeDistanceKm = routeDistanceMeters / 1000;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        routeError = e.toString();
        routePoints = [];
        estimatedMinutes = null;
        routeDistanceKm = null;
      });
    } finally {
      _routeRequestInFlight = false;

      if (!mounted) return;

      setState(() {
        isLoadingRoute = false;
      });
    }
  }

  void moveCameraToFit({
    required LatLng clientPoint,
    LatLng? technicianPoint,
  }) {
    try {
      if (technicianPoint == null) {
        _mapController.move(clientPoint, 15);
        return;
      }

      final distanceKm = _distanceInMeters(clientPoint, technicianPoint) / 1000;

      if (distanceKm > 20) {
        _mapController.move(technicianPoint, 15);
        return;
      }

      final bounds = LatLngBounds.fromPoints([clientPoint, technicianPoint]);

      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.all(60),
        ),
      );
    } catch (_) {}
  }

  void _centerMap({
    required LatLng clientPoint,
    LatLng? technicianPoint,
  }) {
    moveCameraToFit(
      clientPoint: clientPoint,
      technicianPoint: technicianPoint,
    );
  }

  void _handleMapUpdates({
    required LatLng clientPoint,
    LatLng? technicianPoint,
  }) {
    if (!_didInitialFit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        moveCameraToFit(
          clientPoint: clientPoint,
          technicianPoint: technicianPoint,
        );
      });
      _didInitialFit = true;
    }

    if (technicianPoint == null) return;

    final tripDistanceMeters = _distanceInMeters(clientPoint, technicianPoint);

    if (tripDistanceMeters < 15) {
      if (routePoints.isNotEmpty ||
          routeError != null ||
          isLoadingRoute ||
          estimatedMinutes != null ||
          routeDistanceKm != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            routePoints = [];
            routeError = null;
            isLoadingRoute = false;
            _lastRouteKey = null;
            estimatedMinutes = null;
            routeDistanceKm = null;
          });
        });
      }
      return;
    }

    if (tripDistanceMeters > 20000) {
      if (routePoints.isNotEmpty ||
          routeError != null ||
          estimatedMinutes != null ||
          routeDistanceKm != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            routePoints = [];
            routeError = 'Distance too large for route preview';
            isLoadingRoute = false;
            _lastRouteKey = null;
            estimatedMinutes = null;
            routeDistanceKm = null;
          });
        });
      } else if (routeError == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            routeError = 'Distance too large for route preview';
            isLoadingRoute = false;
          });
        });
      }
      return;
    }

    final shouldFetchRoute =
        _lastTechnicianPoint == null ||
        _distanceInMeters(_lastTechnicianPoint!, technicianPoint) > 20;

    if (shouldFetchRoute) {
      _lastTechnicianPoint = technicianPoint;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        fetchRoute(
          clientPoint: clientPoint,
          technicianPoint: technicianPoint,
        );
      });
    }
  }

  String _arrivalStatusText(String status, int? minutes, double? distanceMeters) {
    if (status == 'matched') return 'تم تأكيد الفني';
    if (status == 'arrived') return 'الفني وصل إليك';
    if (status == 'in_progress') return 'جاري تنفيذ الخدمة';
    if (status == 'completed') return 'تم إنهاء الخدمة';
    if (status == 'cancelled') return 'تم إلغاء الطلب';

    if (distanceMeters != null && distanceMeters < 15) {
      return 'الفني وصل إليك';
    }

    if (minutes == null) return 'الفني في الطريق';
    if (minutes <= 1) return 'الفني على وشك الوصول';
    if (minutes <= 2) return 'الفني قريب جدًا';
    return 'الفني في الطريق إليك';
  }

  String _statusSubtitle(String status, int? minutes) {
    switch (status) {
      case 'matched':
        return 'تم قبول طلبك وجاري التوجّه إليك';
      case 'on_the_way':
        return minutes == null
            ? 'يتم تتبع موقع الفني الآن'
            : 'الوقت المتوقع للوصول حوالي $minutes دقيقة';
      case 'arrived':
        return 'يمكنك التواصل مع الفني أو بدء الخدمة';
      case 'in_progress':
        return 'الخدمة بدأت بالفعل';
      case 'completed':
        return 'يتم تجهيز الفاتورة الآن';
      case 'cancelled':
        return 'تم إلغاء الطلب والعودة للرئيسية';
      default:
        return 'جاري متابعة الطلب';
    }
  }

  double _progressValue(String status) {
    switch (status) {
      case 'matched':
        return 0.25;
      case 'on_the_way':
        return 0.55;
      case 'arrived':
        return 0.78;
      case 'in_progress':
        return 0.90;
      case 'completed':
        return 1.0;
      case 'cancelled':
        return 0.0;
      default:
        return 0.10;
    }
  }

  bool _canCancelRequest(String status) {
    return status == 'matched' || status == 'on_the_way';
  }

  Widget _buildStep({
    required String title,
    required bool active,
    required bool done,
  }) {
    return Expanded(
      child: Column(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: done || active
                  ? const Color(0xFF4B59F7)
                  : const Color(0xFFE5E7EB),
              shape: BoxShape.circle,
            ),
            child: Icon(
              done ? Icons.check : Icons.circle,
              size: done ? 15 : 9,
              color: done || active ? Colors.white : Colors.transparent,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active
                  ? const Color(0xFF4B59F7)
                  : const Color(0xFF6B7280),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSteps(String status) {
    final steps = ['تم القبول', 'في الطريق', 'وصل', 'جاري العمل', 'اكتمل'];
    int currentIndex;

    switch (status) {
      case 'matched':
        currentIndex = 0;
        break;
      case 'on_the_way':
        currentIndex = 1;
        break;
      case 'arrived':
        currentIndex = 2;
        break;
      case 'in_progress':
        currentIndex = 3;
        break;
      case 'completed':
        currentIndex = 4;
        break;
      default:
        currentIndex = 0;
    }

    return Row(
      children: List.generate(steps.length, (index) {
        return _buildStep(
          title: steps[index],
          active: index == currentIndex,
          done: index < currentIndex,
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F8),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('requests')
            .doc(widget.requestId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Text('Error: ${snapshot.error}'),
            );
          }

          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(
              child: Text('Request not found'),
            );
          }

          final data = snapshot.data!.data() as Map<String, dynamic>;
          final bool hasInvoice =
              data['hasInvoice'] == true && data['invoice'] is Map<String, dynamic>;
          final String status = (data['status'] ?? '').toString();

          if (status == 'completed' && hasInvoice) {
            if (!_didNavigateToInvoice) {
              _didNavigateToInvoice = true;

              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;

                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                    builder: (_) => InvoiceScreen(
                      requestId: widget.requestId,
                      requestData: data,
                      userRole: 'client',
                    ),
                  ),
                );
              });
            }

            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            );
          }

          if (status == 'cancelled') {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(
                  builder: (_) => const ClientHomeScreen(),
                ),
                (route) => false,
              );
            });

            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            );
          }

          final location = data['location'] as Map<String, dynamic>?;
          final liveLocation =
              data['technicianLiveLocation'] as Map<String, dynamic>?;

          final String? technicianPhone = data['technicianPhone']?.toString();
          final String technicianName =
              data['technicianName']?.toString() ?? 'الفني';
          final String serviceName =
              data['serviceType']?.toString() ?? 'الخدمة';
          final String clientArea =
              data['clientArea']?.toString() ?? 'غير محدد';

          if (location == null ||
              location['lat'] == null ||
              location['lng'] == null) {
            return const Center(
              child: Text('Client location unavailable'),
            );
          }

          final clientPoint = LatLng(
            (location['lat'] as num).toDouble(),
            (location['lng'] as num).toDouble(),
          );

          final bool hasTechnicianLocation =
              liveLocation != null &&
              liveLocation['lat'] != null &&
              liveLocation['lng'] != null;

          final LatLng? technicianPoint = hasTechnicianLocation
              ? LatLng(
                  (liveLocation['lat'] as num).toDouble(),
                  (liveLocation['lng'] as num).toDouble(),
                )
              : null;

          final double? distanceMeters = technicianPoint != null
              ? _distanceInMeters(clientPoint, technicianPoint)
              : null;

          _handleMapUpdates(
            clientPoint: clientPoint,
            technicianPoint: technicianPoint,
          );

          final List<LatLng> displayLinePoints =
              routePoints.isNotEmpty && technicianPoint != null
                  ? routePoints
                  : (technicianPoint != null
                      ? [clientPoint, technicianPoint]
                      : []);

          final markers = <Marker>[
            Marker(
              point: clientPoint,
              width: 56,
              height: 56,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.home_rounded,
                  color: Color(0xFF0E63B6),
                  size: 30,
                ),
              ),
            ),
          ];

          if (technicianPoint != null) {
            markers.add(
              Marker(
                point: technicianPoint,
                width: 60,
                height: 60,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF111827),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.handyman_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
              ),
            );
          }

          return Stack(
            children: [
              Positioned.fill(
                child: FlutterMap(
                  mapController: _mapController,
                  options: const MapOptions(
                    initialCenter: LatLng(31.2001, 29.9187),
                    initialZoom: 15,
                    interactionOptions: InteractionOptions(
                      flags: InteractiveFlag.all,
                      scrollWheelVelocity: 0.001,
                    ),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.example.sanay3i_app',
                      maxZoom: 19,
                    ),
                    if (displayLinePoints.isNotEmpty)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: displayLinePoints,
                            strokeWidth: 6,
                            color: const Color(0xFF0E63B6),
                          ),
                        ],
                      ),
                    MarkerLayer(markers: markers),
                  ],
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Container(
                        decoration: const BoxDecoration(
                          color: Color(0xCC111827),
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: Colors.white,
                            size: 30,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                right: 14,
                bottom: 310,
                child: FloatingActionButton.small(
                  heroTag: 'center_map_btn',
                  backgroundColor: Colors.white,
                  onPressed: () {
                    _centerMap(
                      clientPoint: clientPoint,
                      technicianPoint: technicianPoint,
                    );
                  },
                  child: const Icon(
                    Icons.center_focus_strong,
                    color: Color(0xFF111827),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  decoration: const BoxDecoration(
                    color: Color(0xFF111111),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x40000000),
                        blurRadius: 18,
                        offset: Offset(0, -4),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              width: 54,
                              height: 5,
                              decoration: BoxDecoration(
                                color: Colors.white24,
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            _arrivalStatusText(
                              status,
                              estimatedMinutes,
                              distanceMeters,
                            ),
                            style: const TextStyle(
                              fontSize: 30,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _statusSubtitle(status, estimatedMinutes),
                            style: const TextStyle(
                              fontSize: 16,
                              color: Colors.white70,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 18),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(50),
                            child: LinearProgressIndicator(
                              value: _progressValue(status),
                              minHeight: 6,
                              backgroundColor: Colors.white12,
                              valueColor: const AlwaysStoppedAnimation(
                                Color(0xFF6EA8FF),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          _buildSteps(status),
                          const SizedBox(height: 18),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: const Color(0xFF151515),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: Colors.white10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'تفاصيل الطلب',
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: Colors.white70,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  serviceName,
                                  style: const TextStyle(
                                    fontSize: 28,
                                    height: 1.2,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0D2C17),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Text(
                                        'Cash',
                                        style: TextStyle(
                                          color: Color(0xFF7EE787),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (routeDistanceKm != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white10,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          '${routeDistanceKm!.toStringAsFixed(1)} km',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    if (estimatedMinutes != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white10,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          '$estimatedMinutes min',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Container(
                                      width: 52,
                                      height: 52,
                                      decoration: BoxDecoration(
                                        color: Colors.white10,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: const Icon(
                                        Icons.person_outline,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            technicianName,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 16,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            clientArea,
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (technicianPhone != null &&
                                        technicianPhone.isNotEmpty)
                                      InkWell(
                                        onTap: () =>
                                            _makePhoneCall(technicianPhone),
                                        borderRadius: BorderRadius.circular(14),
                                        child: Container(
                                          width: 52,
                                          height: 52,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0E63B6),
                                            borderRadius:
                                                BorderRadius.circular(16),
                                          ),
                                          child: const Icon(
                                            Icons.call,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (_canCancelRequest(status))
                            Column(
                              children: [
                                SizedBox(
                                  width: double.infinity,
                                  height: 54,
                                  child: OutlinedButton.icon(
                                    onPressed: _isCancelling ? null : _cancelRequest,
                                    icon: _isCancelling
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.red,
                                            ),
                                          )
                                        : const Icon(Icons.close_rounded),
                                    label: Text(
                                      _isCancelling
                                          ? 'جاري الإلغاء...'
                                          : 'إلغاء الطلب',
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.redAccent,
                                      side: const BorderSide(
                                        color: Colors.redAccent,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),
                              ],
                            ),
                          if (routeError != null &&
                              routeError != 'Distance too large for route preview')
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.red.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.red.withOpacity(0.35),
                                ),
                              ),
                              child: Text(
                                routeError!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  color: Colors.black38,
                  child: const Text(
                    '© OpenStreetMap contributors',
                    style: TextStyle(fontSize: 11, color: Colors.white),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}