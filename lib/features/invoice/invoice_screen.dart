import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:sanay3i_app/features/client/client_home_screen.dart';
import 'package:sanay3i_app/features/technician/technician_home_screen.dart';

class InvoiceScreen extends StatefulWidget {
  final String requestId;
  final Map<String, dynamic> requestData;
  final String userRole;

  const InvoiceScreen({
    super.key,
    required this.requestId,
    required this.requestData,
    required this.userRole,
  });

  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  bool isSubmittingReview = false;
  int selectedStars = 0;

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

  String getRoleText() {
    return widget.userRole == 'technician'
        ? 'نسخة الفني'
        : 'نسخة العميل';
  }

  String formatDate(dynamic value) {
    if (value is Timestamp) {
      final date = value.toDate();

      return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}   '
          '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    }

    return '-';
  }

  Future<void> openRatingDialog() async {
    int dialogSelectedRating = 5;
    final commentController = TextEditingController();

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
                title: const Text(
                  'قيم الفني',
                  textAlign: TextAlign.center,
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'كيف كانت تجربتك؟',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment:
                            MainAxisAlignment.center,
                        children: List.generate(5, (index) {
                          final starIndex = index + 1;

                          return IconButton(
                            onPressed: () {
                              setDialogState(() {
                                dialogSelectedRating =
                                    starIndex;
                              });
                            },
                            icon: Icon(
                              starIndex <=
                                      dialogSelectedRating
                                  ? Icons.star_rounded
                                  : Icons
                                      .star_border_rounded,
                              color: const Color(
                                0xFFF7C948,
                              ),
                              size: 36,
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: commentController,
                        maxLines: 4,
                        decoration: InputDecoration(
                          labelText:
                              'تعليقك (اختياري)',
                          hintText:
                              'اكتب رأيك هنا',
                          border:
                              OutlineInputBorder(
                            borderRadius:
                                BorderRadius
                                    .circular(16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: isSubmittingReview
                        ? null
                        : () => Navigator.pop(
                              dialogContext,
                            ),
                    child: const Text(
                      'إلغاء',
                    ),
                  ),
                  ElevatedButton(
                    onPressed: isSubmittingReview
                        ? null
                        : () async {
                            Navigator.pop(
                                dialogContext);

                            setState(() {
                              selectedStars =
                                  dialogSelectedRating;
                            });

                            await submitReview(
                              rating:
                                  dialogSelectedRating,
                              comment:
                                  commentController
                                      .text
                                      .trim(),
                            );
                          },
                    style:
                        ElevatedButton.styleFrom(
                      backgroundColor:
                          const Color(
                        0xFF0E63B6,
                      ),
                      foregroundColor:
                          Colors.white,
                      shape:
                          RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius
                                .circular(14),
                      ),
                    ),
                    child: const Text(
                      'إرسال',
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );

    commentController.dispose();
  }

  Future<void> submitReview({
    required int rating,
    required String comment,
  }) async {
    final requestId = widget.requestId;
    final clientId =
        widget.requestData['clientId']?.toString();
    final technicianId =
        widget.requestData['technicianId']
            ?.toString();

    if (clientId == null ||
        technicianId == null) {
      return;
    }

    setState(() {
      isSubmittingReview = true;
    });

    try {
      final requestRef = FirebaseFirestore
          .instance
          .collection('requests')
          .doc(requestId);

      final technicianRef =
          FirebaseFirestore.instance
              .collection('users')
              .doc(technicianId);

      final reviewRef =
          FirebaseFirestore.instance
              .collection('reviews')
              .doc();

      await FirebaseFirestore.instance
          .runTransaction(
        (transaction) async {
          final requestSnapshot =
              await transaction
                  .get(requestRef);

          final technicianSnapshot =
              await transaction
                  .get(technicianRef);

          final requestData =
              requestSnapshot.data()
                  as Map<String, dynamic>;

          if (requestData['hasReview'] ==
              true) {
            throw Exception(
              'Already reviewed',
            );
          }

          final technicianData =
              technicianSnapshot.data() ??
                  {};

          final oldAverage =
              (technicianData[
                              'ratingAverage']
                          as num?)
                      ?.toDouble() ??
                  0.0;

          final oldCount =
              (technicianData[
                          'ratingCount']
                      as num?)
                  ?.toInt() ??
              0;

          final newCount =
              oldCount + 1;

          final newAverage =
              ((oldAverage *
                          oldCount) +
                      rating) /
                  newCount;

          transaction.set(reviewRef, {
            'requestId': requestId,
            'clientId': clientId,
            'technicianId':
                technicianId,
            'rating': rating,
            'comment': comment,
            'createdAt':
                Timestamp.now(),
          });

          transaction.update(
              requestRef, {
            'hasReview': true,
            'reviewId':
                reviewRef.id,
          });

          transaction.update(
              technicianRef, {
            'ratingAverage':
                double.parse(
              newAverage
                  .toStringAsFixed(
                      2),
            ),
            'ratingCount':
                newCount,
          });
        },
      );

      if (!mounted) return;

      setState(() {
        widget.requestData[
            'hasReview'] = true;
      });
    } finally {
      if (!mounted) return;

      setState(() {
        isSubmittingReview = false;
      });
    }
  }

  Widget _buildStarRow({
    required int count,
    double size = 34,
    MainAxisAlignment alignment =
        MainAxisAlignment.center,
  }) {
    return Row(
      mainAxisAlignment: alignment,
      children: List.generate(5, (index) {
        return Padding(
          padding:
              const EdgeInsets.symmetric(
            horizontal: 4,
          ),
          child: Icon(
            Icons.star_rounded,
            color: index < count
                ? const Color(
                    0xFFF7C948)
                : Colors.white
                    .withOpacity(0.65),
            size: size,
          ),
        );
      }),
    );
  }

  Widget _detailRow(
    String title,
    String value,
  ) {
    return Padding(
      padding:
          const EdgeInsets.only(
        bottom: 12,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 14,
                color:
                    Colors.grey.shade700,
                fontWeight:
                    FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign:
                  TextAlign.end,
              style:
                  const TextStyle(
                fontSize: 14,
                fontWeight:
                    FontWeight.w700,
                color: Color(
                  0xFF1F2937,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final invoice = widget
            .requestData['invoice']
        as Map<String, dynamic>? ??
        {};

    final serviceType =
        invoice['serviceType']
                ?.toString() ??
            widget.requestData[
                    'serviceType']
                ?.toString() ??
            '-';

    final predictedPrice =
        invoice['predictedPrice'];

    final durationHours =
        invoice['durationHours'];

    final areaLevel =
        invoice['areaLevel']
            ?.toString();

    final distanceCategory =
        invoice['distanceCategory']
            ?.toString();

    final timeOfRequest =
        invoice['timeOfRequest']
                ?.toString() ??
            '-';

    final clientArea = widget
            .requestData['clientArea']
        ?.toString() ??
        '-';

    final technicianName =
        widget.requestData[
                    'technicianName']
                ?.toString() ??
            '-';

    final completedAt =
        formatDate(widget.requestData[
            'completedAt']);

    final generatedAt =
        formatDate(
            invoice['generatedAt']);

    final bool isFallback =
        invoice['fallback'] ==
            true;

    final bool canReview =
        widget.userRole ==
                'client' &&
            widget.requestData[
                    'status'] ==
                'completed' &&
            widget.requestData[
                    'hasReview'] !=
                true &&
            widget.requestData[
                    'technicianId'] !=
                null;

    final bool isTechnician =
        widget.userRole ==
            'technician';

    return Directionality(
      textDirection:
          TextDirection.rtl,
      child: Scaffold(
        backgroundColor:
            const Color(
          0xFFF3F4F8,
        ),
        appBar: AppBar(
          backgroundColor:
              const Color(
            0xFFF3F4F8,
          ),
          elevation: 0,
          centerTitle: true,
          title: const Text(
            'الفاتورة',
            style: TextStyle(
              color: Color(
                0xFF111827,
              ),
            ),
          ),
          iconTheme:
              const IconThemeData(
            color: Color(
              0xFF111827,
            ),
          ),
        ),
        body:
            SingleChildScrollView(
          padding:
              const EdgeInsets
                  .fromLTRB(
            18,
            8,
            18,
            24,
          ),
          child: Column(
            children: [
              Container(
                width:
                    double.infinity,
                decoration:
                    BoxDecoration(
                  color:
                      const Color(
                    0xFF0E63B6,
                  ),
                  borderRadius:
                      BorderRadius
                          .circular(
                    30,
                  ),
                ),
                child: Column(
                  children: [
                    const SizedBox(
                      height: 26,
                    ),
                    const Text(
                      'اجمالي السعر:',
                      style:
                          TextStyle(
                        color: Colors
                            .white,
                        fontSize:
                            18,
                        fontWeight:
                            FontWeight
                                .w700,
                      ),
                    ),
                    const SizedBox(
                      height: 34,
                    ),
                    Text(
                      predictedPrice ==
                              null
                          ? 'Pending AI Price'
                          : 'EGP ${predictedPrice.toString()}',
                      style:
                          const TextStyle(
                        color: Colors
                            .white,
                        fontSize:
                            34,
                        fontWeight:
                            FontWeight
                                .w500,
                      ),
                    ),
                    const SizedBox(
                      height: 34,
                    ),
                    Container(
                      width: 58,
                      height: 58,
                      decoration:
                          BoxDecoration(
                        color: Colors
                            .white,
                        borderRadius:
                            BorderRadius.circular(
                                29),
                      ),
                      child:
                          const Icon(
                        Icons
                            .engineering_outlined,
                        color: Color(
                            0xFF111827),
                        size: 30,
                      ),
                    ),

                    /// client only rating
                    if (!isTechnician) ...[
                      const SizedBox(
                        height: 28,
                      ),
                      const Text(
                        'قيم الفني',
                        style:
                            TextStyle(
                          color: Colors
                              .white,
                          fontSize:
                              17,
                          fontWeight:
                              FontWeight
                                  .w700,
                        ),
                      ),
                      const SizedBox(
                        height: 20,
                      ),
                      if (canReview)
                        GestureDetector(
                          onTap:
                              isSubmittingReview
                                  ? null
                                  : openRatingDialog,
                          child:
                              Padding(
                            padding:
                                const EdgeInsets.only(
                              bottom:
                                  26,
                            ),
                            child:
                                isSubmittingReview
                                    ? const SizedBox(
                                        width:
                                            28,
                                        height:
                                            28,
                                        child:
                                            CircularProgressIndicator(
                                          color:
                                              Colors.white,
                                          strokeWidth:
                                              2.4,
                                        ),
                                      )
                                    : _buildStarRow(
                                        count: selectedStars == 0
                                            ? 1
                                            : selectedStars,
                                      ),
                          ),
                        )
                      else
                        Padding(
                          padding:
                              const EdgeInsets.only(
                            bottom:
                                26,
                          ),
                          child:
                              _buildStarRow(
                            count:
                                0,
                          ),
                        ),
                    ] else
                      const SizedBox(
                        height: 26,
                      ),
                  ],
                ),
              ),

              const SizedBox(
                height: 18,
              ),

              if (isFallback)
                Container(
                  width:
                      double.infinity,
                  padding:
                      const EdgeInsets
                          .all(
                    14,
                  ),
                  decoration:
                      BoxDecoration(
                    color: Colors
                        .orange
                        .shade50,
                    borderRadius:
                        BorderRadius.circular(
                            16),
                  ),
                  child:
                      const Text(
                    'AI price is still pending.',
                  ),
                ),

              const SizedBox(
                height: 18,
              ),

              Container(
                width:
                    double.infinity,
                padding:
                    const EdgeInsets
                        .all(20),
                decoration:
                    BoxDecoration(
                  color:
                      Colors.white,
                  borderRadius:
                      BorderRadius
                          .circular(
                    24,
                  ),
                ),
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment
                          .start,
                  children: [
                    const Text(
                      'تفاصيل الفاتورة',
                      style:
                          TextStyle(
                        fontSize:
                            18,
                        fontWeight:
                            FontWeight
                                .w800,
                      ),
                    ),
                    const SizedBox(
                        height:
                            18),
                    _detailRow(
                        'رقم الطلب',
                        widget
                            .requestId),
                    _detailRow(
                        'نوع النسخة',
                        getRoleText()),
                    _detailRow(
                        'الخدمة',
                        serviceType),
                    _detailRow(
                        'المنطقة',
                        clientArea),
                    _detailRow(
                        'الفني',
                        technicianName),
                    _detailRow(
                        'وقت الطلب',
                        timeOfRequest),
                    _detailRow(
                        'مستوى المنطقة',
                        getAreaLevelText(
                            areaLevel)),
                    _detailRow(
                        'المسافة',
                        getDistanceCategoryText(
                            distanceCategory)),
                    _detailRow(
                      'مدة العمل',
                      durationHours ==
                              null
                          ? '-'
                          : '${durationHours.toString()} ساعة',
                    ),
                    _detailRow(
                        'طريقة الدفع',
                        'كاش'),
                    _detailRow(
                        'وقت الانتهاء',
                        completedAt),
                    _detailRow(
                        'وقت إنشاء الفاتورة',
                        generatedAt),
                  ],
                ),
              ),

              const SizedBox(
                height: 18,
              ),

              SizedBox(
                width:
                    double.infinity,
                height: 54,
                child:
                    ElevatedButton(
                  onPressed:
                      () async {
                    if (isTechnician) {
                      Navigator.pushAndRemoveUntil(
                        context,
                        MaterialPageRoute(
                          builder:
                              (_) =>
                                  const TechnicianHomeScreen(),
                        ),
                        (route) =>
                            false,
                      );
                    } else {
                      await FirebaseFirestore
                          .instance
                          .collection(
                              'requests')
                          .doc(widget
                              .requestId)
                          .update({
                        'clientClosed':
                            true,
                      });

                      if (!mounted)
                        return;

                      Navigator.pushAndRemoveUntil(
                        context,
                        MaterialPageRoute(
                          builder:
                              (_) =>
                                  const ClientHomeScreen(),
                        ),
                        (route) =>
                            false,
                      );
                    }
                  },
                  style:
                      ElevatedButton.styleFrom(
                    backgroundColor:
                        const Color(
                      0xFF111827,
                    ),
                    foregroundColor:
                        Colors.white,
                    shape:
                        RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(
                              16),
                    ),
                  ),
                  child: Text(
                    isTechnician
                        ? 'العودة للرئيسية'
                        : 'إنهاء',
                    style:
                        const TextStyle(
                      fontSize:
                          17,
                      fontWeight:
                          FontWeight
                              .w700,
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