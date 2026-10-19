
///  description: 封装permission_handler

import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
// import '/project/configs/project_config.dart';
import '../widgets/zjc_dialog.dart';
import 'zjc_device_utils.dart';
import '../../../index.dart';

class ZjcPermissionUtils {
  /// 请求权限
  static Future<bool> _requestPermission(Permission permission, String message) async {
    var status = await permission.status;
    if (status.isGranted || status.isLimited) {
      return true;
    }
    if (status.isDenied) {
      PermissionStatus permissionStatus = await permission.request();
      if (permissionStatus.isGranted || permissionStatus.isLimited) {
        return true;
      }
      if (permissionStatus.isPermanentlyDenied || permissionStatus.isDenied) {
        _showDialog(message);
        return false;
      }
      return false;
    }
    // 永久拒绝
    if (status.isPermanentlyDenied) {
      _showDialog(message);
      return false;
    }

    // iOS14+部分访问相册
    // bool isLimited = await permission.isLimited;
    // if (isLimited) {
    //   _showDialog('你已设置应用只能访问部分相册资源，请前往设置改为所有');
    //   return false;
    // }
    return false;
  }

  static _showDialog(String message) {
    Future.delayed(const Duration(milliseconds: 200), () {
      // 这里context树待观察
      BuildContext context = MainPage.navigatorKey.currentContext!;
      ZjcDialog.show(context, title: '提示', content: message, clickBtnPop: false, onConfirm: () {
        Navigator.of(context).pop(false);
        openAppSettings();
      }, onCancel: () {
        Navigator.of(context).pop(false);
      });
    });
  }

  /// 相册 权限检查和请求
  static Future<bool> photos({String message = '暂无相册权限，请前往设置开启权限'}) async {
    Permission permission = Permission.photos;
    if (ZjcDeviceUtils.isAndroid) {
      AndroidDeviceInfo androidInfo = await DeviceInfoPlugin().androidInfo;
      final sdk = androidInfo.version.sdkInt;
      // Android 13+ (API 33): READ_MEDIA_IMAGES 通过 Permission.photos 请求
      // Android 12 及以下 (API 32-): READ_EXTERNAL_STORAGE 通过 Permission.storage 请求
      if (sdk < 33) {
        permission = Permission.storage;
      }
      debugPrint('[相册权限] Android SDK=$sdk, 使用 permission=${permission.toString()}');
    }
    final status = await permission.status;
    debugPrint('[相册权限] 当前状态: $status');
    if (status.isGranted || status.isLimited) {
      return true;
    }
    bool isGranted = await _requestPermission(permission, message);
    debugPrint('[相册权限] 请求后结果: $isGranted');
    return isGranted;
  }

  /// 相机 权限检查和请求
  static Future<bool> camera({String message = '暂无相机权限，请前往设置开启权限'}) async {
    bool isGranted = await _requestPermission(Permission.camera, message);
    return isGranted;
  }

  /// 麦克风 权限检查和请求
  static Future<bool> microphone({String message = '暂无麦克风权限，请前往设置开启权限'}) async {
    bool isGranted = await _requestPermission(Permission.microphone, message);
    return isGranted;
  }

  /// 手机存储 权限检查和请求
  static Future<bool> storage({String message = '暂无手机存储权限，请前往设置开启权限'}) async {
    bool isGranted = await _requestPermission(Permission.storage, message);
    return isGranted;
  }
}

// // 相机权限
// var isGrantedCamera = await Permission.camera.request().isGranted;
// if (!isGrantedCamera) {
//   JhProgressHUD.showText('暂无相机权限,请前往设置开启权限');
//   return;
// }
//
// // 麦克风权限
// var isGrantedMicrophone = await Permission.microphone.request().isGranted;
// if (!isGrantedMicrophone) {
//   JhProgressHUD.showText('暂无麦克风权限,请前往设置开启权限');
//   return;
// }
