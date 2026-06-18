## Instructions for Installation

Follow these steps to install and run the OSTA Flutter application on your local machine.

---

### 1. Prerequisites

Before running the project, make sure you have the following tools installed:

* Flutter SDK
* Dart SDK
* Android Studio or VS Code
* Git
* Firebase account
* Android Emulator or a real Android device

You can check that Flutter is installed correctly by running:

```bash
flutter doctor
```

Make sure there are no critical errors before continuing.

---

### 2. Clone the Repository

Open the terminal and run:

```bash
git clone https://github.com/adinazz099-boop/OSTA-Flutter-App.git
```

Then open the project folder:

```bash
cd OSTA-Flutter-App
```

---

### 3. Install Project Dependencies

Run the following command to download all required Flutter packages:

```bash
flutter pub get
```

---

### 4. Firebase Setup

This project uses Firebase for authentication and database services.
For security reasons, Firebase configuration files are not included in this public repository.

You need to create or connect a Firebase project, then add the required Firebase configuration files.

Required files:

```text
android/app/google-services.json
lib/firebase_options.dart
```

Steps:

1. Go to Firebase Console.
2. Create a new Firebase project or use an existing one.
3. Add an Android app to the Firebase project.
4. Use the same Android package name used in this Flutter project.
5. Download the `google-services.json` file.
6. Place it inside:

```text
android/app/google-services.json
```

7. Generate the Flutter Firebase options file using FlutterFire CLI:

```bash
dart pub global activate flutterfire_cli
flutterfire configure
```

8. Make sure the generated file exists in:

```text
lib/firebase_options.dart
```

---

### 5. Enable Firebase Services

In Firebase Console, enable the following services:

* Firebase Authentication
* Cloud Firestore
* Firebase Storage, if required by your version of the project

For Authentication, enable:

```text
Email/Password Sign-in
```

Cloud Firestore is used to store:

```text
users
requests
request_offers
reviews
```

These collections can be created automatically when the app starts saving data.

---

### 6. Run the Application

Connect an Android device or start an Android emulator, then run:

```bash
flutter run
```

If you have more than one device connected, you can check available devices using:

```bash
flutter devices
```

Then run the app on a specific device:

```bash
flutter run -d DEVICE_ID
```

---

### 7. Notes

* The app will not run correctly without Firebase configuration files.
* Make sure location permission is allowed on the device.
* A stable internet connection is required because the app depends on Firebase, maps, live tracking, and AI pricing API.
* If the AI pricing API is deployed online, make sure the API URL used inside the app is correct and active.
* If you face dependency issues, run:

```bash
flutter clean
flutter pub get
flutter run
```

---

### 8. Future Updates

After making changes to the project, use the following Git commands to upload updates to GitHub:

```bash
git add .
git commit -m "Update project"
git push
```
