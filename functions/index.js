const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const admin = require('firebase-admin');

admin.initializeApp();

exports.sendNewOfferNotification = onDocumentCreated(
  'request_offers/{offerId}',
  async (event) => {
    const offer = event.data.data();

    if (!offer) return;

    const technicianId = offer.technicianId;
    if (!technicianId) return;

    const technicianDoc = await admin.firestore()
      .collection('users')
      .doc(technicianId)
      .get();

    if (!technicianDoc.exists) return;

    const technicianData = technicianDoc.data();
    const token = technicianData.fcmToken;

    if (!token) {
      console.log('No FCM token found for technician:', technicianId);
      return;
    }

    const message = {
      token: token,
      notification: {
        title: 'New Request Offer',
        body: `You have a new ${offer.serviceType} request`,
      },
      data: {
        requestId: offer.requestId ?? '',
        offerId: event.params.offerId ?? '',
        type: 'new_offer',
        serviceType: offer.serviceType ?? '',
      },
    };

    await admin.messaging().send(message);
    console.log('Notification sent to technician:', technicianId);
  }
);