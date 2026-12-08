import 'dart:io';

import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/chain.dart';
import '../domain/trip.dart';

/// A gauge photo kept in the app's folder, named by its fingerprint.
class CapturedPhoto {
  const CapturedPhoto({required this.sha256, required this.path});
  final String sha256;
  final String path;
}

/// Why a photo or a location could not be had. Shown to the operator as is.
class EvidenceUnavailable implements Exception {
  const EvidenceUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Where the photo and the location come from. The phone in real use; a fake
/// in tests.
abstract class EvidenceSource {
  /// Opens the camera. Null if the operator backed out.
  Future<CapturedPhoto?> takeGaugePhoto();

  /// One location fix. Throws [EvidenceUnavailable] with a reason.
  Future<GeoFix> locate();
}

/// For a device without a camera or location, and for tests.
class NoEvidence implements EvidenceSource {
  const NoEvidence();
  @override
  Future<CapturedPhoto?> takeGaugePhoto() async =>
      throw const EvidenceUnavailable('No camera on this device.');
  @override
  Future<GeoFix> locate() async =>
      throw const EvidenceUnavailable('No location on this device.');
}

/// The phone's camera and location, through the two plugins.
class DeviceEvidence implements EvidenceSource {
  DeviceEvidence(this.photoDir);

  final Directory photoDir;
  final ImagePicker _picker = ImagePicker();

  @override
  Future<CapturedPhoto?> takeGaugePhoto() async {
    final XFile? shot;
    try {
      shot = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 75,
      );
    } on Exception catch (e) {
      throw EvidenceUnavailable('The camera could not be opened ($e).');
    }
    if (shot == null) return null;
    try {
      final bytes = await shot.readAsBytes();
      final sha = photoFingerprint(bytes);
      await photoDir.create(recursive: true);
      final file = File('${photoDir.path}/$sha.jpg');
      // The name is the fingerprint, so the same photo is stored once and a
      // file that no longer matches its name has been changed.
      if (!file.existsSync()) await file.writeAsBytes(bytes, flush: true);
      return CapturedPhoto(sha256: sha, path: file.path);
    } on FileSystemException catch (e) {
      throw EvidenceUnavailable('The photo could not be kept: ${e.message}.');
    }
  }

  @override
  Future<GeoFix> locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const EvidenceUnavailable('Location is switched off.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw const EvidenceUnavailable('Location permission was refused.');
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (p.isMocked) {
        // A fake-GPS app is running; a fix from it is worse than none.
        throw const EvidenceUnavailable(
          'A mock-location app is active, so no location was recorded.',
        );
      }
      return GeoFix.fromDegrees(p.latitude, p.longitude, p.accuracy);
    } on EvidenceUnavailable {
      rethrow;
    } on Exception catch (e) {
      throw EvidenceUnavailable('No location fix ($e).');
    }
  }
}
