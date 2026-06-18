import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:sanay3i_app/features/client/client_request_screen.dart';
import 'package:sanay3i_app/features/client/client_tracking_map_screen.dart';
import 'package:sanay3i_app/features/invoice/invoice_screen.dart';
import 'package:sanay3i_app/features/splash/splash_screen.dart';

class ClientHomeScreen extends StatefulWidget {
  const ClientHomeScreen({super.key});

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen> {
  String? selectedCategory;
  final TextEditingController searchController = TextEditingController();

  bool isClosingRequest = false;
  String? _autoOpenedScreenKey;

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<void> logout(BuildContext context) async {
    await FirebaseAuth.instance.signOut();

    if (!mounted) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const SplashScreen()),
    );
  }

  void _maybeOpenNextScreen(DocumentSnapshot requestDoc) {
    final data = requestDoc.data() as Map<String, dynamic>;
    final String status = (data['status'] ?? '').toString();
    final bool hasInvoice =
        data['hasInvoice'] == true && data['invoice'] is Map<String, dynamic>;

    final shouldOpenTracking = status == 'matched' ||
        status == 'on_the_way' ||
        status == 'arrived' ||
        status == 'in_progress';

    final shouldOpenInvoice = status == 'completed' && hasInvoice;

    if (!shouldOpenTracking && !shouldOpenInvoice) return;

    final targetKey = shouldOpenInvoice
        ? 'invoice_${requestDoc.id}'
        : 'tracking_${requestDoc.id}';

    if (_autoOpenedScreenKey == targetKey) return;

    _autoOpenedScreenKey = targetKey;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      if (shouldOpenInvoice) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => InvoiceScreen(
              requestId: requestDoc.id,
              requestData: data,
              userRole: 'client',
            ),
          ),
        );
        return;
      }

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ClientTrackingMapScreen(
            requestId: requestDoc.id,
          ),
        ),
      );
    });
  }

  String getArabicCategory(String? category) {
    switch (category) {
      case 'electrician':
        return 'كهرباء';
      case 'plumber':
        return 'سباكة';
      default:
        return category ?? '-';
    }
  }

  String getAreaLevelText(String? level) {
    switch (level) {
      case 'high':
        return 'راقية';
      case 'medium':
        return 'متوسطة';
      case 'low':
        return 'عادية';
      default:
        return level ?? '-';
    }
  }

  String getDistanceCategoryText(String? distance) {
    switch (distance) {
      case 'near':
        return 'قريبة';
      case 'medium':
        return 'متوسطة';
      case 'far':
        return 'بعيدة';
      default:
        return distance ?? '-';
    }
  }

  Future<void> cancelRequest(String docId) async {
    await FirebaseFirestore.instance.collection('requests').doc(docId).update({
      'status': 'cancelled',
    });

    final offersSnapshot = await FirebaseFirestore.instance
        .collection('request_offers')
        .where('requestId', isEqualTo: docId)
        .where('status', isEqualTo: 'pending')
        .get();

    final batch = FirebaseFirestore.instance.batch();

    for (final doc in offersSnapshot.docs) {
      batch.update(doc.reference, {'status': 'rejected'});
    }

    await batch.commit();

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text("Request Cancelled")));
  }

  Future<void> closeCompletedRequest(String docId) async {
    setState(() {
      isClosingRequest = true;
    });

    try {
      await FirebaseFirestore.instance.collection('requests').doc(docId).update(
        {'clientClosed': true},
      );

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Request closed")));
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error: $e")));
    } finally {
      if (!mounted) return;

      setState(() {
        isClosingRequest = false;
      });
    }
  }

  String getStatusText(String status) {
    switch (status) {
      case 'searching':
        return 'Searching for technician...';
      case 'matched':
        return 'Technician Found';
      case 'on_the_way':
        return 'Technician On The Way';
      case 'arrived':
        return 'Technician Arrived';
      case 'in_progress':
        return 'Work In Progress';
      case 'completed':
        return 'Service Completed';
      default:
        return status;
    }
  }

  Widget _buildTopCategoryCard({
    required String title,
    required IconData icon,
    required bool selected,
    required VoidCallback? onTap,
    bool disabled = false,
    String? subtitle,
    Color iconColor = const Color(0xFF0E63B6),
  }) {
    final borderColor = selected
        ? const Color(0xFFD62828)
        : const Color(0xFFE9E9E9);

    return GestureDetector(
      onTap: disabled ? null : onTap,
      child: Container(
        height: 108,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: borderColor,
            width: selected ? 3 : 1.2,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 34,
              color: disabled ? Colors.grey.shade300 : iconColor,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: disabled ? Colors.grey.shade400 : Colors.black87,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: disabled ? Colors.grey.shade400 : Colors.grey.shade600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTechnicianCard({
    required String name,
    required String job,
    required String area,
  }) {
    return Container(
      width: 102,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F8),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.person_outline, size: 22),
          ),
          const SizedBox(height: 8),
          Text(
            name,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            job,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11.5, color: Colors.black87),
          ),
          const SizedBox(height: 3),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: 15,
                color: Color(0xFF4B59F7),
              ),
              Flexible(
                child: Text(
                  area,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF4B59F7),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tabButton({
    required String title,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: selected ? const Color(0xFF0E63B6) : Colors.black87,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget buildCreateRequestUI(User user) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        color: const Color(0xFFF3F4F8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.topRight,
                child: Image.asset(
                  'assets/images/osta_logo.png',
                  width: 110,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.92,
                children: [
                  _buildTopCategoryCard(
                    title: 'عاجل',
                    icon: Icons.timer_outlined,
                    selected: false,
                    iconColor: const Color(0xFF1967FF),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ClientRequestScreen(),
                        ),
                      );
                    },
                  ),
                  _buildTopCategoryCard(
                    title: 'سباكة',
                    icon: Icons.plumbing_outlined,
                    selected: selectedCategory == 'plumber',
                    subtitle: '(coming soon)',
                    onTap: () {
                      setState(() {
                        selectedCategory = 'plumber';
                      });
                    },
                  ),
                  _buildTopCategoryCard(
                    title: 'كهرباء',
                    icon: Icons.electrical_services_outlined,
                    selected: selectedCategory == 'electrician',
                    subtitle: '(coming soon)',
                    onTap: () {
                      setState(() {
                        selectedCategory = 'electrician';
                      });
                    },
                  ),
                  _buildTopCategoryCard(
                    title: 'الموبيتال',
                    icon: Icons.chair_outlined,
                    selected: false,
                    disabled: true,
                    onTap: null,
                  ),
                  _buildTopCategoryCard(
                    title: 'نجارة',
                    icon: Icons.handyman_outlined,
                    selected: false,
                    disabled: true,
                    onTap: null,
                  ),
                  _buildTopCategoryCard(
                    title: 'نقاش',
                    icon: Icons.format_paint_outlined,
                    selected: false,
                    disabled: true,
                    onTap: null,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Text(
                'احجز كشف',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: searchController,
                decoration: InputDecoration(
                  hintText: 'ابحث بالتخصص، اسم الفني',
                  hintStyle: const TextStyle(color: Color(0xFFB0B0B0)),
                  suffixIcon: const Icon(Icons.search, color: Colors.black54),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 15,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFD8D8D8)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFD8D8D8)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFF0E63B6),
                      width: 1.3,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'الفنيين الاكثر اختيارا',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDEFF3),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFD8DCE2)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _tabButton(
                        title: 'الكل',
                        selected: selectedCategory == null,
                        onTap: () {
                          setState(() {
                            selectedCategory = null;
                          });
                        },
                      ),
                    ),
                    Expanded(
                      child: _tabButton(
                        title: 'سباكة',
                        selected: selectedCategory == 'plumber',
                        onTap: () {
                          setState(() {
                            selectedCategory = 'plumber';
                          });
                        },
                      ),
                    ),
                    Expanded(
                      child: _tabButton(
                        title: 'كهرباء',
                        selected: selectedCategory == 'electrician',
                        onTap: () {
                          setState(() {
                            selectedCategory = 'electrician';
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _buildTechnicianCard(
                    name: 'محمد احمد',
                    job: 'فني كهربائي',
                    area: 'سيدي بشر',
                  ),
                  _buildTechnicianCard(
                    name: 'محمد احمد',
                    job: 'فني كهربائي',
                    area: 'سيدي بشر',
                  ),
                  _buildTechnicianCard(
                    name: 'محمد احمد',
                    job: 'فني سباكة',
                    area: 'سموحة',
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                'مرحبا ${user.email}',
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.black54,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildInvoicePreviewCard(DocumentSnapshot requestDoc) {
    final data = requestDoc.data() as Map<String, dynamic>;
    final invoice = data['invoice'] as Map<String, dynamic>?;

    if (invoice == null) return const SizedBox.shrink();

    final predictedPrice = invoice['predictedPrice'];
    final durationHours = invoice['durationHours'];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.shade300),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.receipt_long_rounded, size: 24),
              SizedBox(width: 10),
              Text(
                'Invoice Ready',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _infoRow('Service', invoice['serviceType']?.toString() ?? '-'),
          _infoRow(
            'Estimated Price',
            predictedPrice == null
                ? 'Pending AI Price'
                : '${predictedPrice.toString()} EGP',
          ),
          _infoRow(
            'Duration',
            durationHours == null ? '-' : '${durationHours.toString()} hour(s)',
          ),
          _infoRow(
            'Distance',
            getDistanceCategoryText(invoice['distanceCategory']?.toString()),
          ),
          _infoRow(
            'Area Level',
            getAreaLevelText(invoice['areaLevel']?.toString()),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.visibility_outlined),
              label: const Text('View Invoice'),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => InvoiceScreen(
                      requestId: requestDoc.id,
                      requestData: data,
                      userRole: 'client',
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget buildRequestStatusUI(DocumentSnapshot requestDoc) {
    final data = requestDoc.data() as Map<String, dynamic>;
    final String status = (data['status'] ?? '').toString();
    final bool hasInvoice =
        data['hasInvoice'] == true && data['invoice'] is Map<String, dynamic>;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'الطلب الحالي',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (data['category'] != null)
                      _infoRow(
                        'القسم',
                        getArabicCategory(data['category']?.toString()),
                      ),
                    _infoRow('الخدمة', data['serviceType']?.toString() ?? '-'),
                    if (data['clientArea'] != null)
                      _infoRow(
                        'المنطقة',
                        data['clientArea']?.toString() ?? '-',
                      ),
                    _infoRow('الحالة', getStatusText(status)),
                    if (data['technicianName'] != null)
                      _infoRow(
                        'الفني',
                        data['technicianName']?.toString() ?? '-',
                      ),
                  ],
                ),
              ),
              if (status == 'completed' && hasInvoice)
                buildInvoicePreviewCard(requestDoc),
              const SizedBox(height: 20),
              if (status == 'searching')
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => cancelRequest(requestDoc.id),
                    child: const Text(
                      'إلغاء الطلب',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              if (status == 'completed')
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton(
                    onPressed: isClosingRequest
                        ? null
                        : () => closeCompletedRequest(requestDoc.id),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF111827),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: isClosingRequest
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.4,
                            ),
                          )
                        : const Text(
                            'إنهاء',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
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

  static Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser!;

    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F8),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF3F4F8),
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const Text(
          "Client Home",
          style: TextStyle(color: Colors.black),
        ),
        actions: [
          IconButton(
            onPressed: () => logout(context),
            icon: const Icon(Icons.logout, color: Colors.black),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('requests')
            .where('clientId', isEqualTo: user.uid)
            .where('clientClosed', isEqualTo: false)
            .where(
              'status',
              whereIn: [
                'searching',
                'matched',
                'on_the_way',
                'arrived',
                'in_progress',
                'completed',
              ],
            )
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }

          if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
            final requestDoc = snapshot.data!.docs.first;
            _maybeOpenNextScreen(requestDoc);
            return buildRequestStatusUI(requestDoc);
          }

          _autoOpenedScreenKey = null;
          return buildCreateRequestUI(user);
        },
      ),
    );
  }
}