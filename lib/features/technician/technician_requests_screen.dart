import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:sanay3i_app/features/technician/technician_home_screen.dart';
import 'package:sanay3i_app/features/technician/technician_job_screen.dart';

class TechnicianRequestsScreen extends StatefulWidget {
  const TechnicianRequestsScreen({super.key});

  @override
  State<TechnicianRequestsScreen> createState() =>
      _TechnicianRequestsScreenState();
}

class _TechnicianRequestsScreenState extends State<TechnicianRequestsScreen> {
  String technicianId = '';
  String technicianName = '';
  String serviceType = '';
  bool isLoading = true;
  bool isActionLoading = false;

  @override
  void initState() {
    super.initState();
    loadTechnicianData();
  }

  Future<void> loadTechnicianData() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      final data = doc.data();

      if (!mounted) return;

      setState(() {
        technicianId = user.uid;
        technicianName = data?['name'] ?? '';
        serviceType =
            data?['category']?.toString() ??
            data?['serviceType']?.toString() ??
            '';
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        isLoading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error loading data: $e')),
      );
    }
  }

  String serviceTypeArabic(String type) {
    switch (type) {
      case 'electrician':
        return 'كهرباء';
      case 'plumber':
        return 'سباكة';
      default:
        return type;
    }
  }

  Future<void> acceptOffer(
    String offerId,
    Map<String, dynamic> offerData,
  ) async {
    if (technicianId.isEmpty) return;

    setState(() {
      isActionLoading = true;
    });

    try {
      final requestId = offerData['requestId']?.toString();

      if (requestId == null || requestId.isEmpty) {
        throw Exception('Missing requestId');
      }

      final requestRef =
          FirebaseFirestore.instance.collection('requests').doc(requestId);

      final offerRef =
          FirebaseFirestore.instance.collection('request_offers').doc(offerId);

      final requestSnapshot = await requestRef.get();

      if (!requestSnapshot.exists) {
        throw Exception('Request not found');
      }

      final requestData = requestSnapshot.data() as Map<String, dynamic>;
      final requestStatus = requestData['status']?.toString() ?? '';

      if (requestStatus != 'searching') {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم قبول الطلب بواسطة فني آخر')),
        );
        return;
      }

      final batch = FirebaseFirestore.instance.batch();

      batch.update(requestRef, {
        'status': 'matched',
        'technicianId': technicianId,
        'technicianName': technicianName,
        'matchedAt': Timestamp.now(),
      });

      batch.update(offerRef, {
        'status': 'accepted',
      });

      batch.update(
        FirebaseFirestore.instance.collection('users').doc(technicianId),
        {
          'isAvailable': false,
        },
      );

      final otherOffers = await FirebaseFirestore.instance
          .collection('request_offers')
          .where('requestId', isEqualTo: requestId)
          .where('status', isEqualTo: 'pending')
          .get();

      for (final doc in otherOffers.docs) {
        if (doc.id != offerId) {
          batch.update(doc.reference, {'status': 'rejected'});
        }
      }

      await batch.commit();

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => TechnicianJobScreen(
            requestId: requestId,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error accepting request: $e')),
      );
    } finally {
      if (!mounted) return;

      setState(() {
        isActionLoading = false;
      });
    }
  }

  Future<void> rejectOffer(String offerId) async {
    setState(() {
      isActionLoading = true;
    });

    try {
      await FirebaseFirestore.instance
          .collection('request_offers')
          .doc(offerId)
          .update({
        'status': 'rejected',
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error rejecting request: $e')),
      );
    } finally {
      if (!mounted) return;

      setState(() {
        isActionLoading = false;
      });
    }
  }

  Widget buildInfoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontSize: 13,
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

  Widget offerCard(
    String offerId,
    Map<String, dynamic> data,
  ) {
    final service = data['serviceType']?.toString() ?? '-';
    final distanceKm = data['distanceKm'];
    final requestId = data['requestId']?.toString() ?? '-';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          buildInfoRow('الخدمة', service),
          buildInfoRow('رقم الطلب', requestId),
          buildInfoRow(
            'المسافة',
            distanceKm == null ? '-' : '${distanceKm.toString()} km',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: isActionLoading
                      ? null
                      : () => rejectOffer(offerId),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF111827),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text(
                    'رفض',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: isActionLoading
                      ? null
                      : () => acceptOffer(offerId, data),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0E63B6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text(
                    'قبول الطلب',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget offlineCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: const Text(
        'أنت غير متصل الآن. ارجع واضغط ابدأ لاستقبال الطلبات.',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 18,
          height: 1.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF111827),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F8),
        appBar: AppBar(
          backgroundColor: const Color(0xFFF3F4F8),
          elevation: 0,
          centerTitle: true,
          title: const Text(
            'الطلبات',
            style: TextStyle(color: Colors.black),
          ),
          leading: IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new,
              color: Colors.black,
            ),
            onPressed: () {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (_) => const TechnicianHomeScreen(),
                ),
              );
            },
          ),
        ),
        body: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .doc(technicianId)
              .snapshots(),
          builder: (context, userSnapshot) {
            if (!userSnapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(),
              );
            }

            final userData =
                userSnapshot.data!.data() as Map<String, dynamic>? ?? {};

            final bool isAvailable = userData['isAvailable'] == true;

            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'أهلاً $technicianName',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'الحالة الحالية: ${isAvailable ? "متصل" : "غير متصل"} - ${serviceTypeArabic(serviceType)}',
                    style: const TextStyle(
                      fontSize: 15,
                      color: Color(0xFF6B7280),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (!isAvailable)
                    offlineCard()
                  else
                    Expanded(
                      child: StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance
                            .collection('request_offers')
                            .where('technicianId', isEqualTo: technicianId)
                            .where('status', isEqualTo: 'pending')
                            .snapshots(),
                        builder: (context, snapshot) {
                          if (!snapshot.hasData) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }

                          final docs = snapshot.data!.docs;

                          if (docs.isEmpty) {
                            return const Center(
                              child: Text(
                                'لا توجد طلبات حالياً',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            );
                          }

                          return ListView.builder(
                            itemCount: docs.length,
                            itemBuilder: (context, index) {
                              final doc = docs[index];
                              final data = doc.data() as Map<String, dynamic>;

                              return offerCard(doc.id, data);
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}