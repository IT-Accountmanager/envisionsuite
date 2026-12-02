import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:maamaaspartner/Registration01/models/vendor_form_data.dart';
import '../../API/Apiclient.dart';

class VendorApiService {
  static const String _endpoint = 'api/vendors';
  static const String _foodBaseUrl = 'https://backend.maamaas.com/food/';
  // static const String _foodBaseUrl = 'http://staging.maamaas.com:8080/food/';

  static Future<Map<String, dynamic>?> getVendor(String vendorId) async {
    try {
      final response = await ApiClient.get(
        '$_endpoint/$vendorId',
        service: 'food',
      );
      if (response.statusCode == 200) return jsonDecode(response.body);

      return null;
    } catch (e) {
      debugPrint('GET Vendor Error: $e');
      return null;
    }
  }

  static Future<VendorFormData?> getVendorFormData(String vendorId) async {
    final raw = await getVendor(vendorId);
    if (raw == null) return null;
    return parseVendorData(raw);
  }

  static VendorFormData parseVendorData(Map<String, dynamic> data) {
    debugPrint('🟢 Parsing vendor data for ID: ${data['vendorId']}');
    return VendorFormData(
      companyName: data['registeredName'] ?? data['companyName'] ?? '',
      brandName: data['brandName']?.toString() ?? '',
      position: data['position'] ?? '',
      verticalType: _normalizeVendorType(data['vendorType'] ?? ''),
      doorNumber: data['doorNumber'] ?? '',
      addressLine: data['addressLine'] ?? '',
      landMark: data['landMark'] ?? '',
      city: data['city'] ?? '',
      state: data['state'] ?? '',
      pincode: data['pincode']?.toString() ?? '',
      latitude: data['latitude']?.toDouble(),
      longitude: data['longitude']?.toDouble(),
      address: data['fullAddress'] ?? '',
      contactName: data['holderName'] ?? data['ownerName'] ?? '',
      phone: data['mobileNumber']?.toString() ?? '',
      email: data['email'] ?? '',
      aadhar: data['aadharNumber']?.toString() ?? '',
      aadharFile: null,
      gst: data['gstNumber'] ?? '',
      gstFile: null,
      pan: data['panCardNumber'] ?? '',
      panFile: null,
      fssaiNo: data['fssaiLicenseNumber'] ?? '',
      fssaiStart: data['fssaiStartDate'] ?? '',
      fssaiEnd: data['fssaiEndDate'] ?? '',
      fssaiFile: null,
      tradeLicenseNo: data['tradeLicenseNumber'] ?? '',
      tradeStart: data['tradeLicenseStartDate'] ?? '',
      tradeEnd: data['tradeLicenseEndDate'] ?? '',
      tradeLicenseFile: null,
      labourLicenseNo: data['labourLicenseNumber'] ?? '',
      labourStart: data['labourStartDate'] ?? '',
      labourEnd: data['labourEndDate'] ?? '',
      labourFile: null,
      bankName: data['branchName'] ?? data['bankName'] ?? '',
      ifsc: data['ifscCode'] ?? '',
      accountNumber: data['accountNumber']?.toString() ?? '',
      passbookFile: null,
    );
  }

  static Future<bool> registerVendor(
    String vendorId,
    VendorFormData formData,
  ) async {
    final normalised = await _normaliseFileExtensions(_buildFileMap(formData));
    try {
      final response = await ApiClient.sendMultipartRequest(
        endpoint: '$_endpoint/$vendorId',
        method: 'POST',
        service: 'food',
        data: {'vendorData': jsonEncode(_buildVendorJson(vendorId, formData))},
        files: normalised,
      );
      debugPrint('registerVendor → ${response.statusCode}: ${response.body}');
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('registerVendor Error: $e');
      return false;
    } finally {
      _deleteTempFiles(normalised);
    }
  }

  static Future<PublicRegisterResult> registerVendorPublic(
    String vendorId,
    VendorFormData formData,
  ) async {
    try {
      final uri = Uri.parse('$_foodBaseUrl$_endpoint/$vendorId');
      final request = http.MultipartRequest('POST', uri)
        ..headers['Accept'] = 'application/json';

      request.files.add(
        http.MultipartFile.fromString(
          'vendorData',
          jsonEncode(_buildVendorJson(vendorId, formData)),
          contentType: MediaType('application', 'json'),
        ),
      );

      for (final entry in _buildFileMap(formData).entries) {
        final mimeType = _mimeTypeForFile(entry.value);
        request.files.add(
          await http.MultipartFile.fromPath(
            entry.key,
            entry.value.path,
            contentType: MediaType.parse(mimeType),
          ),
        );
      }

      final streamed = await request.send().timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw Exception('Request timed out'),
      );
      final response = await http.Response.fromStream(streamed);

      if (response.statusCode == 200 || response.statusCode == 201) {
        return const PublicRegisterResult(success: true);
      }

      String errorMessage = 'Registration failed (${response.statusCode})';
      try {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        errorMessage =
            body['message']?.toString() ??
            body['error']?.toString() ??
            body['msg']?.toString() ??
            errorMessage;
      } catch (_) {
        if (response.body.isNotEmpty) errorMessage = response.body;
      }
      return PublicRegisterResult(success: false, errorMessage: errorMessage);
    } catch (e) {
      debugPrint('registerVendorPublic Error: $e');
      return PublicRegisterResult(
        success: false,
        errorMessage: 'Network error: ${e.toString()}',
      );
    }
  }

  // ── Shared Helpers ─────────────────────────────────────────────────────────
  static Map<String, dynamic> _buildVendorJson(
    String vendorId,
    VendorFormData f,
  ) => {
    'vendorId': int.tryParse(vendorId) ?? 0,
    'latitude': f.latitude ?? 0,
    'longitude': f.longitude ?? 0,
    'fullAddress': f.address,
    'addressLine': f.addressLine,
    'doorNumber': f.doorNumber,
    'landMark': f.landMark,
    'city': f.city,
    'state': f.state.isEmpty ? 'Telangana' : f.state,
    'pincode': int.tryParse(f.pincode) ?? 0,
    'companyName': f.companyName,
    'registeredName': f.companyName,
    'ownerName': f.companyName,
    'brandName': f.brandName,
    'position': f.position,
    'vendorType': _normalizeVendorType(f.verticalType),
    'holderName': f.contactName,
    'mobileNumber': f.phone,
    'email': f.email,
    'aadharNumber': f.aadhar,
    'panCardNumber': f.pan,
    'gstNumber': f.gst,
    'tradeLicenseNumber': f.tradeLicenseNo,
    'tradeLicenseStartDate': f.tradeStart,
    'tradeLicenseEndDate': f.tradeEnd,
    'fssaiLicenseNumber': f.fssaiNo,
    'fssaiStartDate': f.fssaiStart,
    'fssaiEndDate': f.fssaiEnd,
    'labourLicenseNumber': f.labourLicenseNo,
    'labourStartDate': f.labourStart,
    'labourEndDate': f.labourEnd,
    'accountNumber': f.accountNumber,
    'ifscCode': f.ifsc,
    'bankName': f.bankName,
    'branchName': f.bankName,
    'aadharNumberStatus': false,
    'panCardStatus': false,
    'gstNumberStatus': false,
    'tradeLicenseStatus': false,
    'labourLicenseStatus': false,
    'fssaiLicenseStatus': false,
    'online': false,
    'termsAndConditions': true,
  };

  static Map<String, File> _buildFileMap(VendorFormData f) => {
    if (f.aadharFile != null) 'aadharPhotoFront': f.aadharFile!,
    if (f.panFile != null) 'panCard': f.panFile!,
    if (f.passbookFile != null) 'passbook': f.passbookFile!,
    if (f.labourFile != null) 'labourLicense': f.labourFile!,
    if (f.fssaiFile != null) 'fssaiLicense': f.fssaiFile!,
    if (f.tradeLicenseFile != null) 'tradeLicense': f.tradeLicenseFile!,
    if (f.gstFile != null) 'gstFile': f.gstFile!,
  };

  static String _mimeTypeForFile(File file) {
    final ext = file.path.split('.').last.toLowerCase();
    switch (ext) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'pdf':
        return 'application/pdf';
      case 'webp':
        return 'image/webp';
      case 'heic':
        return 'image/heic';
      default:
        return 'image/jpeg';
    }
  }

  static String _normalizeVendorType(String type) {
    if (type.isEmpty) return 'Restaurant';
    switch (type.toLowerCase().trim()) {
      case 'restaurant':
        return 'Restaurant';
      case 'hotel':
        return 'Hotel';
      case 'cafe':
        return 'CAFE';
      case 'cloud_kitchen':
      case 'cloud kitchen':
        return 'CLOUD_KITCHEN';
      case 'food_court':
      case 'food court':
        return 'FOOD_COURT';
      case 'street_food':
      case 'street food':
        return 'STREET_FOOD';
      case 'bakery':
        return 'BAKERY';
      default:
        return 'Restaurant';
    }
  }

  static Future<Map<String, File>> _normaliseFileExtensions(
    Map<String, File> fileMap,
  ) async {
    final result = <String, File>{};
    for (final entry in fileMap.entries) {
      final file = entry.value;
      final mime = _mimeTypeForFile(file);
      final expectedExt =
          {
            'image/jpeg': 'jpg',
            'image/png': 'png',
            'application/pdf': 'pdf',
            'image/webp': 'webp',
            'image/heic': 'heic',
          }[mime] ??
          'jpg';
      final currentExt = file.path.contains('.')
          ? file.path.split('.').last.toLowerCase()
          : '';
      if (currentExt == expectedExt ||
          (currentExt == 'jpeg' && expectedExt == 'jpg')) {
        result[entry.key] = file;
      } else {
        final tmpDir = Directory.systemTemp;
        final tmpPath =
            '${tmpDir.path}/vendor_upload_${entry.key}_${DateTime.now().millisecondsSinceEpoch}.$expectedExt';
        final tmpFile = await file.copy(tmpPath);
        result[entry.key] = tmpFile;
      }
    }
    return result;
  }

  static void _deleteTempFiles(Map<String, File> normalised) {
    final tmpDir = Directory.systemTemp.path;
    for (final file in normalised.values) {
      if (file.path.startsWith(tmpDir)) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
    }
  }
}

class PublicRegisterResult {
  final bool success;
  final String? errorMessage;
  const PublicRegisterResult({required this.success, this.errorMessage});
}
