import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

class ClientRequestScreen extends StatefulWidget {
  const ClientRequestScreen({super.key});

  @override
  State<ClientRequestScreen> createState() => _ClientRequestScreenState();
}

class _ClientRequestScreenState extends State<ClientRequestScreen> {
  String? selectedCategory;
  String? selectedService;
  String? selectedArea;

  double? clientLat;
  double? clientLng;

  bool isLoading = false;
  bool isGettingLocation = false;

  final List<String> areaOptions = const [
    'ميامي',
    'سيدي بشر بحري',
    'سيدي بشر قبلي',
    'العصافرة بحري',
    'المندرة بحري',
    'أبو قير',
    'المعمورة الشاطئ',
    'سموحة',
    'مصطفى كامل',
    'كليوباترا',
    'رشدي',
    'جليم',
    'سان ستيفانو',
    'زيزينيا',
    'كفر عبده',
    'سبورتنج',
    'كامب شيزار',
    'محطة الرمل',
    'الشاطبي',
    'الأزاريطة',
    'باب شرق',
    'محرم بك',
    'الإبراهيمية',
    'المنشية',
    'البيطاش',
    'السيوف',
    'الورديان',
  ];

  final List<String> electricalServices = const [
    'انقطاع كهرباء داخلي',
    'شورت كهرباء',
    'تماس ماء مع الكهرباء',
    'ريحة شياط / سخونة لوحة الكهرباء',
    'سلك عاري / مقطوع',
  ];

  final List<String> plumbingServices = const [
    'رجوع صرف',
    'عطل سخان',
    'انفجار ماسورة',
    'تسريب شديد',
    'انسداد كامل',
  ];

  List<String> get availableServices {
    if (selectedCategory == 'electrician') return electricalServices;
    if (selectedCategory == 'plumber') return plumbingServices;
    return [];
  }

  double calculateDistanceKm({
    required double startLat,
    required double startLng,
    required double endLat,
    required double endLng,
  }) {
    const double earthRadiusKm = 6371;

    final double dLat = _degreesToRadians(endLat - startLat);
    final double dLng = _degreesToRadians(endLng - startLng);

    final double a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(_degreesToRadians(startLat)) *
            cos(_degreesToRadians(endLat)) *
            sin(dLng / 2) *
            sin(dLng / 2);

    final double c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadiusKm * c;
  }

  double _degreesToRadians(double degree) {
    return degree * pi / 180;
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: Color(0xFF9E9E9E),
        fontSize: 16,
      ),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFD7D7D7)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFD7D7D7)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF0E63B6), width: 1.4),
      ),
    );
  }

  Future<void> getCurrentLocation() async {
    setState(() {
      isGettingLocation = true;
    });

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enable location services')),
        );
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Location permission denied')),
        );
        return;
      }

      if (permission == LocationPermission.deniedForever) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Permission permanently denied. Enable from settings.',
            ),
          ),
        );
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      if (!mounted) return;

      setState(() {
        clientLat = position.latitude;
        clientLng = position.longitude;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Location loaded successfully')),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      if (!mounted) return;

      setState(() {
        isGettingLocation = false;
      });
    }
  }

  Future<void> createRequest() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) return;

    if (selectedCategory == null ||
        selectedService == null ||
        selectedArea == null ||
        clientLat == null ||
        clientLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please choose category, service, area, and use current location',
          ),
        ),
      );
      return;
    }

    setState(() {
      isLoading = true;
    });

    try {
      final requestRef = await FirebaseFirestore.instance
          .collection('requests')
          .add({
            'clientId': user.uid,
            'category': selectedCategory,
            'serviceType': selectedService,
            'status': 'searching',
            'clientClosed': false,
            'location': {'lat': clientLat, 'lng': clientLng},
            'clientArea': selectedArea,
            'createdAt': Timestamp.now(),
          });

      final techniciansSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'technician')
          .where('approvalStatus', isEqualTo: 'approved')
          .where('isAvailable', isEqualTo: true)
          .where('serviceType', isEqualTo: selectedCategory)
          .get();

      final List<Map<String, dynamic>> techniciansWithDistance = [];

      for (final doc in techniciansSnapshot.docs) {
        final data = doc.data();

        if (data['location'] == null) continue;

        final location = data['location'] as Map<String, dynamic>;
        final techLat = (location['lat'] as num?)?.toDouble();
        final techLng = (location['lng'] as num?)?.toDouble();

        if (techLat == null || techLng == null) continue;

        final distance = calculateDistanceKm(
          startLat: clientLat!,
          startLng: clientLng!,
          endLat: techLat,
          endLng: techLng,
        );

        techniciansWithDistance.add({
          'technicianId': doc.id,
          'distanceKm': distance,
        });
      }

      techniciansWithDistance.sort(
        (a, b) =>
            (a['distanceKm'] as double).compareTo(b['distanceKm'] as double),
      );

      final nearestTechnicians = techniciansWithDistance.take(5).toList();

      final batch = FirebaseFirestore.instance.batch();

      for (final technician in nearestTechnicians) {
        final offerRef = FirebaseFirestore.instance
            .collection('request_offers')
            .doc();

        batch.set(offerRef, {
          'requestId': requestRef.id,
          'technicianId': technician['technicianId'],
          'clientId': user.uid,
          'category': selectedCategory,
          'serviceType': selectedService,
          'status': 'pending',
          'createdAt': Timestamp.now(),
          'distanceKm': technician['distanceKm'],
          'requestLocation': {'lat': clientLat, 'lng': clientLng},
        });
      }

      await batch.commit();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Request created and sent to ${nearestTechnicians.length} nearest technician(s)',
          ),
        ),
      );

      Navigator.pop(context);
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      if (!mounted) return;

      setState(() {
        isLoading = false;
      });
    }
  }

  Widget _buildCategoryItem({
    required String title,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final color = selected ? const Color(0xFF0E63B6) : const Color(0xFF6E6E6E);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFEAF4FF) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: selected
                ? Border.all(color: const Color(0xFF0E63B6), width: 1.2)
                : null,
          ),
          child: Column(
            children: [
              Icon(icon, size: 34, color: color),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hasLocation = clientLat != null && clientLng != null;
    final LatLng mapCenter = hasLocation
        ? LatLng(clientLat!, clientLng!)
        : LatLng(30.0444, 31.2357);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F8),
        appBar: AppBar(
          backgroundColor: const Color(0xFFF3F4F8),
          elevation: 0,
          centerTitle: true,
          title: const Text(
            'عاجل',
            style: TextStyle(
              color: Color(0xFF1D1D1D),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          iconTheme: const IconThemeData(color: Color(0xFF1D1D1D)),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                height: 240,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: Colors.white,
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  children: [
                    FlutterMap(
                      options: MapOptions(
                        initialCenter: mapCenter,
                        initialZoom: hasLocation ? 14 : 5,
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.example.sanay3i_app',
                        ),
                        if (hasLocation)
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: LatLng(clientLat!, clientLng!),
                                width: 50,
                                height: 50,
                                child: const Icon(
                                  Icons.location_on,
                                  size: 42,
                                  color: Color(0xFF0E63B6),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                    Positioned(
                      right: 12,
                      bottom: 12,
                      left: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.92),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          hasLocation
                              ? 'تم تحديد موقعك الحالي بنجاح'
                              : 'حدد موقعك الحالي لإكمال الطلب',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF333333),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F8),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    _buildCategoryItem(
                      title: 'سباكة',
                      icon: Icons.plumbing_outlined,
                      selected: selectedCategory == 'plumber',
                      onTap: () {
                        setState(() {
                          selectedCategory = 'plumber';
                          selectedService = null;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryItem(
                      title: 'كهرباء',
                      icon: Icons.electrical_services_outlined,
                      selected: selectedCategory == 'electrician',
                      onTap: () {
                        setState(() {
                          selectedCategory = 'electrician';
                          selectedService = null;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryItem(
                      title: 'نجارة',
                      icon: Icons.handyman_outlined,
                      selected: false,
                      onTap: () {},
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: DropdownButtonFormField<String>(
                  value: selectedService,
                  decoration: _inputDecoration('اختر الخدمة'),
                  items: availableServices
                      .map(
                        (service) => DropdownMenuItem(
                          value: service,
                          child: Text(service),
                        ),
                      )
                      .toList(),
                  onChanged: selectedCategory == null
                      ? null
                      : (value) {
                          setState(() {
                            selectedService = value;
                          });
                        },
                ),
              ),

              const SizedBox(height: 14),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: DropdownButtonFormField<String>(
                  value: selectedArea,
                  decoration: _inputDecoration('اختر المنطقة'),
                  items: areaOptions
                      .map(
                        (area) => DropdownMenuItem(
                          value: area,
                          child: Text(area),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    setState(() {
                      selectedArea = value;
                    });
                  },
                ),
              ),

              const SizedBox(height: 14),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: isGettingLocation ? null : getCurrentLocation,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEAF4FF),
                      foregroundColor: const Color(0xFF0E63B6),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: isGettingLocation
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location),
                    label: Text(
                      isGettingLocation
                          ? 'جاري تحديد الموقع...'
                          : hasLocation
                              ? 'تم تحديد الموقع'
                              : 'استخدم موقعي الحالي',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 18),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton(
                    onPressed: isLoading ? null : createRequest,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0E63B6),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: isLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.4,
                            ),
                          )
                        : const Text(
                            'اطلب الخدمة',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}