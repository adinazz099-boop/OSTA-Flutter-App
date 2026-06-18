import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:sanay3i_app/features/invoice/invoice_screen.dart';
import 'package:sanay3i_app/features/technician/technician_requests_screen.dart';
import 'package:sanay3i_app/features/technician/technician_tracking_screen.dart';

class TechnicianJobScreen extends StatefulWidget {
  final String requestId;

  const TechnicianJobScreen({
    super.key,
    required this.requestId,
  });

  @override
  State<TechnicianJobScreen> createState() => _TechnicianJobScreenState();
}

class _TechnicianJobScreenState extends State<TechnicianJobScreen> {
  bool isLoading = false;

  StreamSubscription<Position>? _positionStreamSubscription;
  String? _trackingRequestId;

  static const String predictApiUrl =
      'https://web-production-49f99.up.railway.app/predict';

  Future<bool> _ensureLocationReady() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enable location services')),
        );
      }
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Location permission denied')),
        );
      }
      return false;
    }

    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Location permission permanently denied. Enable it from settings.',
            ),
          ),
        );
      }
      return false;
    }

    return true;
  }

  Future<void> startLiveTracking(String requestId) async {
    if (_trackingRequestId == requestId &&
        _positionStreamSubscription != null) {
      return;
    }

    final isReady = await _ensureLocationReady();
    if (!isReady) return;

    await stopLiveTracking();
    _trackingRequestId = requestId;

    try {
      final currentPosition = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      await FirebaseFirestore.instance
          .collection('requests')
          .doc(requestId)
          .update({
        'technicianLiveLocation': {
          'lat': currentPosition.latitude,
          'lng': currentPosition.longitude,
          'updatedAt': Timestamp.now(),
        },
      });

      _positionStreamSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen((Position position) async {
        if (_trackingRequestId == null) return;

        try {
          await FirebaseFirestore.instance
              .collection('requests')
              .doc(_trackingRequestId)
              .update({
            'technicianLiveLocation': {
              'lat': position.latitude,
              'lng': position.longitude,
              'updatedAt': Timestamp.now(),
            },
          });
        } catch (_) {}
      });
    } catch (e) {
      await stopLiveTracking();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Live tracking error: $e')),
      );
    }
  }

  Future<void> stopLiveTracking() async {
    await _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;
    _trackingRequestId = null;
  }

  String _getTimeOfRequestFromTimestamp(Timestamp timestamp) {
    final hour = timestamp.toDate().hour;

    if (hour >= 3 && hour < 8) {
      return 'وقت الفجر';
    } else if (hour >= 8 && hour < 18) {
      return 'وقت الذروة';
    } else {
      return 'وقت بليل';
    }
  }

  double _getDurationHours({
    required Timestamp? workStartedAt,
    required Timestamp? completedAt,
  }) {
    if (workStartedAt == null || completedAt == null) return 1.0;

    final start = workStartedAt.toDate();
    final end = completedAt.toDate();
    final minutes = end.difference(start).inMinutes;

    if (minutes <= 0) return 1.0;

    return double.parse((minutes / 60).toStringAsFixed(2));
  }

  Future<void> generateInvoice(String requestId) async {
    final requestRef =
        FirebaseFirestore.instance.collection('requests').doc(requestId);

    try {
      final snapshot = await requestRef.get();

      if (!snapshot.exists) return;

      final data = snapshot.data() as Map<String, dynamic>;

      final String? serviceType = data['serviceType']?.toString();
      final String? areaLevel = data['areaLevel']?.toString() ?? 'medium';
      final String? distanceCategory =
          data['distanceCategory']?.toString() ?? 'medium';
      final Timestamp? createdAt = data['createdAt'] as Timestamp?;
      final Timestamp? workStartedAt = data['workStartedAt'] as Timestamp?;
      final Timestamp? completedAt = data['completedAt'] as Timestamp?;

      if (serviceType == null || createdAt == null) {
        await requestRef.update({
          'invoiceError': 'Missing required AI invoice fields',
        });
        return;
      }

      final body = {
        'service_type': serviceType,
        'time_of_request': _getTimeOfRequestFromTimestamp(createdAt),
        'area_level': areaLevel,
        'distance': distanceCategory,
        'duration_hours': _getDurationHours(
          workStartedAt: workStartedAt,
          completedAt: completedAt,
        ),
      };

      final response = await http
          .post(
            Uri.parse(predictApiUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 45));

      if (response.statusCode != 200) {
        await requestRef.update({
          'invoiceError': 'API error ${response.statusCode}: ${response.body}',
          'invoiceRequestBody': body,
        });
        return;
      }

      final decoded = jsonDecode(response.body);

      num? predictedPrice;
      if (decoded is Map<String, dynamic>) {
        if (decoded['predicted_price'] is num) {
          predictedPrice = decoded['predicted_price'] as num;
        } else if (decoded['prediction'] is num) {
          predictedPrice = decoded['prediction'] as num;
        } else if (decoded['price'] is num) {
          predictedPrice = decoded['price'] as num;
        } else if (decoded['estimated_price'] is num) {
          predictedPrice = decoded['estimated_price'] as num;
        }
      }

      await requestRef.update({
        'invoice': {
          'serviceType': serviceType,
          'timeOfRequest': body['time_of_request'],
          'areaLevel': areaLevel,
          'distanceCategory': distanceCategory,
          'durationHours': body['duration_hours'],
          'predictedPrice': predictedPrice,
          'rawResponse': decoded,
          'generatedAt': Timestamp.now(),
        },
        'hasInvoice': true,
        'invoiceError': FieldValue.delete(),
      });
    } catch (e) {
      try {
        final snapshot = await requestRef.get();
        final data = snapshot.data();

        if (data != null) {
          final String serviceType = data['serviceType']?.toString() ?? '-';
          final String areaLevel = data['areaLevel']?.toString() ?? 'medium';
          final String distanceCategory =
              data['distanceCategory']?.toString() ?? 'medium';
          final Timestamp? createdAt = data['createdAt'] as Timestamp?;
          final Timestamp? workStartedAt = data['workStartedAt'] as Timestamp?;
          final Timestamp? completedAt = data['completedAt'] as Timestamp?;

          await requestRef.update({
            'invoice': {
              'serviceType': serviceType,
              'timeOfRequest': createdAt != null
                  ? _getTimeOfRequestFromTimestamp(createdAt)
                  : '-',
              'areaLevel': areaLevel,
              'distanceCategory': distanceCategory,
              'durationHours': _getDurationHours(
                workStartedAt: workStartedAt,
                completedAt: completedAt,
              ),
              'predictedPrice': null,
              'generatedAt': Timestamp.now(),
              'fallback': true,
            },
            'hasInvoice': true,
            'invoiceError': e.toString(),
          });
        } else {
          await requestRef.update({'invoiceError': e.toString()});
        }
      } catch (_) {}
    }
  }

  Future<void> updateStatus(String status) async {
    setState(() {
      isLoading = true;
    });

    try {
      final updateData = <String, dynamic>{'status': status};

      if (status == 'in_progress') {
        updateData['workStartedAt'] = Timestamp.now();
      }

      if (status == 'completed') {
        updateData['completedAt'] = Timestamp.now();
      }

      await FirebaseFirestore.instance
          .collection('requests')
          .doc(widget.requestId)
          .update(updateData);

      if (status == 'on_the_way' ||
          status == 'arrived' ||
          status == 'in_progress') {
        await startLiveTracking(widget.requestId);
      }

      if (status == 'completed') {
        await stopLiveTracking();

        await FirebaseFirestore.instance
            .collection('requests')
            .doc(widget.requestId)
            .update({
          'technicianLiveLocation': FieldValue.delete(),
        });

        await generateInvoice(widget.requestId);

        final requestSnapshot = await FirebaseFirestore.instance
            .collection('requests')
            .doc(widget.requestId)
            .get();

        final requestData = requestSnapshot.data() ?? <String, dynamic>{};

        if (!mounted) return;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => InvoiceScreen(
              requestId: widget.requestId,
              requestData: requestData,
              userRole: 'technician',
            ),
          ),
        );
        return;
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تحديث الحالة')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  String getStatusText(String status) {
    switch (status) {
      case 'matched':
        return 'تم قبول الطلب';
      case 'on_the_way':
        return 'في الطريق';
      case 'arrived':
        return 'تم الوصول';
      case 'in_progress':
        return 'جاري العمل';
      case 'completed':
        return 'تم إنهاء الخدمة';
      default:
        return status;
    }
  }

  double getProgress(String status) {
    switch (status) {
      case 'matched':
        return 0.20;
      case 'on_the_way':
        return 0.45;
      case 'arrived':
        return 0.65;
      case 'in_progress':
        return 0.82;
      case 'completed':
        return 1.0;
      default:
        return 0.10;
    }
  }

  Widget buildMainButton({
    required String text,
    required VoidCallback onPressed,
    Color color = const Color(0xFF0E63B6),
  }) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2.2,
                ),
              )
            : Text(
                text,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
      ),
    );
  }

  Widget buildInfoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontSize: 14,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildActionButton(String status) {
    if (status == 'matched') {
      return buildMainButton(
        text: 'في الطريق',
        onPressed: () => updateStatus('on_the_way'),
      );
    }

    if (status == 'on_the_way') {
      return buildMainButton(
        text: 'وصلت',
        onPressed: () => updateStatus('arrived'),
      );
    }

    if (status == 'arrived') {
      return buildMainButton(
        text: 'ابدأ العمل',
        onPressed: () => updateStatus('in_progress'),
      );
    }

    if (status == 'in_progress') {
      return buildMainButton(
        text: 'إنهاء الخدمة',
        color: const Color(0xFF111827),
        onPressed: () => updateStatus('completed'),
      );
    }

    return const SizedBox.shrink();
  }

  @override
  void dispose() {
    _positionStreamSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F8),
        appBar: AppBar(
          backgroundColor: const Color(0xFFF3F4F8),
          elevation: 0,
          centerTitle: true,
          title: const Text(
            'تفاصيل الطلب',
            style: TextStyle(color: Colors.black),
          ),
          iconTheme: const IconThemeData(color: Colors.black),
        ),
        body: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance
              .collection('requests')
              .doc(widget.requestId)
              .snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            if (!snapshot.data!.exists) {
              return const Center(child: Text('الطلب غير موجود'));
            }

            final data = snapshot.data!.data() as Map<String, dynamic>;
            final status = data['status']?.toString() ?? '';
            final location = data['location'] as Map<String, dynamic>?;

            final double? clientLat = (location?['lat'] as num?)?.toDouble();
            final double? clientLng = (location?['lng'] as num?)?.toDouble();

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      children: [
                        Text(
                          getStatusText(status),
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 18),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(30),
                          child: LinearProgressIndicator(
                            value: getProgress(status),
                            minHeight: 7,
                            backgroundColor: Colors.grey.shade300,
                            valueColor: const AlwaysStoppedAnimation(
                              Color(0xFF0E63B6),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      children: [
                        buildInfoRow(
                          'الخدمة',
                          data['serviceType']?.toString() ?? '-',
                        ),
                        buildInfoRow(
                          'اسم العميل',
                          data['clientName']?.toString() ?? '-',
                        ),
                        buildInfoRow(
                          'المنطقة',
                          data['clientArea']?.toString() ?? '-',
                        ),
                        buildInfoRow(
                          'الحالة',
                          getStatusText(status),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (clientLat != null &&
                      clientLng != null &&
                      status != 'completed')
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => TechnicianTrackingScreen(
                                requestId: widget.requestId,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.navigation_outlined),
                        label: const Text(
                          'عرض الطريق',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0E63B6),
                          side: const BorderSide(color: Color(0xFF0E63B6)),
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                  if (status != 'completed') buildActionButton(status),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}